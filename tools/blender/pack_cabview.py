"""Turns the cab-view renders of tools/blender/cabview.py into pixel art in
the colours of the station pictures, and packs each env / time of day into
one atlas per pass for the app:

  assets/art/train3d/cab_{env}_{part}.webp        the frames, 8 across, 4 down
  assets/art/train3d/cab_{env}_{part}_wires.webp  the overhead masts and wires
  assets/art/train3d/cab.json                     frame size, frames, metres a loop

  python tools/blender/pack_cabview.py docs/art/gen/train3d/cab
"""

import json
import os
import sys

import numpy as np
from PIL import Image, ImageEnhance, ImageFilter

SRC = sys.argv[1]
OUT = "assets/art/train3d"
W, H = 384, 160
FRAMES = 32
COLS = 8
ENVS = ["town", "country", "seaside", "mountain", "snow", "city"]
# Lines with two tracks: a train can pass the other way.
DOUBLE = ["town", "city"]
PASS_FRAMES = 28
PASS_COLS = 7
PARTS = ["day", "evening", "night"]


def palette_of(part):
    """The colours of the platform picture of that time of day, so the cab
    view is painted from the same box of paints."""
    im = Image.open(f"assets/art/scene_{part}.webp").convert("RGB")
    return im.quantize(64, method=Image.Quantize.MEDIANCUT)


def frame(env, part, pname, f):
    im = Image.open(os.path.join(SRC, f"{env}_{part}_{pname}_{f:02d}.png")).convert("RGBA")
    im = im.resize((W, H), Image.LANCZOS)
    # Livelier than the render, like the hand-painted station pictures.
    rgb = ImageEnhance.Contrast(ImageEnhance.Color(im.convert("RGB")).enhance(1.45)).enhance(1.12)
    rgb.putalpha(im.getchannel("A"))
    return rgb


INK = np.array([26, 28, 44], dtype=np.float32)


def ink(rgba):
    """Pixel-art outlines drawn from the picture: on the darker side of every
    strong step in brightness (where one thing stands in front of another),
    and round the edge of everything against the sky."""
    a = np.asarray(rgba, dtype=np.float32)
    rgb, solid = a[..., :3], a[..., 3] > 0
    lum = rgb @ np.array([0.3, 0.59, 0.11], dtype=np.float32)
    edge = np.zeros(solid.shape, bool)
    for dy, dx in ((0, 1), (0, -1), (1, 0), (-1, 0)):
        nl = np.roll(np.roll(lum, dy, 0), dx, 1)
        ns = np.roll(np.roll(solid, dy, 0), dx, 1)
        edge |= solid & ns & (nl - lum > 46)
        edge |= solid & ~ns
    out = a.copy()
    out[..., :3][edge] = out[..., :3][edge] * 0.3 + INK * 0.7
    return Image.fromarray(out.astype(np.uint8), "RGBA")


def pixel(im, pal, outline):
    a = im.getchannel("A")
    solid = a.point(lambda v: 255 if v >= 110 else 0)
    q = im.convert("RGB").quantize(palette=pal, dither=Image.Dither.NONE).convert("RGB")
    out = Image.new("RGBA", im.size, (0, 0, 0, 0))
    if outline:
        # A faint dark edge where things meet the sky, as in the station art.
        ring = solid.filter(ImageFilter.MaxFilter(3))
        edge = Image.new("RGBA", im.size, (20, 22, 36, 90))
        out.paste(edge, mask=ring)
    out.paste(q, mask=solid)
    return ink(out) if outline else out


# horizon: where the track meets the sky, from the top (camera 4 degrees down, 28 mm lens).
meta = {"w": W, "h": H, "frames": FRAMES, "cols": COLS, "metres": 40.0, "horizon": 59, "envs": {},
        "double": DOUBLE, "pass": {"frames": PASS_FRAMES, "cols": PASS_COLS, "liveries": []}}
for env in ENVS:
    if not os.path.exists(os.path.join(SRC, f"{env}_day_base_00.png")):
        continue
    meta["envs"][env] = PARTS
    for part in PARTS:
        pal = palette_of(part)
        for pname, outline in (("base", True), ("wires", False)):
            sheet = Image.new("RGBA", (COLS * W, (FRAMES // COLS) * H), (0, 0, 0, 0))
            for f in range(FRAMES):
                sheet.paste(pixel(frame(env, part, pname, f), pal, outline), ((f % COLS) * W, (f // COLS) * H))
            name = f"cab_{env}_{part}" + ("" if pname == "base" else "_wires")
            sheet.save(os.path.join(OUT, name + ".webp"), lossless=True, quality=100, method=6)
            print(name, os.path.getsize(os.path.join(OUT, name + ".webp")) // 1024, "KB")
# The trains passing the other way (only the train, over the running view).
for livery in ("a", "b"):
    if not os.path.exists(os.path.join(SRC, f"pass_{livery}_day_00.png")):
        continue
    meta["pass"]["liveries"].append(livery)
    for part in PARTS:
        pal = palette_of(part)
        sheet = Image.new("RGBA", (PASS_COLS * W, (PASS_FRAMES // PASS_COLS) * H), (0, 0, 0, 0))
        for f in range(PASS_FRAMES):
            im = Image.open(os.path.join(SRC, f"pass_{livery}_{part}_{f:02d}.png")).convert("RGBA").resize((W, H), Image.LANCZOS)
            rgb = ImageEnhance.Contrast(ImageEnhance.Color(im.convert("RGB")).enhance(1.45)).enhance(1.12)
            rgb.putalpha(im.getchannel("A"))
            sheet.paste(pixel(rgb, pal, True), ((f % PASS_COLS) * W, (f // PASS_COLS) * H))
        name = f"cab_pass_{livery}_{part}"
        sheet.save(os.path.join(OUT, name + ".webp"), lossless=True, quality=100, method=6)
        print(name, os.path.getsize(os.path.join(OUT, name + ".webp")) // 1024, "KB")
json.dump(meta, open(os.path.join(OUT, "cab.json"), "w"), separators=(",", ":"))
