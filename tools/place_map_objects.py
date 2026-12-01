"""Stand the PixelLab buildings (tools/data/map_objects.json) on the route
maps at their real places: each picture is downloaded once to
assets/art/map_obj/<name>.png and added to the city's map.json as decor,
drawn at the map's scale (UNIT map units per picture pixel), so it shows
when the map is zoomed in, over the fine tiles.

  python -X utf8 tools/place_map_objects.py

Run it again after tools/build_map.py or tools/tottori/build_map.py (they
write map.json without these).
"""
import json
import math
import os
import sys
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
OUT = os.path.join(ROOT, 'assets', 'art', 'map_obj')
URL = 'https://api.pixellab.ai/mcp/map-objects/{}/download'
# Map units per picture pixel: a little larger than life so a building reads
# at a glance; the app also keeps it between 0.75x and 1.3x its own pixels on
# screen (decorScale in route_map_screen.dart).
UNIT = {'tottori': 0.5, 'tokyo': 0.42}


def tottori_to_map(lat, lng):
    """tools/tottori/build_map.py's to_map (one flat scale)."""
    ground = (35.06, 133.02, 35.66, 134.40)
    units = 55.0
    return (lng - ground[1]) * 90.9 * units, (ground[2] - lat) * 111.0 * units


def tokyo_to_map():
    sys.path.insert(0, HERE)
    from build_tokyo_fine import tokyo_projection
    return tokyo_projection()


def download(name, oid):
    path = os.path.join(OUT, f'{name}.png')
    if os.path.exists(path):
        return path
    req = urllib.request.Request(URL.format(oid), headers={'User-Agent': 'tsugiwa-metro-map/1.0'})
    with urllib.request.urlopen(req, timeout=60) as r:
        data = r.read()
    if not data.startswith(b'\x89PNG'):
        print('  not ready:', name)
        return None
    open(path, 'wb').write(data)
    return path


def main():
    os.makedirs(OUT, exist_ok=True)
    objs = json.load(open(os.path.join(ROOT, 'tools', 'data', 'map_objects.json'), encoding='utf8'))
    for city, to_map in (('tottori', tottori_to_map), ('tokyo', None)):
        if to_map is None:
            to_map = tokyo_to_map()
        decor = []
        for o in objs.get(city, []):
            if not download(o['name'], o['id']):
                continue
            x, y = to_map(o['lat'], o['lng'])
            decor.append({'image': f'assets/art/map_obj/{o["name"]}.png', 'x': round(x, 1), 'y': round(y, 1),
                          'unit': o.get('unit', UNIT[city])})
        path = os.path.join(ROOT, 'assets', 'cities', city, 'map.json')
        data = json.load(open(path, encoding='utf8'))
        # Drop coarse map_decor sprites right underneath a fine building so trees
        # or generic temples do not sit directly beneath the new building.
        kept = []
        dropped = 0
        for d in data.get('decor', []):
            if d['image'].startswith('assets/art/map_obj/'):
                continue
            if any(math.hypot(d['x'] - n['x'], d['y'] - n['y']) < 45 for n in decor):
                dropped += 1
                continue
            kept.append(d)
        data['decor'] = kept + decor
        json.dump(data, open(path, 'w', encoding='utf8'), ensure_ascii=False, separators=(',', ':'))
        print(city, len(decor), 'buildings', f'(dropped {dropped} overlapping coarse decor)')


if __name__ == '__main__':
    main()
