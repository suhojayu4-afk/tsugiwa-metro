-- つぎは Metro accounts (optional login): coins and bought items follow the
-- account to another phone, and one account is used on ONE phone at a time.
--
-- What is stored: the login's id (auth.users, no name, no e-mail asked for),
-- the coin balance, bought items, purchases. No location, no trips, no stamps.
--
-- The app never writes these tables directly: every change goes through the
-- functions below, which check that the caller's phone is the account's
-- current phone. A login on a new phone calls claim_device(); from then on
-- the old phone's calls answer 'device_replaced' and it signs itself out.

create table public.accounts (
  user_id uuid primary key references auth.users (id) on delete cascade,
  coins integer not null default 0 check (coins >= 0),
  -- The phone this account is used on now (a random id the app makes at install).
  device_id uuid,
  device_since timestamptz,
  -- The coins a phone had before its first login are taken over once.
  local_taken boolean not null default false,
  created_at timestamptz not null default now()
);

create table public.account_items (
  user_id uuid not null references public.accounts (user_id) on delete cascade,
  item_id text not null check (char_length(item_id) between 1 and 80),
  got_at timestamptz not null default now(),
  primary key (user_id, item_id)
);

-- Coin changes made on the phone (a trip's coins, buying an item with coins).
-- The id is made on the phone, so one sent twice after a lost reply counts once.
create table public.coin_events (
  id uuid primary key,
  user_id uuid not null references public.accounts (user_id) on delete cascade,
  delta integer not null,
  reason text not null check (reason in ('trip', 'bonus', 'invite', 'item', 'local')),
  item_id text,
  at timestamptz not null default now()
);
create index coin_events_user_at on public.coin_events (user_id, at);

-- Money purchases, written only by the server after the store confirmed them
-- (the verify-purchase function, with the service key). One store transaction
-- gives coins once.
create table public.purchases (
  id bigint generated always as identity primary key,
  user_id uuid not null references public.accounts (user_id) on delete cascade,
  store text not null check (store in ('apple', 'google')),
  product_id text not null,
  transaction_id text not null,
  coins integer not null default 0 check (coins >= 0),
  item_id text,
  at timestamptz not null default now(),
  unique (store, transaction_id)
);

alter table public.accounts enable row level security;
alter table public.account_items enable row level security;
alter table public.coin_events enable row level security;
alter table public.purchases enable row level security;

-- Reading one's own rows is allowed; there is no insert/update/delete policy,
-- so the app can change nothing except through the functions.
create policy "own account" on public.accounts for select using (auth.uid() = user_id);
create policy "own items" on public.account_items for select using (auth.uid() = user_id);
create policy "own coin events" on public.coin_events for select using (auth.uid() = user_id);
create policy "own purchases" on public.purchases for select using (auth.uid() = user_id);

-- Limits on what a phone may report (a tampered app cannot mint coins freely;
-- coins bought with money only ever come from `purchases`).
create or replace function public.coin_limits()
returns table (max_gain_event integer, max_gain_day integer, max_local integer)
language sql immutable
as $$ select 400, 1500, 5000 $$;

-- The caller's account as the app shows it.
create or replace function public.account_state(p_user uuid)
returns jsonb
language sql stable security definer set search_path = public
as $$
  select jsonb_build_object(
    'coins', a.coins,
    'device_id', a.device_id,
    'local_taken', a.local_taken,
    'items', coalesce((select jsonb_agg(i.item_id order by i.item_id) from account_items i where i.user_id = a.user_id), '[]'::jsonb)
  )
  from accounts a where a.user_id = p_user
$$;
revoke all on function public.account_state(uuid) from public, anon, authenticated;

-- Login on this phone: it becomes the account's one phone (the phone used
-- before is signed out the next time it talks to the server).
create or replace function public.claim_device(p_device uuid)
returns jsonb
language plpgsql security definer set search_path = public
as $$
declare
  v_user uuid := auth.uid();
begin
  if v_user is null then raise exception 'not_signed_in'; end if;
  if p_device is null then raise exception 'no_device'; end if;
  insert into accounts (user_id, device_id, device_since)
    values (v_user, p_device, now())
    on conflict (user_id) do update
      set device_id = excluded.device_id,
          device_since = case when accounts.device_id is distinct from excluded.device_id then now() else accounts.device_since end;
  return account_state(v_user);
end $$;

-- Every other call starts here: the account row, locked, and only for its
-- current phone.
create or replace function public.my_account(p_device uuid)
returns public.accounts
language plpgsql security definer set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_acc accounts;
begin
  if v_user is null then raise exception 'not_signed_in'; end if;
  select * into v_acc from accounts where user_id = v_user for update;
  if not found then raise exception 'no_account'; end if;
  if v_acc.device_id is distinct from p_device then raise exception 'device_replaced'; end if;
  return v_acc;
end $$;
revoke all on function public.my_account(uuid) from public, anon, authenticated;

