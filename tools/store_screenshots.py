"""Build the App Store screenshots from the app screens drawn by
test/tools/render_store_shots.dart (the real app, in each language).

Usage:
  flutter test test/tools/render_store_shots.dart --dart-define=SHOT_LANG=ko
  python tools/store_screenshots.py ko          (ja, or both when left out)
Writes docs/store/screenshots/<lang>/NN.png (6.9", 1320x2868) and
docs/store/screenshots_1206x2622/<lang>/NN.png (the size on App Store Connect).
"""
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "docs" / "store" / "screenshots"
W, H = 1320, 2868
BG = (24, 74, 45)        # deep green, app accent family
FG = (255, 255, 255)
SUB = (196, 232, 205)
FONTS = {
    "ja": ("C:/Windows/Fonts/YuGothB.ttc", "C:/Windows/Fonts/YuGothM.ttc"),
    "ko": ("C:/Windows/Fonts/malgunbd.ttf", "C:/Windows/Fonts/malgun.ttf"),
}

# (app screen, width on the picture, bottom crop ratio, {lang: (headline, sub)})
# The ride is cut above the speed buttons, which only debug builds have.
SHOTS = [
    ("trip", 1216, 0.145, {
        "ja": ("降りる駅を、\nもう乗り過ごさない", "GPSと時刻表で、手前でお知らせ"),
        "ko": ("일본에서 내릴 역,\n이제 놓치지 마세요", "GPS와 시간표로 직전에 알려 드려요")}),
    ("home", 1040, 0, {
        "ja": ("つぎの電車まで\nあと何分？", "終電・始発アラームもワンタップ"),
        "ko": ("다음 전철까지\n몇 분 남았을까?", "막차·첫차 알람도 한 번에")}),
    ("map", 1040, 0, {
        "ja": ("電車の現在地を\n路線図で", "乗り換え駅もひと目でわかる"),
        "ko": ("전철 위치를\n노선도로 한눈에", "환승역도 바로 보여요")}),
    ("sights", 1040, 0, {
        "ja": ("駅まわりの\nおでかけスポット", "6都市の路線図を収録"),
        "ko": ("역 주변 명소까지\n한 지도에", "6개 도시 노선도 수록")}),
    ("stamps", 1040, 0, {
        "ja": ("降りた駅に\nスタンプ", "路線を制覇して限定アイテム"),
        "ko": ("내린 역마다\n스탬프", "노선을 다 모으면 한정 아이템")}),
    ("share", 1040, 0, {
        "ja": ("わたしの駅を\nシェア", "東京・大阪・福岡・札幌・仙台・鳥取"),
        "ko": ("나만의 역을\n공유", "도쿄·오사카·후쿠오카·삿포로·센다이·돗토리")}),
]


def rounded(img: Image.Image, r: int) -> Image.Image:
    mask = Image.new("L", img.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, *img.size), r, fill=255)
    out = Image.new("RGBA", img.size)
    out.paste(img, (0, 0), mask)
    return out


def build(lang: str, idx: int, src: str, sw: int, bottom: float, text) -> Path:
    bold, regular = FONTS[lang]
    cap = Image.open(ROOT / "docs" / "store" / "app_screens" / lang / f"{src}.png").convert("RGB")
    w, h = cap.size
    cap = cap.crop((0, 0, w, int(h * (1 - bottom))))
    cap = cap.resize((sw, round(cap.height * sw / cap.width)), Image.LANCZOS)
    canvas = Image.new("RGB", (W, H), BG)
    d = ImageDraw.Draw(canvas)
    head, sub = text
    hf = ImageFont.truetype(bold, 112)
    sf = ImageFont.truetype(regular, 56)
    y = 170
    for line in head.split("\n"):
        tw = d.textlength(line, font=hf)
        d.text(((W - tw) / 2, y), line, font=hf, fill=FG)
        y += 140
    tw = d.textlength(sub, font=sf)
    d.text(((W - tw) / 2, y + 24), sub, font=sf, fill=SUB)
    top_y = y + 150
    avail = H - top_y
    if cap.height > avail:
        cap = cap.crop((0, 0, cap.width, avail + 60))  # runs off the bottom edge
    shot = rounded(cap, 56)
    x = (W - sw) // 2
    shadow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle((x, top_y + 18, x + sw, top_y + 18 + cap.height), 56, fill=(0, 0, 0, 110))
    canvas = Image.alpha_composite(canvas.convert("RGBA"), shadow.filter(ImageFilter.GaussianBlur(24)))
    canvas.alpha_composite(shot, (x, top_y))
    path = OUT / lang / f"{idx:02d}.png"
    path.parent.mkdir(parents=True, exist_ok=True)
    picture = canvas.convert("RGB")
    picture.save(path, optimize=True)
    small = ROOT / "docs" / "store" / "screenshots_1206x2622" / lang / path.name
    small.parent.mkdir(parents=True, exist_ok=True)
    picture.resize((1206, 2622), Image.LANCZOS).save(small, optimize=True)
    return path


def main() -> None:
    for lang in sys.argv[1:] or FONTS:
        for i, (src, sw, bottom, texts) in enumerate(SHOTS, 1):
            print(build(lang, i, src, sw, bottom, texts[lang]).relative_to(ROOT))


if __name__ == "__main__":
    main()
