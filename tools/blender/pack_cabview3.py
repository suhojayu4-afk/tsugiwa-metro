"""Packs the 3D cab view (tools/blender/cabview3.py: the scenes; cabview2.py:
the masts and wires, the passing trains) for the app. Each picture is taken
down to 448 x 187: finer pixels than the trip view's 384-wide
grid, so the detail of the textures stays.

  assets/art/train3d/cab3_{scene}_{part}.webp   64 frames, 8 across
  assets/art/train3d/cab3_wires_{part}.webp
  assets/art/train3d/cab3_pass_{livery}_{part}.webp
  assets/art/train3d/cab3.json

  python tools/blender/pack_cabview3.py docs/art/gen/train3d/cabv3
"""

import json
import os
import sys

from PIL import Image

SRC = sys.argv[1]
OUT = "assets/art/train3d"
# 448 wide and 64 colours: a third lighter than 512 / 96, the difference hard to see.
W, H = 448, 187
FRAMES, COLS = 64, 8
PASS_FRAMES, PASS_COLS = 28, 7
SCENES = ["city", "town", "oldtown", "country", "seaside", "mountain"]
PARTS = ["day", "evening", "night"]


_palettes = {}


def palette(prefix):
    """One palette for a whole loop (no flicker between frames): 64 colours from
    a few of its frames, like the station pictures' limited paint box."""
    if prefix not in _palettes:
        n = len([f for f in os.listdir(SRC) if f.startswith(prefix + "_")])
        pick = [Image.open(os.path.join(SRC, f"{prefix}_{i:02d}.png")).convert("RGB").resize((W, H), Image.BOX)
                for i in range(0, n, max(1, n // 4))][:4]
        strip = Image.new("RGB", (W, H * len(pick)))
        for i, im in enumerate(pick):
            strip.paste(im, (0, i * H))
        _palettes[prefix] = strip.quantize(64, method=Image.Quantize.MEDIANCUT)
    return _palettes[prefix]


def frame(name, prefix):
    im = Image.open(os.path.join(SRC, name)).convert("RGBA")
    # Two thirds the size, averaged (no stray texels), then back to a limited
    # palette with no dithering: hard pixels again.
    im = im.resize((W, H), Image.BOX)
    a = im.getchannel("A").point(lambda v: 255 if v >= 128 else 0)
    q = im.convert("RGB").quantize(palette=palette(prefix), dither=Image.Dither.NONE).convert("RGBA")
    q.putalpha(a)
    return q


def sheet(prefix, frames, cols, out_name):
    if not os.path.exists(os.path.join(SRC, f"{prefix}_{frames - 1:02d}.png")):
        return False
    s = Image.new("RGBA", (cols * W, -(-frames // cols) * H), (0, 0, 0, 0))
    for f in range(frames):
        s.paste(frame(f"{prefix}_{f:02d}.png", prefix), ((f % cols) * W, (f // cols) * H))
    path = os.path.join(OUT, out_name + ".webp")
    s.save(path, lossless=True, quality=100, method=6)
    print(out_name, os.path.getsize(path) // 1024, "KB")
    return True


meta = {"w": W, "h": H, "frames": FRAMES, "cols": COLS, "metres": 120.0, "horizon": 93,
        "scenes": [], "pass": {"frames": PASS_FRAMES, "cols": PASS_COLS, "liveries": []}}
# The scenes by day and by night only: the app paints the evening over the day
# frames (each scene's frames are the heavy part of the app's pictures).
SCENE_PARTS = ["day", "night"]
meta["eveningFromDay"] = True
for scene in SCENES:
    if all(sheet(f"{scene}_{p}", FRAMES, COLS, f"cab3_{scene}_{p}") for p in SCENE_PARTS):
        meta["scenes"].append(scene)
for p in PARTS:
    sheet(f"wires_{p}", FRAMES, COLS, f"cab3_wires_{p}")
for livery in ("a", "b"):
    if all(sheet(f"pass_{livery}_{p}", PASS_FRAMES, PASS_COLS, f"cab3_pass_{livery}_{p}") for p in PARTS):
        meta["pass"]["liveries"].append(livery)
json.dump(meta, open(os.path.join(OUT, "cab3.json"), "w"), separators=(",", ":"))
print(meta["scenes"], meta["pass"]["liveries"])
