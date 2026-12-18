"""Builds the power-up models (stylized, clean PBR) and their inventory icons.

blender -b --factory-startup --python build_items.py
Outputs: game/assets/items/items.glb            (one root node per item: banana, banana_peel, drink, chili,
                                                 shield, sneakers, chocolate, ice, star)
         game/assets/items/icons/<item>.png     (256 px, transparent, studio-lit renders)
         blender/source/items/items.blend
All geometry is generated here (original work, no third-party meshes).
"""
import bpy
import bmesh
import math
from pathlib import Path
from mathutils import Vector, Matrix, Euler

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "game" / "assets" / "items"
ICONS = OUT / "icons"
BLEND = ROOT / "blender" / "source" / "items"
ITEMS = ["banana", "banana_peel", "drink", "chili", "shield", "sneakers", "chocolate", "ice", "star"]


# ---------------------------------------------------------------- materials

def mat(name, color, rough=0.5, metal=0.0, alpha=1.0, emit=None, emit_str=0.0, coat=0.0):
    m = bpy.data.materials.get(name)
    if m:
        return m
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes.get("Principled BSDF")
    b.inputs["Base Color"].default_value = (*color, 1.0)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    if coat > 0 and "Coat Weight" in b.inputs:
        b.inputs["Coat Weight"].default_value = coat
    if alpha < 1.0:
        b.inputs["Alpha"].default_value = alpha
        try:
            m.surface_render_method = "BLENDED"
        except Exception:
            m.blend_method = "BLEND"
    if emit:
        b.inputs["Emission Color"].default_value = (*emit, 1.0)
        b.inputs["Emission Strength"].default_value = emit_str
    m.diffuse_color = (*color, alpha)
    return m


def srgb(h):
    """'#rrggbb' -> linear rgb tuple"""
    h = h.lstrip("#")
    c = [int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4)]
    return tuple(((x + 0.055) / 1.055) ** 2.4 if x > 0.04045 else x / 12.92 for x in c)


# ---------------------------------------------------------------- object helpers

COL = None


def new_obj(name, bm, materials, parent, smooth=True):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    for m in materials:
        me.materials.append(m)
    for p in me.polygons:
        p.use_smooth = smooth
    ob = bpy.data.objects.new(name, me)
    COL.objects.link(ob)
    ob.parent = parent
    return ob


def bevel(ob, width, segs=3, limit="ANGLE"):
    md = ob.modifiers.new("Bevel", "BEVEL")
    md.width = width
    md.segments = segs
    md.limit_method = limit
    md.harden_normals = False
    return md


def subsurf(ob, levels=1):
    md = ob.modifiers.new("Subsurf", "SUBSURF")
    md.levels = levels
    md.render_levels = levels
    return md


def box(name, size, loc, parent, material, rot=(0, 0, 0), bev=0.0, segs=3, sub=0):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=Vector(size), verts=bm.verts)
    ob = new_obj(name, bm, [material], parent, smooth=bev > 0 or sub > 0)
    ob.location = loc
    ob.rotation_euler = rot
    if bev > 0:
        bevel(ob, bev, segs)
    if sub:
        subsurf(ob, sub)
    return ob


def cylinder(name, r, depth, loc, parent, material, segs=32, rot=(0, 0, 0), r2=None, bev=0.0):
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=segs, radius1=r, radius2=r if r2 is None else r2, depth=depth)
    ob = new_obj(name, bm, [material], parent)
    ob.location = loc
    ob.rotation_euler = rot
    if bev > 0:
        bevel(ob, bev, 3)
    return ob


def sphere(name, r, loc, parent, material, scale=(1, 1, 1), segs=24, rings=14):
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=segs, v_segments=rings, radius=r)
    bmesh.ops.scale(bm, vec=Vector(scale), verts=bm.verts)
    ob = new_obj(name, bm, [material], parent)
    ob.location = loc
    return ob


