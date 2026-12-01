"""Download the detail for the fine zoom tiles of central Tokyo (inside the
Yamanote Line, with Shinagawa, Shinjuku, Ikebukuro, Ueno and the Sumida
riverside at its edges): every building, every street, land use, water,
parks, rails. Buildings come in pieces (there are hundreds of thousands).
Saved in tools/data/osm_tokyo_fine/ (not in git: fetch again when needed).

  python -X utf8 tools/fetch_tokyo_fine.py            # every layer
  python -X utf8 tools/fetch_tokyo_fine.py roads      # one layer

Data (c) OpenStreetMap contributors, ODbL.
"""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), 'tottori'))
from fetch_fine import fetch, layers  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, 'tools', 'data', 'osm_tokyo_fine')
AREA = (35.615, 139.680, 35.745, 139.815)   # south, west, north, east
SPLIT = 4                                    # buildings in SPLIT x SPLIT pieces


def main():
    import json
    import time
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
                    time.sleep(5)
            continue
        path = os.path.join(OUT, f'{name}.json')
        print(name, '...', flush=True)
        js = fetch(q)
        json.dump(js, open(path, 'w', encoding='utf-8'), separators=(',', ':'))
        print('  ', len(js.get('elements', [])), 'elements', flush=True)
        time.sleep(5)


if __name__ == '__main__':
    main()
