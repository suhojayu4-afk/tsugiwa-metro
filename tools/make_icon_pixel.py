"""Pixel-art app icon drafts with the name つぎは: clean, few colours, one
idea each, drawn here on a 64x64 grid and enlarged without smoothing.

  python tools/make_icon_pixel.py  ->  docs/art/gen/icon/pixel_<1..6>.png (1024x1024)
"""
import os

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, 'docs', 'art', 'gen', 'icon')
DOT = os.path.join(ROOT, 'assets', 'fonts', 'DotGothic16-Regular.ttf')
ROUND = os.path.join(OUT, 'fonts', 'MPLUSRounded1c-Black.ttf')
G = 64
NAME = 'つぎは'

NAVY = (18, 26, 58)
INK = (24, 30, 52)
GREEN = (40, 178, 88)
GREEN_D = (22, 132, 70)
GREEN_L = (92, 208, 124)
AMBER = (255, 178, 56)
AMBER_L = (255, 226, 150)
WHITE = (255, 255, 255)
CREAM = (250, 244, 228)


def dot_text(bold=True):
    """The name in the app's own bitmap font (16 px), made bold."""
    f = ImageFont.truetype(DOT, 16)
    im = Image.new('L', (60, 24), 0)
    d = ImageDraw.Draw(im)
    d.fontmode = '1'
    d.text((2, 2), NAME, font=f, fill=255)
    if bold:
        im = ImageChops.lighter(im, ImageChops.offset(im, 1, 0))
    return im.crop(im.getbbox())


