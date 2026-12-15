"""The fine zoom tiles of central Osaka (Umeda, Nakanoshima, Osaka Castle,
Dotonbori, Namba, Tennoji, Sumiyoshi, USJ and Tempozan): takes Osaka's base
water/green ground from g_*.png, clears the coarse town blocks, and draws real
OpenStreetMap buildings, streets, parks, water, and rails at 0.75 units/px
using the exact same renderer as Tokyo and Tottori (tools/tottori/build_fine.py).

  python -X utf8 tools/osaka/fetch_fine.py
  python -X utf8 tools/osaka/build_fine.py

Writes assets/art/sapporo/map_fine/fp_<x>_<y>.png and registers the fine tileset
in assets/cities/osaka/map.json (and tools/osaka/osm/fine_sets.json so
tools/osaka/build_map.py preserves it).

Data (c) OpenStreetMap contributors, ODbL.
"""
import glob
import importlib.util
import json
import math
import os
import sys

import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
TOOLS = os.path.dirname(HERE)
ROOT = os.path.dirname(TOOLS)
sys.path.insert(0, HERE)
import conf  # noqa: E402

_bf_path = os.path.join(TOOLS, 'tottori', 'build_fine.py')
sys.path.insert(0, os.path.dirname(_bf_path))
_spec = importlib.util.spec_from_file_location('tottori_build_fine', _bf_path)
bf = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(bf)

DATA = os.path.join(ROOT, 'tools', 'data', 'osm_sapporo_fine')
OUT = os.path.join(ROOT, 'assets', 'art', 'sapporo', 'map_fine')
CITY = os.path.join(ROOT, 'assets', 'cities', 'sapporo')
FS = 0.75
AREA = (43.005, 141.295, 43.095, 141.425)

GROUND = conf.GROUND
UNITS = conf.UNITS
KX = 90.9 * math.cos(math.radians((GROUND[0] + GROUND[2]) / 2)) / math.cos(math.radians(35.4))


def to_map(lat, lng):
    return ((lng - GROUND[1]) * KX * UNITS, (GROUND[2] - lat) * 111.0 * UNITS)


def base_ground(ox, oy, pw, ph):
    """Osaka's g_*.png tiles under the fine area, upscaled to FS units/px,
    keeping only water and parks/forest so OSM buildings & streets sit cleanly."""
    m = json.load(open(os.path.join(CITY, 'map.json'), encoding='utf8'))
    base = next(s for s in m['terrain']['sets'] if s['prefix'] == 'g_')
    cox, coy = base['origin']
    sc, size = base['scale'], base['size']
    x0, y0 = (ox - cox) / sc, (oy - coy) / sc
    x1, y1 = x0 + pw * FS / sc, y0 + ph * FS / sc
    tx0, ty0, tx1, ty1 = int(x0 // size), int(y0 // size), int(x1 // size), int(y1 // size)
    big = Image.new('RGB', ((tx1 - tx0 + 1) * size, (ty1 - ty0 + 1) * size), bf.GROUND_RES)
    for tx in range(tx0, tx1 + 1):
        for ty in range(ty0, ty1 + 1):
            p = os.path.join(ROOT, base['dir'], f'g_{tx}_{ty}.png')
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
    s, w, n, e = AREA
    xs = [to_map(la, lo)[0] for la in (s, n) for lo in (w, e)]
    ys = [to_map(la, lo)[1] for la in (s, n) for lo in (w, e)]
    ox, oy = math.floor(min(xs)), math.floor(min(ys))
    pw, ph = math.ceil((max(xs) - ox) / FS), math.ceil((max(ys) - oy) / FS)
    print('sapporo painting', pw, 'x', ph, 'at', FS, 'units/px', flush=True)
    img, water = base_ground(ox, oy, pw, ph)

    def tp(lat, lng):
        x, y = to_map(lat, lng)
        return (x - ox) / FS, (y - oy) / FS

    def load(layer):
        if layer == 'buildings':
            out = []
            for p in sorted(glob.glob(os.path.join(DATA, 'buildings_*.json'))):
                out += json.load(open(p, encoding='utf8'))['elements']
            seen, uniq = set(), []
            for el in out:
                if el['id'] not in seen:
                    seen.add(el['id'])
                    uniq.append(el)
            return uniq
        p = os.path.join(DATA, f'{layer}.json')
        return json.load(open(p, encoding='utf8'))['elements'] if os.path.exists(p) else []

    img = bf.draw_detail(img, water, tp, load, ox, oy, FS)
    os.makedirs(os.path.join(ROOT, 'docs', 'art', 'gen', 'sapporo'), exist_ok=True)
    img.save(os.path.join(ROOT, 'docs', 'art', 'gen', 'sapporo', 'fine_sapporo.png'))
    img = bf.feather(img)
    os.makedirs(OUT, exist_ok=True)
    for f in os.listdir(OUT):
        os.remove(os.path.join(OUT, f))
    have = []
    T = bf.TILE
    for ty in range(-(-img.height // T)):
        for tx in range(-(-img.width // T)):
            part = img.crop((tx * T, ty * T, min(img.width, (tx + 1) * T), min(img.height, (ty + 1) * T)))
            # A sliver that is all feathered edge (a few px wide, nearly all
            # transparent) is not worth a tile of its own.
            if np.asarray(part.convert('RGBA'))[..., 3].mean() < 255 * 0.05:
                continue
            bf.save_rgba(part, os.path.join(OUT, f'fp_{tx}_{ty}.png'))
            have.append(f'{tx}_{ty}')
    sets = [{'dir': 'assets/art/sapporo/map_fine', 'prefix': 'fp_', 'origin': [ox, oy], 'scale': FS, 'size': T,
             'from': 0.55, 'pixels': list(img.size), 'have': have}]
    os.makedirs(os.path.join(HERE, 'osm'), exist_ok=True)
    json.dump(sets, open(os.path.join(HERE, 'osm', 'fine_sets.json'), 'w', encoding='utf8'), separators=(',', ':'))
    mp = os.path.join(CITY, 'map.json')
    m = json.load(open(mp, encoding='utf8'))
    m['terrain']['sets'] = [s for s in m['terrain']['sets'] if s['prefix'] != 'fp_'] + sets
    json.dump(m, open(mp, 'w', encoding='utf8'), ensure_ascii=False, separators=(',', ':'))
    sz = sum(os.path.getsize(os.path.join(OUT, f)) for f in os.listdir(OUT))
    print(f'sapporo: {len(have)} fine tiles, {sz / 1e6:.2f} MB', flush=True)


if __name__ == '__main__':
    main()
