"""Pixel-art textures for the 3D cab view (tools/blender/cabview3.py), drawn
by GPT image generation (codex exec) in the style of the station pictures:
building fronts, roofs, trees, seen straight on so they can be put on 3D
boxes and boards, like the textures of a 128-bit era game.

Raw pictures go to docs/art/gen/cab_tex/{name}.png (existing ones skipped).

  python tools/gen_cab_textures_gpt.py [--jobs 3] [--only facade_apartment ...]
"""
import argparse
import os
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from gen_side_train_gpt import HEAD, MODEL, ROOT, RULES, STYLE  # noqa: E402

RAW = f'{ROOT}/docs/art/gen/cab_tex'

FLAT = """It is a TEXTURE for a 3D game: a perfectly FLAT, ORTHOGRAPHIC front elevation, seen exactly straight on, NO
perspective at all, NO vanishing point, nothing in front of it, no sky, no ground. It fills the WHOLE picture from edge
to edge."""

TILE_H = """It must TILE HORIZONTALLY: the left edge continues seamlessly into the right edge (the same storey lines at the
same heights at both edges)."""

PROMPTS = {
    'facade_apartment': f"""{FLAT}
Draw the FRONT WALL of a 5-storey Japanese apartment block (mansion): five floors of identical units, each with a
balcony with a railing, sliding glass doors behind, laundry and futons hanging on some, potted plants, air-conditioner
units; cream and light brown tiles; daytime light from the upper left, soft hue-shifted shading so balconies look deep.
The five storeys fill the full height exactly, the roof edge at the very top, the ground-floor base at the very bottom.
{TILE_H}""",
    'facade_shop': f"""{FLAT}
Draw the FRONT of a row of small two-storey Japanese shops: on the ground floor shop fronts with striped awnings,
glass doors, displays, a vending machine (all WITHOUT any letters or writing; shop signs are blank colour boards),
on the upper floor windows with curtains and air-conditioner units; mixed wall colours (mint, cream, brick); daytime.
The two storeys fill the full height exactly. {TILE_H}""",
    'roof_tiles': f"""{FLAT}
Draw a ROOF TEXTURE: dark blue-grey Japanese kawara clay roof tiles in neat rows, seen straight on (as a flat
surface), with the curved tile ridges catching the light; it TILES in both directions seamlessly.""",
    'track_topdown': f"""It is a TEXTURE for a 3D game, seen exactly from ABOVE (top-down, orthographic, no perspective), filling the
whole picture: ONE RAILWAY TRACK running straight from the bottom edge to the top edge through the middle: two shiny
steel rails (light grey with a bright top line), concrete sleepers across at even spacing (light grey, slightly worn),
grey and brown ballast stones between and beside them, the ballast shoulder sloping to a narrow strip of dark earth and
a few weeds at the far left and right edges. Exactly like the track in the station pictures, in the same palette. It
must TILE VERTICALLY: the top edge continues seamlessly into the bottom edge (sleepers evenly spaced across the seam).""",
    'ground_grass': f"""It is a TEXTURE for a 3D game, seen exactly from ABOVE (top-down, orthographic, no perspective), filling the
whole picture: short grass by a railway line, in the soft green of the station pictures' hedges and lawns (not a
neon green), with small clumps, a few tiny white and yellow flowers, some bare earth patches; gentle hue-shifted
pixel shading, no strong pattern. It TILES in both directions seamlessly.""",
    'fence_hedge': f"""{FLAT}
Draw a SIDE VIEW of a low railway-side FENCE with a HEDGE behind it, exactly like the white fence with green hedges in the
station pictures: a white steel railing (posts and two rails) in front, a dense rounded green hedge with a few small
flowers just behind and above it; the fence stands on the bottom edge; ABOVE the hedge the picture is plain flat solid
MAGENTA (#FF00FF) (keyed out later). The fence and hedge fill the bottom 55 percent. {TILE_H} Crisp edges against the
magenta, no glow.""",
    'facade_house': f"""{FLAT}
Draw the FRONT WALLS of a row of three two-storey Japanese detached houses side by side: siding walls in cream, light
blue and beige, sliding windows with frames and small balconies, a front door with a little canopy, potted plants, an
air-conditioner unit, a bicycle; daytime. The two storeys fill the full height, the eaves line at the very top.
{TILE_H}""",
    'facade_machiya': f"""{FLAT}
Draw the FRONT of a row of old two-storey Japanese wooden townhouses (machiya): dark brown wooden lattice (koshi) on
the ground floor, a narrow sliding entrance with a noren curtain WITHOUT writing, white plaster upper walls with small
mushiko lattice windows, a little tiled eave between the floors; daytime. The two storeys fill the full height.
{TILE_H}""",
    'facade_farmhouse': f"""{FLAT}
Draw the FRONT WALL of an old Japanese farmhouse and its barn side by side: dark wooden boards and white plaster, wide
wooden sliding doors, a stone foundation, firewood stacked by the wall, a hanging persimmon string, a straw bale;
daytime. The wall fills the full height (one tall storey). {TILE_H}""",
    'facade_office': f"""{FLAT}
Draw the FRONT of a tall modern office tower: a grid of blue-tinted glass curtain-wall windows reflecting a pale sky
and clouds, slim light grey mullions, every few floors a darker band; daytime. The grid fills the whole picture
(tile it in both directions seamlessly).""",
    'facade_warehouse': f"""{FLAT}
Draw the FRONT of old harbour WAREHOUSES: red brick walls with arched windows, a big green steel sliding door, a pulley
beam at the top, a few crates and a forklift-free loading step; daytime. The wall fills the full height. {TILE_H}""",
    'ground_paddy': """It is a TEXTURE for a 3D game, seen exactly from ABOVE (top-down, orthographic), filling the whole picture: rice
paddies in early summer, rows of young green rice plants standing in shallow water that reflects a pale blue sky, with a
narrow raised earth path (aze) across; it TILES in both directions seamlessly.""",
    'ground_sand': """It is a TEXTURE for a 3D game, seen exactly from ABOVE (top-down, orthographic), filling the whole picture: a
sandy beach, warm beige sand with tiny ripples, a few shells and small pebbles, gentle pixel shading; it TILES in both
directions seamlessly.""",
    'sea_water': """It is a TEXTURE for a 3D game, seen exactly from ABOVE (top-down, orthographic), filling the whole picture: the
open sea in sunshine, deep blue water with lighter wave crests and small white sparkles, calm; it TILES in both
directions seamlessly.""",
    'forest_slope': f"""{FLAT}
Draw a TEXTURE of a steep FORESTED MOUNTAIN SLOPE seen straight on: dense dark green Japanese cedars and lighter
broadleaf trees packed together, their round and pointed crowns overlapping, a few gaps of shadow between them,
daytime light from the upper left. It TILES in both directions seamlessly.""",
    'pines': """Draw a SPRITE SHEET of trees for a 3D game, each seen exactly from the side, on a plain flat solid MAGENTA
background (#FF00FF): in the top row three wind-bent Japanese black PINES by the sea (crooked trunks, flat layered
dark green crowns), in the bottom row three round leafy broadleaf trees in autumn-free summer green. Every tree stands
apart with magenta around it, its trunk base on an invisible line at the bottom of its row. Crisp edges, no glow.""",
    'trees': f"""Draw a SPRITE SHEET of trees for a 3D game, each seen exactly from the side, on a plain flat solid MAGENTA
background (#FF00FF): in the top row three round leafy broadleaf trees of different sizes (bright green, light from
the upper left, hue-shifted shading), in the bottom row three tall dark green Japanese cedars. Every tree stands
apart with magenta around it, its trunk base on an invisible line at the bottom of its row. Crisp edges against the
magenta: no glow, no anti-aliased fringe, no shadow.""",
}


