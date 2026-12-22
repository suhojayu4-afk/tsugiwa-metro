"""Cuts the pictures of tools/gen_window_view_gpt.py (and the far scenery of
tools/gen_side_scenery_gpt.py) for the shots looking out of the train's window
(lib/features/trip/widgets/tracking_intro.dart). One art pixel is a block of
the raw picture; the scene is 384 x 160 of them. Makes assets/art/window/:

  inside_{light}    384x160, the glass clear, without the hanging straps
  strap_{light}     a sheet of 17 x 9 cells of 48x30: the strap leaning -8..8
                    degrees (columns), its ring -4..4 degrees off it (rows)
  far_{set}_{part}  384x151, drawn mirrored beside itself
  platform_{light}  the platform; tunnel; signal; express, _stripe, _glass

  python tools/cut_window_view.py
"""
import os
from concurrent.futures import ProcessPoolExecutor

import numpy as np
from PIL import Image
from scipy import ndimage as nd

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RAW = f'{ROOT}/docs/art/gen/window_view'
SIDE = f'{ROOT}/docs/art/gen/side_train'
OUT = f'{ROOT}/assets/art/window'
INK = (38, 24, 52)


def load(path):
    return np.asarray(Image.open(path).convert('RGB'), float)


def shrink(a, k, colors, key=True):
    """[a] at one pixel per k x k block, magenta clear, in few colours."""
    h, w = a.shape[0] // k, a.shape[1] // k
    a = a[:h * k, :w * k]
    r, g, b = a[..., 0], a[..., 1], a[..., 2]
    m = ~((np.minimum(r, b) - g > 105) & (abs(r - b) < 90)) if key else np.ones(r.shape, bool)

    def blocks(x):
        return x.reshape(h, k, w, k, -1).transpose(0, 2, 1, 3, 4).reshape(h, w, k * k, -1)
    mm = blocks(m[..., None])[..., 0]
    n = mm.sum(-1)
    c = (blocks(a) * mm[..., None]).sum(2) / np.maximum(n, 1)[..., None]
    on = n > k * k * .5
    if key:  # magenta that ran into the rim
        rim = nd.binary_dilation(~on, np.ones((3, 3)))
        s = np.clip(np.minimum(c[..., 0], c[..., 2]) - c[..., 1] - 60, 0, None) * rim
        c[..., 0] -= s * .6
        c[..., 2] -= s * .8
    img = Image.fromarray(c.clip(0, 255).astype(np.uint8)).quantize(colors, dither=0).convert('RGB')
    return np.dstack([np.asarray(img), on * 255]).astype(np.uint8) * on[..., None].astype(np.uint8)