def sweep(name, path, radii, parent, materials, sides=10, profile=None, mat_at=None, flat=(1.0, 1.0), cap=True):
    """Tube along a polyline path. radii: per path point. profile: list of 2D points (unit) for the
    cross-section (default circle). mat_at(t) -> material index per segment. flat scales the section."""
    bm = bmesh.new()
    n = len(path)
    pts = [Vector(p) for p in path]
    prof = profile or [(math.cos(2 * math.pi * i / sides), math.sin(2 * math.pi * i / sides)) for i in range(sides)]
    rings = []
    up_ref = Vector((0, 0, 1))
    for i, p in enumerate(pts):
        if i == 0:
            tng = (pts[1] - pts[0]).normalized()
        elif i == n - 1:
            tng = (pts[-1] - pts[-2]).normalized()
        else:
            tng = (pts[i + 1] - pts[i - 1]).normalized()
        side = tng.cross(up_ref)
        if side.length < 1e-4:
            side = tng.cross(Vector((0, 1, 0)))
        side.normalize()
        nrm = side.cross(tng).normalized()
        r = max(radii[i], 0.0005)
        ring = [bm.verts.new(p + side * (x * r * flat[0]) + nrm * (y * r * flat[1])) for x, y in prof]
        rings.append(ring)
    m = len(prof)
    for i in range(n - 1):
        mi = mat_at((i + 0.5) / (n - 1)) if mat_at else 0
        for j in range(m):
            k = (j + 1) % m
            f = bm.faces.new([rings[i][j], rings[i][k], rings[i + 1][k], rings[i + 1][j]])
            f.material_index = mi
    if cap:
        f0 = bm.faces.new(list(reversed(rings[0])))
        f0.material_index = mat_at(0.0) if mat_at else 0
        f1 = bm.faces.new(rings[-1])
        f1.material_index = mat_at(1.0) if mat_at else 0
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return new_obj(name, bm, materials, parent)


def prism(name, outline, depth, loc, parent, material, rot=(0, 0, 0), bev=0.0):
    """Extrude a 2D outline (XY, CCW) along Z, centred on z=0."""
    bm = bmesh.new()
    top = [bm.verts.new((x, y, depth / 2)) for x, y in outline]
    bot = [bm.verts.new((x, y, -depth / 2)) for x, y in outline]
    bm.faces.new(top)
    bm.faces.new(list(reversed(bot)))
    n = len(outline)
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new([bot[i], bot[j], top[j], top[i]])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    ob = new_obj(name, bm, [material], parent, smooth=False)
    ob.location = loc
    ob.rotation_euler = rot
    if bev > 0:
        bevel(ob, bev, 2)
        ob.data.polygons.foreach_set("use_smooth", [True] * len(ob.data.polygons))
    return ob


def root(name):
    e = bpy.data.objects.new(name, None)
    e.empty_display_type = "PLAIN_AXES"
    COL.objects.link(e)
    return e


def arc(n, radius, a0, a1, center=(0, 0, 0), plane="xz"):
    pts = []
    for i in range(n + 1):
        a = a0 + (a1 - a0) * i / n
        if plane == "xz":
            pts.append((center[0] + math.cos(a) * radius, center[1], center[2] + math.sin(a) * radius))
        else:
            pts.append((center[0] + math.cos(a) * radius, center[1] + math.sin(a) * radius, center[2]))
    return pts


# ---------------------------------------------------------------- items (each ~0.4-0.55 m, origin at centre)

def build_banana():
    r = root("banana")
    yel = mat("banana_skin", srgb("#f7d23a"), 0.42)
    tip = mat("banana_tip", srgb("#5b3a1c"), 0.6)
    green = mat("banana_stem", srgb("#9bb53c"), 0.5)
    path = arc(22, 0.3, math.radians(200), math.radians(340), center=(0, 0, 0.26))
    n = len(path)
    radii = []
    for i in range(n):
        t = i / (n - 1)
        radii.append(0.012 + 0.055 * math.sin(math.pi * min(1.0, max(0.0, t * 1.05 - 0.02))) ** 0.55)
    penta = [(math.cos(2 * math.pi * i / 5 + 0.3), math.sin(2 * math.pi * i / 5 + 0.3)) for i in range(5)]
    ob = sweep("banana_body", path, radii, r, [yel, tip, green], profile=penta,
               mat_at=lambda t: 1 if t > 0.95 else (2 if t < 0.06 else 0))
    subsurf(ob, 2)
    # stalk at the start of the curve
    p0 = Vector(path[0])
    d = (Vector(path[0]) - Vector(path[1])).normalized()
    st = sweep("banana_stalk", [p0, p0 + d * 0.05, p0 + d * 0.08 + Vector((0, 0, 0.01))], [0.016, 0.014, 0.015], r, [green, tip],
               sides=6, mat_at=lambda t: 1 if t > 0.7 else 0)
    subsurf(st, 1)
    r.location = (0, 0, 0)
    return r


