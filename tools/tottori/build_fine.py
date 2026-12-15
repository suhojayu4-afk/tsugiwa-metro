"""The fine zoom tiles round Yonago: the same ground as the route map's tiles
(tools/tottori/build_map.py: sea, coast, lakes, mountains), drawn four times
finer, with what OpenStreetMap knows there on top: every building (a roof
with a one-pixel shadow), every street, land use in pixel textures made with
PixelLab (rice paddies, fields, woods, pine woods, beaches, scrub, marsh,
graves: docs/art/gen/map_tex/tex_*.png), parks, schools, water, rails and the
airport.

  python -X utf8 tools/tottori/fetch_fine.py     # once: the data
  python -X utf8 tools/tottori/build_fine.py

Writes assets/art/tottori/map_fine/f_<x>_<y>.png and adds the set to
assets/cities/tottori/map.json (and tools/data/osm_tottori/fine_sets.json,
which build_map.py keeps when it writes map.json again).

Data (c) OpenStreetMap contributors, ODbL.
"""
import json
import math
import os
import sys

import numpy as np
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import build_map as bm  # noqa: E402  (loads the coarse map's data)

ROOT = bm.ROOT
OSM = bm.OSM
TEX = os.path.join(ROOT, 'docs', 'art', 'gen', 'map_tex')
OUT = os.path.join(ROOT, 'assets', 'art', 'tottori', 'map_fine')
FS = 0.75          # map units per pixel (about 14 m: the detail of Tokyo's centre tiles)
TILE = 512
AREAS = {
    'yonago': (35.35, 133.18, 35.58, 133.45),
    'tottori': (35.44, 134.13, 35.56, 134.30),
    'kurayoshi': (35.39, 133.77, 35.50, 133.90),
}
FEATHER = 12      # pixels at the edge that fade into the coarse tiles (organic dither)

# PixelLab textures (create_tiles_pro, 64 px, seamless: docs/art/gen/map_tex/big_<n>.png).
PADDY, PADDY_WET, PADDY_GOLD, FARM, WOOD, PINE, PARK, BEACH = 0, 1, 2, 3, 4, 5, 6, 7
DUNE, SCRUB, MARSH, GRAVES, PARKING_TEX, ORCHARD = 8, 9, 10, 11, 13, 14
GRASS = PARK      # the meadow texture (15) has dark stripes that stand out
AIRFIELD = (198, 222, 162)

GROUND_RES = (236, 231, 221)
GROUND_SHOP = (234, 224, 222)
GROUND_IND = (222, 223, 230)
GROUND_RAIL = (226, 221, 212)
PARKING = (218, 218, 214)
SCHOOL = (230, 220, 196)
APRON = (206, 208, 212)
RUNWAY = (150, 152, 160)
WATER = (150, 196, 228)
WATER_EDGE = (126, 178, 218)
ROAD = (252, 251, 247)
ROAD_EDGE = (214, 206, 192)
MAJOR = (250, 228, 160)
MAJOR_EDGE = (212, 176, 104)
MOTOR = (244, 196, 120)
MOTOR_EDGE = (196, 140, 76)
RAIL = (110, 112, 122)
# Pale roofs (the town reads as a light pattern, not a brown carpet).
ROOFS_HOUSE = [(222, 200, 188), (204, 204, 214), (220, 212, 196), (196, 206, 218), (228, 216, 198),
               (212, 194, 192), (190, 198, 210), (214, 192, 180)]
ROOFS_BIG = [(226, 228, 234), (240, 240, 242), (214, 220, 228), (232, 226, 218), (206, 214, 224)]
SHADOW = (190, 184, 174)


# The woods in the coarse map's four greens (terrain_paint.TREE), darker for
# pines, so a wood from OpenStreetMap meets the painted forest without a seam.
TREE = [(56, 104, 70), (84, 142, 84), (126, 182, 102), (168, 210, 128)]
PINES = [(46, 92, 62), (70, 124, 76), (104, 160, 92), (146, 192, 116)]


