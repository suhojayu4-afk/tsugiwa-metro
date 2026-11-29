"""Packs the renders of tools/blender/cabview2.py for the app. The pictures
are pixel art already (sampled pixel by pixel), so they are only halved
pixel for pixel to the trip view's 384 x 160 grid, never smoothed.

  assets/art/train3d/cab2_{theme}_{part}.webp   64 frames, 8 across
  assets/art/train3d/cab2_wires_{part}.webp     the masts and wires
  assets/art/train3d/cab2_pass_{livery}_{part}.webp  a train passing the other way
  assets/art/train3d/cab2.json

  python tools/blender/pack_cabview2.py docs/art/gen/train3d/cabv2
"""

import json
import os
import sys

from PIL import Image

SRC = sys.argv[1]
OUT = "assets/art/train3d"
W, H = 384, 160
FRAMES, COLS = 64, 8
PASS_FRAMES, PASS_COLS = 28, 7
THEMES = ["city", "seaside", "country", "mountain", "oldtown", "river", "suburb", "snow", "harbor", "flower"]
PARTS = ["day", "evening", "night"]


def frame(name):
    im = Image.open(os.path.join(SRC, name)).convert("RGBA").resize((W, H), Image.NEAREST)
    a = im.getchannel("A").point(lambda v: 255 if v >= 128 else 0)
    im.putalpha(a)
    return im


def sheet(prefix, frames, cols, out_name):
    if not os.path.exists(os.path.join(SRC, f"{prefix}_00.png")):
        return False
    s = Image.new("RGBA", (cols * W, -(-frames // cols) * H), (0, 0, 0, 0))
    for f in range(frames):
        s.paste(frame(f"{prefix}_{f:02d}.png"), ((f % cols) * W, (f // cols) * H))
    path = os.path.join(OUT, out_name + ".webp")
    s.save(path, lossless=True, quality=100, method=6)
    print(out_name, os.path.getsize(path) // 1024, "KB")
    return True


meta = {"w": W, "h": H, "frames": FRAMES, "cols": COLS, "metres": 120.0, "horizon": 80,
        "themes": [], "double": THEMES, "pass": {"frames": PASS_FRAMES, "cols": PASS_COLS, "liveries": []}}
for theme in THEMES:
    if all(sheet(f"{theme}_{p}", FRAMES, COLS, f"cab2_{theme}_{p}") for p in PARTS):
        meta["themes"].append(theme)
for p in PARTS:
    sheet(f"wires_{p}", FRAMES, COLS, f"cab2_wires_{p}")
for livery in ("a", "b"):
    if all(sheet(f"pass_{livery}_{p}", PASS_FRAMES, PASS_COLS, f"cab2_pass_{livery}_{p}") for p in PARTS):
        meta["pass"]["liveries"].append(livery)
json.dump(meta, open(os.path.join(OUT, "cab2.json"), "w"), separators=(",", ":"))
print(meta["themes"], meta["pass"]["liveries"])