def build_banana_peel():
    r = root("banana_peel")
    yel = mat("banana_skin", srgb("#f7d23a"), 0.42)
    spot = mat("banana_spot", srgb("#8a5a22"), 0.6)
    inner = mat("banana_inner", srgb("#f6ecc0"), 0.7)
    tip = mat("banana_tip", srgb("#5b3a1c"), 0.6)
    flat_prof = [(math.cos(2 * math.pi * i / 10), math.sin(2 * math.pi * i / 10)) for i in range(10)]
    for k in range(4):
        a = k * math.pi / 2 + 0.35
        d = Vector((math.cos(a), math.sin(a), 0))
        pts, radii = [], []
        for i in range(9):
            t = i / 8
            out = 0.03 + 0.2 * t
            h = 0.085 * (1 - t) ** 1.6 + 0.014 + 0.035 * max(0.0, t - 0.75) ** 1.5 * 4
            p = d * out + Vector((0, 0, h))
            pts.append(p)
            radii.append(0.045 * (1 - 0.6 * t ** 1.5))
        ob = sweep(f"peel_flap_{k}", pts, radii, r, [yel, inner], profile=flat_prof, flat=(1.0, 0.34),
                   mat_at=lambda t: 0)
        subsurf(ob, 1)
        for s_i, s_t in enumerate((0.35, 0.62)):
            sp = d * (0.03 + 0.2 * s_t) + Vector((0, 0, 0.085 * (1 - s_t) ** 1.6 + 0.022))
            sphere(f"peel_spot_{k}_{s_i}", 0.012, sp, r, spot, scale=(1.4, 1.0, 0.35), segs=10, rings=6)
    stub = sweep("peel_stub", [(0, 0, 0.02), (0, 0, 0.1), (0.01, 0, 0.15)], [0.05, 0.035, 0.018], r, [inner, tip],
                 sides=5, mat_at=lambda t: 1 if t > 0.6 else 0)
    subsurf(stub, 1)
    return r


def build_drink():
    r = root("drink")
    silver = mat("can_silver", srgb("#c9ced4"), 0.28, 1.0)
    teal = mat("can_teal", srgb("#18b9a6"), 0.32, 0.6, coat=0.6)
    bolt = mat("can_bolt", srgb("#ffe14a"), 0.35, 0.0, emit=srgb("#ffd21a"), emit_str=0.6)
    dark = mat("can_dark", srgb("#173338"), 0.4, 0.5)
    h = 0.34
    rad = 0.1
    cylinder("can_bottom", rad * 0.86, 0.03, (0, 0, 0.015), r, silver, r2=rad)
    cylinder("can_body", rad, h - 0.07, (0, 0, 0.03 + (h - 0.07) / 2), r, teal)
    cylinder("can_band", rad * 1.005, 0.03, (0, 0, 0.06), r, dark)
    cylinder("can_neck", rad, 0.04, (0, 0, h - 0.02), r, silver, r2=rad * 0.82)
    cylinder("can_lid", rad * 0.82, 0.012, (0, 0, h + 0.006), r, silver)
    t = box("can_tab", (0.05, 0.03, 0.006), (0.02, 0, h + 0.016), r, silver, bev=0.006)
    # lightning bolt badge on the front (-Y)
    outline = [(-0.02, 0.07), (0.035, 0.07), (0.005, 0.012), (0.04, 0.012), (-0.03, -0.075), (-0.005, -0.015), (-0.04, -0.015)]
    prism("can_bolt_front", outline, 0.012, (0, -rad - 0.002, 0.17), r, bolt, rot=(math.radians(90), 0, 0), bev=0.003)
    prism("can_bolt_back", outline, 0.012, (0, rad + 0.002, 0.17), r, bolt, rot=(math.radians(-90), 0, math.pi), bev=0.003)
    for ob in r.children:
        ob.location.z -= h / 2
    return r