def tex(i):
    t = np.asarray(Image.open(os.path.join(TEX, f'big_{i}.png')).convert('RGB'))
    if i in (WOOD, PINE):
        lum = t.astype(np.float32) @ np.array([0.3, 0.59, 0.11], dtype=np.float32)
        q = np.quantile(lum, [0.2, 0.5, 0.85])
        lvl = np.digitize(lum, q)
        t = np.array(TREE if i == WOOD else PINES, dtype=np.uint8)[lvl]
    if i == PARK:
        # The park texture has pale paths: grass there too (the paths come
        # from the street data).
        t = t.copy()
        pale = (t.min(axis=2) > 185) & (np.ptp(t, axis=2) < 20)
        t[pale] = np.median(t[~pale].reshape(-1, 3), axis=0).astype(np.uint8)
    return t


def shade(c, k):
    return tuple(max(0, min(255, round(v * k))) for v in c)


def _hash(s):
    h = 2166136261
    for ch in str(s):
        h = ((h ^ ord(ch)) * 16777619) & 0xffffffff
    return h


_coarse = None


def coarse_sea():
    """Sea and lakes of the whole coarse map (filled from the open sea in the north)."""
    global _coarse
    if _coarse is None:
        nat = bm.nature(bm.SCALE, 0, 0, bm.W // bm.SCALE, bm.H // bm.SCALE)
        _coarse = np.asarray(nat['kind']) == 1
    return _coarse


def fine_sea(ox, oy, pw, ph, fine_coast):
    """The sea at the fine scale: the coastline (coarse and fine data) as a
    wall, and each area it closes off is sea when most of it is sea on the
    coarse map."""
    from scipy import ndimage

    def tp(lat, lng):
        x, y = bm.to_map(lat, lng)
        return (x - ox) / FS, (y - oy) / FS

    wall = Image.new('L', (pw, ph), 0)
    wd = ImageDraw.Draw(wall)
    for _, pts in bm.coast:
        wd.line([tp(*q) for q in pts], fill=1, width=2)
    for pts in fine_coast:
        wd.line([tp(*q) for q in pts], fill=1, width=2)
    w = np.asarray(wall) > 0
    cs = coarse_sea()
    yy, xx = np.mgrid[0:ph, 0:pw]
    cx = np.clip(((ox + (xx + 0.5) * FS) / bm.SCALE).astype(int), 0, cs.shape[1] - 1)
    cy = np.clip(((oy + (yy + 0.5) * FS) / bm.SCALE).astype(int), 0, cs.shape[0] - 1)
    up = cs[cy, cx]
    lab, n = ndimage.label(~w)
    frac = ndimage.mean(up.astype(np.float32), lab, index=np.arange(1, n + 1))
    is_sea = np.concatenate([[False], np.asarray(frac) > 0.5])
    sea = is_sea[lab]
    # The wall itself: sea where the coarse map says so.
    sea |= w & up
    return sea


def build(area, box):
    s, w, n, e = box
    x0, y0 = bm.to_map(n, w)
    x1, y1 = bm.to_map(s, e)
    ox, oy = math.floor(x0), math.floor(y0)
    pw, ph = math.ceil((x1 - ox) / FS), math.ceil((y1 - oy) / FS)
    print(area, 'painting', pw, 'x', ph, 'at', FS, 'units/px', flush=True)
    cp = os.path.join(OSM, f'fine_{area}_coast.json')
    fine_coast = [[(g['lat'], g['lon']) for g in e['geometry']]
                  for e in (json.load(open(cp, encoding='utf8'))['elements'] if os.path.exists(cp) else [])
                  if 'geometry' in e]
    sea_fine = fine_sea(ox, oy, pw, ph, fine_coast)
    orig = bm.nature

    def nature(scale, ox_, oy_, pw_, ph_, wide=False):
        nat = orig(scale, ox_, oy_, pw_, ph_, wide=wide)
        # The coarse fill floods from the top row, which is land here (the
        # Shimane Peninsula): the sea comes from fine_sea() instead.
        kind = Image.fromarray(sea_fine.astype(np.uint8), 'L')
        # Lakes and lagoons (Nakaumi) from the coarse map's water shapes.
        kd = ImageDraw.Draw(kind)

        def tq(lat, lng):
            x, y = bm.to_map(lat, lng)
            return (x - ox_) / scale, (y - oy_) / scale

        for ring in bm.water_o:
            if len(ring) > 2:
                kd.polygon([tq(*q) for q in ring], fill=1)
        for ring in bm.water_i:
            if len(ring) > 2:
                kd.polygon([tq(*q) for q in ring], fill=0)
        nat['kind'] = kind
        return nat

    bm.nature = nature
    try:
        img, water = bm.paint_ground(FS, ox, oy, pw, ph)
    finally:
        bm.nature = orig

    def tp(lat, lng):
        x, y = bm.to_map(lat, lng)
        return (x - ox) / FS, (y - oy) / FS

    def load(layer):
        p = os.path.join(OSM, f'fine_{area}_{layer}.json')
        return json.load(open(p, encoding='utf8'))['elements'] if os.path.exists(p) else []

    return draw_detail(img, np.asarray(water), tp, load, ox, oy, FS), (ox, oy)


def draw_detail(img, sea, tp, load, ox, oy, fs):
    """OpenStreetMap's detail over a painted ground [img]: land use in the
    PixelLab textures, water, rails, runways, buildings and streets. [sea]:
    the ground's water, left as it is; [tp]: (lat, lng) -> pixel; [load]:
    layer name -> OSM elements; ([ox], [oy]) the picture's top-left in map
    units at [fs] units per pixel (the textures stay put across tiles)."""
    pw, ph = img.size

    def rings(e):
        """Outer and inner rings (pixel points) of a way or a multipolygon relation."""
        if e['type'] == 'way' and 'geometry' in e:
            pts = [tp(g['lat'], g['lon']) for g in e['geometry']]
            return [pts] if len(pts) > 2 else [], []
        if e['type'] == 'relation':
            o, i = [], []
            for m in e.get('members', []):
                if 'geometry' not in m:
                    continue
                pts = [tp(g['lat'], g['lon']) for g in m['geometry'] if g]
                if len(pts) > 2:
                    (i if m.get('role') == 'inner' else o).append(pts)
            return o, i
        return [], []

    # One label per pixel: what the ground is there (0 = keep the coarse
    # ground). Painted in order, later wins.
    label = Image.new('L', (pw, ph), 0)
    ld = ImageDraw.Draw(label)
    fills = {}   # label -> ('tex', i) or ('col', rgb)

    def kind_of(name, how):
        if name not in fills:
            fills[name] = (len(fills) + 1, how)
        return fills[name][0]

    def fill(e, name, how):
        k = kind_of(name, how)
        o, i = rings(e)
        for r in o:
            ld.polygon(r, fill=k)
        for r in i:
            ld.polygon(r, fill=0)

    for e in load('landuse'):
        lu = e.get('tags', {}).get('landuse')
        if lu in ('residential',):
            fill(e, 'res', ('col', GROUND_RES))
        elif lu in ('commercial', 'retail'):
            fill(e, 'shop', ('col', GROUND_SHOP))
        elif lu in ('industrial', 'port', 'harbour'):
            fill(e, 'ind', ('col', GROUND_IND))
        elif lu == 'railway':
            fill(e, 'rail', ('col', GROUND_RAIL))
        elif lu in ('farmland', 'paddy'):
            # Most paddies green, some still flooded, some ripe; a few vegetable fields.
            h = _hash(e['id']) % 20
            if h < 3:
                fill(e, 'paddy_wet', ('tex', PADDY_WET))
            elif h < 6:
                fill(e, 'paddy_gold', ('tex', PADDY_GOLD))
            elif h < 8:
                fill(e, 'farm', ('tex', FARM))
            else:
                fill(e, 'paddy', ('tex', PADDY))
        elif lu in ('orchard', 'vineyard'):
            fill(e, 'orchard', ('tex', ORCHARD))
        elif lu in ('plant_nursery', 'allotments', 'greenhouse_horticulture'):
            fill(e, 'farm', ('tex', FARM))
        elif lu in ('meadow', 'grass', 'village_green', 'recreation_ground'):
            fill(e, 'grass', ('tex', GRASS))
        elif lu == 'forest':
            pine = e.get('tags', {}).get('leaf_type') == 'needleleaved'
            fill(e, 'pine' if pine else 'wood', ('tex', PINE if pine else WOOD))
        elif lu == 'cemetery':
            fill(e, 'graves', ('tex', GRAVES))
        elif lu in ('basin', 'reservoir'):
            fill(e, 'water', ('col', WATER))
        elif lu in ('military', 'construction', 'brownfield', 'landfill'):
            fill(e, 'ind', ('col', GROUND_IND))
    for e in load('natural'):
        nt = e.get('tags', {}).get('natural')
        if nt == 'wood':
            pine = e.get('tags', {}).get('leaf_type') == 'needleleaved'
            fill(e, 'pine' if pine else 'wood', ('tex', PINE if pine else WOOD))
        elif nt in ('scrub', 'heath', 'grassland'):
            fill(e, 'scrub', ('tex', SCRUB))
        elif nt == 'beach':
            fill(e, 'beach', ('tex', BEACH))
        elif nt == 'sand':
            fill(e, 'dune', ('tex', DUNE))
        elif nt == 'wetland':
            fill(e, 'marsh', ('tex', MARSH))
    for e in load('leisure'):
        le = e.get('tags', {}).get('leisure')
        if le == 'golf_course':
            fill(e, 'grass', ('tex', GRASS))
        elif le in ('park', 'garden', 'playground'):
            fill(e, 'park', ('tex', PARK))
        elif le in ('pitch', 'track', 'stadium'):
            fill(e, 'school', ('col', SCHOOL))
    for e in load('amenity'):
        am = e.get('tags', {}).get('amenity')
        if am in ('school', 'university', 'college'):
            fill(e, 'school', ('col', SCHOOL))
        elif am == 'parking':
            fill(e, 'parking', ('tex', PARKING_TEX))
        elif am == 'grave_yard':
            fill(e, 'graves', ('tex', GRAVES))
    for e in load('aeroway'):
        av = e.get('tags', {}).get('aeroway')
        if av in ('apron', 'aerodrome'):
            fill(e, 'apron' if av == 'apron' else 'airfield', ('col', APRON) if av == 'apron' else ('col', AIRFIELD))
    for e in load('natural'):
        if e.get('tags', {}).get('natural') == 'water':
            fill(e, 'water', ('col', WATER))

    lab = np.asarray(label)
    arr = np.asarray(img).copy()
    yy, xx = np.mgrid[0:ph, 0:pw]
    wx = xx + round(ox / fs)
    wy = yy + round(oy / fs)
    for name, (k, how) in fills.items():
        m = (lab == k) & ~sea
        if not m.any():
            continue
        if how[0] == 'col':
            c = np.array(how[1], dtype=np.uint8)
            # A faint grain so big plain areas are not flat.
            grain = ((xx * 7 + yy * 13 + (xx // 5) * (yy // 7)) % 23 == 0)
            arr[m] = c
            arr[m & grain] = np.array(shade(how[1], 0.97), dtype=np.uint8)
        else:
            t = tex(how[1])
            arr[m] = t[wy[m] % t.shape[0], wx[m] % t.shape[1]]
    img = Image.fromarray(arr, 'RGB')
    d = ImageDraw.Draw(img)

    # Water lines: rivers wide, canals and streams thin, the countless
    # drains of the paddies a faint line; none drawn over the sea or a lake.
    wl = Image.new('RGB', (pw, ph))
    wm = Image.new('L', (pw, ph), 0)
    wld, wmd = ImageDraw.Draw(wl), ImageDraw.Draw(wm)
    for e in load('waterways'):
        if 'geometry' not in e:
            continue
        wv = e['tags'].get('waterway')
        pts = [tp(g['lat'], g['lon']) for g in e['geometry']]
        if wv in ('drain', 'ditch'):
            wld.line(pts, fill=(176, 208, 226), width=1)
            wmd.line(pts, fill=255, width=1)
            continue
        wd = {'river': 4, 'canal': 2, 'stream': 1}.get(wv, 1)
        if wd > 1:
            wld.line(pts, fill=WATER_EDGE, width=wd + 1)
            wmd.line(pts, fill=255, width=wd + 1)
        wld.line(pts, fill=WATER, width=wd)
        wmd.line(pts, fill=255, width=wd)
    on = (np.asarray(wm) > 0) & ~sea
    arr = np.asarray(img).copy()
    arr[on] = np.asarray(wl)[on]
    img = Image.fromarray(arr, 'RGB')
    d = ImageDraw.Draw(img)

    # Rails under the roads (they pass beneath at crossings drawn later).
    for e in load('rail'):
        if 'geometry' not in e:
            continue
        rw = e['tags'].get('railway')
        pts = [tp(g['lat'], g['lon']) for g in e['geometry']]
        if rw == 'platform':
            if len(pts) > 2:
                d.polygon(pts, fill=(204, 200, 196))
            continue
        if e['tags'].get('service'):
            d.line(pts, fill=shade(RAIL, 1.3), width=1)
        else:
            d.line(pts, fill=RAIL, width=2)

    # Runways.
    for e in load('aeroway'):
        if e['tags'].get('aeroway') in ('runway', 'taxiway') and 'geometry' in e:
            pts = [tp(g['lat'], g['lon']) for g in e['geometry']]
            if e['tags']['aeroway'] == 'runway':
                d.line(pts, fill=RUNWAY, width=5)
                d.line(pts, fill=(236, 236, 240), width=1)
            else:
                d.line(pts, fill=shade(RUNWAY, 1.2), width=2)

    # Buildings, under the streets (which cut clean lines through the town):
    # a roof and, down-right, its shadow; big ones in pale greys.
    blds = []
    for e in load('buildings'):
        if e['type'] != 'way' or 'geometry' not in e:
            continue
        pts = [tp(g['lat'], g['lon']) for g in e['geometry']]
        if len(pts) < 3:
            continue
        a = 0.0
        for (ax, ay), (bx, by) in zip(pts, pts[1:] + pts[:1]):
            a += ax * by - bx * ay
        blds.append((abs(a) / 2, pts, e))
    for _, pts, _ in blds:
        d.polygon([(x + 1, y + 1) for x, y in pts], fill=SHADOW)
    for area_px, pts, e in blds:
        h = _hash(e['id'])
        big = area_px > 6 or e['tags'].get('building') in ('commercial', 'industrial', 'retail', 'school',
                                                            'hospital', 'warehouse', 'apartments', 'public')
        roof = (ROOFS_BIG if big else ROOFS_HOUSE)[h % (5 if big else 8)]
        d.polygon(pts, fill=roof, outline=shade(roof, 0.88) if area_px > 12 else None)

    # Streets: small ones first, the big ones on top, each with an edge.
    order = [('service', 1, ROAD, None), ('living_street', 1, ROAD, None), ('residential', 1, ROAD, None),
             ('unclassified', 1, ROAD, None), ('pedestrian', 1, ROAD, None), ('tertiary', 2, ROAD, ROAD_EDGE),
             ('secondary', 2, MAJOR, MAJOR_EDGE), ('primary', 3, MAJOR, MAJOR_EDGE),
             ('trunk', 3, MOTOR, MOTOR_EDGE), ('motorway', 3, MOTOR, MOTOR_EDGE)]
    roads = load('roads')
    for hw, wd, col, edge in order:
        for e in roads:
            t = e.get('tags', {})
            if 'geometry' not in e or t.get('highway', '').replace('_link', '') != hw:
                continue
            if t.get('tunnel') in ('yes', 'building_passage'):
                continue
            if hw == 'service' and t.get('service') in ('parking_aisle', 'driveway'):
                continue
            pts = [tp(g['lat'], g['lon']) for g in e['geometry']]
            if edge:
                d.line(pts, fill=edge, width=wd + 2)
        for e in roads:
            t = e.get('tags', {})
            if 'geometry' not in e or t.get('highway', '').replace('_link', '') != hw:
                continue
            if t.get('tunnel') in ('yes', 'building_passage'):
                continue
            if hw == 'service' and t.get('service') in ('parking_aisle', 'driveway'):
                continue
            pts = [tp(g['lat'], g['lon']) for g in e['geometry']]
            d.line(pts, fill=col if hw != 'service' else shade(col, 0.98), width=wd)

    return img


BAYER = np.array([[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]) / 16 + 1 / 32


def feather(img, band=FEATHER):
    """The edge band fades out in a gently wavy Bayer dither pattern, so the
    fine tiles dissolve into the coarse ones without a straight seam."""
    w, h = img.size
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    # Gentle multi-frequency edge wobble (scaled to the transition width) breaks up straight lines.
    wobble_x = 14.0 * np.sin(yy / 47.0) + 9.0 * np.sin(yy / 19.0 + 1.3)
    wobble_y = 14.0 * np.sin(xx / 43.0 + 0.7) + 9.0 * np.sin(xx / 17.0 + 2.1)
    dx = np.minimum(xx, w - 1 - xx) + wobble_x * (band / 64)
    dy = np.minimum(yy, h - 1 - yy) + wobble_y * (band / 64)
    edge = np.clip(np.minimum(dx, dy) / band, 0.0, 1.0)
    # Smoothstep makes the outer edge taper more softly.
    edge = edge * edge * (3.0 - 2.0 * edge)
    keep = edge > BAYER[yy.astype(np.int32) % 4, xx.astype(np.int32) % 4]
    rgba = img.convert('RGBA')
    a = np.asarray(rgba).copy()
    a[..., 3] = np.where(keep, 255, 0)
    return Image.fromarray(a, 'RGBA')


def save_rgba(img, path):
    """A palette PNG with one transparent colour."""
    rgb = img.convert('RGB')
    q = rgb.quantize(255, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE)
    idx = np.asarray(q).copy()
    idx[np.asarray(img)[..., 3] == 0] = 255
    out = Image.fromarray(idx, 'P')
    pal = (q.getpalette() + [0] * 768)[:255 * 3] + [0, 0, 0]
    out.putpalette(pal)
    out.save(path, optimize=True, transparency=255)


def main():
    os.makedirs(OUT, exist_ok=True)
    for f in os.listdir(OUT):
        os.remove(os.path.join(OUT, f))
    sets = []
    for area, box in AREAS.items():
        if not os.path.exists(os.path.join(OSM, f'fine_{area}_buildings.json')):
            print(area, ': no data yet (tools/tottori/fetch_fine.py)')
            continue
        img, (ox, oy) = build(area, box)
        img.save(os.path.join(bm.GEN, f'fine_{area}.png'))
        img = feather(img)
        have = []
        prefix = f'f{area[0]}_'
        for ty in range(-(-img.height // TILE)):
            for tx in range(-(-img.width // TILE)):
                part = img.crop((tx * TILE, ty * TILE, min(img.width, (tx + 1) * TILE),
                                 min(img.height, (ty + 1) * TILE)))
                save_rgba(part, os.path.join(OUT, f'{prefix}{tx}_{ty}.png'))
                have.append(f'{tx}_{ty}')
        sets.append({'dir': 'assets/art/tottori/map_fine', 'prefix': prefix, 'origin': [ox, oy], 'scale': FS,
                     'size': TILE, 'from': 0.5, 'pixels': list(img.size), 'have': have})
    json.dump(sets, open(os.path.join(OSM, 'fine_sets.json'), 'w', encoding='utf8'), indent=1)
    path = os.path.join(bm.CITY, 'map.json')
    data = json.load(open(path, encoding='utf8'))
    data['terrain']['sets'] = [s for s in data['terrain']['sets'] if 'map_fine' not in s['dir']] + sets
    json.dump(data, open(path, 'w', encoding='utf8'), ensure_ascii=False, separators=(',', ':'))
    sz = sum(os.path.getsize(os.path.join(OUT, f)) for f in os.listdir(OUT))
    print(f'{sum(len(s["have"]) for s in sets)} fine tiles, {sz / 1e6:.1f} MB')


if __name__ == '__main__':
    main()
