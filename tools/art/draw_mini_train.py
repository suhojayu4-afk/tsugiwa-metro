"""The small train on the trip screen's progress rail, drawn block by block
after the platform's side-view cars (assets/art/side_car_*.webp): a silver
body with a soft top light and a shaded skirt, pairs of doors, windows with a
sky glint and passengers, a pantograph and roof units, bogies with wheels,
and on the leading car a raked windscreen and a headlight. The line's stripe
is a separate white mask the app paints in the line's colour.

  python tools/art/draw_mini_train.py [out_dir]
  -> mini_car_{lead,mid,mid_diesel,lead_express,mid_express,mid_express_electric}.png and _stripe masks
"""

import os
import sys

from PIL import Image

OUT = sys.argv[1] if len(sys.argv) > 1 else "assets/art"
W, H = 42, 17

C = {
    "K": (26, 28, 38),  # outline
    "k": (120, 126, 142),  # soft line (door edges)
    "R": (204, 208, 218),  # roof
    "r": (160, 165, 178),  # roof shade
    "Q": (128, 133, 146),  # roof unit
    "q": (176, 181, 192),  # roof unit light
    "H": (250, 251, 253),  # top light on the body
    "B": (228, 231, 237),  # body
    "b": (192, 196, 206),  # body shade (skirt)
    "D": (214, 217, 225),  # door
    "G": (46, 58, 84),  # glass
    "g": (112, 146, 192),  # glass glint (sky)
    "p": (28, 34, 50),  # passenger
    "U": (84, 86, 98),  # underfloor
    "u": (56, 58, 68),  # underfloor shade
    "W": (24, 25, 31),  # wheel
    "w": (120, 122, 132),  # hub
    "L": (255, 226, 120),  # headlight
    "l": (255, 250, 220),  # headlight core
    "S": (230, 232, 238),  # stripe (painted over by the mask)
}

# Rows of the car body.
ROOF, ROOF2, TOP, WIN0, WIN1, BODY, STRIPE, SKIRT, FLOOR = 4, 5, 6, 7, 9, 10, 11, 12, 13


def blank():
    return [["." for _ in range(W)] for _ in range(H)]


def put(g, x, y, c):
    if 0 <= x < W and 0 <= y < H:
        g[y][x] = c


def rect(g, x0, y0, x1, y1, c):
    for y in range(y0, y1 + 1):
        for x in range(x0, x1 + 1):
            put(g, x, y, c)


def fill_row(y):
    return {ROOF: "R", ROOF2: "r", TOP: "H", STRIPE: "S", SKIRT: "b"}.get(y, "B")


def body(g, x0, x1):
    """The box of one car from column x0 to x1 (outline included)."""
    for y in range(ROOF, SKIRT + 1):
        rect(g, x0 + 1, y, x1 - 1, y, fill_row(y))
        put(g, x0, y, "K")
        put(g, x1, y, "K")
    # Rounded shoulders.
    rect(g, x0 + 2, ROOF - 1, x1 - 2, ROOF - 1, "K")
    put(g, x0 + 1, ROOF, "K")
    put(g, x1 - 1, ROOF, "K")
    put(g, x0, ROOF, ".")
    put(g, x1, ROOF, ".")
    rect(g, x0 + 1, FLOOR, x1 - 1, FLOOR, "K")


def window(g, x0, x1, people=()):
    rect(g, x0, WIN0, x1, WIN1, "G")
    for x in range(x0, x1 + 1):
        if (x - x0) % 4 != 3:
            put(g, x, WIN0, "g")
    for x in people:
        put(g, x, WIN1, "p")
        put(g, x, WIN1 - 1, "p")
    # A dark sill under the glass.
    rect(g, x0, WIN1 + 1, x1, WIN1 + 1, "b")


def door(g, x):
    """A pair of doors, 4 wide: seams at the sides and the middle, and a
    narrow window in each leaf."""
    for y in range(WIN0 - 1, SKIRT + 1):
        put(g, x - 1, y, "k")
        put(g, x + 4, y, "k")
        for i in range(4):
            if y != STRIPE:
                put(g, x + i, y, "D")
    for i in (0, 3):
        put(g, x + i, WIN0, "g")
        put(g, x + i, WIN0 + 1, "G")
        put(g, x + i, WIN0 + 2, "G")
    for y in range(WIN0 - 1, SKIRT + 1):
        if y != STRIPE:
            put(g, x + 2, y, "k")


def under(g, x0, x1):
    # Equipment boxes under the floor between the bogies.
    rect(g, x0 + 14, FLOOR + 1, x1 - 14, FLOOR + 1, "U")
    rect(g, x0 + 15, FLOOR + 2, x1 - 15, FLOOR + 2, "u")


def bogie(g, cx):
    rect(g, cx - 4, FLOOR + 1, cx + 4, FLOOR + 1, "U")
    rect(g, cx - 3, FLOOR + 2, cx + 3, FLOOR + 2, "u")
    for wx in (cx - 3, cx + 2):
        rect(g, wx, FLOOR + 2, wx + 1, FLOOR + 3, "W")
        put(g, wx + 1, FLOOR + 2, "w")


def roof_unit(g, x0, x1):
    rect(g, x0, ROOF - 2, x1, ROOF - 2, "K")
    rect(g, x0, ROOF - 1, x1, ROOF - 1, "Q")
    rect(g, x0 + 1, ROOF - 1, x1 - 1, ROOF - 1, "q")
    put(g, x0 - 1, ROOF - 1, "K")
    put(g, x1 + 1, ROOF - 1, "K")