def build_chili():
    r = root("chili")
    red = mat("chili_red", srgb("#e0261b"), 0.22, coat=0.8)
    green = mat("chili_green", srgb("#3f8f2f"), 0.45)
    pts, radii = [], []
    for i in range(18):
        t = i / 17
        a = t * 1.9
        pts.append((math.sin(a) * 0.12 * t, 0, 0.2 - 0.42 * t + 0.1 * t * t))
        radii.append(0.075 * (1 - t ** 1.6) + 0.004)
    ob = sweep("chili_body", pts, radii, r, [red], sides=12)
    subsurf(ob, 1)
    cap = sphere("chili_calyx", 0.07, (0, 0, 0.215), r, green, scale=(1, 1, 0.45))
    subsurf(cap, 1)
    st = sweep("chili_stalk", [(0, 0, 0.23), (0.005, 0, 0.28), (0.03, 0, 0.31), (0.06, 0, 0.315)], [0.018, 0.016, 0.014, 0.013], r, [green], sides=8)
    subsurf(st, 1)
    return r


def build_shield():
    r = root("shield")
    blue = mat("shield_blue", srgb("#2f7fe0"), 0.3, 0.2, coat=0.8)
    rim = mat("shield_rim", srgb("#dfe6ee"), 0.25, 1.0)
    white = mat("shield_star", srgb("#ffffff"), 0.35, emit=srgb("#cfe6ff"), emit_str=0.4)
    d = sphere("shield_dome", 0.26, (0, 0, 0), r, blue, scale=(1, 0.3, 1), segs=40, rings=20)
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=False, segments=48, radius1=0.27, radius2=0.27, depth=0.05)
    rim_ob = new_obj("shield_rim", bm, [rim], r)
    rim_ob.rotation_euler = (math.radians(90), 0, 0)
    sol = rim_ob.modifiers.new("Solidify", "SOLIDIFY")
    sol.thickness = 0.03
    bevel(rim_ob, 0.008, 2)
    star = []
    for i in range(10):
        a = math.pi / 2 + i * math.pi / 5
        rr = 0.12 if i % 2 == 0 else 0.05
        star.append((math.cos(a) * rr, math.sin(a) * rr))
    prism("shield_emblem_f", star, 0.03, (0, -0.075, 0), r, white, rot=(math.radians(90), 0, 0), bev=0.006)
    prism("shield_emblem_b", star, 0.03, (0, 0.075, 0), r, white, rot=(math.radians(-90), 0, 0), bev=0.006)
    return r


def build_sneakers():
    r = root("sneakers")
    sole = mat("shoe_sole", srgb("#f4f1ea"), 0.6)
    upper = mat("shoe_upper", srgb("#ff7a1a"), 0.48)
    accent = mat("shoe_accent", srgb("#2a2f45"), 0.5)
    lace = mat("shoe_lace", srgb("#ffffff"), 0.7)
    flame = mat("shoe_flame", srgb("#ffd23a"), 0.4, emit=srgb("#ff9a1a"), emit_str=0.5)
    X90 = (math.radians(90), 0, 0)
    # side silhouette (x = length, toe at -x; y = height), extruded across the width
    up_o = [(-0.215, 0.045), (-0.2, 0.085), (-0.15, 0.11), (-0.06, 0.13), (0.06, 0.175), (0.13, 0.215), (0.2, 0.215),
            (0.225, 0.17), (0.225, 0.045)]
    ob = prism("shoe_upper", up_o, 0.13, (0, 0, 0), r, upper, rot=X90, bev=0.035)
    sole_o = [(-0.235, 0.0), (0.24, 0.0), (0.245, 0.03), (0.235, 0.055), (-0.22, 0.055), (-0.24, 0.035)]
    prism("shoe_sole", sole_o, 0.15, (0, 0, 0), r, sole, rot=X90, bev=0.018)
    stripe_o = [(-0.236, 0.008), (0.241, 0.008), (0.243, 0.02), (-0.238, 0.02)]
    prism("shoe_stripe", stripe_o, 0.155, (0, 0, 0), r, accent, rot=X90, bev=0.004)
    toe_o = [(-0.22, 0.05), (-0.205, 0.088), (-0.15, 0.108), (-0.12, 0.1), (-0.12, 0.05)]
    prism("shoe_toe", toe_o, 0.135, (0, 0, 0), r, sole, rot=X90, bev=0.02)
    heel_o = [(0.15, 0.05), (0.15, 0.2), (0.205, 0.205), (0.23, 0.17), (0.23, 0.05)]
    prism("shoe_heel", heel_o, 0.134, (0, 0, 0), r, accent, rot=X90, bev=0.02)
    # collar opening and tongue
    sphere("shoe_opening", 0.06, (0.155, 0, 0.212), r, accent, scale=(1.2, 0.85, 0.2))
    box("shoe_tongue", (0.09, 0.075, 0.025), (0.085, 0, 0.215), r, upper, rot=(0, math.radians(-30), 0), bev=0.011)
    for i in range(4):
        x = -0.04 + i * 0.038
        z = 0.14 + (x + 0.06) * 0.42
        box(f"shoe_lace_{i}", (0.016, 0.105, 0.012), (x, 0, z + 0.012), r, lace, rot=(0, math.radians(-22), 0), bev=0.005)
    flame_o = [(-0.08, -0.02), (0.05, -0.025), (0.09, 0.0), (0.03, 0.005), (0.06, 0.03), (-0.02, 0.01), (-0.05, 0.025)]
    prism("shoe_flame_l", flame_o, 0.01, (0.02, -0.071, 0.1), r, flame, rot=X90, bev=0.003)
    prism("shoe_flame_r", flame_o, 0.01, (0.02, 0.071, 0.1), r, flame, rot=(math.radians(-90), 0, math.pi), bev=0.003)
    for o in r.children:
        o.location.z -= 0.11
    return r

