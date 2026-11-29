"""The view from the cab for the trip screen while the train runs, rendered in
Blender and then turned into pixel art (tools/blender/pack_cabview.py), in the
perspective of the station pictures: the track running ahead to the horizon.

One period of the line (P metres: sleepers, rails, poles, the things beside
it) is repeated far ahead; the camera moves forward one period over FRAMES
frames, so the frames loop seamlessly. Things fade to transparent with
distance: the app shows the far scenery (sky, mountains, skyline) behind.

  env:   town (double track, houses), country (paddies), seaside (the sea on the
         left), mountain (wooded slopes), snow, city (elevated, towers); or
         pass: a train coming the other way on the other track, alone
  part:  day, evening, night
  pass:  base (everything but the overhead wires), wires (masts and wires only;
         left out on lines without them)

  "C:/Program Files/Blender Foundation/Blender 5.3/blender.exe" -b -P tools/blender/cabview.py -- <out dir> [env ...]
"""

import math
import os
import random
import sys

import bpy

ARGS = sys.argv[sys.argv.index("--") + 1:]
OUT = ARGS[0]
ENVS = ARGS[1:] or ["town", "country", "seaside", "mountain", "snow", "city", "pass"]
QUICK = os.environ.get("QUICK")
os.makedirs(OUT, exist_ok=True)

W, H = 768, 320          # twice the trip view's 384 x 160 grid (aspect 2.4)
P = 40.0                 # metres of one period of the line
FRAMES = 32
TILES = 9                # periods laid out ahead
CAM_Z = 2.9
FADE = (150.0, 290.0)    # metres: things fade out to nothing between these

# The colour of the light at each time of day, multiplied into every paint
# (the toon paint glows by itself, so the dark of night is put in here).
TINT = {"day": (1.0, 1.0, 1.0), "evening": (1.0, 0.80, 0.72), "night": (0.30, 0.34, 0.52)}
_tint = [1.0, 1.0, 1.0]

