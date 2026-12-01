"""Download the detail for the fine zoom tiles round Yonago (Yonago city,
Kaike, the Yumigahama Peninsula up to Sakaiminato, Yonago Airport): every
building, every street, land use, water, woods, beaches, parks, rails and
the airport. Saved in tools/data/osm_tottori/fine_<area>_<layer>.json so
tools/tottori/build_fine.py works offline and always gives the same picture.

  python -X utf8 tools/tottori/fetch_fine.py              # every layer
  python -X utf8 tools/tottori/fetch_fine.py buildings    # one layer
  FINE_AREAS=tottori,kurayoshi python -X utf8 tools/tottori/fetch_fine.py   # some areas

Data (c) OpenStreetMap contributors, ODbL.
"""
import json
import os
import sys
import time
import urllib.parse
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, 'tools', 'data', 'osm_tottori')
URL = os.environ.get('OVERPASS_URL', 'https://maps.mail.ru/osm/tools/overpass/api/interpreter')

# (south, west, north, east) of each fine area.
AREAS = {
    'yonago': (35.35, 133.18, 35.58, 133.45),
    'tottori': (35.44, 134.13, 35.56, 134.30),     # Tottori city, the dunes, Koyama-ike
    'kurayoshi': (35.39, 133.77, 35.50, 133.90),   # Kurayoshi, Lake Togo
}


def layers(b):
    return {
        'buildings': f'way["building"]{b};out geom;',
        'roads': (f'way["highway"~"^(motorway|trunk|primary|secondary|tertiary|unclassified|residential|'
                  f'living_street|service|motorway_link|trunk_link|primary_link|secondary_link|tertiary_link|'
                  f'pedestrian)$"]{b};out geom;'),
        'landuse': (f'way["landuse"]{b};out geom;rel["landuse"]{b};out geom;'),
        'natural': (f'way["natural"~"^(water|wood|scrub|sand|beach|heath|grassland|wetland)$"]{b};out geom;'
                    f'rel["natural"~"^(water|wood|scrub|sand|beach|wetland)$"]{b};out geom;'),
        'waterways': f'way["waterway"~"^(river|stream|canal|drain|ditch)$"]{b};out geom;',
        # Big parks and campuses are multipolygon relations (Ueno, Shinjuku Gyoen).
        'leisure': (f'way["leisure"~"^(park|pitch|golf_course|garden|playground|stadium|track)$"]{b};out geom;'
                    f'rel["leisure"~"^(park|garden|golf_course|stadium)$"]{b};out geom;'),
        'amenity': (f'way["amenity"~"^(school|hospital|university|college|parking|grave_yard)$"]{b};out geom;'
                    f'rel["amenity"~"^(school|university|college|hospital)$"]{b};out geom;'),
        'rail': f'way["railway"~"^(rail|platform)$"]{b};out geom;',
        'aeroway': f'way["aeroway"~"^(runway|taxiway|apron|aerodrome)$"]{b};out geom;',
        'coast': f'way["natural"="coastline"]{b};out geom;',
    }


def fetch(query):
    data = urllib.parse.urlencode({'data': f'[out:json][timeout:300];{query}'}).encode()
    for attempt in range(5):
        try:
            req = urllib.request.Request(URL, data=data, headers={'User-Agent': 'tsugiwa-metro-map/1.0'})
            with urllib.request.urlopen(req, timeout=400) as r:
                return json.loads(r.read())
        except Exception as e:  # busy server: wait and try again
            print('  retry', attempt + 1, e)
            time.sleep(30 * (attempt + 1))
    raise SystemExit('Overpass failed')


def main():
    only = sys.argv[1:]
    pick = os.environ.get('FINE_AREAS')
    for area, box in AREAS.items():
        if pick and area not in pick.split(','):
            continue
        b = '(%s,%s,%s,%s)' % box
        for name, q in layers(b).items():
            if only and name not in only:
                continue
            path = os.path.join(OUT, f'fine_{area}_{name}.json')
            print(area, name, '...', flush=True)
            js = fetch(q)
            with open(path, 'w', encoding='utf-8') as f:
                json.dump(js, f, separators=(',', ':'))
            print('  ', len(js.get('elements', [])), 'elements,', os.path.getsize(path) // 1024, 'KB', flush=True)
            time.sleep(5)


if __name__ == '__main__':
    main()
