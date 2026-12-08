"""The app icon (Android and iPhone) from the chosen draft: a little train on
an elevated track in the evening city, with the name つぎは.

  python -X utf8 tools/make_app_icon.py

Source: docs/art/gen/icon/v6_B_128.png (128x128 pixel art, no lettering).
The lettering is drawn here, on the pixel grid.
  iPhone : ios/Runner/Assets.xcassets/AppIcon.appiconset/*.png (square, no alpha)
  Android: mipmap-*/ic_launcher.png (square, old phones) and the adaptive
           icon's ic_launcher_foreground.png. The launcher cuts an adaptive
           icon to the middle 2/3 (a circle on many phones), so there the
           name is smaller and sits inside that circle.
"""
import json
import os

from PIL import Image, ImageFont, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ICON = os.path.join(ROOT, 'docs', 'art', 'gen', 'icon')
FONT = os.path.join(ICON, 'fonts', 'MPLUSRounded1c-Black.ttf')
RES = os.path.join(ROOT, 'android', 'app', 'src', 'main', 'res')
IOS = os.path.join(ROOT, 'ios', 'Runner', 'Assets.xcassets', 'AppIcon.appiconset')
NAME = 'つぎは'
INK = (38, 28, 64)
CREAM = (255, 250, 236)
WARM = (255, 196, 120)


def text(height, spacing=2):
    """The name in a heavy rounded face, snapped to the pixel grid ('L' mask)."""
    k = 8
    f = ImageFont.truetype(FONT, height * k)
    big = Image.new('L', (400 * k, height * k * 2), 0)
    d = ImageDraw.Draw(big)
    x = 8
    for ch in NAME:
        d.text((x, 0), ch, font=f, fill=255)
        x += f.getlength(ch) + spacing * k
    big = big.crop(big.getbbox())
    small = big.resize((big.width // k, big.height // k), Image.BOX)
    return small.point(lambda v: 255 if v >= 118 else 0)


def titled(src, height, top, spacing=2, edge=2):
    im = src.copy()
    t = text(height, spacing)
    x = (im.width - t.width) // 2
    for dx in range(-edge, edge + 1):
        for dy in range(-edge, edge + 2):
            if abs(dx) + abs(dy) <= edge + 1:
                im.paste(INK, (x + dx, top + dy), t)
    im.paste(WARM, (x, top + 1), t)
    im.paste(CREAM, (x, top), t)
    return im


def scaled(im, size):
    """Pixel art to [size]: sharp pixels first, then a smooth reduction."""
    return im.resize((1024, 1024), Image.NEAREST).resize((size, size), Image.LANCZOS)


src = Image.open(os.path.join(ICON, 'v6_B_128.png')).convert('RGB')
square = titled(src, 30, 8)
adaptive = titled(src, 16, 32, spacing=1, edge=1)

# iPhone
with open(os.path.join(IOS, 'Contents.json'), encoding='utf-8') as f:
    for e in json.load(f)['images']:
        px = round(float(e['size'].split('x')[0]) * int(e['scale'][0]))
        scaled(square, px).save(os.path.join(IOS, e['filename']))

# Android
for dpi, k in (('mdpi', 1), ('hdpi', 1.5), ('xhdpi', 2), ('xxhdpi', 3), ('xxxhdpi', 4)):
    d = os.path.join(RES, f'mipmap-{dpi}')
    scaled(square, round(48 * k)).save(os.path.join(d, 'ic_launcher.png'))
    scaled(adaptive, round(108 * k)).save(os.path.join(d, 'ic_launcher_foreground.png'))

# Play Store listing icon (512) and a preview of the adaptive cut.
scaled(square, 512).save(os.path.join(ICON, 'store_icon_512.png'))
prev = scaled(adaptive, 432).crop((72, 72, 360, 360))
mask = Image.new('L', (288, 288), 0)
ImageDraw.Draw(mask).ellipse((0, 0, 287, 287), fill=255)
out = Image.new('RGB', (288, 288), (44, 46, 54))
out.paste(prev, (0, 0), mask)
out.save(os.path.join(ICON, 'adaptive_preview.png'))
print('ok')
