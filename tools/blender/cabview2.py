"""The cab view, second version: Blender for the perspective and the motion,
the station pictures' pixel art for everything you look at (HD-2D).

Read from the のりば pictures (assets/art/scene_*.webp): eye level, so the
horizon is in the middle; the track to a vanishing point; portal masts;
64 colours, one-pixel detail, dark (not black) outlines.

  - Beside the line, both sides: the scenery set's near picture
    (assets/art/side_<theme>_mid_<part>.webp, GPT pixel art, keyed out) on
    tall boards, sampled pixel by pixel (no smoothing).
  - The ground and the ballast: pixel textures in the station palette.
  - Track, sleepers, masts: 3D, flat paint from the same palette.
  - The train passing the other way: a box whose front and sides carry the
    station's train pictures (train_front_*, side_car_*), its band tinted.

One period P of the line is repeated ahead; the camera moves one period over
FRAMES frames, so the frames loop. Things fade to transparent far ahead (the
app shows the far scenery picture behind).

  "C:/Program Files/Blender Foundation/Blender 5.3/blender.exe" -b -P tools/blender/cabview2.py -- <out dir> [theme ...] [wires] [pass]
"""

import math
import os
import random
import sys

import bpy

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
ART = os.path.join(ROOT, "assets", "art")
ARGS = sys.argv[sys.argv.index("--") + 1:]
OUT = ARGS[0]
THEMES = ["city", "seaside", "country", "mountain", "oldtown", "river", "suburb", "snow", "harbor", "flower"]
JOBS = ARGS[1:] or THEMES + ["wires", "pass"]
QUICK = os.environ.get("QUICK")
os.makedirs(OUT, exist_ok=True)

W, H = 768, 320          # twice the trip view's 384 x 160 grid
P = 120.0                # metres of one period: one width of the near picture
FRAMES = 64
TILES = 4                # periods laid out ahead (plus one behind)
CAM_Z = 2.4
FADE = (150.0, 300.0)
BOARD_X = 12.0           # how far the scenery boards stand from our track
TRACK2 = 3.8             # the other track (trains keep left)
PARTS = ["day", "evening", "night"]
# Multiplied in linear light: night has to go low to read as dark on screen.
TINT = {"day": (1.0, 1.0, 1.0), "evening": (1.0, 0.86, 0.80), "night": (0.16, 0.19, 0.34)}


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def node_mat(name):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    for n in list(nt.nodes):
        nt.nodes.remove(n)
    return m, nt


def fade_out(nt, surface):
    """Melt [surface] into transparency far ahead; returns the output node."""
    cam = nt.nodes.new("ShaderNodeCameraData")
    ramp = nt.nodes.new("ShaderNodeMapRange")
    ramp.inputs["From Min"].default_value = FADE[0]
    ramp.inputs["From Max"].default_value = FADE[1]
    ramp.clamp = True
    nt.links.new(cam.outputs["View Distance"], ramp.inputs["Value"])
    clear = nt.nodes.new("ShaderNodeBsdfTransparent")
    mix = nt.nodes.new("ShaderNodeMixShader")
    nt.links.new(ramp.outputs["Result"], mix.inputs["Fac"])
    nt.links.new(surface, mix.inputs[1])
    nt.links.new(clear.outputs[0], mix.inputs[2])
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    nt.links.new(mix.outputs[0], out.inputs[0])
    return out


def flat(name, color, tint, glow=None):
    """Flat paint (no lighting: the art is already shaded), tinted for the hour."""
    m, nt = node_mat(name)
    e = nt.nodes.new("ShaderNodeEmission")
    # [color] is given as seen on screen (sRGB); Blender paints in linear light.
    lin = [(c * k) ** 2.2 for c, k in zip(color, tint)]
    e.inputs["Color"].default_value = (*lin, 1)
    surface = e.outputs[0]
    if glow:
        g = nt.nodes.new("ShaderNodeEmission")
        g.inputs["Color"].default_value = (*glow, 1)
        g.inputs["Strength"].default_value = 3.0
        add = nt.nodes.new("ShaderNodeAddShader")
        nt.links.new(e.outputs[0], add.inputs[0])
        nt.links.new(g.outputs[0], add.inputs[1])
        surface = add.outputs[0]
    fade_out(nt, surface)
    return m


def pixel_image(name, path):
    img = bpy.data.images.load(path, check_existing=True)
    img.name = name
    return img