PARTS = {
    # sun elevation, azimuth (deg), colour, strength; world colour, strength; lamps lit
    "day": (48, -35, (1.0, 0.97, 0.9), 3.0, (0.62, 0.74, 0.9), 0.9, False),
    "evening": (9, -60, (1.0, 0.62, 0.38), 3.2, (0.62, 0.45, 0.55), 0.55, True),
    "night": (35, 40, (0.55, 0.65, 1.0), 0.35, (0.10, 0.13, 0.25), 0.35, True),
}


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def faded(name, color, rough=0.7, emit=None, emit_strength=0.0):
    """A pixel-art (toon) material: the light falls into three flat bands of
    the colour, never a smooth gradient; lamps and windows glow on top; and
    it melts into transparency with distance (the far scenery shows there)."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    for n in list(nt.nodes):
        nt.nodes.remove(n)
    L = nt.links.new
    diffuse = nt.nodes.new("ShaderNodeBsdfDiffuse")
    diffuse.inputs["Color"].default_value = (1, 1, 1, 1)
    to_rgb = nt.nodes.new("ShaderNodeShaderToRGB")
    L(diffuse.outputs[0], to_rgb.inputs[0])
    bw = nt.nodes.new("ShaderNodeRGBToBW")
    L(to_rgb.outputs["Color"], bw.inputs[0])
    bands = nt.nodes.new("ShaderNodeValToRGB")
    bands.color_ramp.interpolation = "CONSTANT"
    el = bands.color_ramp.elements
    el[0].position, el[0].color = 0.0, (0.46, 0.46, 0.52, 1)   # shade: a little cooler
    el[1].position, el[1].color = 0.22, (0.74, 0.74, 0.76, 1)
    top = el.new(0.55)
    top.color = (1.0, 0.98, 0.94, 1)                          # lit: a little warmer
    L(bw.outputs[0], bands.inputs[0])
    tint = nt.nodes.new("ShaderNodeMix")
    tint.data_type = "RGBA"
    tint.blend_type = "MULTIPLY"
    tint.inputs[0].default_value = 1.0
    tint.inputs[6].default_value = (color[0] * _tint[0], color[1] * _tint[1], color[2] * _tint[2], 1)
    L(bands.outputs["Color"], tint.inputs[7])
    paint = nt.nodes.new("ShaderNodeEmission")
    L(tint.outputs[2], paint.inputs["Color"])
    surface = paint.outputs[0]
    if emit and emit_strength > 0:
        glow = nt.nodes.new("ShaderNodeEmission")
        glow.inputs["Color"].default_value = (*emit, 1)
        glow.inputs["Strength"].default_value = emit_strength
        add = nt.nodes.new("ShaderNodeAddShader")
        L(paint.outputs[0], add.inputs[0])
        L(glow.outputs[0], add.inputs[1])
        surface = add.outputs[0]
    cam = nt.nodes.new("ShaderNodeCameraData")
    ramp = nt.nodes.new("ShaderNodeMapRange")
    ramp.inputs["From Min"].default_value = FADE[0]
    ramp.inputs["From Max"].default_value = FADE[1]
    ramp.clamp = True
    L(cam.outputs["View Distance"], ramp.inputs["Value"])
    clear = nt.nodes.new("ShaderNodeBsdfTransparent")
    mix = nt.nodes.new("ShaderNodeMixShader")
    L(ramp.outputs["Result"], mix.inputs["Fac"])
    L(surface, mix.inputs[1])
    L(clear.outputs[0], mix.inputs[2])
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    L(mix.outputs[0], out.inputs[0])
    return m


def outlines(scene, skip=None):
    """Dark pixel outlines round things (Freestyle), fading out with distance;
    none on [skip] (the track: its sleepers would merge into one dark band)."""
    # Freestyle is slow (half a minute a frame here); the pack script draws the
    # outlines from the picture instead unless CAB_FREESTYLE is set.
    scene.render.use_freestyle = bool(os.environ.get("CAB_FREESTYLE"))
    if not scene.render.use_freestyle:
        return
    scene.render.line_thickness_mode = "ABSOLUTE"
    scene.render.line_thickness = 1.6
    fs = scene.view_layers[0].freestyle_settings
    ls = fs.linesets[0] if fs.linesets else fs.linesets.new("lines")
    ls.select_by_visibility = True
    ls.select_silhouette = True
    ls.select_border = True
    ls.select_crease = False
    fs.use_culling = True
    if skip is not None:
        ls.select_by_collection = True
        ls.collection = skip
        ls.collection_negation = "EXCLUSIVE"
    style = ls.linestyle or bpy.data.linestyles.new("ink")
    ls.linestyle = style
    style.color = (0.07, 0.07, 0.11)
    fade = style.alpha_modifiers.new("far", "DISTANCE_FROM_CAMERA")
    fade.range_min, fade.range_max = 25.0, 120.0
    fade.mapping = "LINEAR"
    fade.invert = True


def holdout():
    m = bpy.data.materials.new("hold")
    m.use_nodes = True
    nt = m.node_tree
    for n in list(nt.nodes):
        nt.nodes.remove(n)
    o = nt.nodes.new("ShaderNodeOutputMaterial")
    nt.links.new(nt.nodes.new("ShaderNodeHoldout").outputs[0], o.inputs[0])
    return m


class Kit:
    """Materials and a little geometry helper, all into one collection per role."""

    def __init__(self, lit, snow=False):
        self.lit = lit
        ground = (0.86, 0.88, 0.92) if snow else (0.20, 0.42, 0.14)
        self.m = {
            "grass": faded("grass", ground, 0.9),
            "grass2": faded("grass2", (0.92, 0.93, 0.96) if snow else (0.30, 0.50, 0.16), 0.9),
            "paddy": faded("paddy", (0.80, 0.83, 0.88) if snow else (0.34, 0.56, 0.20), 0.8),
            "water": faded("water", (0.62, 0.70, 0.78) if snow else (0.28, 0.42, 0.40), 0.15),
            "sea": faded("sea", (0.12, 0.36, 0.62), 0.1),
            "foam": faded("foam", (0.86, 0.92, 0.96), 0.4),
            "sand": faded("sand", (0.86, 0.78, 0.60), 0.9),
            "rock": faded("rock", (0.45, 0.44, 0.40), 0.9),
            "slope": faded("slope", (0.16, 0.34, 0.14), 0.9),
            "ballast": faded("ballast", (0.42, 0.40, 0.37), 0.95),
            "sleeper": faded("sleeper", (0.22, 0.17, 0.13), 0.9),
            "rail": faded("rail", (0.72, 0.73, 0.76), 0.25),
            "steel": faded("steel", (0.40, 0.42, 0.45), 0.5),
            "wire": faded("wire", (0.10, 0.10, 0.12), 0.5),
            "concrete": faded("concrete", (0.62, 0.60, 0.56), 0.85),
            "road": faded("road", (0.30, 0.30, 0.32), 0.9),
            "trunk": faded("trunk", (0.25, 0.17, 0.10), 0.9),
            "leaf": faded("leaf", (0.88, 0.90, 0.94) if snow else (0.13, 0.32, 0.12), 0.9),
            "leaf2": faded("leaf2", (0.80, 0.84, 0.90) if snow else (0.22, 0.40, 0.14), 0.9),
            "cedar": faded("cedar", (0.20, 0.30, 0.28) if snow else (0.08, 0.22, 0.12), 0.9),
            "snowcap": faded("snowcap", (0.94, 0.95, 0.98), 0.9),
            "fence": faded("fence", (0.36, 0.40, 0.36), 0.7),
        }
        walls = [(0.86, 0.82, 0.74), (0.78, 0.72, 0.62), (0.70, 0.74, 0.78), (0.88, 0.86, 0.82), (0.55, 0.42, 0.32)]
        roofs = [(0.20, 0.24, 0.32), (0.45, 0.16, 0.12), (0.28, 0.28, 0.30), (0.22, 0.34, 0.36)]
        if snow:
            roofs = [(0.93, 0.94, 0.97)] * 4
        towers = [(0.62, 0.68, 0.76), (0.72, 0.70, 0.66), (0.46, 0.52, 0.60), (0.80, 0.80, 0.82)]
        self.walls = [faded(f"wall{i}", c) for i, c in enumerate(walls)]
        self.roofs = [faded(f"roof{i}", c, 0.6) for i, c in enumerate(roofs)]
        self.towers = [faded(f"tower{i}", c, 0.3) for i, c in enumerate(towers)]
        win_lit = (1.0, 0.66, 0.30)
        self.window = faded("window", (0.08, 0.10, 0.14), 0.2, emit=win_lit, emit_strength=1.4 if lit else 0.0)
        self.lamp = faded("lamp", (0.9, 0.9, 0.8), 0.3, emit=(1.0, 0.9, 0.65), emit_strength=8.0 if lit else 0.0)

    def box(self, size, loc, mat, coll, rot=(0, 0, 0)):
        bpy.ops.mesh.primitive_cube_add(size=1, location=loc, rotation=rot)
        o = bpy.context.object
        o.scale = size
        bpy.ops.object.transform_apply(scale=True)
        o.data.materials.append(mat)
        move(o, coll)
        return o

    def cyl(self, r, h, loc, mat, coll, verts=10, cone=False, rot=(0, 0, 0)):
        if cone:
            bpy.ops.mesh.primitive_cone_add(radius1=r, depth=h, location=loc, vertices=verts, rotation=rot)
        else:
            bpy.ops.mesh.primitive_cylinder_add(radius=r, depth=h, location=loc, vertices=verts, rotation=rot)
        o = bpy.context.object
        o.data.materials.append(mat)
        move(o, coll)
        return o

    def ball(self, r, loc, mat, coll, squash=1.0):
        bpy.ops.mesh.primitive_ico_sphere_add(radius=r, location=loc, subdivisions=1)
        o = bpy.context.object
        o.scale = (1, 1, squash)
        o.data.materials.append(mat)
        move(o, coll)
        return o


def move(o, coll):
    for c in o.users_collection:
        c.objects.unlink(o)
    coll.objects.link(o)


# ---------------------------------------------------------------- the line

TRACK2 = 3.8  # the other track of a double line (on the right: trains keep left)


def track(k, coll, x=0.0):
    """Ballast, sleepers and the two rails of one period."""
    k.box((3.4, P, 0.3), (x, P / 2, 0.15), k.m["ballast"], coll)
    for i in range(int(P / 0.6)):
        k.box((2.3, 0.22, 0.12), (x, i * 0.6 + 0.3, 0.33), k.m["sleeper"], coll)
    for dx in (-0.53, 0.53):
        k.box((0.08, P, 0.16), (x + dx, P / 2, 0.45), k.m["rail"], coll)


def masts(k, coll, double):
    """An overhead-wire portal every half period, and the wires along."""
    left, right = -3.2, (TRACK2 + 3.0) if double else 3.2
    mid, span = (left + right) / 2, right - left + 0.4
    for y in (0.0, P / 2):
        for x in (left, right):
            k.box((0.28, 0.28, 7.2), (x, y, 3.6), k.m["steel"], coll)
        k.box((span, 0.22, 0.32), (mid, y, 6.9), k.m["steel"], coll)
        for wx in ((0.0, TRACK2) if double else (0.0,)):
            k.box((0.05, 0.05, 1.2), (wx, y, 6.2), k.m["steel"], coll)
    for wx in ((0.0, TRACK2) if double else (0.0,)):
        k.box((0.05, P, 0.05), (wx, P / 2, 5.55), k.m["wire"], coll)
        k.box((0.04, P, 0.04), (wx, P / 2, 6.55), k.m["wire"], coll)


# ---------------------------------------------------------------- things beside it

def house(k, rnd, x, y, coll, big=False):
    w = rnd.uniform(6, 9) if not big else rnd.uniform(10, 16)
    d = rnd.uniform(6, 9)
    h = rnd.uniform(5, 7) if not big else rnd.uniform(9, 18)
    k.box((w, d, h), (x, y, h / 2), rnd.choice(k.walls), coll)
    if big:
        k.box((w + 0.4, d + 0.4, 0.4), (x, y, h + 0.2), k.roofs[2], coll)
        for f in range(int(h / 3)):
            for i in range(int(w / 2.4)):
                k.box((1.2, d + 0.06, 1.1), (x - w / 2 + 1.4 + i * 2.4, y, 1.6 + f * 3), k.window, coll)
    else:
        roof = rnd.choice(k.roofs)
        for s in (-1, 1):
            k.box((w + 0.8, d / 2 + 0.6, 0.25), (x, y + s * d / 4, h + 1.0), roof, coll,
                  rot=(s * math.radians(-28), 0, 0))
        for i in range(2):
            k.box((1.3, d + 0.06, 1.1), (x - w / 4 + i * w / 2, y, 2.2), k.window, coll)
            k.box((1.3, d + 0.06, 1.0), (x - w / 4 + i * w / 2, y, h - 1.6), k.window, coll)


def tower(k, rnd, x, y, coll, base=0.0):
    """A city block: a tall box with rows of windows."""
    w, d, h = rnd.uniform(12, 18), rnd.uniform(12, 16), rnd.uniform(20, 36)
    k.box((w, d, h), (x, y, base + h / 2), rnd.choice(k.towers), coll)
    k.box((w * 0.5, d * 0.5, 2.5), (x, y, base + h + 1.2), k.m["concrete"], coll)
    # Windows one by one on the side facing the line (rows of short panes, not long bands).
    face = x - w / 2 - 0.03 if x > 0 else x + w / 2 + 0.03
    for f in range(int(h / 3.4)):
        for i in range(int(d / 3.0)):
            k.box((0.08, 1.6, 1.2), (face, y - d / 2 + 1.6 + i * 3.0, base + 2.0 + f * 3.4), k.window, coll)


def tree(k, rnd, x, y, coll, cedar=False, snow=False):
    h = rnd.uniform(5, 9)
    k.cyl(0.25, h * 0.4, (x, y, h * 0.2), k.m["trunk"], coll, verts=6)
    if cedar:
        k.cyl(h * 0.22, h * 0.8, (x, y, h * 0.55), k.m["cedar"], coll, verts=8, cone=True)
        if snow:
            k.cyl(h * 0.12, h * 0.3, (x, y, h * 0.82), k.m["snowcap"], coll, verts=8, cone=True)
    else:
        k.ball(h * 0.32, (x, y, h * 0.62), rnd.choice([k.m["leaf"], k.m["leaf2"]]), coll)


def pine(k, rnd, x, y, coll):
    """A wind-bent sea pine: a leaning trunk and flat crowns."""
    h = rnd.uniform(6, 9)
    lean = rnd.uniform(-0.25, 0.25)
    k.cyl(0.22, h, (x + lean * h / 2, y, h / 2), k.m["trunk"], coll, verts=6, rot=(0, lean, 0))
    for i in range(3):
        k.ball(1.8 - i * 0.3, (x + lean * h + rnd.uniform(-1, 1), y, h - i * 1.3), k.m["cedar"], coll, squash=0.45)


def pole(k, x, y, coll):
    k.cyl(0.15, 8.5, (x, y, 4.25), k.m["concrete"], coll, verts=8)
    k.box((1.6, 0.1, 0.1), (x, y, 7.8), k.m["steel"], coll)
    k.box((0.35, 0.35, 0.25), (x + (0.5 if x > 0 else -0.5), y, 5.2), k.lamp, coll)


def side_town(k, coll, right):
    rnd = random.Random(3)
    k.box((70, P, 0.05), (0, P / 2, 0.02), k.m["grass"], coll)
    for s in (-1, 1):
        o = right if s > 0 else 0.0
        k.box((0.06, P, 0.8), (o + s * 3.9, P / 2, 0.4), k.m["fence"], coll)
        k.box((5.0, P, 0.06), (o + s * 8.0, P / 2, 0.06), k.m["road"], coll)
        pole(k, o + s * 5.4, 6.0 if s < 0 else 26.0, coll)
        for i, y in enumerate((5.0, 18.0, 31.0)):
            big = (i == 1 and s > 0) or (i == 2 and s < 0)
            house(k, rnd, o + s * (15 + rnd.uniform(0, 4) + (6 if big else 0)), y, coll, big=big)
        tree(k, rnd, o + s * 11.5, 12.0, coll)
        tree(k, rnd, o + s * 12.5, 37.0, coll)


def side_country(k, coll, right, snow=False):
    rnd = random.Random(7)
    k.box((70, P, 0.05), (0, P / 2, 0.02), k.m["grass"], coll)
    for s in (-1, 1):
        for i in range(4):
            mat = k.m["paddy"] if (i + (s > 0)) % 2 else k.m["water"]
            k.box((14, 9.2, 0.06), (s * 13, 5 + i * 10, 0.08), mat, coll)
        k.box((0.6, P, 0.15), (s * 5.6, P / 2, 0.1), k.m["grass2"], coll)
        pole(k, s * 4.8, 14.0 if s < 0 else 34.0, coll)
        for y in (3.0, 21.0):
            tree(k, rnd, s * (24 + rnd.uniform(0, 6)), y, coll, cedar=snow or rnd.random() < 0.5, snow=snow)
        if s > 0:
            house(k, rnd, s * 30, 28.0, coll)
        else:
            for y in (8.0, 16.0, 30.0):
                tree(k, rnd, s * (32 + rnd.uniform(0, 5)), y, coll, cedar=True, snow=snow)


def side_snow(k, coll, right):
    side_country(k, coll, right, snow=True)
    rnd = random.Random(11)
    # Snow banks along the line.
    for s in (-1, 1):
        k.box((1.4, P, 0.6), (s * 2.6, P / 2, 0.3), k.m["snowcap"], coll)
        house(k, rnd, s * 18, 10.0 if s < 0 else 24.0, coll)


def side_seaside(k, coll, right):
    rnd = random.Random(5)
    # The sea on the left, past a low sea wall and a strip of sand.
    k.box((400, P, 0.05), (-206, P / 2, -0.6), k.m["sea"], coll)
    k.box((10, P, 0.08), (-11, P / 2, -0.3), k.m["sand"], coll)
    k.box((1.0, P, 1.2), (-5.6, P / 2, 0.1), k.m["concrete"], coll)
    for y in (7.0, 22.0, 33.0):
        k.box((rnd.uniform(3, 6), 0.4, 0.06), (-rnd.uniform(16, 40), y, -0.52), k.m["foam"], coll)
    k.box((60, P, 0.05), (30, P / 2, 0.02), k.m["grass"], coll)
    pole(k, 4.8, 18.0, coll)
    for y in (4.0, 14.0, 27.0, 36.0):
        pine(k, rnd, rnd.uniform(9, 16), y, coll)
    for y in (9.0, 30.0):
        house(k, rnd, rnd.uniform(20, 26), y, coll)
    for y in (12.0, 34.0):
        pine(k, rnd, -rnd.uniform(7, 9), y, coll)


def side_mountain(k, coll, right):
    rnd = random.Random(9)
    k.box((70, P, 0.05), (0, P / 2, 0.02), k.m["grass2"], coll)
    for s in (-1, 1):
        # A steep wooded slope rising from the line, cedars all over it.
        k.box((40, P + 0.2, 1.0), (s * 24, P / 2, 9.0), k.m["slope"], coll, rot=(0, s * math.radians(-28), 0))
        for i in range(14):
            x = s * rnd.uniform(6, 26)
            k.cyl(1.4, 7.0, (x, rnd.uniform(0, P), 1.0 + (abs(x) - 5) * 0.53 + 3.0), k.m["cedar"], coll,
                  verts=7, cone=True)
        if s < 0:
            # A low retaining wall at the foot of the slope.
            k.box((0.5, P, 1.4), (-4.8, P / 2, 0.7), k.m["rock"], coll)
    pole(k, 4.6, 8.0, coll)


def side_city(k, coll, right):
    """An elevated line through the city: parapets, then towers below and beside."""
    rnd = random.Random(13)
    for s in (-1, 1):
        o = right if s > 0 else 0.0
        k.box((0.3, P, 1.1), (o + s * 2.3, P / 2, 0.55), k.m["concrete"], coll)
        for i, y in enumerate((4.0, 22.0)):
            tower(k, rnd, o + s * (26 + rnd.uniform(0, 10)), y + rnd.uniform(-2, 2), coll, base=-10.0)
        # Lower blocks nearer the line, their roofs below the viaduct deck.
        k.box((9, 12, 7.5), (o + s * 11, 13.0, -6.2), rnd.choice(k.walls), coll)
        k.box((9, 10, 5.0), (o + s * 12, 33.0, -7.5), rnd.choice(k.walls), coll)
    k.box((90, P, 0.05), (0, P / 2, -10.0), k.m["road"], coll)


ENVS_DEF = {
    "town": (side_town, True, False),
    "country": (side_country, False, False),
    "seaside": (side_seaside, False, False),
    "mountain": (side_mountain, False, False),
    "snow": (side_snow, False, True),
    "city": (side_city, True, False),
}


# ---------------------------------------------------------------- a passing train

LIVERIES = {"a": (0.10, 0.55, 0.30), "b": (0.92, 0.45, 0.10)}
PASS_FRAMES = 28


def passing_train(k, coll, band):
    """Four cars coming the other way on the other track, cab first."""
    body = faded("pass_body", (0.80, 0.81, 0.84), 0.3)
    stripe = faded("pass_band", band, 0.3)
    glass = faded("pass_glass", (0.05, 0.07, 0.10), 0.1)
    lamp = faded("pass_lamp", (1, 1, 0.9), 0.2, emit=(1.0, 0.95, 0.8), emit_strength=6.0)
    dark = faded("pass_dark", (0.10, 0.10, 0.12), 0.8)
    x = TRACK2
    for car in range(4):
        y0 = car * 20.4
        k.box((2.9, 20.0, 3.0), (x, y0 + 10.0, 2.65), body, coll)
        k.box((2.95, 20.0, 0.35), (x, y0 + 10.0, 2.0), stripe, coll)
        k.box((2.6, 19.0, 0.3), (x, y0 + 10.0, 4.25), k.m["steel"], coll)
        for i in range(5):
            k.box((2.96, 2.2, 0.9), (x, y0 + 2.5 + i * 3.8, 3.2), glass, coll)
        for by in (y0 + 3.0, y0 + 17.0):
            k.box((2.4, 2.6, 0.6), (x, by, 0.95), dark, coll)
        if car == 0:
            # The cab front (facing us at y = 0): windscreen, band, headlights.
            k.box((2.7, 0.2, 1.1), (x, -0.05, 3.35), glass, coll)
            k.box((2.9, 0.22, 0.35), (x, -0.05, 2.0), stripe, coll)
            for lx in (-0.95, 0.95):
                k.box((0.45, 0.2, 0.25), (x + lx, -0.08, 1.55), lamp, coll)


# ---------------------------------------------------------------- scene and render

def scene_for(part):
    reset()
    scene = bpy.context.scene
    el, az, col, strength, wcol, wstr, _ = PARTS[part]
    sun_d = bpy.data.lights.new("sun", "SUN")
    sun_d.energy = strength
    sun_d.color = col
    sun_d.angle = math.radians(8)
    sun = bpy.data.objects.new("sun", sun_d)
    sun.rotation_euler = (math.radians(90 - el), 0, math.radians(az))
    scene.collection.objects.link(sun)
    world = bpy.data.worlds.new("w")
    scene.world = world
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs[0].default_value = (*wcol, 1)
    world.node_tree.nodes["Background"].inputs[1].default_value = wstr
    cam_d = bpy.data.cameras.new("cam")
    cam_d.lens = 28
    cam_d.sensor_width = 36
    cam_d.clip_end = 400
    cam = bpy.data.objects.new("cam", cam_d)
    scene.collection.objects.link(cam)
    scene.camera = cam
    cam.rotation_euler = (math.radians(86), 0, 0)
    scene.render.resolution_x = W
    scene.render.resolution_y = H
    scene.render.film_transparent = True
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.view_settings.view_transform = "Standard"
    try:
        scene.render.engine = "BLENDER_EEVEE"
        scene.eevee.taa_render_samples = 16
    except Exception:  # noqa: BLE001
        scene.render.engine = "CYCLES"
        scene.cycles.samples = 24
    return scene, cam


def build(env, part):
    scene, cam = scene_for(part)
    side, double, snow = ENVS_DEF[env]
    _tint[:] = TINT[part]
    k = Kit(PARTS[part][6], snow=snow)
    root = scene.collection
    tile_base = bpy.data.collections.new("tile_base")
    tile_wires = bpy.data.collections.new("tile_wires")
    rails = bpy.data.collections.new("track")
    root.children.link(rails)
    for t in range(-1, TILES):
        first = len(rails.objects)
        track(k, rails)
        if double:
            track(k, rails, TRACK2)
        made = list(rails.objects)[first:]
        for o in made:
            o.location.y += t * P
        # One mesh per period: thousands of sleepers as separate objects make
        # the outline pass (Freestyle) crawl.
        bpy.ops.object.select_all(action="DESELECT")
        for o in made:
            o.select_set(True)
        bpy.context.view_layer.objects.active = made[0]
        bpy.ops.object.join()
    outlines(scene, skip=rails)
    side(k, tile_base, TRACK2 if double else 0.0)
    masts(k, tile_wires, double)
    for t in range(-1, TILES):
        for coll in (tile_base, tile_wires):
            inst = bpy.data.objects.new(f"{coll.name}_{t}", None)
            inst.instance_type = "COLLECTION"
            inst.instance_collection = coll
            inst.location = (0, t * P, 0)
            root.objects.link(inst)
    if part == "night":
        # Our headlights on the track ahead.
        spot_d = bpy.data.lights.new("head", "SPOT")
        spot_d.energy = 4000
        spot_d.spot_size = math.radians(38)
        spot_d.color = (1.0, 0.95, 0.8)
        spot = bpy.data.objects.new("head", spot_d)
        spot.rotation_euler = (math.radians(84), 0, 0)
        root.objects.link(spot)
    return scene, cam, tile_base, tile_wires, rails


def render(env):
    only = os.environ.get("PARTS")
    for part in (only.split(",") if only else (["day", "night"] if QUICK else PARTS)):
        scene, cam, tile_base, tile_wires, rails = build(env, part)
        hold = holdout()
        held = list(tile_base.objects) + list(rails.objects)
        kept = [o.data.materials[0] for o in held]
        for pname in ("base", "wires"):
            if pname == "wires":
                # Only the masts and wires; everything else holds them out where it is in front.
                for o in held:
                    o.data.materials[0] = hold
                tile_wires.hide_render = False
            else:
                tile_wires.hide_render = True
            for f in range(1 if QUICK else FRAMES):
                path = os.path.join(OUT, f"{env}_{part}_{pname}_{f:02d}.png")
                if os.path.exists(path):
                    continue
                y = f * P / FRAMES
                cam.location = (0, y, CAM_Z)
                if "head" in scene.objects:
                    scene.objects["head"].location = (0, y, 1.4)
                scene.render.filepath = path
                bpy.ops.render.render(write_still=True)
        for o, m in zip(held, kept):
            o.data.materials[0] = m
        print("done", env, part, flush=True)


def render_passing():
    """A train passing the other way: only the train, coming from far ahead
    to beside us and away behind, over PASS_FRAMES frames."""
    for livery, band in LIVERIES.items():
        for part in (["day"] if QUICK else PARTS):
            scene, cam = scene_for(part)
            _tint[:] = TINT[part]
            k = Kit(PARTS[part][6])
            coll = bpy.data.collections.new("train")
            scene.collection.children.link(coll)
            passing_train(k, coll, band)
            outlines(scene)
            cam.location = (0, 0, CAM_Z)
            for f in range(1 if QUICK else PASS_FRAMES):
                path = os.path.join(OUT, f"pass_{livery}_{part}_{f:02d}.png")
                if os.path.exists(path):
                    continue
                # From 260 m ahead to past us, faster as it comes closer (the eye catches it late).
                t = f / (PASS_FRAMES - 1)
                for o in coll.objects:
                    o["y0"] = o.get("y0", o.location.y)
                    o.location.y = o["y0"] + 260 * (1 - t) ** 1.6 - 95 * t
                scene.render.filepath = path
                bpy.ops.render.render(write_still=True)
            print("done pass", livery, part, flush=True)


for env in ENVS:
    if env == "pass":
        render_passing()
    else:
        render(env)
