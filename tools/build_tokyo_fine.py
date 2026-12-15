"""The fine zoom tiles of central Tokyo (inside the Yamanote Line and round
it): the Tokyo map's own ground (its detailed tiles, assets/art/map_tiles/
core_*: rivers, moats, parks, the bay) drawn finer, its made-up town blocks
cleared, and what OpenStreetMap knows there on top, the same way as round
Yonago (tools/tottori/build_fine.py: buildings, streets, land use in the
PixelLab textures, water, rails).

  python -X utf8 tools/fetch_tokyo_fine.py     # once: the data
  python -X utf8 tools/build_tokyo_fine.py

Writes assets/art/map_fine_tokyo/ft_<x>_<y>.png and adds the set to
assets/cities/tokyo/map.json (and tools/data/tokyo_fine_sets.json, which
tools/build_map.py keeps when it writes map.json again).

Data (c) OpenStreetMap contributors, ODbL.
"""
import glob
import json
import math
import os
import sys

import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, os.path.join(HERE, 'tottori'))
import build_fine as bf  # noqa: E402

DATA = os.path.join(ROOT, 'tools', 'data', 'osm_tokyo_fine')
OUT = os.path.join(ROOT, 'assets', 'art', 'map_fine_tokyo')
CITY = os.path.join(ROOT, 'assets', 'cities', 'tokyo')
FS = 0.75
AREA = (35.615, 139.680, 35.745, 139.815)


def tokyo_projection():
    """to_map() of tools/build_map.py, taken from its own source (the part
    before the terrain: projection and the map's corner), so the two agree."""
    src = open(os.path.join(HERE, 'build_map.py'), encoding='utf8').read()
    head = src[:src.index('# The detailed pixel terrain covers')]
    ns = {'__file__': os.path.join(HERE, 'build_map.py'), '__name__': 'tokyo_map_head'}
    exec(compile(head, 'build_map.py (head)', 'exec'), ns)
    return ns['to_map']


def core_ground(to_map, ox, oy, pw, ph):
    """The Tokyo map's detailed tiles under the area, at FS units per pixel,
    with their made-up town blocks cleared to plain ground: only water and
    green are kept (OpenStreetMap's land use and buildings go on top)."""
    m = json.load(open(os.path.join(CITY, 'map.json'), encoding='utf8'))
    core = next(s for s in m['terrain']['sets'] if s['prefix'] == 'core_')
    cox, coy = core['origin']
    sc, size = core['scale'], core['size']
    # The part of the core picture under this area.
    x0, y0 = (ox - cox) / sc, (oy - coy) / sc
    x1, y1 = x0 + pw * FS / sc, y0 + ph * FS / sc
    tx0, ty0, tx1, ty1 = int(x0 // size), int(y0 // size), int(x1 // size), int(y1 // size)
    big = Image.new('RGB', ((tx1 - tx0 + 1) * size, (ty1 - ty0 + 1) * size), bf.GROUND_RES)
    for tx in range(tx0, tx1 + 1):
        for ty in range(ty0, ty1 + 1):
            p = os.path.join(ROOT, core['dir'], f'core_{tx}_{ty}.png')
            if os.path.exists(p):
                big.paste(Image.open(p).convert('RGB'), ((tx - tx0) * size, (ty - ty0) * size))
    crop = big.crop((round(x0 - tx0 * size), round(y0 - ty0 * size),
                     round(x1 - tx0 * size), round(y1 - ty0 * size)))
    up = np.asarray(crop.resize((pw, ph), Image.NEAREST)).astype(np.int16)
    r, g, b = up[..., 0], up[..., 1], up[..., 2]
    water = (b > r + 25) & (b > 170)
    green = (g > r + 18) & (g > b)
    out = np.empty_like(up)
    out[...] = bf.GROUND_RES
    out[water | green] = up[water | green]
    return Image.fromarray(out.astype(np.uint8), 'RGB'), water


def main():
    to_map = tokyo_projection()
    s, w, n, e = AREA
    xs = [to_map(la, lo)[0] for la in (s, n) for lo in (w, e)]
    ys = [to_map(la, lo)[1] for la in (s, n) for lo in (w, e)]
    ox, oy = math.floor(min(xs)), math.floor(min(ys))
    pw, ph = math.ceil((max(xs) - ox) / FS), math.ceil((max(ys) - oy) / FS)
    print('tokyo painting', pw, 'x', ph, 'at', FS, 'units/px', flush=True)
    img, water = core_ground(to_map, ox, oy, pw, ph)

    def tp(lat, lng):
        x, y = to_map(lat, lng)
        return (x - ox) / FS, (y - oy) / FS

    def load(layer):
        if layer == 'buildings':
            out = []
            for p in sorted(glob.glob(os.path.join(DATA, 'buildings_*.json'))):
                out += json.load(open(p, encoding='utf8'))['elements']
            # Pieces overlap at their edges: each building once.
            seen, uniq = set(), []
            for el in out:
                if el['id'] not in seen:
                    seen.add(el['id'])
                    uniq.append(el)
            return uniq
        p = os.path.join(DATA, f'{layer}.json')
        return json.load(open(p, encoding='utf8'))['elements'] if os.path.exists(p) else []

    img = bf.draw_detail(img, water, tp, load, ox, oy, FS)
    img.save(os.path.join(ROOT, 'docs', 'art', 'gen', 'fine_tokyo.png'))
    img = bf.feather(img)
    os.makedirs(OUT, exist_ok=True)
    for f in os.listdir(OUT):
        os.remove(os.path.join(OUT, f))
    have = []
    T = bf.TILE
    for ty in range(-(-img.height // T)):
        for tx in range(-(-img.width // T)):
            part = img.crop((tx * T, ty * T, min(img.width, (tx + 1) * T), min(img.height, (ty + 1) * T)))
            bf.save_rgba(part, os.path.join(OUT, f'ft_{tx}_{ty}.png'))
            have.append(f'{tx}_{ty}')
    sets = [{'dir': 'assets/art/map_fine_tokyo', 'prefix': 'ft_', 'origin': [ox, oy], 'scale': FS, 'size': T,
             'from': 0.8, 'pixels': list(img.size), 'have': have}]
    json.dump(sets, open(os.path.join(ROOT, 'tools', 'data', 'tokyo_fine_sets.json'), 'w', encoding='utf8'), indent=1)
    path = os.path.join(CITY, 'map.json')
    data = json.load(open(path, encoding='utf8'))
    data['terrain']['sets'] = [x for x in data['terrain']['sets'] if 'map_fine' not in x['dir']] + sets
    json.dump(data, open(path, 'w', encoding='utf8'), ensure_ascii=False, separators=(',', ':'))
    sz = sum(os.path.getsize(os.path.join(OUT, f)) for f in os.listdir(OUT))
    print(f'{len(have)} fine tiles, {sz / 1e6:.1f} MB')


if __name__ == '__main__':
    main()
