"""Flat, designed app icon drafts with the name つぎは (drawn here, not
generated: lettering in open-licence fonts under docs/art/gen/icon/fonts).

  python tools/make_icon_drafts.py  ->  docs/art/gen/icon/flat_<A..F>.png (1024x1024)
"""
import math
import os

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, 'docs', 'art', 'gen', 'icon')
FONTS = os.path.join(OUT, 'fonts')
S = 2048  # drawn at twice the size, then smoothed down
NAME = 'つぎは'

NAVY = (16, 24, 56)
INK = (22, 28, 48)
GREEN = (38, 176, 86)
DEEP = (16, 122, 66)
CREAM = (250, 244, 230)
AMBER = (255, 176, 56)
WHITE = (255, 255, 255)


def font(name, size):
    return ImageFont.truetype(os.path.join(FONTS, name), size)


ROUND = 'MPLUSRounded1c-Black.ttf'
ZEN = 'ZenMaruGothic-Black.ttf'
DELA = 'DelaGothicOne-Regular.ttf'


def centred(d, text, f, cx, cy, fill, spacing=0):
    """[text] with its ink box centred on (cx, cy), letters [spacing] apart."""
    boxes = [d.textbbox((0, 0), ch, font=f) for ch in text]
    widths = [f.getlength(ch) for ch in text]
    total = sum(widths) + spacing * (len(text) - 1)
    top = min(b[1] for b in boxes)
    bottom = max(b[3] for b in boxes)
    x = cx - total / 2
    y = cy - (top + bottom) / 2
    for ch, w in zip(text, widths):
        d.text((x, y), ch, font=f, fill=fill)
        x += w + spacing
    return total


def new(colour):
    im = Image.new('RGB', (S, S), colour)
    return im, ImageDraw.Draw(im)


def gradient(top, bottom):
    im = Image.new('RGB', (S, S))
    px = im.load()
    for y in range(S):
        t = y / (S - 1)
        c = tuple(round(a + (b - a) * t) for a, b in zip(top, bottom))
        for x in range(S):
            px[x, y] = c
    return im, ImageDraw.Draw(im)


def glow(im, centre, radius, colour, strength=0.8):
    layer = Image.new('RGB', im.size, (0, 0, 0))
    d = ImageDraw.Draw(layer)
    cx, cy = centre
    d.ellipse((cx - radius, cy - radius, cx + radius, cy + radius), fill=tuple(round(c * strength) for c in colour))
    layer = layer.filter(ImageFilter.GaussianBlur(radius * 0.55))
    return Image.composite(im, im, Image.new('L', im.size, 255)) if False else ImageChopsAdd(im, layer)


def ImageChopsAdd(a, b):
    from PIL import ImageChops
    return ImageChops.add(a, b)


def draft_a():
    """Station number mark: a thick green ring, the name inside."""
    im, d = new(CREAM)
    c = S // 2
    d.ellipse((c - 820, c - 820, c + 820, c + 820), fill=GREEN)
    d.ellipse((c - 610, c - 610, c + 610, c + 610), fill=WHITE)
    centred(d, NAME, font(ROUND, 370), c, c - 40, INK, spacing=-6)
    # A short route line under the name: this stop, the next one.
    y = c + 300
    d.rounded_rectangle((c - 250, y - 22, c + 250, y + 22), radius=22, fill=GREEN)
    d.ellipse((c - 290, y - 58, c - 174, y + 58), fill=WHITE, outline=GREEN, width=28)
    d.ellipse((c + 174, y - 58, c + 290, y + 58), fill=AMBER)
    return im


def draft_b():
    """The name as the hero on deep green, a route line running through."""
    im, d = gradient((34, 170, 88), (12, 112, 70))
    c = S // 2
    centred(d, NAME, font(ROUND, 560), c, c - 150, WHITE, spacing=-10)
    y = c + 420
    d.rounded_rectangle((300, y - 30, S - 300, y + 30), radius=30, fill=WHITE)
    for x in (300, c):
        d.ellipse((x - 76, y - 76, x + 76, y + 76), fill=WHITE)
        d.ellipse((x - 40, y - 40, x + 40, y + 40), fill=DEEP)
    x = S - 300
    im = glow(im, (x, y), 230, AMBER, 0.55)
    d = ImageDraw.Draw(im)
    d.ellipse((x - 104, y - 104, x + 104, y + 104), fill=AMBER)
    d.ellipse((x - 54, y - 54, x + 54, y + 54), fill=WHITE)
    return im