def build_chocolate():
    r = root("chocolate")
    choc = mat("choc", srgb("#5a3220"), 0.42)
    wrap = mat("choc_wrap", srgb("#7a2cc4"), 0.4, 0.3, coat=0.5)
    foil = mat("choc_foil", srgb("#e8c35a"), 0.25, 1.0)
    W, D, H = 0.38, 0.17, 0.03
    box("choc_slab", (W, D, H), (0, 0, 0), r, choc, bev=0.006)
    nx, ny = 5, 3
    for i in range(nx):
        for j in range(ny):
            x = -W / 2 + (i + 0.5) * W / nx
            y = -D / 2 + (j + 0.5) * D / ny
            if x > W / 2 - 0.15:
                continue
            box(f"choc_sq_{i}_{j}", (W / nx - 0.012, D / ny - 0.012, 0.018), (x, y, H / 2 + 0.006), r, choc, bev=0.006, segs=2)
    box("choc_wrapper", (0.16, D + 0.014, H + 0.03), (W / 2 - 0.07, 0, 0.004), r, wrap, bev=0.008)
    box("choc_foil", (0.02, D + 0.016, H + 0.032), (W / 2 - 0.155, 0, 0.004), r, foil, bev=0.004)
    stripe = [(-0.04, -0.012), (0.04, -0.012), (0.04, 0.012), (-0.04, 0.012)]
    prism("choc_label", stripe, 0.004, (W / 2 - 0.07, 0, H / 2 + 0.021), r, foil, bev=0.002)
    r.rotation_euler = (math.radians(70), 0, 0)
    return r


def build_ice():
    r = root("ice")
    ice = mat("ice_shell", srgb("#a8e4ff"), 0.06, 0.0, alpha=0.62, emit=srgb("#6fcaff"), emit_str=0.15)
    core = mat("ice_core", srgb("#ffffff"), 0.4, 0.0, alpha=0.5)
    box("ice_cube", (0.26, 0.26, 0.26), (0, 0, 0), r, ice, bev=0.04, segs=4)
    box("ice_core", (0.15, 0.15, 0.15), (0.01, -0.01, 0.0), r, core, rot=(0.3, 0.5, 0.2), bev=0.03, segs=2)
    for i, (x, y, z) in enumerate([(0.08, -0.131, 0.05), (-0.06, -0.131, -0.07), (0.131, 0.04, 0.08)]):
        sphere(f"ice_bubble_{i}", 0.012, (x, y, z), r, core, segs=8, rings=6)
    r.rotation_euler = (math.radians(12), math.radians(-8), math.radians(20))
    return r


def build_star():
    r = root("star")
    gold = mat("star_gold", srgb("#ffc21a"), 0.22, 1.0, emit=srgb("#ffb000"), emit_str=0.35)
    bm = bmesh.new()
    outline = []
    for i in range(10):
        a = math.pi / 2 + i * math.pi / 5
        rr = 0.26 if i % 2 == 0 else 0.115
        outline.append((math.cos(a) * rr, math.sin(a) * rr))
    depth = 0.035
    ring_f = [bm.verts.new((x, -depth, y)) for x, y in outline]
    ring_b = [bm.verts.new((x, depth, y)) for x, y in outline]
    cf = bm.verts.new((0, -0.09, 0))
    cb = bm.verts.new((0, 0.09, 0))
    n = len(outline)
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new([cf, ring_f[j], ring_f[i]])
        bm.faces.new([cb, ring_b[i], ring_b[j]])
        bm.faces.new([ring_f[i], ring_f[j], ring_b[j], ring_b[i]])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    ob = new_obj("star_body", bm, [gold], r, smooth=False)
    bevel(ob, 0.006, 2)
    return r