def textured(name, path, tint, repeat=(1.0, 1.0), offset=(0.0, 0.0), band=None, band_mask=None, cutout=True):
    """Pixel art on a surface: nearest-pixel sampling, alpha cut out, tinted;
    [band_mask] pixels take the [band] colour (a train's line colour)."""
    m, nt = node_mat(name)
    uv = nt.nodes.new("ShaderNodeTexCoord")
    mapping = nt.nodes.new("ShaderNodeMapping")
    mapping.inputs["Scale"].default_value = (repeat[0], repeat[1], 1)
    mapping.inputs["Location"].default_value = (offset[0], offset[1], 0)
    nt.links.new(uv.outputs["UV"], mapping.inputs["Vector"])
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = pixel_image(name, path)
    tex.interpolation = "Closest"
    tex.extension = "REPEAT"
    nt.links.new(mapping.outputs[0], tex.inputs["Vector"])
    col = tex.outputs["Color"]
    if band is not None and band_mask:
        mt = nt.nodes.new("ShaderNodeTexImage")
        mt.image = pixel_image(name + "_mask", band_mask)
        mt.interpolation = "Closest"
        nt.links.new(mapping.outputs[0], mt.inputs["Vector"])
        mix = nt.nodes.new("ShaderNodeMix")
        mix.data_type = "RGBA"
        mix.inputs[7].default_value = (*band, 1)
        nt.links.new(mt.outputs["Alpha"], mix.inputs[0])
        nt.links.new(col, mix.inputs[6])
        col = mix.outputs[2]
    tinted = nt.nodes.new("ShaderNodeMix")
    tinted.data_type = "RGBA"
    tinted.blend_type = "MULTIPLY"
    tinted.inputs[0].default_value = 1.0
    tinted.inputs[7].default_value = (*tint, 1)
    nt.links.new(col, tinted.inputs[6])
    e = nt.nodes.new("ShaderNodeEmission")
    nt.links.new(tinted.outputs[2], e.inputs["Color"])
    surface = e.outputs[0]
    if cutout:
        # Pixel art has hard edges: keep a pixel or drop it, never half.
        step = nt.nodes.new("ShaderNodeMath")
        step.operation = "GREATER_THAN"
        step.inputs[1].default_value = 0.5
        nt.links.new(tex.outputs["Alpha"], step.inputs[0])
        clear = nt.nodes.new("ShaderNodeBsdfTransparent")
        cut = nt.nodes.new("ShaderNodeMixShader")
        nt.links.new(step.outputs[0], cut.inputs["Fac"])
        nt.links.new(clear.outputs[0], cut.inputs[1])
        nt.links.new(e.outputs[0], cut.inputs[2])
        surface = cut.outputs[0]
    fade_out(nt, surface)
    return m


def box(size, loc, mat, coll, rot=(0, 0, 0)):
    bpy.ops.mesh.primitive_cube_add(size=1, location=loc, rotation=rot)
    o = bpy.context.object
    o.scale = size
    bpy.ops.object.transform_apply(scale=True)
    o.data.materials.append(mat)
    move(o, coll)
    return o


def plane(w, h, loc, rot, mat, coll):
    """A board w x h metres, its picture the right way up."""
    bpy.ops.mesh.primitive_plane_add(size=1, location=loc, rotation=rot)
    o = bpy.context.object
    o.scale = (w, h, 1)
    # Only the size: its place and turn stay on the object (a later flip turns it about itself).
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    o.data.materials.append(mat)
    move(o, coll)
    return o


def move(o, coll):
    for c in o.users_collection:
        c.objects.unlink(o)
    coll.objects.link(o)


# ---------------------------------------------------------------- pixel textures in the station palette

def make_textures():
    """Ground and ballast as small pixel tiles, from the のりば colours."""
    from_scene = os.path.join(OUT, "_tex")
    os.makedirs(from_scene, exist_ok=True)
    rnd = random.Random(1)

    def tile(name, base, spots, size=32):
        path = os.path.join(from_scene, name + ".png")
        if os.path.exists(path):
            return path
        img = bpy.data.images.new(name, size, size, alpha=True)
        px = []
        for _ in range(size * size):
            c = base
            r = rnd.random()
            acc = 0.0
            for col, share in spots:
                acc += share
                if r < acc:
                    c = col
                    break
            px += [c[0], c[1], c[2], 1.0]
        img.pixels = px
        img.filepath_raw = path
        img.file_format = "PNG"
        img.save()
        return path

    def lin(hexc):
        r, g, b = (int(hexc[i:i + 2], 16) / 255 for i in (0, 2, 4))
        return tuple(c ** 2.2 for c in (r, g, b))

    return {
        "grass": tile("grass", lin("5E9E4A"), [(lin("78B657"), 0.18), (lin("4A8A3E"), 0.16), (lin("A8C860"), 0.03)]),
        "snow": tile("snow", lin("E8EEF4"), [(lin("D2DCE8"), 0.2), (lin("FFFFFF"), 0.15)]),
        "ballast": tile("ballast", lin("9C968C"), [(lin("7A746C"), 0.25), (lin("BDB6AA"), 0.2), (lin("625C56"), 0.08)], 16),
    }