def chunky_text(height=19, spacing=-1):
    """The name in a heavy rounded face, snapped to the pixel grid."""
    k = 8
    f = ImageFont.truetype(ROUND, height * k)
    big = Image.new('L', (G * k * 2, height * k * 2), 0)
    d = ImageDraw.Draw(big)
    x = 8
    for ch in NAME:
        d.text((x, 0), ch, font=f, fill=255)
        x += f.getlength(ch) + spacing * k
    big = big.crop(big.getbbox())
    small = big.resize((max(1, big.width // k), max(1, big.height // k)), Image.BOX)
    return small.point(lambda v: 255 if v >= 118 else 0)


def put(im, mask, x, y, colour):
    im.paste(colour, (x, y), mask)


def centre_x(mask):
    return (G - mask.width) // 2


def bands(colours, heights):
    """Flat horizontal colour bands with a one-row dither between them."""
    im = Image.new('RGB', (G, G), colours[0])
    px = im.load()
    y = 0
    for i, (c, h) in enumerate(zip(colours, heights)):
        for yy in range(y, min(G, y + h)):
            for x in range(G):
                px[x, yy] = c
        if i + 1 < len(colours) and y + h < G:
            for x in range(G):
                if (x + y + h) % 2 == 0:
                    px[x, y + h - 1] = colours[i + 1]
        y += h
    return im


def route(d, y, x0, x1, line, stop, glow=AMBER, glow_l=AMBER_L, mid=True):
    """A route line: plain stops, and the next one lit."""
    d.rectangle((x0, y, x1, y + 1), fill=line)
    stops = [x0] + ([(x0 + x1) // 2] if mid else [])
    for x in stops:
        d.rectangle((x - 2, y - 2, x + 3, y + 3), fill=line)
        d.rectangle((x - 1, y - 1, x + 2, y + 2), fill=stop)
    x = x1
    d.rectangle((x - 4, y - 3, x + 5, y + 4), fill=glow)
    d.rectangle((x - 3, y - 4, x + 4, y + 5), fill=glow)
    d.rectangle((x - 2, y - 2, x + 3, y + 3), fill=glow_l)
    d.rectangle((x - 1, y - 1, x + 2, y + 2), fill=WHITE)


def train(d, cx, top, stripe=GREEN, night=False):
    """A small pixel train face, 26 wide and 30 tall."""
    body = (196, 204, 220) if night else (232, 236, 244)
    shade = (150, 160, 184) if night else (188, 196, 212)
    x0 = cx - 13
    d.rectangle((x0 + 2, top, x0 + 23, top + 1), fill=shade)          # roof
    d.rectangle((x0 + 1, top + 1, x0 + 24, top + 27), fill=body)
    d.rectangle((x0, top + 3, x0 + 25, top + 25), fill=body)
    d.rectangle((x0 + 3, top + 4, x0 + 22, top + 14), fill=(28, 38, 70))  # windscreen
    d.rectangle((x0 + 4, top + 5, x0 + 10, top + 7), fill=(70, 96, 150))  # reflection
    d.rectangle((x0, top + 17, x0 + 25, top + 19), fill=stripe)
    for x in (x0 + 4, x0 + 19):
        d.rectangle((x, top + 22, x + 2, top + 23), fill=(255, 230, 140))
    d.rectangle((x0 + 2, top + 27, x0 + 23, top + 29), fill=(64, 70, 92))  # skirt
    d.rectangle((x0 + 11, top + 26, x0 + 14, top + 28), fill=(40, 44, 60))  # coupler


def draft_1():
    """Green, the name in white, the next stop lit."""
    im = bands([GREEN_L, GREEN, GREEN_D], [10, 34, 20])
    d = ImageDraw.Draw(im)
    t = chunky_text(20)
    put(im, t, centre_x(t) + 1, 15, GREEN_D)
    put(im, t, centre_x(t), 14, WHITE)
    route(d, 47, 10, 53, WHITE, GREEN_D)
    return im


def draft_2():
    """The same idea in the app's own bitmap letters, at night."""
    im = bands([(30, 40, 86), NAVY, (10, 16, 40)], [14, 30, 20])
    d = ImageDraw.Draw(im)
    for x, y in ((6, 6), (51, 9), (40, 4), (14, 12), (58, 20), (4, 24), (26, 7)):
        d.point((x, y), fill=(200, 210, 255))
    t = chunky_text(20)
    put(im, t, centre_x(t) + 1, 17, (6, 10, 28))
    put(im, t, centre_x(t), 16, WHITE)
    route(d, 48, 10, 53, GREEN, NAVY)
    return im


def draft_3():
    """A train's destination display: the name in amber dots, lamps below."""
    im = bands([(26, 34, 76), NAVY, (8, 12, 32)], [8, 36, 20])
    d = ImageDraw.Draw(im)
    d.rectangle((5, 10, 58, 34), fill=(6, 8, 16))
    d.rectangle((5, 10, 58, 10), fill=(60, 72, 120))
    d.rectangle((5, 34, 58, 34), fill=(60, 72, 120))
    d.rectangle((5, 10, 5, 34), fill=(60, 72, 120))
    d.rectangle((58, 10, 58, 34), fill=(60, 72, 120))
    for y in range(12, 34, 2):           # unlit dots
        for x in range(7, 58, 2):
            d.point((x, y), fill=(34, 28, 22))
    t = dot_text()
    put(im, t, centre_x(t), 14 + (18 - t.height) // 2, AMBER)
    d.rectangle((5, 40, 58, 42), fill=GREEN)
    for x in (15, 46):
        d.rectangle((x - 3, 48, x + 4, 55), fill=(120, 104, 70))
        d.rectangle((x - 2, 49, x + 3, 54), fill=AMBER_L)
        d.rectangle((x - 1, 50, x + 2, 53), fill=WHITE)
    return im


def draft_4():
    """Sky, a station board with the name, the train below."""
    im = bands([(96, 184, 255), (134, 206, 255), (178, 226, 255)], [20, 22, 22])
    d = ImageDraw.Draw(im)
    for x, y, w in ((6, 6, 9), (46, 12, 11)):   # clouds
        d.rectangle((x, y, x + w, y + 2), fill=WHITE)
        d.rectangle((x + 2, y - 2, x + w - 3, y), fill=WHITE)
    d.rectangle((4, 5, 59, 27), fill=INK)
    d.rectangle((5, 6, 58, 26), fill=WHITE)
    d.rectangle((5, 22, 58, 26), fill=GREEN)
    d.rectangle((44, 24, 52, 24), fill=WHITE)
    d.polygon([(52, 22), (55, 24), (52, 26)], fill=WHITE)
    t = dot_text()
    put(im, t, centre_x(t), 6 + (16 - t.height) // 2, INK)
    train(d, 32, 33)
    d.rectangle((0, 62, 63, 63), fill=(120, 132, 160))
    return im


def draft_5():
    """Sunset: the name large, the train coming over the horizon."""
    im = bands([(255, 128, 110), (255, 160, 112), (255, 196, 124), (255, 222, 150)], [10, 12, 12, 12])
    d = ImageDraw.Draw(im)
    d.ellipse((20, 26, 43, 49), fill=(255, 240, 200))
    d.rectangle((0, 46, 63, 63), fill=(58, 38, 86))
    d.rectangle((0, 46, 63, 46), fill=(255, 200, 130))
    for k in (-1, 1):
        d.line([(32 + k * 6, 60), (32 + k * 20, 63)], fill=(130, 104, 160))
    t = chunky_text(20)
    put(im, t, centre_x(t) + 1, 7, (255, 226, 170))
    put(im, t, centre_x(t), 6, (58, 38, 86))
    train(d, 32, 30)
    return im


def draft_6():
    """Cream, a green roundel, the name and a small train."""
    im = Image.new('RGB', (G, G), CREAM)
    d = ImageDraw.Draw(im)
    d.ellipse((3, 3, 60, 60), fill=GREEN)
    d.ellipse((4, 4, 59, 59), fill=GREEN)
    d.ellipse((10, 10, 53, 53), fill=WHITE)
    t = dot_text()
    put(im, t, centre_x(t), 19, INK)
    route(d, 41, 21, 42, GREEN, WHITE, mid=False)
    return im


def main():
    for n, make in enumerate((draft_1, draft_2, draft_3, draft_4, draft_5, draft_6), 1):
        make().resize((1024, 1024), Image.NEAREST).save(os.path.join(OUT, f'pixel_{n}.png'))
        print('pixel', n)


if __name__ == '__main__':
    main()
