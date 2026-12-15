"""App Store review screenshots + listing text for the in-app purchases.

Each picture: the item's art large on top, and the real buy sheet from the
app (docs/captures/iap_review/<id>.png, made by
`flutter test test/tools/render_iap_review.dart`) below it.

    python tools/iap_review_shots.py
    -> docs/store/iap/<productId>.png (1290x2796)
    -> docs/store/iap/listing.md (ja/ko display name + description)
"""
import json
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parent.parent
CAPS = ROOT / "docs/captures/iap_review"
OUT = ROOT / "docs/store/iap"
W, H = 1290, 2796
BG_TOP, BG_BOTTOM = (18, 58, 36), (32, 96, 58)
FONT_B = "C:/Windows/Fonts/YuGothB.ttc"
FONT_M = "C:/Windows/Fonts/YuGothM.ttc"

# Seasonal items are left out of the first review (not in the shop off-season).
SKIP = {"scene.sakura", "scene.hanabi", "scene.xmas"}

TRAIN_STRIPE = {
    "train.ryusei": (30, 91, 184),
    "train.yako": (217, 162, 27),
    "train.tenbo": (200, 50, 60),
    "train.oni": (226, 166, 30),
    "train.kidosha": (224, 123, 42),
}

# Store listing text (display name <= 30, description <= 45 characters).
TEXT = {
    "scene.tokyo": ("東京駅ホーム", "도쿄역 승강장"),
    "scene.shinjuku": ("新宿駅ホーム", "신주쿠역 승강장"),
    "scene.asakusa": ("浅草駅ホーム", "아사쿠사역 승강장"),
    "scene.ginza": ("銀座駅ホーム", "긴자역 승강장"),
    "scene.tottori_tottori": ("鳥取駅ホーム", "돗토리역 승강장"),
    "scene.tottori_yonago": ("米子駅ホーム", "요나고역 승강장"),
    "scene.tottori_sakaiminato": ("境港駅ホーム", "사카이미나토역 승강장"),
    "scene.tottori_koiyamagata": ("恋山形駅ホーム", "고이야마가타역 승강장"),
    "scene.osaka_umeda": ("大阪・梅田ホーム", "오사카 우메다 승강장"),
    "scene.osaka_castle": ("大阪城ホーム", "오사카성 승강장"),
    "scene.osaka_shinsekai": ("新世界ホーム", "신세카이 승강장"),
    "scene.fukuoka_nakasu": ("中洲ホーム", "나카스 승강장"),
    "scene.fukuoka_momochi": ("ももち浜ホーム", "모모치 해변 승강장"),
    "scene.sendai_aoba": ("仙台駅ホーム", "센다이역 승강장"),
    "scene.sendai_matsushima": ("松島ホーム", "마쓰시마 승강장"),
    "scene.sapporo_odori": ("大通公園ホーム", "오도리 공원 승강장"),
    "scene.sapporo_otaru": ("小樽運河ホーム", "오타루 운하 승강장"),
    "train.ryusei": ("特別列車 流星号", "특별 열차 류세이호"),
    "train.yako": ("特別列車 夜行号", "특별 열차 야행호"),
    "train.tenbo": ("特別列車 展望号", "특별 열차 전망호"),
    "train.oni": ("特別列車 鬼号", "특별 열차 도깨비호"),
    "train.kidosha": ("のんびり気動車", "느긋한 기동차"),
}
DESC_SCENE = ("MY駅の背景が{n}に。昼・夕方・夜の絵つきで、ずっと使えます", "MY역 배경이 {n}으로. 낮·저녁·밤 그림 포함, 계속 써요")
DESC_TRAIN = ("のりばに入ってくる列車が{n}に。一度買えばずっと使えます", "승강장에 들어오는 열차가 {n}로. 한 번 사면 계속 써요")


def font(path, size):
    return ImageFont.truetype(path, size)


def gradient():
    im = Image.new("RGB", (W, H))
    d = ImageDraw.Draw(im)
    for y in range(H):
        t = y / (H - 1)
        d.line([(0, y), (W, y)], fill=tuple(round(a + (b - a) * t) for a, b in zip(BG_TOP, BG_BOTTOM)))
    return im.convert("RGBA")