-- The phone's coin changes since the last sync, oldest first:
--   [{"id": uuid, "delta": 10, "reason": "trip"},
--    {"id": uuid, "delta": -300, "reason": "item", "item_id": "scene_shibuya"}]
-- Returns the account as it is afterwards. Events seen before are skipped;
-- a gain over the limits is cut to what is left of the day's allowance; a
-- spend the balance cannot pay is refused whole ('rejected' lists those ids,
-- and the phone takes the item back).
create or replace function public.sync_coins(p_device uuid, p_events jsonb)
returns jsonb
language plpgsql security definer set search_path = public
as $$
declare
  v_acc accounts := my_account(p_device);
  v_lim record;
  v_e jsonb;
  v_id uuid;
  v_delta integer;
  v_reason text;
  v_item text;
  v_today integer;
  v_rejected jsonb := '[]'::jsonb;
begin
  select * into v_lim from coin_limits();
  if jsonb_typeof(coalesce(p_events, '[]'::jsonb)) <> 'array' or jsonb_array_length(coalesce(p_events, '[]'::jsonb)) > 500 then
    raise exception 'bad_events';
  end if;
  select coalesce(sum(delta), 0) into v_today
    from coin_events where user_id = v_acc.user_id and delta > 0 and reason <> 'local' and at >= now() - interval '24 hours';

  for v_e in select * from jsonb_array_elements(coalesce(p_events, '[]'::jsonb)) loop
    v_id := (v_e ->> 'id')::uuid;
    v_delta := (v_e ->> 'delta')::integer;
    v_reason := v_e ->> 'reason';
    v_item := v_e ->> 'item_id';
    if v_id is null or v_delta is null or v_delta = 0 or v_reason is null or v_reason = 'local' then
      raise exception 'bad_events';
    end if;
    if exists (select 1 from coin_events where id = v_id) then continue; end if;

    if v_delta > 0 then
      if v_reason not in ('trip', 'bonus', 'invite') then raise exception 'bad_events'; end if;
      v_delta := least(v_delta, v_lim.max_gain_event, greatest(v_lim.max_gain_day - v_today, 0));
      if v_delta = 0 then
        v_rejected := v_rejected || to_jsonb(v_id);
        continue;
      end if;
      v_today := v_today + v_delta;
    else
      if v_reason <> 'item' or v_item is null then raise exception 'bad_events'; end if;
      if v_acc.coins + v_delta < 0 then
        v_rejected := v_rejected || to_jsonb(v_id);
        continue;
      end if;
      insert into account_items (user_id, item_id) values (v_acc.user_id, v_item) on conflict do nothing;
    end if;

    insert into coin_events (id, user_id, delta, reason, item_id) values (v_id, v_acc.user_id, v_delta, v_reason, v_item);
    v_acc.coins := v_acc.coins + v_delta;
  end loop;

  update accounts set coins = v_acc.coins where user_id = v_acc.user_id;
  return account_state(v_acc.user_id) || jsonb_build_object('rejected', v_rejected);
end $$;

-- First login on a phone that was used without an account: its coins and
-- items come along, once per account (so several phones cannot be poured
-- into one account).
create or replace function public.take_local(p_device uuid, p_coins integer, p_items text[])
returns jsonb
language plpgsql security definer set search_path = public
as $$
declare
  v_acc accounts := my_account(p_device);
  v_lim record;
  v_coins integer;
begin
  if v_acc.local_taken then return account_state(v_acc.user_id); end if;
  select * into v_lim from coin_limits();
  v_coins := least(greatest(coalesce(p_coins, 0), 0), v_lim.max_local);
  if coalesce(array_length(p_items, 1), 0) > 500 then raise exception 'bad_items'; end if;
  if v_coins > 0 then
    insert into coin_events (id, user_id, delta, reason) values (gen_random_uuid(), v_acc.user_id, v_coins, 'local');
  end if;
  insert into account_items (user_id, item_id)
    select v_acc.user_id, i from unnest(coalesce(p_items, '{}'::text[])) as i
    where char_length(i) between 1 and 80
    on conflict do nothing;
  update accounts set coins = coins + v_coins, local_taken = true where user_id = v_acc.user_id;
  return account_state(v_acc.user_id);
end $$;

-- 設定 > アカウントを削除: the login and everything stored for it.
create or replace function public.delete_account()
returns void
language plpgsql security definer set search_path = public, auth
as $$
declare
  v_user uuid := auth.uid();
begin
  if v_user is null then raise exception 'not_signed_in'; end if;
  delete from auth.users where id = v_user;
end $$;

revoke all on function public.claim_device(uuid) from public, anon;
revoke all on function public.sync_coins(uuid, jsonb) from public, anon;
revoke all on function public.take_local(uuid, integer, text[]) from public, anon;
revoke all on function public.delete_account() from public, anon;
grant execute on function public.claim_device(uuid) to authenticated;
grant execute on function public.sync_coins(uuid, jsonb) to authenticated;
grant execute on function public.take_local(uuid, integer, text[]) to authenticated;
grant execute on function public.delete_account() to authenticated;
