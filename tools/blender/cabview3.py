"""The cab view, third version: real 3D buildings and trees with pixel-art
textures (GPT, tools/gen_cab_textures_gpt.py), lit in flat toon bands so their
sunny and shady sides stand apart, like a 128-bit era game, in the colours of
the station pictures. Track, masts and the passing train as in cabview2.py.

  "C:/Program Files/Blender Foundation/Blender 5.3/blender.exe" -b -P tools/blender/cabview3.py -- <out dir> [env ...]
"""

import math
import os
import random
import sys

import bmesh
import bpy

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
os.environ["CAB_AS_LIBRARY"] = "1"
import cabview2 as base  # noqa: E402

ROOT = base.ROOT
TEX = os.path.join(ROOT, "docs", "art", "gen", "cab_tex", "px")
OUT = base.OUT
ENVS = base.ARGS[1:] or ["city", "town", "oldtown", "country", "seaside", "mountain"]
QUICK = base.QUICK
P, FRAMES, TILES = base.P, base.FRAMES, base.TILES

# Each texture's real size in metres (one copy of the picture).
SIZES = {
    "facade_apartment": (22.0, 15.0),
    "facade_shop": (12.0, 7.5),
    "roof_tiles": (5.0, 5.0),
}

SUN = {"day": (50, -40, 1.0), "evening": (12, -65, 1.0), "night": (40, 30, 1.0)}


def lit(name, path, tint, repeat=(1.0, 1.0)):
    """A pixel texture lit in three flat bands (sunny, half, shade), sampled pixel by pixel."""
    m, nt = base.node_mat(name)
    L = nt.links.new
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = bpy.data.images.load(path, check_existing=True)
    tex.interpolation = "Closest"
    uv = nt.nodes.new("ShaderNodeTexCoord")
    mapping = nt.nodes.new("ShaderNodeMapping")
    mapping.inputs["Scale"].default_value = (repeat[0], repeat[1], 1)
    L(uv.outputs["UV"], mapping.inputs["Vector"])
    L(mapping.outputs[0], tex.inputs["Vector"])
    diffuse = nt.nodes.new("ShaderNodeBsdfDiffuse")
    to_rgb = nt.nodes.new("ShaderNodeShaderToRGB")
    L(diffuse.outputs[0], to_rgb.inputs[0])
    bw = nt.nodes.new("ShaderNodeRGBToBW")
    L(to_rgb.outputs["Color"], bw.inputs[0])
    bands = nt.nodes.new("ShaderNodeValToRGB")
    bands.color_ramp.interpolation = "CONSTANT"
    el = bands.color_ramp.elements
    el[0].position, el[0].color = 0.0, (0.52, 0.54, 0.66, 1)   # shade, bluish
    el[1].position, el[1].color = 0.18, (0.78, 0.78, 0.84, 1)
    hi = el.new(0.5)
    hi.color = (1.0, 0.98, 0.92, 1)                           # sun, warm
    L(bw.outputs[0], bands.inputs[0])
    shade = nt.nodes.new("ShaderNodeMix")
    shade.data_type = "RGBA"
    shade.blend_type = "MULTIPLY"
    shade.inputs[0].default_value = 1.0
    L(tex.outputs["Color"], shade.inputs[6])
    L(bands.outputs["Color"], shade.inputs[7])
    tinted = nt.nodes.new("ShaderNodeMix")
    tinted.data_type = "RGBA"
    tinted.blend_type = "MULTIPLY"
    tinted.inputs[0].default_value = 1.0
    tinted.inputs[7].default_value = (*tint, 1)
    L(shade.outputs[2], tinted.inputs[6])
    e = nt.nodes.new("ShaderNodeEmission")
    L(tinted.outputs[2], e.inputs["Color"])
    surface = e.outputs[0]
    # Cut-out pixels (trees on their sprite sheet): keep or drop, never half.
    step = nt.nodes.new("ShaderNodeMath")
    step.operation = "GREATER_THAN"
    step.inputs[1].default_value = 0.5
    L(tex.outputs["Alpha"], step.inputs[0])
    clear = nt.nodes.new("ShaderNodeBsdfTransparent")
    cut = nt.nodes.new("ShaderNodeMixShader")
    L(step.outputs[0], cut.inputs["Fac"])
    L(clear.outputs[0], cut.inputs[1])
    L(surface, cut.inputs[2])
    base.fade_out(nt, cut.outputs[0])
    return m


