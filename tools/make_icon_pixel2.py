"""Pixel-art app icon drafts, round 2: the name つぎは together with the
app's own train (its real sprites), in looks a Japanese rail fan knows - a
station name board, cherry blossoms, Mt Fuji at dusk, a night train, a
little train running along its line, a red station stamp.

  python tools/make_icon_pixel2.py  ->  docs/art/gen/icon/jp_<1..6>.png (1024x1024)
"""
import math
import os

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ART = os.path.join(ROOT, 'assets', 'art')
OUT = os.path.join(ROOT, 'docs', 'art', 'gen', 'icon')
ROUND = os.path.join(OUT, 'fonts', 'MPLUSRounded1c-Black.ttf')
NAME = 'つぎは'

INK = (26, 32, 58)
GREEN = (58, 178, 84)
GREEN_D = (30, 132, 66)
WHITE = (255, 255, 255)
AMBER = (255, 180, 60)
YAMANOTE = (128, 194, 65)


def text(height, spacing=-1):
    """The name in a heavy rounded face, snapped to the pixel grid ('L' mask)."""
    k = 8
    f = ImageFont.truetype(ROUND, height * k)
    big = Image.new('L', (200 * k, height * k * 2), 0)
    d = ImageDraw.Draw(big)
    x = 8
    for ch in NAME:
        d.text((x, 0), ch, font=f, fill=255)
        x += f.getlength(ch) + spacing * k
    big = big.crop(big.getbbox())
    small = big.resize((max(1, big.width // k), max(1, big.height // k)), Image.BOX)
    return small.point(lambda v: 255 if v >= 118 else 0)


def grown(mask, n=1):
    """[mask] with an [n]-pixel outline around it."""
    out = Image.new('L', (mask.width + 2 * n, mask.height + 2 * n), 0)
    for dy in range(-n, n + 1):
        for dx in range(-n, n + 1):
            if abs(dx) + abs(dy) <= n + (n > 1):
                out.paste(255, (n + dx, n + dy), mask)
    return out


def lettering(im, t, x, y, fill, edge=None, shadow=None, n=1):
    if shadow:
        im.paste(shadow, (x + 1, y + 2), t)
    if edge:
        im.paste(edge, (x - n, y - n), grown(t, n))
    im.paste(fill, (x, y), t)


def bands(size, colours, heights):
    im = Image.new('RGB', (size, size), colours[-1])
    px = im.load()
    y = 0
    for i, (c, h) in enumerate(zip(colours, heights)):
        for yy in range(y, min(size, y + h)):
            for x in range(size):
                px[x, yy] = c
        if i + 1 < len(colours) and 0 < y + h <= size:
            for x in range(size):
                if (x + y + h) % 2 == 0:
                    px[x, y + h - 1] = colours[i + 1]
        y += h
    return im


def front(part='day', colour=YAMANOTE):
    """The app's train, head-on (75x96), its stripe in the line colour."""
    base = Image.open(os.path.join(ART, f'train_front_base_{part}.webp')).convert('RGBA')
    stripe = Image.open(os.path.join(ART, 'train_front_stripe.webp')).convert('RGBA')
    px = stripe.load()
    for y in range(stripe.height):
        for x in range(stripe.width):
            r, g, b, a = px[x, y]
            if a:
                px[x, y] = (r * colour[0] // 255, g * colour[1] // 255, b * colour[2] // 255, a)
    base.alpha_composite(stripe)
    return base


def side(colour=YAMANOTE):
    base = Image.open(os.path.join(ART, 'train_side_base.webp')).convert('RGBA')
    stripe = Image.open(os.path.join(ART, 'train_side_stripe.webp')).convert('RGBA')
    px = stripe.load()
    for y in range(stripe.height):
        for x in range(stripe.width):
            r, g, b, a = px[x, y]
            if a:
                px[x, y] = (r * colour[0] // 255, g * colour[1] // 255, b * colour[2] // 255, a)
    base.alpha_composite(stripe)
    return base


def cloud(d, x, y, w, colour=WHITE):
    d.rectangle((x, y, x + w, y + 3), fill=colour)
    d.rectangle((x + 2, y - 2, x + w - 4, y), fill=colour)
    if w >= 14:
        d.rectangle((x + 5, y - 4, x + w - 8, y - 2), fill=colour)


def fuji(d, cx, base, w, body, snow):
    h = w // 3
    for i in range(h):
        half = w // 2 - i * (w // 2 - 5) // h
        d.rectangle((cx - half, base - i, cx + half, base - i), fill=body)
    for i in range(h * 2 // 3, h):
        half = w // 2 - i * (w // 2 - 5) // h
        d.rectangle((cx - half, base - i, cx + half, base - i), fill=snow)
    for k in (-3, 0, 3):  # the snow line's teeth
        d.rectangle((cx + k * 2 - 1, base - h * 2 // 3 + 1, cx + k * 2, base - h * 2 // 3 + 2), fill=snow)


def petals(d, size, colour, n=26, seed=3):
    for i in range(n):
        x = (i * 37 + seed * 11) % size
        y = (i * 53 + i * i * 7 + seed * 5) % size
        d.rectangle((x, y, x + 1, y), fill=colour)
        if i % 3 == 0:
            d.point((x, y + 1), fill=colour)


def draft_1():
    """A station name board with the name; the whole train face under it."""
    S = 128
    im = bands(S, [(104, 188, 255), (140, 208, 255), (184, 228, 255)], [40, 44, 44])
    d = ImageDraw.Draw(im)
    cloud(d, 3, 58, 18)
    cloud(d, 106, 70, 18)
    # Board: hangers, white face, the line-colour band with its arrow.
    for x in (30, 95):
        d.rectangle((x, 0, x + 2, 5), fill=(90, 100, 124))
    d.rectangle((7, 4, 120, 40), fill=INK)
    d.rectangle((8, 5, 119, 39), fill=WHITE)
    d.rectangle((8, 32, 119, 39), fill=GREEN)
    d.rectangle((59, 32, 68, 39), fill=GREEN_D)
    d.rectangle((84, 35, 104, 36), fill=WHITE)
    d.polygon([(104, 32), (110, 35), (110, 36), (104, 39)], fill=WHITE)
    t = text(24)
    lettering(im, t, (S - t.width) // 2, 6, INK)
    tr = front('day')
    im.paste(tr, ((S - 75) // 2, 36), tr)
    return im


def draft_2():
    """Cherry blossom season: pink sky, boughs, petals, the train, the name."""
    S = 128
    im = bands(S, [(255, 186, 208), (255, 204, 220), (255, 224, 232)], [40, 44, 44])
    d = ImageDraw.Draw(im)
    for cx, cy, r in ((6, 10, 20), (122, 8, 22), (28, 0, 12), (100, -2, 11), (2, 40, 10), (126, 44, 9)):
        d.ellipse((cx - r, cy - r, cx + r, cy + r), fill=(255, 146, 182))
        d.ellipse((cx - r + 4, cy - r + 3, cx + r - 7, cy + r - 8), fill=(255, 174, 202))
    petals(d, S, (255, 126, 168), n=40)
    petals(d, S, WHITE, n=20, seed=8)
    t = text(27)
    lettering(im, t, (S - t.width) // 2, 6, WHITE, edge=(214, 72, 120), shadow=(170, 50, 96))
    tr = front('day')
    im.paste(tr, ((S - 75) // 2, 36), tr)
    return im


def draft_3():
    """Dusk: Mt Fuji behind, the evening train, the name."""
    S = 128
    im = bands(S, [(118, 90, 170), (210, 118, 150), (255, 160, 118), (255, 206, 138)], [22, 22, 26, 58])
    d = ImageDraw.Draw(im)
    fuji(d, 64, 112, 150, (104, 88, 156), (252, 238, 242))
    d.rectangle((0, 112, S, S), fill=(64, 52, 104))
    t = text(27)
    lettering(im, t, (S - t.width) // 2, 5, (255, 244, 214), edge=(70, 46, 110), shadow=(52, 34, 86))
    tr = front('evening')
    im.paste(tr, ((S - 75) // 2, 36), tr)
    return im


def draft_4():
    """The night train: lamps glowing, the name on an amber display."""
    S = 128
    im = bands(S, [(34, 44, 96), (22, 30, 72), (12, 18, 48)], [36, 46, 46])
    d = ImageDraw.Draw(im)
    for x, y in ((8, 50), (118, 56), (14, 76), (112, 84), (4, 98), (122, 104), (12, 62), (116, 70), (20, 110)):
        d.point((x, y), fill=(210, 220, 255))
    d.rectangle((6, 3, 121, 37), fill=(60, 72, 122))
    d.rectangle((7, 4, 120, 36), fill=(8, 10, 18))
    for y in range(6, 36, 2):
        for x in range(9, 120, 2):
            d.point((x, y), fill=(38, 30, 22))
    t = text(24)
    lettering(im, t, (S - t.width) // 2, 8, AMBER)
    tr = front('night')
    x0, y0 = (S - 75) // 2, 36
    im.paste(tr, (x0, y0), tr)
    glow = Image.new('RGB', (S, S), (0, 0, 0))
    gd = ImageDraw.Draw(glow)
    for lx in (x0 + 14, x0 + 58):
        gd.ellipse((lx - 8, y0 + 64 - 8, lx + 9, y0 + 64 + 9), fill=(170, 146, 90))
    im = ImageChops.add(im, glow.filter(ImageFilter.GaussianBlur(3)))
    d = ImageDraw.Draw(im)
    for lx in (x0 + 14, x0 + 58):
        d.rectangle((lx - 1, y0 + 63, lx + 2, y0 + 65), fill=(255, 244, 210))
    return im


def draft_5():
    """A little train running along its line under Mt Fuji."""
    S = 64
    im = bands(S, [(110, 190, 255), (150, 212, 255), (196, 232, 255)], [22, 16, 26])
    d = ImageDraw.Draw(im)
    cloud(d, 3, 30, 12)
    cloud(d, 49, 27, 11)
    fuji(d, 32, 46, 56, (92, 124, 200), WHITE)
    d.rectangle((0, 46, S, S), fill=(104, 190, 96))
    d.rectangle((0, 46, S, 46), fill=(70, 160, 76))
    d.rectangle((0, 56, S, 57), fill=(120, 110, 104))   # rail
    for x in range(1, S, 5):
        d.rectangle((x, 58, x + 2, 58), fill=(150, 120, 90))
    t = text(18)
    lettering(im, t, (S - t.width) // 2, 5, WHITE, edge=INK, shadow=(20, 60, 120))
    tr = side()
    im.paste(tr, ((S - tr.width) // 2, 56 - tr.height + 1), tr)
    return im


def draft_6():
    """A red station stamp: the ring, the name, the little train."""
    S = 64
    red = (214, 60, 52)
    im = Image.new('RGB', (S, S), (250, 244, 228))
    d = ImageDraw.Draw(im)
    d.ellipse((2, 2, 61, 61), fill=red)
    d.ellipse((5, 5, 58, 58), fill=(250, 244, 228))
    d.ellipse((7, 7, 56, 56), outline=red, width=1)
    t = text(15)
    lettering(im, t, (S - t.width) // 2, 14, red)
    tr = side((214, 60, 52))
    im.paste(tr, ((S - tr.width) // 2 + 0, 34), tr)
    d.rectangle((12, 54, 51, 54), fill=red)
    for x in (20, 32, 44):
        d.rectangle((x - 1, 4, x, 5), fill=(250, 244, 228))
    return im


def main():
    for n, make in enumerate((draft_1, draft_2, draft_3, draft_4, draft_5, draft_6), 1):
        im = make()
        # 96 does not divide 1024: enlarged 11x (1056), the middle 1024 kept.
        k = -(-1024 // im.width)
        big = im.resize((im.width * k, im.height * k), Image.NEAREST)
        o = (big.width - 1024) // 2
        big.crop((o, o, o + 1024, o + 1024)).save(os.path.join(OUT, f'jp_{n}.png'))
        print('jp', n, im.size)


if __name__ == '__main__':
    main()