# ---------------------------------------------------------------- the line

def track(mats, coll, x=0.0):
    box((3.4, P, 0.3), (x, P / 2, 0.15), mats["ballast"], coll)
    for i in range(int(P / 0.6)):
        box((2.2, 0.16, 0.06), (x, i * 0.6 + 0.3, 0.32), mats["sleeper"], coll)
    for dx in (-0.53, 0.53):
        box((0.06, P, 0.12), (x + dx, P / 2, 0.41), mats["rail"], coll)


def masts(mats, coll, double=True):
    """Portal masts like the station picture's, every 30 m, and the wires."""
    left, right = -3.0, (TRACK2 + 2.8) if double else 3.0
    mid, span = (left + right) / 2, right - left + 0.4
    for i in range(int(P / 30)):
        y = i * 30.0
        for x in (left, right):
            box((0.22, 0.22, 7.4), (x, y, 3.7), mats["steel"], coll)
        box((span, 0.18, 0.26), (mid, y, 7.0), mats["steel"], coll)
        box((span, 0.12, 0.12), (mid, y, 6.4), mats["steel"], coll)
        for wx in (0.0, TRACK2) if double else (0.0,):
            box((0.05, 0.05, 1.1), (wx, y, 6.0), mats["steel"], coll)
    for wx in (0.0, TRACK2) if double else (0.0,):
        box((0.05, P, 0.05), (wx, P / 2, 5.5), mats["wire"], coll)
        box((0.04, P, 0.04), (wx, P / 2, 6.6), mats["wire"], coll)


def boards(theme, part, tint, coll):
    """The near picture of [theme] on a board along each side, one period long."""
    path = os.path.join(ART, f"side_{theme}_mid_{part}.webp" if theme != "city" else f"side_mid_{part}.webp")
    if not os.path.exists(path):
        path = os.path.join(ART, f"side_mid_{part}.webp")
    import struct  # noqa: F401  (Blender reads webp)
    img = bpy.data.images.load(path, check_existing=True)
    w_px, h_px = img.size
    height = P * h_px / w_px
    # Left: the picture as drawn; right: the same, half a period on, so the sides differ.
    left = textured(f"board_l_{theme}", path, tint)
    right = textured(f"board_r_{theme}", path, tint, offset=(0.5, 0.0))
    plane(P, height, (-BOARD_X, P / 2, height / 2 - 0.6), (math.pi / 2, 0, -math.pi / 2), left, coll)
    plane(P, height, (BOARD_X + TRACK2, P / 2, height / 2 - 0.6), (math.pi / 2, 0, math.pi / 2), right, coll)


def ground(tex, snow, tint, coll):
    g = textured("ground", tex["snow" if snow else "grass"], tint, repeat=(60, 40), cutout=False)
    plane(60, P, (0, P / 2, 0.0), (0, 0, 0), g, coll)


# ---------------------------------------------------------------- render

def scene_base():
    reset()
    scene = bpy.context.scene
    cam_d = bpy.data.cameras.new("cam")
    cam_d.lens = 26
    cam_d.sensor_width = 36
    cam_d.clip_end = 420
    cam = bpy.data.objects.new("cam", cam_d)
    scene.collection.objects.link(cam)
    scene.camera = cam
    # Eye level, looking straight down the line: the horizon in the middle, as on のりば.
    cam.rotation_euler = (math.radians(90), 0, 0)
    scene.render.resolution_x = W
    scene.render.resolution_y = H
    scene.render.film_transparent = True
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.view_settings.view_transform = "Standard"
    scene.render.engine = "BLENDER_EEVEE"
    scene.eevee.taa_render_samples = 1  # no smoothing of the pixel art
    scene.render.filter_size = 0.0
    return scene, cam


def paints(part):
    t = TINT[part]
    return {
        "ballast": None,
        "sleeper": flat("sleeper", (0.36, 0.26, 0.22), t),
        "rail": flat("rail", (0.70, 0.72, 0.78), t),
        "steel": flat("steel", (0.62, 0.64, 0.70), t),
        "wire": flat("wire", (0.20, 0.20, 0.26), t),
    }


