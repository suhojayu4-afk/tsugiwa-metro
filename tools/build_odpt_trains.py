"""Real Tokyo trains, train by train, from the ODPT Center (公共交通オープンデータ).

    python tools/build_odpt_trains.py           # fetch (cached) + build
    python tools/build_odpt_trains.py --refetch # fetch again (new timetable revision)

Needs secrets.json {"ODPT_KEY": ...} (gitignored). Raw answers are cached in
tools/data/odpt/ (gitignored, ~100 MB).

Writes assets/cities/tokyo/trains.json in the compact form CityData reads:
    {lineId: {"st": [stationId, ...],
              "weekday": [[no, kind, to, [i0, dep0, di, dt, dw, di, dt, dw, ...]], ...],
              "holiday": [...]}}
i0 = first stop's index into "st", dep0 = its departure in minutes of the
service day (04:00 start; 00:30 = 1470); then for each next stop: di = index
step, dt = minutes from the previous departure to arriving, dw = minutes standing.

Sources: odpt:TrainTimetable where the operator publishes it; Yurikamome only
publishes odpt:StationTimetable, so its trains are put together from those
(the last stop's arrival = the departure before it + the usual run time).
Calendars: weekday = Weekday; holiday = SaturdayHoliday, or else Holiday.
JR East and the private railways are not on api.odpt.org: they keep estimates.
"""

import json
import os
import re
import sys
import time
import unicodedata
import urllib.parse
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CITY = os.path.join(ROOT, 'assets', 'cities', 'tokyo')
CACHE = os.path.join(ROOT, 'tools', 'data', 'odpt')
API = 'https://api.odpt.org/api/v4/'

# ODPT railway -> app lines it may fall on (a train is cut where it moves to another).
RAILWAYS = {
    'odpt.Railway:TokyoMetro.Ginza': ['tokyo.ginza'],
    'odpt.Railway:TokyoMetro.Marunouchi': ['tokyo.marunouchi', 'tokyo.marunouchi_branch'],
    'odpt.Railway:TokyoMetro.MarunouchiBranch': ['tokyo.marunouchi_branch'],
    'odpt.Railway:TokyoMetro.Hibiya': ['tokyo.hibiya'],
    'odpt.Railway:TokyoMetro.Tozai': ['tokyo.tozai'],
    'odpt.Railway:TokyoMetro.Chiyoda': ['tokyo.chiyoda'],
    'odpt.Railway:TokyoMetro.Yurakucho': ['tokyo.yurakucho'],
    'odpt.Railway:TokyoMetro.Hanzomon': ['tokyo.hanzomon'],
    'odpt.Railway:TokyoMetro.Namboku': ['tokyo.namboku'],
    'odpt.Railway:TokyoMetro.Fukutoshin': ['tokyo.fukutoshin'],
    'odpt.Railway:Toei.Asakusa': ['tokyo.toei_asakusa'],
    'odpt.Railway:Toei.Mita': ['tokyo.toei_mita'],
    'odpt.Railway:Toei.Shinjuku': ['tokyo.toei_shinjuku'],
    'odpt.Railway:Toei.Oedo': ['tokyo.toei_oedo', 'tokyo.toei_oedo_branch'],
    'odpt.Railway:Toei.Arakawa': ['tokyo.toden_arakawa'],
    'odpt.Railway:Toei.NipporiToneri': ['tokyo.nippori_toneri'],
    'odpt.Railway:YokohamaMunicipal.Blue': ['tokyo.yokohama_blue'],
    'odpt.Railway:YokohamaMunicipal.Green': ['tokyo.yokohama_green'],
    'odpt.Railway:TWR.Rinkai': ['tokyo.rinkai'],
    'odpt.Railway:MIR.TsukubaExpress': ['tokyo.tsukuba_express'],
    'odpt.Railway:TamaMonorail.TamaMonorail': ['tokyo.tama_monorail'],
    'odpt.Railway:Yurikamome.Yurikamome': ['tokyo.yurikamome'],
}
OPERATORS = sorted({r.split(':')[1].split('.')[0] for r in RAILWAYS})
STATION_ONLY = {'Yurikamome'}  # no odpt:TrainTimetable

# Train type words (the ODPT id's last part) -> what the station boards say.
KIND = {
    'Local': '各停', 'Express': '急行', 'SemiExpress': '準急', 'Rapid': '快速',
    'RapidExpress': '快速急行', 'CommuterRapid': '通勤快速', 'CommuterExpress': '通勤急行',
    'CommuterSemiExpress': '通勤準急', 'LimitedExpress': '特急', 'CommuterLimitedExpress': '通勤特急',
    'RapidLimitedExpress': '快特', 'AirportRapidLimitedExpress': 'エアポート快特',
    'AccessExpress': 'アクセス特急', 'SemiRapid': '区間快速', 'SectionExpress': '区間急行',
    'SectionSemiExpress': '区間準急', 'TH_LimitedExpress': 'THライナー', 'S-TRAIN': 'S-TRAIN',
    'LimitedExpressRomanceCar': '特急ロマンスカー', 'Liner': 'ライナー',
}