def textured_block(coll, x, y, w, d, h, wall, roof, wall_size, roof_size, gable=True):
    """A building: walls carrying [wall] (its picture [wall_size] metres a copy),
    a gable roof (or a flat one) carrying [roof]."""
    mesh = bpy.data.meshes.new("block")
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new()
    x0, x1, y0, y1 = x - w / 2, x + w / 2, y - d / 2, y + d / 2
    v = [bm.verts.new(p) for p in [(x0, y0, 0), (x1, y0, 0), (x1, y1, 0), (x0, y1, 0),
                                    (x0, y0, h), (x1, y0, h), (x1, y1, h), (x0, y1, h)]]
    ww, wh = wall_size
    # Walls: u along the wall in metres / picture width, v up.
    for a, b, length in ((0, 1, w), (1, 2, d), (2, 3, w), (3, 0, d)):
        f = bm.faces.new((v[a], v[b], v[b + 4], v[a + 4]))
        f.material_index = 0
        for loop, (uu, vv) in zip(f.loops, ((0, 0), (length / ww, 0), (length / ww, h / wh), (0, h / wh))):
            loop[uv].uv = (uu, vv)
    rw, rh = roof_size
    if gable:
        rise = min(w, d) * 0.32
        if w >= d:
            r0, r1 = bm.verts.new((x0 - 0.4, y, h + rise)), bm.verts.new((x1 + 0.4, y, h + rise))
            eaves = [bm.verts.new(p) for p in [(x0 - 0.4, y0 - 0.5, h - 0.2), (x1 + 0.4, y0 - 0.5, h - 0.2),
                                               (x1 + 0.4, y1 + 0.5, h - 0.2), (x0 - 0.4, y1 + 0.5, h - 0.2)]]
            slopes = [(eaves[0], eaves[1], r1, r0), (eaves[2], eaves[3], r0, r1)]
            run = w + 0.8
            for e0, e1, ra, rb in slopes:
                f = bm.faces.new((e0, e1, ra, rb))
                f.material_index = 1
                for loop, (uu, vv) in zip(f.loops, ((0, 0), (run / rw, 0), (run / rw, d / 2 / rh), (0, d / 2 / rh))):
                    loop[uv].uv = (uu, vv)
            for a, b, top in ((v[4], v[7], r0), (v[5], v[6], r1)):
                bm.faces.new((a, b, top)).material_index = 0
        else:
            r0, r1 = bm.verts.new((x, y0 - 0.4, h + rise)), bm.verts.new((x, y1 + 0.4, h + rise))
            eaves = [bm.verts.new(p) for p in [(x0 - 0.5, y0 - 0.4, h - 0.2), (x0 - 0.5, y1 + 0.4, h - 0.2),
                                               (x1 + 0.5, y1 + 0.4, h - 0.2), (x1 + 0.5, y0 - 0.4, h - 0.2)]]
            run = d + 0.8
            for e0, e1, ra, rb in ((eaves[0], eaves[1], r1, r0), (eaves[2], eaves[3], r0, r1)):
                f = bm.faces.new((e0, e1, ra, rb))
                f.material_index = 1
                for loop, (uu, vv) in zip(f.loops, ((0, 0), (run / rw, 0), (run / rw, w / 2 / rh), (0, w / 2 / rh))):
                    loop[uv].uv = (uu, vv)
            for a, b, top in ((v[4], v[5], r0), (v[7], v[6], r1)):
                bm.faces.new((a, b, top)).material_index = 0
    else:
        f = bm.faces.new((v[4], v[5], v[6], v[7]))
        f.material_index = 1
        for loop, (uu, vv) in zip(f.loops, ((0, 0), (w / rw, 0), (w / rw, d / rh), (0, d / rh))):
            loop[uv].uv = (uu, vv)
    bm.normal_update()
    bm.to_mesh(mesh)
    bm.free()
    o = bpy.data.objects.new("block", mesh)
    o.data.materials.append(wall)
    o.data.materials.append(roof)
    coll.objects.link(o)
    return o


def tree(coll, x, y, sprite, size):
    """A tree of two crossed boards (it keeps its shape as we pass)."""
    w, h = size
    for rot in (0.0, math.pi / 2):
        bpy.ops.mesh.primitive_plane_add(size=1, location=(x, y, h / 2), rotation=(math.pi / 2, 0, rot + math.pi / 2))
        o = bpy.context.object
        o.scale = (w, h, 1)
        bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
        o.data.materials.append(sprite)
        base.move(o, coll)


def board(coll, w, h, loc, rot, mat):
    bpy.ops.mesh.primitive_plane_add(size=1, location=loc, rotation=rot)
    o = bpy.context.object
    o.scale = (w, h, 1)
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    o.data.materials.append(mat)
    base.move(o, coll)
    return o