def save(a, name):
    im = Image.fromarray(np.asarray(a).clip(0, 255).astype(np.uint8), 'RGBA')
    im.save(f'{OUT}/{name}.webp', lossless=True, quality=100, method=6)
    print(name, im.size, os.path.getsize(f'{OUT}/{name}.webp') // 1024, 'KB', flush=True)


# ------------------------------------------------------- the car, the straps
STRAPS = (296, 738, 1202)  # left edges of the three 120 px wide boxes


def bare(a):
    """The car without its straps: each row carried on from both sides."""
    a = a.copy()
    t = np.linspace(0, 1, 120)[None, :, None]
    for x in STRAPS:
        left = np.median(a[:206, x - 10:x], 1)[:, None]
        right = np.median(a[:206, x + 120:x + 130], 1)[:, None]
        a[:206, x:x + 120] = left * (1 - t) + right * t
    return a


def strap_mask():
    """The middle strap, found in the evening picture; the others match it."""
    a = load(f'{RAW}/inside_evening_raw.png')
    x = STRAPS[1]
    m = nd.binary_opening(np.abs(a - bare(a))[:206, x:x + 120].sum(-1) > 70, np.ones((3, 3)))

    def biggest(m):
        lab, k = nd.label(m)
        return lab == 1 + int(np.argmax(nd.sum(m, lab, range(1, k + 1))))
    m = nd.binary_closing(np.pad(biggest(m), 6), np.ones((5, 5)))[6:-6, 6:-6]
    lab, k = nd.label(~m)
    for i in range(1, k + 1):  # small holes, not the ring's
        if (lab == i).sum() < 900:
            m = m | (lab == i)
    return biggest(nd.binary_opening(m, np.ones((7, 3))))


def straps(a, mask):
    x = STRAPS[1]
    rgba = np.dstack([a[:206, x:x + 120], mask * 255.]).astype(np.uint8)
    yy, xx = np.mgrid[:206, :120]
    leather = (yy < 98) | ((yy < 120) & (xx > 43) & (xx < 74))

    def layer(where):
        q = rgba.copy()
        q[~where] = 0
        return Image.fromarray(np.pad(q, ((60, 34), (60, 60), (0, 0))))
    band, ring = layer(leather), layer(~leather)
    sheet = np.zeros((9 * 30, 17 * 48, 4))
    for i in range(17):
        for j in range(9):
            # The ring turns in its loop, then all of it about the rail. Drawn
            # 10.6 degrees off plumb (the ring 9 more).
            o = ring.rotate(j - 4 + 9, Image.BICUBIC, center=(119, 170))
            o.alpha_composite(band)
            q = np.asarray(o.rotate(i - 8 + 10.6, Image.BICUBIC, center=(126, 54)), float)
            q = q.reshape(75, 4, 60, 4, 4).transpose(0, 2, 1, 3, 4).reshape(75, 60, 16, 4)
            al = q[..., 3:] / 255
            on = al.mean((2, 3)) > .45
            c = (q[..., :3] * al).sum(2) / np.maximum(al.sum(2), 1e-6)
            edge = nd.binary_dilation(on) & ~on
            c[edge] = INK
            cell = np.dstack([c, (on | edge) * 255.]) * (on | edge)[..., None]
            sheet[j * 30:j * 30 + 30, i * 48:i * 48 + 48] = cell[39:69, 8:56]
    on = sheet[..., 3] > 0
    q = Image.fromarray(sheet[..., :3].astype(np.uint8)).quantize(24, dither=0).convert('RGB')
    return np.dstack([np.asarray(q) * on[..., None], on * 255])


SETS = ('city', 'seaside', 'country', 'mountain', 'oldtown', 'river', 'suburb', 'snow', 'harbor', 'flower')


def far(which):
    s, part = which
    raw = f'{SIDE}/{"" if s == "city" else s + "_"}far_{part}_raw.png'
    save(shrink(load(raw)[420:], 4, 64, False), f'far_{s}_{part}')


def main():
    os.makedirs(OUT, exist_ok=True)
    mask = strap_mask()
    for light in ('day', 'evening', 'night'):
        a = load(f'{RAW}/inside_{light}_raw.png')
        save(shrink(bare(a)[96:736], 4, 96), f'inside_{light}')
        save(straps(a, mask), f'strap_{light}')
    for part in ('day', 'evening', 'night'):
        a = load(f'{RAW}/platform_{part}_raw.png')[180:785]
        a = np.concatenate([a, a[:, :345][:, ::-1]], 1)  # on to the next pillar
        q = shrink(a[:, :1880], 5, 96)
        save(q, f'platform_{part}')
    a = load(f'{RAW}/platform_ug_raw.png')[274:834]
    save(shrink(np.concatenate([a, a[:, 966:1160][:, ::-1]], 1), 5, 96, False), 'platform_ug')
    save(shrink(load(f'{SIDE}/tunnel_raw.png')[110:720, 60:1086], 5, 64, False), 'tunnel')

    with ProcessPoolExecutor(6) as pool:
        list(pool.map(far, [(s, p) for s in SETS for p in ('day', 'evening', 'night')]))

    save(shrink(load(f'{RAW}/signal_raw.png')[18:, 648:888], 6, 48), 'signal')

    # The express comes towards us from the right: nose to the left.
    a = load(f'{RAW}/express_lead_raw.png')[300:716][:, ::-1]
    r, g, b = a[..., 0], a[..., 1], a[..., 2]
    green = (g > 150) & (g - np.maximum(r, b) > 70)
    band = nd.binary_dilation(green, np.ones((3, 3))) & (g > np.maximum(r, b) + 12)
    a[band] = (214, 208, 200)
    q = shrink(a, 4, 96)
    on = green[:416, :1536].reshape(104, 4, 384, 4).mean((1, 3)) > .5
    save(q, 'express')
    save(np.dstack([np.full(on.shape + (3,), 255), on * 255]) * on[..., None], 'express_stripe')
    glass = q.copy()
    rows = np.zeros(q.shape[:2], bool)
    rows[16:54, 123:] = True  # the lit windows
    lit = rows & (q[..., 0].astype(int) - q[..., 2] > 25)
    glass[~lit] = 0
    save(glass, 'express_glass')


if __name__ == '__main__':
    main()