def key():
    with open(os.path.join(ROOT, 'secrets.json'), encoding='utf-8') as f:
        return json.load(f)['ODPT_KEY']


def get(kind, params, name, refetch):
    path = os.path.join(CACHE, name + '.json')
    if os.path.exists(path) and not refetch:
        with open(path, encoding='utf-8') as f:
            return json.load(f)
    q = dict(params, **{'acl:consumerKey': key()})
    url = API + kind + '?' + urllib.parse.urlencode(q)
    for attempt in range(4):
        try:
            with urllib.request.urlopen(url, timeout=120) as r:
                data = json.loads(r.read().decode('utf-8'))
            break
        except Exception as e:  # busy server: try again
            if attempt == 3:
                raise
            print('  retry', name, e)
            time.sleep(5 * (attempt + 1))
    os.makedirs(CACHE, exist_ok=True)
    with open(path, 'w', encoding='utf-8') as f:
        json.dump(data, f, ensure_ascii=False)
    if len(data) >= 1000:
        print('  WARNING: 1000 items (the API limit) in', name)
    return data


def fetch(refetch):
    stations, types, trains, boards = [], [], [], []
    for op in OPERATORS:
        o = 'odpt.Operator:' + op
        stations += get('odpt:Station', {'odpt:operator': o}, 'station_' + op, refetch)
        types += get('odpt:TrainType', {'odpt:operator': o}, 'type_' + op, refetch)
    for rw in RAILWAYS:
        op = rw.split(':')[1].split('.')[0]
        short = rw.split(':')[1]
        for cal in ('Weekday', 'SaturdayHoliday', 'Holiday', 'Saturday'):
            p = {'odpt:railway': rw, 'odpt:calendar': 'odpt.Calendar:' + cal}
            if op in STATION_ONLY:
                boards += get('odpt:StationTimetable', p, f'board_{short}_{cal}', refetch)
            else:
                trains += get('odpt:TrainTimetable', p, f'train_{short}_{cal}', refetch)
    return stations, types, trains, boards


def norm(s):
    s = unicodedata.normalize('NFKC', s or '')
    return re.sub(r'[\s・･()（）〈〉<>「」『』ヶケが-]', '', s).replace('ヶ', 'ケ')


def roman(s):
    return re.sub(r'[^a-z0-9]', '', (s or '').lower())


def dist2(a, b):
    return (a[0] - b[0]) ** 2 + ((a[1] - b[1]) * 0.81) ** 2


def clock(hhmm):
    h, m = map(int, hhmm.split(':'))
    v = h * 60 + m
    return v + 1440 if v < 240 else v