def line_bed(coll, tint, fence=True):
    """The ground and the two tracks in the station pictures' paint: grass,
    a slightly raised ballast bed carrying the track picture, and (in towns)
    the fence with its hedge along both sides."""
    grass = lit("grass", os.path.join(TEX, "ground_grass.png"), tint, repeat=(12, 24))
    board(coll, 70, P, (0, P / 2, 0.0), (0, 0, 0), grass)
    # The track picture: 3.6 m across, one copy 4.8 m along (its 8 sleepers 0.6 m apart).
    bed = lit("bed", os.path.join(TEX, "track_topdown.png"), tint, repeat=(1, P / 4.8))
    side = base.flat("bed_side", (0.52, 0.50, 0.47), tint)
    for x in (0.0, base.TRACK2):
        board(coll, 3.6, P, (x, P / 2, 0.28), (0, 0, 0), bed)
        for s in (-1, 1):
            board(coll, 0.5, P, (x + s * 2.0, P / 2, 0.14), (0, s * math.radians(-34), 0), side)
    if fence:
        hedge = lit("fence", os.path.join(TEX, "fence_hedge.png"), tint, repeat=(P / 6.0, 1))
        for x, rot in ((-4.4, -math.pi / 2), (base.TRACK2 + 4.4, math.pi / 2)):
            board(coll, P, 4.0, (x, P / 2, 2.0), (math.pi / 2, 0, rot), hedge)


def tex(name, part):
    """The texture [name], its night picture after dark when there is one."""
    night = os.path.join(TEX, f"{name}_night.png")
    if part == "night" and os.path.exists(night):
        return night, True
    return os.path.join(TEX, f"{name}.png"), False


class Paints:
    """Lit pixel materials for one time of day, made once each."""

    def __init__(self, part):
        self.part = part
        self.tint = base.TINT[part]
        self._m = {}

    def __call__(self, name, repeat=(1.0, 1.0)):
        key = (name, repeat)
        if key not in self._m:
            path, own_night = tex(name, self.part)
            # A night picture is already dark: only a little of the night tint on top.
            t = (0.92, 0.92, 1.0) if own_night else self.tint
            self._m[key] = lit(f"{name}_{len(self._m)}", path, t, repeat=repeat)
        return self._m[key]

    def trees(self, kind="tree"):
        return [self(f"{kind}_{i}") for i in range(6) if os.path.exists(os.path.join(TEX, f"{kind}_{i}.png"))]


SIZES.update({
    "facade_house": (24.0, 7.0),
    "facade_machiya": (18.0, 7.5),
    "facade_farmhouse": (16.0, 6.0),
    "facade_office": (12.0, 12.0),
    "facade_warehouse": (24.0, 9.0),
})


def block(coll, pt, x, y, along, across, h, wall, gable=True):
    """A building whose long side ([along] metres) faces the line."""
    return textured_block(coll, x, y, across, along, h, pt(wall), pt("roof_tiles"), SIZES[wall], SIZES["roof_tiles"],
                          gable=gable)


def row(coll, pt, rnd, s, off, near, kinds, trees):
    """Buildings in a row along one side of the line, one period long.
    kinds: (share, facade, height, depth, gable)."""
    y = 3.0
    while y < P - 8:
        r, acc = rnd.random(), 0.0
        for share, wall, h, depth, gable in kinds:
            acc += share
            if r < acc:
                break
        if wall == "tree":
            sprites = trees
            if sprites:
                i = rnd.randrange(len(sprites))
                tree(coll, off + s * rnd.uniform(near, near + 3), y + 3, sprites[i], (6, 7.5))
            y += 7
            continue
        w = rnd.uniform(*SIZES[wall][:1]) if False else rnd.uniform(SIZES[wall][0] * 0.5, SIZES[wall][0] * 0.9)
        hh = h if isinstance(h, float) else rnd.uniform(*h)
        block(coll, pt, off + s * (near + depth / 2), y + w / 2, w, depth, hh, wall, gable=gable)
        y += w + rnd.uniform(1.5, 4)


def street_trees(coll, rnd, s, off, x, trees, every=30):
    for ty in range(10, int(P), every):
        if trees:
            tree(coll, off + s * x, ty + rnd.uniform(-3, 3), trees[rnd.randrange(len(trees))], (5, 6.5))


def env_city(coll, pt, rnd):
    trees = pt.trees()[:3]
    for s in (-1, 1):
        off = base.TRACK2 if s > 0 else 0.0
        row(coll, pt, rnd, s, off, 12, [(0.5, "facade_shop", 7.5, 9, False), (0.5, "facade_apartment", 15.0, 11, False)],
            trees)
        row(coll, pt, rnd, s, off, 28, [(1.0, "facade_office", (30.0, 60.0), 16, False)], [])
        street_trees(coll, rnd, s, off, 7.0, trees)