BUILDERS = {"banana": build_banana, "banana_peel": build_banana_peel, "drink": build_drink, "chili": build_chili,
            "shield": build_shield, "sneakers": build_sneakers, "chocolate": build_chocolate, "ice": build_ice, "star": build_star}


# ---------------------------------------------------------------- icons

def setup_studio():
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 48
    try:
        scene.cycles.use_denoising = True
    except Exception:
        pass
    scene.render.film_transparent = True
    scene.render.resolution_x = 256
    scene.render.resolution_y = 256
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.view_settings.view_transform = "Standard"
    scene.view_settings.look = "None"
    world = bpy.data.worlds.new("Studio")
    world.use_nodes = True
    bg = world.node_tree.nodes.get("Background")
    bg.inputs[0].default_value = (0.9, 0.92, 1.0, 1)
    bg.inputs[1].default_value = 0.55
    scene.world = world
    lights = []
    for name, loc, energy, size, col in [("key", (-1.2, -1.6, 1.6), 260, 1.2, (1, 0.95, 0.88)),
                                         ("fill", (1.6, -1.0, 0.4), 90, 1.5, (0.85, 0.9, 1.0)),
                                         ("rim", (0.6, 1.6, 1.4), 220, 0.8, (1, 1, 1))]:
        ld = bpy.data.lights.new(name, "AREA")
        ld.energy = energy
        ld.size = size
        ld.color = col
        lo = bpy.data.objects.new(name, ld)
        lo.location = loc
        direction = -Vector(loc)
        lo.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
        scene.collection.objects.link(lo)
        lights.append(lo)
    cam_d = bpy.data.cameras.new("IconCam")
    cam_d.type = "ORTHO"
    cam = bpy.data.objects.new("IconCam", cam_d)
    scene.collection.objects.link(cam)
    scene.camera = cam
    return cam, lights


def world_bounds(r):
    dg = bpy.context.evaluated_depsgraph_get()
    lo = Vector((1e9, 1e9, 1e9))
    hi = Vector((-1e9, -1e9, -1e9))
    for ob in r.children_recursive:
        if ob.type != "MESH":
            continue
        ev = ob.evaluated_get(dg)
        for c in ev.bound_box:
            w = ev.matrix_world @ Vector(c)
            lo = Vector(map(min, lo, w))
            hi = Vector(map(max, hi, w))
    return lo, hi


def render_icons(roots, cam):
    ICONS.mkdir(parents=True, exist_ok=True)
    for name, r in roots.items():
        for other in roots.values():
            hide = other is not r
            for ob in [other] + list(other.children_recursive):
                ob.hide_render = hide
        lo, hi = world_bounds(r)
        c = (lo + hi) / 2
        size = max(hi - lo)
        d = Vector((0.55, -1.0, 0.55)).normalized()
        cam.location = c + d * 3.0
        cam.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler()
        cam.data.ortho_scale = size * 1.32
        bpy.context.scene.cycles.samples = 256 if name == "ice" else 64
        bpy.context.scene.render.filepath = str(ICONS / f"{name}.png")
        bpy.ops.render.render(write_still=True)
    for r in roots.values():
        for ob in [r] + list(r.children_recursive):
            ob.hide_render = False


def main():
    global COL
    bpy.ops.wm.read_factory_settings(use_empty=True)
    COL = bpy.context.scene.collection
    roots = {}
    for i, name in enumerate(ITEMS):
        r = BUILDERS[name]()
        roots[name] = r
    # spread out for the .blend (the GLB keeps them side by side; Godot resets each root transform)
    for i, name in enumerate(ITEMS):
        roots[name].location.x += i * 0.8
    OUT.mkdir(parents=True, exist_ok=True)
    BLEND.mkdir(parents=True, exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=str(OUT / "items.glb"), export_format="GLB", export_yup=True, export_apply=True,
                              export_animations=False, export_materials="EXPORT")
    cam, _ = setup_studio()
    render_icons(roots, cam)
    bpy.ops.wm.save_as_mainfile(filepath=str(BLEND / "items.blend"))
    print("ITEMS BUILT:", ", ".join(ITEMS))


main()