def rounded(im, r):
    mask = Image.new("L", im.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, im.width - 1, im.height - 1], r, fill=255)
    out = im.convert("RGBA")
    out.putalpha(mask)
    return out


def paste_shadow(canvas, im, xy, r=34, blur=26, alpha=110):
    sh = Image.new("RGBA", (im.width + blur * 4, im.height + blur * 4), (0, 0, 0, 0))
    ImageDraw.Draw(sh).rounded_rectangle(
        [blur * 2, blur * 2 + 12, blur * 2 + im.width, blur * 2 + im.height + 12], r, fill=(0, 0, 0, alpha)
    )
    sh = sh.filter(ImageFilter.GaussianBlur(blur))
    canvas.alpha_composite(sh, (xy[0] - blur * 2, xy[1] - blur * 2))
    canvas.alpha_composite(rounded(im, r), xy)


def pixel_scale(im, w):
    k = w / im.width
    return im.resize((round(im.width * k), round(im.height * k)), Image.NEAREST)


def centered(d, y, text, f, fill):
    w = d.textlength(text, font=f)
    d.text(((W - w) / 2, y), text, font=f, fill=fill)


def sheet_crop(cap):
    """The white buy sheet at the bottom of a capture."""
    cx = cap.width // 2
    y = cap.height // 3
    while y < cap.height - 10:
        p = cap.getpixel((cx, y))[:3]
        if min(p) >= 248 and min(cap.getpixel((cap.width // 6, y + 40))[:3]) >= 248:
            break
        y += 2
    # Start below the sheet's own rounded corners (the app shows through them).
    return cap.crop((0, y + 95, cap.width, cap.height))


def scene_art(item):
    imgs = item["images"]
    day = Image.open(ROOT / imgs["day"]).convert("RGBA")
    eve = Image.open(ROOT / imgs["evening"]).convert("RGBA")
    night = Image.open(ROOT / imgs["night"]).convert("RGBA")
    big = pixel_scale(day, 1130)
    small_w = (1130 - 24) // 2
    return big, [(pixel_scale(eve, small_w), "夕方  Evening"), (pixel_scale(night, small_w), "夜  Night")]


def train_art(item):
    folder = ROOT / item["art"]
    base = Image.open(folder / "front_base_day.webp").convert("RGBA")
    stripe = Image.open(folder / "front_stripe.webp").convert("RGBA").resize(base.size)
    color = TRAIN_STRIPE[item["id"]]
    px = stripe.load()
    for yy in range(stripe.height):
        for xx in range(stripe.width):
            r, g, b, a = px[xx, yy]
            if a:
                px[xx, yy] = (r * color[0] // 255, g * color[1] // 255, b * color[2] // 255, a)
    train = base.copy()
    train.alpha_composite(stripe)
    return pixel_scale(train, 560 if base.height / base.width < 1.4 else 500)


def make(item):
    iid = item["id"]
    ja, en = item["name"]["ja"], item["name"]["en"]
    is_train = iid.startswith("train.")
    canvas = gradient()
    d = ImageDraw.Draw(canvas)

    # Header.
    pill = "つぎは Metro ・ App内課金 / In-App Purchase"
    f = font(FONT_M, 38)
    pw = d.textlength(pill, font=f) + 64
    d.rounded_rectangle([(W - pw) / 2, 96, (W + pw) / 2, 160], 32, fill=(52, 118, 78))
    centered(d, 104, pill, f, (214, 240, 220))
    centered(d, 196, TEXT[iid][0], font(FONT_B, 104), (255, 255, 255))
    kind = "Special Train" if is_train else "Station Scene"
    centered(d, 336, f"{en} {kind}", font(FONT_M, 48), (200, 232, 208))
    badge = f"¥{item['priceYen']}  ・  買い切り / Non-Consumable"
    f = font(FONT_B, 40)
    bw = d.textlength(badge, font=f) + 70
    d.rounded_rectangle([(W - bw) / 2, 418, (W + bw) / 2, 484], 33, fill=(255, 205, 64))
    centered(d, 425, badge, f, (40, 40, 30))

    top = 540
    if is_train:
        card = Image.new("RGBA", (1130, 790), (0, 0, 0, 0))
        cd = ImageDraw.Draw(card)
        for y in range(card.height):
            t = y / card.height
            cd.line([(0, y), (card.width, y)], fill=(round(250 - 30 * t), round(246 - 26 * t), round(236 - 30 * t), 255))
        cd.rectangle([0, 640, card.width, card.height], fill=(120, 116, 108, 255))
        for x in range(0, card.width, 70):
            cd.rectangle([x, 640, x + 40, 652], fill=(232, 196, 64, 255))
        train = train_art(item)
        card.alpha_composite(train, ((card.width - train.width) // 2, max(20, 690 - train.height)))
        paste_shadow(canvas, card, ((W - card.width) // 2, top))
        art_bottom = top + card.height
    else:
        big, smalls = scene_art(item)
        paste_shadow(canvas, big, ((W - big.width) // 2, top), r=28)
        y2 = top + big.height + 24
        x = (W - 1130) // 2
        f = font(FONT_B, 34)
        for im, label in smalls:
            paste_shadow(canvas, im, (x, y2), r=22, blur=16, alpha=90)
            d = ImageDraw.Draw(canvas)
            lw = d.textlength(label, font=f) + 36
            d.rounded_rectangle([x + 16, y2 + 16, x + 16 + lw, y2 + 70], 27, fill=(0, 0, 0, 150))
            d.text((x + 34, y2 + 22), label, font=f, fill=(255, 255, 255))
            x += im.width + 24
        art_bottom = y2 + smalls[0][0].height

    # The real buy sheet from the app.
    sheet = sheet_crop(Image.open(CAPS / f"{iid}.png").convert("RGBA"))
    room = H - (art_bottom + 130) - 110
    k = min(1100 / sheet.width, room / sheet.height)
    sheet = sheet.resize((round(sheet.width * k), round(sheet.height * k)), Image.LANCZOS)
    sy = art_bottom + 130 + max(0, (room - sheet.height) // 2)
    d = ImageDraw.Draw(canvas)
    centered(d, sy - 56, "アプリ内の購入画面 / Purchase screen in the app", font(FONT_M, 34), (200, 232, 208))
    paste_shadow(canvas, sheet, ((W - sheet.width) // 2, sy), r=40)
    canvas.convert("RGB").save(OUT / f"{iid}.png", optimize=True)


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    catalog = json.loads((ROOT / "assets/my/catalog.json").read_text(encoding="utf-8"))
    items = [i for i in catalog["items"] if i.get("priceYen") and i["id"] not in SKIP]
    rows = ["# 인앱 결제 표시 이름·설명 (App Store Connect)", "",
            "모두 **비소모성(Non-Consumable)**. 심사 스크린샷: `docs/store/iap/<제품 ID>.png`.",
            "계절 한정 3종(scene.sakura / scene.hanabi / scene.xmas)은 첫 심사에서 제외합니다.", ""]
    for item in items:
        iid = item["id"]
        ja, ko = TEXT[iid]
        dj, dk = DESC_TRAIN if iid.startswith("train.") else DESC_SCENE
        name_ja = ja.replace("特別列車 ", "")
        name_ko = ko.replace("특별 열차 ", "")
        desc_ja, desc_ko = dj.format(n=name_ja), dk.format(n=name_ko)
        for s, limit in ((ja, 30), (ko, 30), (desc_ja, 45), (desc_ko, 45)):
            assert len(s) <= limit, (iid, s, len(s))
        rows += [f"## `{iid}` — ¥{item['priceYen']}", "",
                 "| | 표시 이름 | 설명 |", "|---|---|---|",
                 f"| 日本語 | {ja} | {desc_ja} |", f"| 한국어 | {ko} | {desc_ko} |", ""]
        make(item)
        print("made", iid)
    (OUT / "listing.md").write_text("\n".join(rows), encoding="utf-8")


if __name__ == "__main__":
    main()