def env_town(coll, pt, rnd):
    trees = pt.trees()[:3]
    for s in (-1, 1):
        off = base.TRACK2 if s > 0 else 0.0
        row(coll, pt, rnd, s, off, 11, [(0.3, "facade_apartment", 15.0, 11, False), (0.3, "facade_shop", 7.5, 9, True),
                                       (0.3, "facade_house", 7.0, 8, True), (0.1, "tree", 0, 0, False)], trees)
        street_trees(coll, rnd, s, off, 6.5, trees)


def env_oldtown(coll, pt, rnd):
    trees = pt.trees()[:3]
    for s in (-1, 1):
        off = base.TRACK2 if s > 0 else 0.0
        row(coll, pt, rnd, s, off, 9, [(0.75, "facade_machiya", 7.5, 9, True), (0.15, "facade_house", 7.0, 8, True),
                                      (0.1, "tree", 0, 0, False)], trees)


def env_country(coll, pt, rnd):
    paddy = pt("ground_paddy", (4, 8))
    trees = pt.trees()
    for s in (-1, 1):
        off = base.TRACK2 if s > 0 else 0.0
        board(coll, 40, P, (off + s * 25, P / 2, 0.03), (0, 0, 0), paddy)
        for y in (20.0, 80.0):
            block(coll, pt, off + s * rnd.uniform(34, 44), y + rnd.uniform(-8, 8), 14, 9, 6.0, "facade_farmhouse")
        for i in range(7):
            sp = trees[rnd.randrange(len(trees))]
            tree(coll, off + s * rnd.uniform(46, 60), rnd.uniform(0, P), sp, (7, 10))
        street_trees(coll, rnd, s, off, 6.0, trees[3:] or trees, every=40)


def env_seaside(coll, pt, rnd):
    sea = pt("sea_water", (10, 20))
    sand = pt("ground_sand", (2, 20))
    pines = pt.trees("pine")[:3] or pt.trees()
    # The sea right past a narrow beach, a little below the line.
    board(coll, 200, P, (-107, P / 2, -0.05), (0, 0, 0), sea)
    board(coll, 3.5, P, (-5.6, P / 2, 0.02), (0, 0, 0), sand)
    for i in range(6):
        tree(coll, -rnd.uniform(4.5, 6.5), rnd.uniform(0, P), pines[rnd.randrange(len(pines))], (7, 8))
    off = base.TRACK2
    row(coll, pt, rnd, 1, off, 10, [(0.6, "facade_house", 7.0, 8, True), (0.4, "tree", 0, 0, False)], pines)


def env_mountain(coll, pt, rnd):
    slope = pt("forest_slope", (6, 2))
    cedars = pt.trees()[3:] or pt.trees()
    for s in (-1, 1):
        off = base.TRACK2 if s > 0 else 0.0
        # A steep wooded slope rising away from the line.
        board(coll, 70, P, (off + s * 36, P / 2, 16.0), (0, s * math.radians(-28), math.pi / 2 * 0), slope)
        for i in range(10):
            tree(coll, off + s * rnd.uniform(6.5, 11), rnd.uniform(0, P), cedars[rnd.randrange(len(cedars))], (4, 10))


SCENES = {
    "city": (env_city, True),
    "town": (env_town, True),
    "oldtown": (env_oldtown, True),
    "country": (env_country, False),
    "seaside": (env_seaside, False),
    "mountain": (env_mountain, False),
}


def render_env(env):
    build, fence = SCENES[env]
    only = os.environ.get("PARTS")
    for part in (only.split(",") if only else (["day"] if QUICK else base.PARTS)):
        scene, cam = base.scene_base()
        # Several samples a pixel: far textures settle into their colours instead of
        # flickering one texel per pixel (the pack script brings back the hard pixels).
        scene.eevee.taa_render_samples = 8
        scene.render.filter_size = 1.0
        el, az, _ = SUN[part]
        sun_d = bpy.data.lights.new("sun", "SUN")
        sun_d.energy = 3.0
        sun = bpy.data.objects.new("sun", sun_d)
        sun.rotation_euler = (math.radians(90 - el), 0, math.radians(az))
        scene.collection.objects.link(sun)
        tile = bpy.data.collections.new("tile")
        line_bed(tile, base.TINT[part], fence=fence)
        build(tile, Paints(part), random.Random(4))
        base.lay(scene, tile)
        base.run(scene, cam, f"{env}_{part}", FRAMES)
        print("done", env, part, flush=True)


for env in ENVS:
    render_env(env)