def main():
    refetch = '--refetch' in sys.argv
    stations, types, trains, boards = fetch(refetch)
    app_st = {s['id']: s for s in json.load(open(os.path.join(CITY, 'stations.json'), encoding='utf-8'))}
    lines = {l['id']: l for l in json.load(open(os.path.join(CITY, 'lines.json'), encoding='utf-8'))}

    # ODPT station -> app station, per railway (same name on the line, else nearest on the line).
    odpt_st = {s['owl:sameAs']: s for s in stations}
    to_app = {}
    misses = []
    for sid, s in odpt_st.items():
        rw = s.get('odpt:railway')
        if rw not in RAILWAYS:
            continue
        cands = [a for l in RAILWAYS[rw] for a in lines[l]['stations']]
        title = s.get('odpt:stationTitle') or {}
        ja = norm(title.get('ja') or s.get('dc:title'))
        en = roman(title.get('en'))
        hit = [a for a in cands if norm(app_st[a]['name']['ja']) == ja] or \
              [a for a in cands if en and roman(app_st[a]['name'].get('en')) == en]
        if not hit and s.get('geo:lat'):
            p = (s['geo:lat'], s['geo:long'])
            best = min(cands, key=lambda a: dist2(p, (app_st[a]['geo']['lat'], app_st[a]['geo']['lng'])))
            if dist2(p, (app_st[best]['geo']['lat'], app_st[best]['geo']['lng'])) < (0.006) ** 2:
                hit = [best]
        if hit:
            to_app[sid] = hit[0]
        else:
            misses.append((sid, title.get('ja')))

    # Destination names: ODPT title, else an app station with the same romaji, else the id's last word.
    by_roman = {}
    for a in app_st.values():
        by_roman.setdefault(roman(a['name'].get('en')), a['name']['ja'])

    def dest_name(ids):
        if not ids:
            return ''
        sid = ids[-1]
        s = odpt_st.get(sid)
        if s:
            return (s.get('odpt:stationTitle') or {}).get('ja') or s.get('dc:title') or ''
        if sid in to_app:
            return app_st[to_app[sid]]['name']['ja']
        word = sid.split('.')[-1]
        return by_roman.get(roman(word), word)

    type_title = {t['owl:sameAs']: (t.get('odpt:trainTypeTitle') or {}).get('ja') or t.get('dc:title') for t in types}

    def kind_of(tid):
        if not tid:
            return '各停'
        word = tid.split('.')[-1]
        k = KIND.get(word) or type_title.get(tid) or word
        return '各停' if k in ('普通', '各駅停車') else k

    # Raw runs: (railway, calendar, no, kind, to, [(odptStation, arr, dep)]).
    raw = []
    for t in trains:
        stops = []
        for o in t['odpt:trainTimetableObject']:
            st = o.get('odpt:departureStation') or o.get('odpt:arrivalStation')
            arr = o.get('odpt:arrivalTime') or o.get('odpt:departureTime')
            dep = o.get('odpt:departureTime') or arr
            if st and arr:
                stops.append((st, clock(arr), clock(dep)))
        raw.append((t['odpt:railway'], t['odpt:calendar'].split(':')[1], t.get('odpt:trainNumber', ''),
                     kind_of(t.get('odpt:trainType')), dest_name(t.get('odpt:destinationStation')), stops))

    # Station boards only (Yurikamome): one train = the same odpt:train at each station.
    # The boards carry no train ids: chain them. A departure at one station is
    # the same train as the first departure at the next station (same way,
    # same destination) that leaves about one run time later.
    app_odpt = {}
    for sid, a in to_app.items():
        app_odpt.setdefault(a, sid)
    boards_by = {}
    for b in boards:
        rw, cal = b['odpt:railway'], b['odpt:calendar'].split(':')[1]
        if b['odpt:station'] not in to_app:
            continue
        for o in b['odpt:stationTimetableObject']:
            to = (o.get('odpt:destinationStation') or [''])[-1]
            boards_by.setdefault((rw, cal, to), {}).setdefault(to_app[b['odpt:station']], []).append(
                [clock(o['odpt:departureTime']), o.get('odpt:trainType'), False])
    for (rw, cal, to), at in boards_by.items():
        line = lines[RAILWAYS[rw][0]]
        sts = line['stations']
        if to not in to_app or to_app[to] not in sts:
            continue
        end = sts.index(to_app[to])
        here = [a for a in at if a in sts]
        if not here:
            continue
        step = 1 if sts.index(here[0]) < end else -1
        # The line's stations in this train's way, up to its destination.
        order = [s for s in sts[::step] if (sts.index(s) - end) * step <= 0]
        for v in at.values():
            v.sort()

        def run_min(a, b):
            i, j = sts.index(a), sts.index(b)
            return line['runSec'][min(i, j)] / 60

        for k0, s0 in enumerate(order[:-1]):
            for dep in at.get(s0, []):
                if dep[2]:
                    continue
                dep[2] = True
                stops = [(app_odpt[s0], dep[0], dep[0])]
                t, prev = dep[0], s0
                for s in order[k0 + 1:]:
                    want = t + run_min(prev, s)
                    prev = s
                    if s == order[-1]:
                        arr = max(t + 1, round(want))
                        stops.append((app_odpt.get(s, to), arr, arr))
                        break
                    nxt = [d for d in at.get(s, []) if not d[2] and t < d[0] <= want + 3]
                    if not nxt:
                        break
                    d = min(nxt, key=lambda d: abs(d[0] - want))
                    d[2] = True
                    stops.append((app_odpt[s], d[0], d[0]))
                    t = d[0]
                raw.append((rw, cal, '', kind_of(dep[1]), dest_name([to]), stops))

    # Pick the calendars per railway.
    cals = {}
    for r in raw:
        cals.setdefault(r[0], set()).add(r[1])
    holiday_cal = {rw: ('SaturdayHoliday' if 'SaturdayHoliday' in c else 'Holiday') for rw, c in cals.items()}

    out = {}
    unknown = 0
    for rw, cal, no, kind, to, stops in raw:
        if cal == 'Weekday':
            day = 'weekday'
        elif cal == holiday_cal[rw]:
            day = 'holiday'
        else:
            continue
        # Map onto app stations; cut wherever the train moves to another app line.
        mapped = []
        for st, a, d in stops:
            app = to_app.get(st)
            if app is None:
                unknown += 1
                mapped.append(None)
            else:
                mapped.append((app, a, d))
        pieces = []
        cur, cur_line = [], None
        for m in mapped:
            if m is None:
                if len(cur) > 1:
                    pieces.append((cur_line, cur))
                cur, cur_line = [], None
                continue
            if cur:
                prev = cur[-1][0]
                options = [l for l in RAILWAYS[rw] if prev in lines[l]['stations'] and m[0] in lines[l]['stations']]
                if cur_line in options:
                    line = cur_line
                elif options:
                    line = options[0]
                else:
                    line = None
                seen = {s for s, _, _ in cur}
                if line == cur_line and m[0] in seen:
                    # Round a loop and back to the start: end here, go on from here.
                    cur.append(m)
                    pieces.append((cur_line, cur))
                    cur = [m]
                    continue
                if line is None or (cur_line and line != cur_line):
                    if len(cur) > 1 and cur_line:
                        pieces.append((cur_line, cur))
                    cur = [cur[-1]] if line else []
                    cur_line = line
                elif cur_line is None:
                    cur_line = line
            cur.append(m)
        if len(cur) > 1 and cur_line:
            pieces.append((cur_line, cur))
        for line, run in pieces:
            o = out.setdefault(line, {'st': list(lines[line]['stations']), 'weekday': [], 'holiday': []})
            idx = {s: i for i, s in enumerate(o['st'])}
            # [i0, dep0, then per stop: index step, minutes since the last
            # departure, minutes standing] -- small numbers, a small file.
            s0, _, d0 = run[0]
            flat = [idx[s0], d0]
            pi, pd = idx[s0], d0
            for s, a, d in run[1:]:
                flat += [idx[s] - pi, a - pd, d - a]
                pi, pd = idx[s], d
            o[day].append([no, kind, to, flat])

    for o in out.values():
        for day in ('weekday', 'holiday'):
            o[day].sort(key=lambda r: r[3][1])
    # ODPT station -> app station, for the live train positions (odpt:Train
    # gives ODPT station ids; lib/data/realtime/odpt_live.dart).
    with open(os.path.join(CITY, 'odpt_stations.json'), 'w', encoding='utf-8') as f:
        json.dump(dict(sorted(to_app.items())), f, ensure_ascii=False, separators=(',', ':'))
    path = os.path.join(CITY, 'trains.json')
    with open(path, 'w', encoding='utf-8') as f:
        json.dump(out, f, ensure_ascii=False, separators=(',', ':'))
    write_timetables(out)
    for line, o in sorted(out.items()):
        print(f"{line:28} weekday {len(o['weekday']):4}  holiday {len(o['holiday']):4}")
    print('lines', len(out), 'size', os.path.getsize(path) // 1024, 'KB; unmapped stops', unknown)
    if misses:
        print('stations not matched:', misses[:20])


def hhmm(m):
    return f'{m // 60:02d}:{m % 60:02d}'


def write_timetables(out):
    """timetables.json for the lines with real trains: first / last train and
    「約N分おき」 per hour worked out from those trains (one way, at the
    busiest station), so every estimate in the app matches the timetable."""
    path = os.path.join(CITY, 'timetables.json')
    tts = json.load(open(path, encoding='utf-8'))
    for line, o in out.items():
        def runs(day):
            for no, kind, to, s in o[day]:
                i, dep = s[0], s[1]
                stops = [(i, dep, dep)]
                for k in range(2, len(s), 3):
                    i += s[k]
                    arr = dep + s[k + 1]
                    dep = arr + s[k + 2]
                    stops.append((i, arr, dep))
                yield stops

        def departures(day):
            by = {}
            for stops in runs(day):
                for k in range(len(stops) - 1):
                    i, _, dep = stops[k]
                    way = stops[k + 1][0] > i
                    by.setdefault((i, way), []).append(dep)
            return by

        def bands(day):
            by = departures(day)
            if not by:
                return []
            key_ = max(by, key=lambda k: len(by[k]))
            deps = sorted(by[key_])
            res = []
            for h in range(4, 26):
                inside = [d for d in deps if h * 60 <= d < (h + 1) * 60]
                if not inside:
                    continue
                every = max(1, round(60 / len(inside)))
                if res and res[-1]['everyMin'] == every and res[-1]['to'] == hhmm(h * 60):
                    res[-1]['to'] = hhmm((h + 1) * 60)
                else:
                    res.append({'from': hhmm(h * 60), 'to': hhmm((h + 1) * 60), 'everyMin': every})
            return res

        wd = departures('weekday')
        all_deps = [d for v in wd.values() for d in v]
        if not all_deps:
            continue
        tts[line] = {
            'firstTrain': hhmm(min(all_deps)),
            'lastTrain': hhmm(max(all_deps)),
            'weekday': bands('weekday'),
            'holiday': bands('holiday') or bands('weekday'),
            'source': 'odpt',
        }
    with open(path, 'w', encoding='utf-8') as f:
        json.dump(tts, f, ensure_ascii=False, indent=1)


if __name__ == '__main__':
    main()