def lay(scene, coll, tiles=TILES):
    for t in range(-1, tiles):
        inst = bpy.data.objects.new(f"{coll.name}_{t}", None)
        inst.instance_type = "COLLECTION"
        inst.instance_collection = coll
        inst.location = (0, t * P, 0)
        scene.collection.objects.link(inst)


def run(scene, cam, name, frames, z=CAM_Z):
    for f in range(1 if QUICK else frames):
        path = os.path.join(OUT, f"{name}_{f:02d}.png")
        if os.path.exists(path):
            continue
        cam.location = (0, f * P / frames, z)
        scene.render.filepath = path
        bpy.ops.render.render(write_still=True)


def render_theme(theme, tex):
    for part in (["day"] if QUICK else PARTS):
        scene, cam = scene_base()
        t = TINT[part]
        mats = paints(part)
        mats["ballast"] = textured("ballast", tex["ballast"], t, repeat=(2, 70), cutout=False)
        tile = bpy.data.collections.new("tile")
        ground(tex, theme == "snow", t, tile)
        track(mats, tile)
        track(mats, tile, TRACK2)
        boards(theme, part, t, tile)
        lay(scene, tile)
        run(scene, cam, f"{theme}_{part}", FRAMES)
        print("done", theme, part, flush=True)


def render_wires():
    """The masts and wires alone (the same on every line that has them)."""
    for part in (["day"] if QUICK else PARTS):
        scene, cam = scene_base()
        mats = paints(part)
        tile = bpy.data.collections.new("tile")
        masts(mats, tile)
        lay(scene, tile)
        run(scene, cam, f"wires_{part}", FRAMES)
        print("done wires", part, flush=True)


LIVERIES = {"a": (0.12, 0.62, 0.32), "b": (0.95, 0.50, 0.12)}
PASS_FRAMES = 28


def render_pass():
    """A train coming the other way, alone, made of the station's train pictures."""
    for livery, band in LIVERIES.items():
        for part in (["day"] if QUICK else PARTS):
            scene, cam = scene_base()
            t = TINT[part]
            coll = bpy.data.collections.new("train")
            scene.collection.children.link(coll)
            front = textured("front", os.path.join(ART, f"train_front_base_{part}.webp"), (1, 1, 1),
                             band=band, band_mask=os.path.join(ART, "train_front_stripe.webp"))
            lead = textured("lead", os.path.join(ART, "side_car_lead.webp"), t,
                            band=band, band_mask=os.path.join(ART, "side_car_lead_stripe.webp"))
            mid = textured("mid", os.path.join(ART, "side_car_mid.webp"), t,
                           band=band, band_mask=os.path.join(ART, "side_car_mid_stripe.webp"))
            roof = flat("roof", (0.55, 0.57, 0.62), t)
            x = TRACK2
            car_l, car_h = 20.0, 20.0 * 92 / 365
            for car in range(4):
                y0 = car * 20.3
                # The side we see faces us (-x); its cab end is the near one.
                side = lead if car == 0 else mid
                h = car_h if car == 0 else 20.0 * 109 / 368
                o = plane(car_l, h, (x - 1.45, y0 + car_l / 2, h / 2), (math.pi / 2, 0, math.pi / 2), side, coll)
                o.scale.x = -1  # the cab end of the picture (its right) at the near end
                box((2.8, car_l, 0.25), (x, y0 + car_l / 2, h - 0.5), roof, coll)
            plane(2.9, 3.7, (x, -0.02, 1.85), (math.pi / 2, 0, 0), front, coll)
            cam.location = (0, 0, CAM_Z)
            for f in ([int(os.environ.get("PASS_F", "16"))] if QUICK else range(PASS_FRAMES)):
                path = os.path.join(OUT, f"pass_{livery}_{part}_{f:02d}.png")
                if os.path.exists(path):
                    continue
                k = f / (PASS_FRAMES - 1)
                for o in coll.objects:
                    o["y0"] = o.get("y0", o.location.y)
                    o.location.y = o["y0"] + 260 * (1 - k) ** 1.6 - 95 * k
                scene.render.filepath = path
                bpy.ops.render.render(write_still=True)
            print("done pass", livery, part, flush=True)


if __name__ == "__main__" and not os.environ.get("CAB_AS_LIBRARY"):
    tex = make_textures()
    for job in JOBS:
        if job == "wires":
            render_wires()
        elif job == "pass":
            render_pass()
        else:
            render_theme(job, tex)