NIGHT = HEAD + """Look at {ROOT}/docs/art/gen/cab_tex/{day}.png first (a pixel-art texture of a building front for a 3D game).

Make the SAME picture with ONE change: it is NIGHT. Keep EVERYTHING else exactly the same: identical layout, the same
windows, doors and details in exactly the same places and sizes, the same flat straight-on view, filling the whole
picture. At night: the walls dark blue-purple in shadow, MANY windows lit warm yellow (some dark), lit shop fronts and
entrance lamps glowing, curtains glowing from inside.
""" + RULES

for _d in ('facade_apartment', 'facade_shop', 'facade_house', 'facade_office', 'facade_machiya'):
    PROMPTS[_d + '_night'] = ('NIGHT', _d)


def job(name, prompt):
    raw = f'{RAW}/{name}.png'
    if not os.path.exists(raw):
        if isinstance(prompt, tuple):
            # A night picture, redrawn from its day one.
            full = NIGHT.format(out=raw, ROOT=ROOT, day=prompt[1])
        else:
            full = (HEAD + STYLE + '\n\n' + prompt + '\n' + RULES).format(out=raw, ROOT=ROOT)
        open(f'{RAW}/prompt_{name}.txt', 'w', encoding='utf8').write(full)
        for _ in range(2):
            subprocess.run(['codex', 'exec', '-m', MODEL, '-c', 'model_reasoning_effort=low', '-s', 'workspace-write',
                            '--skip-git-repo-check', '-'], input=full.encode('utf8'), cwd=ROOT,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=900,
                           shell=sys.platform == 'win32')
            if os.path.exists(raw):
                break
    return f'{"ok" if os.path.exists(raw) else "FAILED"} {name}'


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--jobs', type=int, default=3)
    ap.add_argument('--only', nargs='*')
    a = ap.parse_args()
    os.makedirs(RAW, exist_ok=True)
    names = [n for n in PROMPTS if not a.only or n in a.only]
    # Night pictures are redrawn from the day ones: those go last.
    later = [n for n in names if n.endswith('_night')]
    first = [n for n in names if n not in later]
    for batch in (first, later):
        with ThreadPoolExecutor(a.jobs) as pool:
            for line in pool.map(lambda n: job(n, PROMPTS[n]), batch):
                print(line, flush=True)


if __name__ == '__main__':
    main()
