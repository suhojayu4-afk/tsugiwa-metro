"""Facts for each station of a city, for the station sheet: when it opened
(Wikidata, CC0) and the nearest public toilet (OpenStreetMap, ODbL), into
assets/cities/<city>/facts.json:

  {"tottori.yonago": {"opened": "1902-11-01", "wd": "Q...",
                      "toilet": {"m": 35, "wheelchair": true}}, ...}

  python -X utf8 tools/fetch_station_facts.py tottori [tokyo ...]
  (OVERPASS_URL picks another Overpass server when the main one is busy.)
"""
import json
import math
import os
import sys
import time
import urllib.parse
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
UA = {'User-Agent': 'pixel-route-map-builder/1.0'}
OVERPASS = os.environ.get('OVERPASS_URL', 'https://maps.mail.ru/osm/tools/overpass/api/interpreter')
WIKIDATA = 'https://query.wikidata.org/sparql'
TOILET_M = 200   # a toilet further than this is not "at the station"


def get(url, data=None, headers=None, tries=8):
    for i in range(tries):
        try:
            req = urllib.request.Request(url, data=data, headers={**UA, **(headers or {})})
            with urllib.request.urlopen(req, timeout=300) as r:
                return json.load(r)
        except Exception as e:  # noqa: BLE001
            print('  retry', i + 1, e)
            # Wikidata answers 429 when asked more than about once a minute.
            time.sleep(70 if '429' in str(e) else 10 * (i + 1))
    raise SystemExit('failed: ' + url)


def metres(a, b):
    la1, lo1, la2, lo2 = map(math.radians, (a[0], a[1], b[0], b[1]))
    h = math.sin((la2 - la1) / 2) ** 2 + math.cos(la1) * math.cos(la2) * math.sin((lo2 - lo1) / 2) ** 2
    return 2 * 6371000 * math.asin(math.sqrt(h))


def bbox(stations, pad=0.02):
    lats = [s['geo']['lat'] for s in stations]
    lngs = [s['geo']['lng'] for s in stations]
    return min(lats) - pad, min(lngs) - pad, max(lats) + pad, max(lngs) + pad


def openings(box):
    s, w, n, e = box
    q = f'''SELECT ?s ?sLabel ?open ?coord WHERE {{
      SERVICE wikibase:box {{ ?s wdt:P625 ?coord.
        bd:serviceParam wikibase:cornerSouthWest "Point({w} {s})"^^geo:wktLiteral.
        bd:serviceParam wikibase:cornerNorthEast "Point({e} {n})"^^geo:wktLiteral. }}
      ?s wdt:P1619 ?open.
      SERVICE wikibase:label {{ bd:serviceParam wikibase:language "ja". }} }}'''
    url = WIKIDATA + '?' + urllib.parse.urlencode({'query': q})
    d = get(url, headers={'Accept': 'application/sparql-results+json'})
    out = []
    for b in d['results']['bindings']:
        name = b['sLabel']['value']
        if not name.endswith('駅'):
            continue
        lng, lat = b['coord']['value'].removeprefix('Point(').removesuffix(')').split()
        out.append((name[:-1], (float(lat), float(lng)), b['open']['value'][:10], b['s']['value'].rsplit('/', 1)[-1]))
    return out


def toilets(stations):
    """Public toilets within TOILET_M of the stations, asked in small batches
    (one box over all of Tokyo is too much for the Overpass servers)."""
    out, seen = [], set()
    for i in range(0, len(stations), 40):
        part = stations[i:i + 40]
        arounds = ''.join(f'node["amenity"="toilets"](around:{TOILET_M},{s["geo"]["lat"]},{s["geo"]["lng"]});'
                          f'way["amenity"="toilets"](around:{TOILET_M},{s["geo"]["lat"]},{s["geo"]["lng"]});'
                          for s in part)
        q = f'[out:json][timeout:180];({arounds});out center;'
        d = get(OVERPASS, data=urllib.parse.urlencode({'data': q}).encode())
        for el in d['elements']:
            if el['id'] in seen:
                continue
            seen.add(el['id'])
            lat = el.get('lat', el.get('center', {}).get('lat'))
            lng = el.get('lon', el.get('center', {}).get('lon'))
            if lat is None:
                continue
            t = el.get('tags', {})
            if t.get('access') in ('private', 'customers', 'no'):
                continue
            out.append(((lat, lng), t.get('wheelchair') in ('yes', 'designated'), t.get('fee') == 'yes'))
        time.sleep(2)
    return out


def norm(name):
    return name.replace('ヶ', 'ケ').replace('ヵ', 'カ').replace(' ', '')


def main():
    for city in sys.argv[1:] or ['tottori']:
        stations = json.load(open(os.path.join(ROOT, 'assets', 'cities', city, 'stations.json'), encoding='utf-8'))
        box = bbox(stations)
        print(city, len(stations), 'stations', box)
        opened = openings(box)
        print('  wikidata stations with an opening date:', len(opened))
        loos = toilets(stations)
        print('  public toilets:', len(loos))
        facts = {}
        for st in stations:
            here = (st['geo']['lat'], st['geo']['lng'])
            f = {}
            # The same name nearby (a station item, not one of its namesakes elsewhere).
            same = [(metres(here, at), day, q) for nm, at, day, q in opened if norm(nm) == norm(st['name']['ja'])]
            same = [x for x in same if x[0] < 2500]
            if same:
                _, day, q = min(same)
                f['opened'] = day
                f['wd'] = q
            near = sorted((metres(here, at), wc, fee) for at, wc, fee in loos)
            if near and near[0][0] <= TOILET_M:
                m, wc, fee = near[0]
                f['toilet'] = {'m': int(round(m / 5) * 5), **({'wheelchair': True} if wc else {}), **({'fee': True} if fee else {})}
            if f:
                facts[st['id']] = f
        out = os.path.join(ROOT, 'assets', 'cities', city, 'facts.json')
        json.dump({'source': {'opened': 'Wikidata (CC0)', 'toilet': '(c) OpenStreetMap contributors, ODbL'}, 'stations': facts},
                  open(out, 'w', encoding='utf-8'), ensure_ascii=False, indent=0)
        print('  ->', out, 'opened', sum('opened' in v for v in facts.values()),
              'toilet', sum('toilet' in v for v in facts.values()))
        time.sleep(3)


if __name__ == '__main__':
    main()
