"""Download OpenStreetMap detail for the fine zoom tiles of central Osaka
(Umeda, Nakanoshima, Osaka Castle, Dotonbori, Namba, Tennoji, Sumiyoshi,
USJ and Tempozan Bay): buildings, streets, landuse, water, parks, rails.
Saved in tools/data/osm_osaka_fine/ (not in git: fetch again when needed).

  python -X utf8 tools/osaka/fetch_fine.py

Data (c) OpenStreetMap contributors, ODbL.
"""
import json
import os
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
TOOLS = os.path.dirname(HERE)
ROOT = os.path.dirname(TOOLS)
sys.path.insert(0, os.path.join(TOOLS, 'tottori'))
from fetch_fine import fetch, layers  # noqa: E402

OUT = os.path.join(ROOT, 'tools', 'data', 'osm_osaka_fine')
# South, West, North, East: Sumiyoshi to Shin-Osaka, Tempozan/USJ to Kyobashi/Tsuruhashi.
AREA = (34.605, 135.415, 34.735, 135.555)
SPLIT = 3  # buildings in SPLIT x SPLIT pieces


def main():
    os.makedirs(OUT, exist_ok=True)
    only = sys.argv[1:]
    s, w, n, e = AREA
    b = '(%s,%s,%s,%s)' % AREA
    for name, q in layers(b).items():
        if only and name not in only:
            continue
        if name == 'coast':
            continue
        if name == 'buildings':
            for i in range(SPLIT):
                for j in range(SPLIT):
                    path = os.path.join(OUT, f'buildings_{i}_{j}.json')
                    if os.path.exists(path) and not only:
                        continue
                    box = (s + (n - s) * j / SPLIT, w + (e - w) * i / SPLIT,
                           s + (n - s) * (j + 1) / SPLIT, w + (e - w) * (i + 1) / SPLIT)
                    print('buildings', i, j, '...', flush=True)
                    js = fetch(f'way["building"]({box[0]},{box[1]},{box[2]},{box[3]});out geom;')
                    json.dump(js, open(path, 'w', encoding='utf-8'), separators=(',', ':'))
                    print('  ', len(js.get('elements', [])), 'elements', flush=True)
                    time.sleep(3)
            continue
        path = os.path.join(OUT, f'{name}.json')
        if os.path.exists(path) and not only:
            continue
        print(name, '...', flush=True)
        js = fetch(q)
        json.dump(js, open(path, 'w', encoding='utf-8'), separators=(',', ':'))
        print('  ', len(js.get('elements', [])), 'elements', flush=True)
        time.sleep(3)


if __name__ == '__main__':
    main()
