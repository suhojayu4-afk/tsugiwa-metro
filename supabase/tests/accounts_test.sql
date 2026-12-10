\set ON_ERROR_STOP on
create schema if not exists auth;
create table if not exists auth.users (id uuid primary key);
create or replace function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('test.uid', true), '')::uuid $$;
do $$ begin
  if not exists (select 1 from pg_roles where rolname='anon') then create role anon; end if;
  if not exists (select 1 from pg_roles where rolname='authenticated') then create role authenticated; end if;
end $$;
\i /mig.sql
grant usage on schema public, auth to authenticated;
grant select on all tables in schema public to authenticated;
insert into auth.users (id) values ('00000000-0000-0000-0000-0000000000a1');
set role authenticated;
set test.uid = '00000000-0000-0000-0000-0000000000a1';
\echo == login on phone 1
select claim_device('11111111-1111-1111-1111-111111111111');
\echo == local coins taken once (capped 5000), twice does nothing
select take_local('11111111-1111-1111-1111-111111111111', 9999, array['scene_a']);
select take_local('11111111-1111-1111-1111-111111111111', 9999, array['scene_b']);
\echo == sync: trip +10, same id again, spend 300, spend too much, oversized gain
select sync_coins('11111111-1111-1111-1111-111111111111', '[
 {"id":"aaaaaaaa-0000-0000-0000-000000000001","delta":10,"reason":"trip"},
 {"id":"aaaaaaaa-0000-0000-0000-000000000001","delta":10,"reason":"trip"},
 {"id":"aaaaaaaa-0000-0000-0000-000000000002","delta":-300,"reason":"item","item_id":"scene_c"},
 {"id":"aaaaaaaa-0000-0000-0000-000000000003","delta":-99999,"reason":"item","item_id":"scene_x"},
 {"id":"aaaaaaaa-0000-0000-0000-000000000004","delta":100000,"reason":"trip"}]');
\echo == direct write must fail
update accounts set coins = 999999;
do $$ begin insert into account_items (user_id, item_id) values ('00000000-0000-0000-0000-0000000000a1', 'free_item'); raise notice 'INSERT ALLOWED'; exception when insufficient_privilege then raise notice 'direct insert refused: ok'; end $$;
\echo == login on phone 2, then phone 1 is refused
select claim_device('22222222-2222-2222-2222-222222222222') as on_phone2_after_tamper_attempts;
do $$ begin perform sync_coins('11111111-1111-1111-1111-111111111111', '[]'); raise exception 'OLD PHONE STILL WORKS'; exception when others then if sqlerrm = 'device_replaced' then raise notice 'old phone refused: ok'; else raise; end if; end $$;
\echo == delete account
select delete_account();
reset role;
select (select count(*) from auth.users) users, (select count(*) from accounts) accounts, (select count(*) from coin_events) events, (select count(*) from account_items) items;