def pantograph(g, cx):
    # A raised single arm and the collector bar on top.
    rect(g, cx - 3, 0, cx + 3, 0, "K")
    put(g, cx + 1, 1, "K")
    put(g, cx, 2, "K")
    put(g, cx - 1, 2, "K")
    rect(g, cx - 2, ROOF - 1, cx + 2, ROOF - 1, "K")


def mid(pantograph_up=True):
    g = blank()
    body(g, 0, W - 1)
    window(g, 2, 4, people=(3,))
    door(g, 7)
    window(g, 13, 20, people=(14, 18))
    door(g, 23)
    window(g, 29, 34, people=(31,))
    door(g, 36)
    if pantograph_up:
        pantograph(g, 9)
    else:
        # A diesel car: an exhaust stack instead of the pantograph.
        roof_unit(g, 7, 10)
    roof_unit(g, 18, 25)
    under(g, 0, W - 1)
    bogie(g, 8)
    bogie(g, 33)
    return g


def lead():
    g = blank()
    nose = 34  # where the cab's raked front starts
    body(g, 0, nose)
    # The raked front: each row reaches a step further right.
    reach = {ROOF: nose + 1, ROOF2: nose + 2, TOP: nose + 3, WIN0: nose + 4, WIN0 + 1: nose + 5}
    for y in range(ROOF, SKIRT + 1):
        r = min(reach.get(y, W - 1), W - 1)
        rect(g, nose, y, r - 1, y, fill_row(y))
        put(g, r, y, "K")
    put(g, nose - 1, ROOF - 1, "K")
    put(g, nose, ROOF - 1, "K")
    put(g, nose - 1, ROOF, "R")
    rect(g, 1, FLOOR, W - 3, FLOOR, "K")
    put(g, W - 2, SKIRT + 1, ".")
    # Windscreen along the rake, dark glass with a glint.
    for y in range(ROOF2, BODY):
        r = min(reach.get(y, W - 1), W - 1)
        rect(g, max(nose - 2, r - 5), y, r - 1, y, "G")
    put(g, nose - 1, ROOF2 + 1, "g")
    put(g, nose, ROOF2 + 2, "g")
    put(g, nose + 1, ROOF2 + 3, "g")
    # Headlight on the skirt, at the nose.
    put(g, W - 3, SKIRT, "L")
    put(g, W - 2, SKIRT, "l")
    window(g, 2, 4, people=(4,))
    door(g, 7)
    window(g, 13, 20, people=(15, 19))
    door(g, 23)
    window(g, 29, 31, people=(30,))
    roof_unit(g, 14, 21)
    under(g, 0, W - 3)
    bogie(g, 8)
    bogie(g, 32)
    return g


def mid_express(pantograph_up=False):
    """A limited express car: one door at the end, a long band of windows,
    and a pantograph when the express runs under wires (Yakumo)."""
    g = blank()
    body(g, 0, W - 1)
    door(g, 3)
    window(g, 10, 36, people=(12, 17, 22, 27, 33))
    if pantograph_up:
        pantograph(g, 9)
    else:
        roof_unit(g, 7, 10)
    roof_unit(g, 20, 27)
    under(g, 0, W - 1)
    bogie(g, 8)
    bogie(g, 33)
    return g


def lead_express():
    """The express's cab: a long, low nose raked over more rows, a band of
    windows behind it, a door at the back."""
    g = blank()
    nose = 30
    body(g, 0, nose)
    reach = {ROOF: nose + 1, ROOF2: nose + 3, TOP: nose + 5, WIN0: nose + 7, WIN0 + 1: nose + 9, WIN1: nose + 10}
    for y in range(ROOF, SKIRT + 1):
        r = min(reach.get(y, W - 1), W - 1)
        rect(g, nose, y, r - 1, y, fill_row(y))
        put(g, r, y, "K")
        # The rake's outline: the steps between rows closed.
        prev = reach.get(y - 1)
        if prev is not None and y > ROOF:
            rect(g, prev, y - 1, min(r, W - 1) - 1, y - 1, "K") if prev < r - 1 else None
    put(g, nose - 1, ROOF - 1, "K")
    put(g, nose, ROOF - 1, "K")
    put(g, nose - 1, ROOF, "R")
    rect(g, 1, FLOOR, W - 3, FLOOR, "K")
    put(g, W - 2, SKIRT + 1, ".")
    # A long windscreen along the rake.
    for y in range(ROOF2, BODY):
        r = min(reach.get(y, W - 1), W - 1)
        rect(g, max(nose - 3, r - 7), y, r - 1, y, "G")
    for i, y in enumerate(range(ROOF2, WIN1)):
        put(g, nose - 2 + 2 * i, y, "g")
    put(g, W - 3, SKIRT, "L")
    put(g, W - 2, SKIRT, "l")
    door(g, 3)
    window(g, 10, 25, people=(12, 17, 22))
    roof_unit(g, 12, 19)
    under(g, 0, W - 3)
    bogie(g, 8)
    bogie(g, 32)
    return g


def save(g, name, stripe=True):
    im = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    st = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    for y in range(H):
        for x in range(W):
            c = g[y][x]
            if c == ".":
                continue
            im.putpixel((x, y), C[c] + (255,))
            if c == "S":
                st.putpixel((x, y), (255, 255, 255, 255))
    im.save(os.path.join(OUT, f"mini_car_{name}.png"))
    if stripe:
        st.save(os.path.join(OUT, f"mini_car_{name}_stripe.png"))


save(mid(), "mid")
save(mid(pantograph_up=False), "mid_diesel", stripe=False)
save(lead(), "lead")
save(mid_express(), "mid_express")
save(mid_express(pantograph_up=True), "mid_express_electric", stripe=False)
save(lead_express(), "lead_express")
print("ok")
