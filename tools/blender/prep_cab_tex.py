"""Readies the GPT textures (docs/art/gen/cab_tex/*.png) for Blender: shrunk to
their real pixel grid (the pictures paint each art pixel as a block of about
PX x PX), and the tree sheet keyed out and cut into one picture per tree.

  python tools/blender/prep_cab_tex.py
"""
import os

import numpy as np
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
RAW = os.path.join(ROOT, "docs", "art", "gen", "cab_tex")
OUT = os.path.join(RAW, "px")
PX = 6
# Drawn on magenta: keyed out (the rest are full pictures).
KEYED = {"fence_hedge.png"}
# Sprite sheets of 2 rows x 3 trees: cut into one picture each.
SHEETS = {"trees.png": "tree", "pines.png": "pine"}


def shrink(im):
    return im.resize((im.width // PX, im.height // PX), Image.BOX)


def keyed(im):
    a = np.asarray(im.convert("RGB")).astype(int)
    r, g, b = a[..., 0], a[..., 1], a[..., 2]
    magenta = (r > 150) & (b > 150) & (g < 110)
    rgba = np.dstack([a, np.where(magenta, 0, 255)]).astype(np.uint8)
    return Image.fromarray(rgba, "RGBA")


def main():
    os.makedirs(OUT, exist_ok=True)
    for name in os.listdir(RAW):
        if not name.endswith(".png") or name in SHEETS:
            continue
        im = Image.open(os.path.join(RAW, name))
        if name in KEYED:
            k = shrink(keyed(im))
            a = np.asarray(k)
            k = Image.fromarray(np.dstack([a[..., :3], np.where(a[..., 3] >= 128, 255, 0)]).astype(np.uint8), "RGBA")
            k.save(os.path.join(OUT, name))
        else:
            small = shrink(im.convert("RGB"))
            if name == "ground_paddy.png":
                # Young rice, more green than sky-blue water (it sparkled like the sea from the train).
                r, g, b = small.split()
                small = Image.merge("RGB", (r.point(lambda v: int(v * 0.78)), g.point(lambda v: min(255, int(v * 1.08))),
                                            b.point(lambda v: int(v * 0.55))))
            if name == "track_topdown.png":
                # GPT painted the ballast a little purple: towards the grey of the station pictures.
                from PIL import ImageEnhance
                small = ImageEnhance.Color(small).enhance(0.55)
            small.save(os.path.join(OUT, name))
        print(name)
    for sheet_name, kind in SHEETS.items():
        sheet = os.path.join(RAW, sheet_name)
        if not os.path.exists(sheet):
            continue
        k = keyed(Image.open(sheet))
        small = k.resize((k.width // PX, k.height // PX), Image.BOX)
        a = np.asarray(small)
        small = Image.fromarray(np.dstack([a[..., :3], np.where(a[..., 3] >= 128, 255, 0)]).astype(np.uint8), "RGBA")
        w, h = small.size
        n = 0
        for row in range(2):
            for col in range(3):
                part = small.crop((col * w // 3, row * h // 2, (col + 1) * w // 3, (row + 1) * h // 2))
                box = part.getbbox()
                if box:
                    part.crop(box).save(os.path.join(OUT, f"{kind}_{n}.png"))
                    n += 1
        print(kind, n)


if __name__ == "__main__":
    main()