def draft_c():
    """A train's destination display at night: the name in amber dots."""
    im, d = gradient((20, 28, 66), (8, 12, 34))
    # The panel.
    d.rounded_rectangle((170, 520, S - 170, 1210), radius=90, fill=(4, 6, 14))
    d.rounded_rectangle((170, 520, S - 170, 1210), radius=90, outline=(54, 66, 110), width=14)
    mask = Image.new('L', (S, S), 0)
    centred(ImageDraw.Draw(mask), NAME, font(ZEN, 470), S // 2, 865, 255, spacing=6)
    px = mask.load()
    lit = Image.new('RGB', (S, S), (0, 0, 0))
    ld = ImageDraw.Draw(lit)
    step, r = 34, 13
    for y in range(560, 1180, step):
        for x in range(210, S - 200, step):
            on = px[x, y] > 128
            if on:
                ld.ellipse((x - r, y - r, x + r, y + r), fill=AMBER)
            else:
                d.ellipse((x - r + 4, y - r + 4, x + r - 4, y + r - 4), fill=(26, 22, 20))
    halo = lit.filter(ImageFilter.GaussianBlur(26))
    im = ImageChopsAdd(im, halo.point(lambda v: v * 0.55))
    im = ImageChopsAdd(im, lit)
    d = ImageDraw.Draw(im)
    # Two headlights and the line colour below, like a train's face in the dark.
    d.rounded_rectangle((170, 1370, S - 170, 1450), radius=40, fill=GREEN)
    for x in (470, S - 470):
        im = glow(im, (x, 1640), 250, (255, 236, 190), 0.5)
    d = ImageDraw.Draw(im)
    for x in (470, S - 470):
        d.ellipse((x - 92, 1640 - 92, x + 92, 1640 + 92), fill=(255, 244, 214))
    return im


def train_face(d, cx, top, w, h, stripe=GREEN):
    """A flat train front: body, windscreen, line-colour stripe, two lamps."""
    x0, x1 = cx - w // 2, cx + w // 2
    d.rounded_rectangle((x0, top, x1, top + h), radius=int(w * 0.16), fill=(232, 236, 242))
    d.rounded_rectangle((x0 + int(w * 0.09), top + int(h * 0.10), x1 - int(w * 0.09), top + int(h * 0.50)),
                        radius=int(w * 0.07), fill=(30, 40, 70))
    d.rectangle((x0, top + int(h * 0.58), x1, top + int(h * 0.70)), fill=stripe)
    for x in (x0 + int(w * 0.22), x1 - int(w * 0.22)):
        r = int(w * 0.065)
        d.ellipse((x - r, top + int(h * 0.83) - r, x + r, top + int(h * 0.83) + r), fill=(255, 222, 130))
    d.rounded_rectangle((x0 + int(w * 0.08), top + h - int(h * 0.04), x1 - int(w * 0.08), top + h + int(h * 0.05)),
                        radius=20, fill=(60, 66, 84))


def draft_d():
    """A flat train coming at you under its own name board."""
    im, d = gradient((120, 200, 255), (196, 232, 255))
    c = S // 2
    # Name board.
    d.rounded_rectangle((250, 200, S - 250, 680), radius=70, fill=WHITE)
    d.rounded_rectangle((250, 560, S - 250, 680), radius=0, fill=GREEN)
    d.rounded_rectangle((250, 200, S - 250, 680), radius=70, outline=INK, width=22)
    centred(d, NAME, font(ROUND, 300), c, 385, INK, spacing=-4)
    # Arrow on the band.
    d.polygon([(S - 520, 590), (S - 400, 620), (S - 520, 650)], fill=WHITE)
    d.rectangle((S - 760, 608, S - 520, 632), fill=WHITE)
    train_face(d, c, 850, 900, 980)
    return im


def draft_e():
    """Sunset: the name large, a small train on the horizon line."""
    im, d = gradient((255, 150, 110), (255, 214, 140))
    c = S // 2
    im = glow(im, (c, 1330), 520, (255, 240, 200), 0.5)
    d = ImageDraw.Draw(im)
    d.ellipse((c - 330, 1000, c + 330, 1660), fill=(255, 244, 214))
    d.rectangle((0, 1330, S, S), fill=(52, 34, 78))
    d.rectangle((0, 1330, S, 1352), fill=(255, 196, 120))
    train_face(d, c, 1060, 420, 460)
    centred(d, NAME, font(ROUND, 520), c, 520, (52, 34, 78), spacing=-10)
    # Rails running to the viewer.
    for k in (-1, 1):
        d.polygon([(c + k * 90, 1560), (c + k * 120, 1560), (c + k * 560, S), (c + k * 470, S)], fill=(120, 96, 150))
    return im


def draft_f():
    """Bold lettering only, stacked on a round sign, strong contrast."""
    im, d = new(GREEN)
    c = S // 2
    d.rounded_rectangle((170, 170, S - 170, S - 170), radius=240, fill=WHITE)
    centred(d, NAME, font(DELA, 470), c, c - 190, INK, spacing=-18)
    y = c + 330
    d.rounded_rectangle((330, y - 96, S - 330, y + 96), radius=96, fill=GREEN)
    d.polygon([(S - 620, y - 58), (S - 470, y), (S - 620, y + 58)], fill=WHITE)
    d.rounded_rectangle((470, y - 20, S - 610, y + 20), radius=20, fill=WHITE)
    return im


def main():
    for name, make in (('A', draft_a), ('B', draft_b), ('C', draft_c), ('D', draft_d), ('E', draft_e), ('F', draft_f)):
        make().resize((1024, 1024), Image.LANCZOS).save(os.path.join(OUT, f'flat_{name}.png'))
        print('flat', name)


if __name__ == '__main__':
    main()
