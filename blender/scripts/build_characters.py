"""Build the playable Cheeky Chase characters from the CC0 Quaternius Universal Base Characters.

Clothing is generated from the body topology so it inherits the body's skin weights
(no re-weighting, deforms exactly with the body). Garments are inflated, smoothed to
remove anatomical detail, pushed out of the body with a BVH, get hem/cuff trims,
and the body faces they fully cover are removed (no poke-through, fewer triangles).

Run:  blender -b --factory-startup --python build_characters.py
Output: game/assets/characters/<id>.glb  and  blender/source/characters/<id>.blend
"""
import bpy, bmesh, math, os, sys
from mathutils import Vector, Matrix
from mathutils.bvhtree import BVHTree

ROOT = r"C:\Users\ASUS\CheekyChase"
SRC = ROOT + r"\_downloads\ubc\x\Universal_Base_Characters"
BODY_FILES = {
    "M": SRC + r"\Base Characters\Godot - UE\Superhero_Male_FullBody.gltf",
    "F": SRC + r"\Base Characters\Godot - UE\Superhero_Female_FullBody.gltf",
}
SKIN_TEX = {
    ("M", "light"): SRC + r"\Base Characters\Textures\T_Superhero_Male_Ligh.png",
    ("M", "dark"): SRC + r"\Base Characters\Textures\T_Superhero_Male_Dark.png",
    ("F", "light"): SRC + r"\Base Characters\Textures\T_Superhero_Female_Light_BaseColor.png",
    ("F", "dark"): SRC + r"\Base Characters\Textures\T_Superhero_Female_Dark_BaseColor.png",
}
HAIR_DIR = SRC + r"\Hairstyles\Rigged to Head Bone\glTF (Godot -Unreal)"
OUT_GLB = ROOT + r"\game\assets\characters"
OUT_BLEND = ROOT + r"\blender\source\characters"

# ---------------------------------------------------------------- character roster (all adults)
CHARACTERS = [
    dict(id="dez", sex="M", skin="dark", hair=["Hair_Buzzed", "Hair_Beard"],
         garments=[("hoodie", "Top"), ("pants", "Bottom"), ("sneakers", "Shoes")], acc=["beanie", "hood"]),
    dict(id="margo", sex="F", skin="light", hair=["Hair_Buns"],
         garments=[("track_jacket", "Top"), ("track_pants", "Bottom"), ("sneakers", "Shoes")], acc=["whistle"]),
    dict(id="tommy", sex="M", skin="light", hair=["Hair_Buzzed"],
         garments=[("tee", "Top"), ("shorts", "Bottom"), ("socks", "Socks"), ("sneakers", "Shoes")], acc=["cap"]),
    dict(id="priya", sex="F", skin="dark", hair=["Hair_Long"],
         garments=[("longsleeve", "Top"), ("pants", "Bottom"), ("sneakers", "Shoes")], acc=["glasses"]),
    dict(id="kofi", sex="M", skin="dark", hair=["Hair_SimpleParted", "Hair_Beard"],
         garments=[("tee", "Top"), ("vest", "Vest"), ("cargo_shorts", "Bottom"), ("socks", "Socks"), ("sneakers", "Shoes")],
         acc=["glasses"]),
    dict(id="ruth", sex="F", skin="light", hair=["Hair_BuzzedFemale"],
         garments=[("hoodie", "Top"), ("pants", "Bottom"), ("sneakers", "Shoes")], acc=["headband"]),
]

TORSO = {"pelvis", "spine_01", "spine_02", "spine_03", "clavicle_l", "clavicle_r"}
NECKHEAD = {"neck_01", "Head"}
UPPERARM = {"upperarm_l", "upperarm_r"}
LOWERARM = {"lowerarm_l", "lowerarm_r"}
THIGH = {"thigh_l", "thigh_r"}
CALF = {"calf_l", "calf_r"}
FOOT = {"foot_l", "foot_r", "ball_l", "ball_r", "ball_leaf_l", "ball_leaf_r"}


def log(*a):
    print("[chars]", *a, flush=True)


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def import_gltf(path):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=path)
    return [o for o in bpy.data.objects if o not in before]


def set_active(o):
    bpy.ops.object.select_all(action="DESELECT")
    o.select_set(True)
    bpy.context.view_layer.objects.active = o


# ---------------------------------------------------------------- per-vertex analysis
class BodyInfo:
    def __init__(self, body, arm):
        self.body = body
        self.arm = arm
        me = body.data
        gnames = {g.index: g.name for g in body.vertex_groups}
        self.w = []
        for v in me.vertices:
            d = {}
            for g in v.groups:
                n = gnames.get(g.group)
                if n:
                    d[n] = d.get(n, 0.0) + g.weight
            self.w.append(d)
        mw = arm.matrix_world
        self.bone_head = {b.name: mw @ b.head_local for b in arm.data.bones}
        self.bone_tail = {b.name: mw @ b.tail_local for b in arm.data.bones}
        self.co = [body.matrix_world @ v.co for v in me.vertices]
        self.pelvis_z = self.bone_head["pelvis"].z
        self.spine1_z = self.bone_head["spine_01"].z
        # forward = direction from heel to toes
        fwd = self.bone_head["ball_l"] - self.bone_head["foot_l"]
        fwd.z = 0
        self.fwd = fwd.normalized()

    def wsum(self, i, names):
        d = self.w[i]
        return sum(d.get(n, 0.0) for n in names)

    def along(self, i, bone_base):
        """0..1 parameter along the limb bone the vertex mostly belongs to (side-specific)."""
        d = self.w[i]
        side = "l" if d.get(bone_base + "_l", 0) >= d.get(bone_base + "_r", 0) else "r"
        b = f"{bone_base}_{side}"
        h, t = self.bone_head[b], self.bone_tail[b]
        seg = t - h
        return (self.co[i] - h).dot(seg) / max(seg.length_squared, 1e-8)


def region_mask(info, spec):
    """Return per-vertex bool for a garment spec."""
    n = len(info.co)
    out = [False] * n
    for i in range(n):
        z = info.co[i].z
        torso = info.wsum(i, TORSO)
        neck = info.wsum(i, NECKHEAD)
        ua = info.wsum(i, UPPERARM)
        la = info.wsum(i, LOWERARM)
        hand = sum(v for k, v in info.w[i].items() if k.startswith(("hand", "index", "middle", "ring", "pinky", "thumb")))
        th = info.wsum(i, THIGH)
        ca = info.wsum(i, CALF)
        ft = info.wsum(i, FOOT)
        kind = spec["kind"]
        if kind == "top":
            if neck > 0.25 or hand > 0.2 or ca > 0.05 or (th > 0.6 and z < info.pelvis_z - 0.12):
                continue
            if z < spec["hem_z"]:
                continue
            if ua + la > 0.5:
                if la > 0.5:
                    t = info.along(i, "lowerarm")
                    ok = spec["sleeve"] >= 1.0 + t * 0.92
                else:
                    t = info.along(i, "upperarm")
                    ok = spec["sleeve"] >= t
                if not ok:
                    continue
            elif spec.get("sleeveless") and ua > 0.3:
                continue
            out[i] = True
        elif kind == "bottom":
            if torso > 0.5 and z > spec["waist_z"]:
                continue
            if ua + la + hand + neck > 0.1 or ft > 0.25:
                continue
            if th + ca + info.wsum(i, {"pelvis"}) < 0.5 and z > spec["waist_z"] - 0.02:
                continue
            if ca > 0.5:
                if spec["leg"] < 1.0:
                    continue
                t = info.along(i, "calf")
                if t > spec["leg"] - 1.0:
                    continue
            elif th > 0.5 and spec["leg"] < 1.0:
                t = info.along(i, "thigh")
                if t > spec["leg"]:
                    continue
            out[i] = True
        elif kind == "shoes":
            if ft > 0.3:
                out[i] = True
            elif ca > 0.5 and info.along(i, "calf") > spec["collar"]:
                out[i] = True
        elif kind == "socks":
            if ca > 0.5 and spec["lo"] < info.along(i, "calf") <= 0.97:
                out[i] = True
            elif ft > 0.3:
                out[i] = True
    return out


# ---------------------------------------------------------------- garment construction
def ensure_mat(name, color, rough=0.85):
    m = bpy.data.materials.get(name)
    if m is None:
        m = bpy.data.materials.new(name)
        m.use_nodes = True
        bsdf = m.node_tree.nodes.get("Principled BSDF")
        if bsdf:
            bsdf.inputs["Base Color"].default_value = (*color, 1.0)
            bsdf.inputs["Roughness"].default_value = rough
    return m


def duplicate_faces(body, face_mask, name):
    set_active(body)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_mode(type="FACE")
    bpy.ops.mesh.select_all(action="DESELECT")
    bpy.ops.object.mode_set(mode="OBJECT")
    for p in body.data.polygons:
        p.select = face_mask[p.index]
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.duplicate()
    bpy.ops.mesh.separate(type="SELECTED")
    bpy.ops.object.mode_set(mode="OBJECT")
    new = [o for o in bpy.context.selected_objects if o is not body][0]
    new.name = name
    new.data.name = name
    return new


def body_bvh(body):
    bm = bmesh.new()
    bm.from_mesh(body.data)
    bm.transform(body.matrix_world)
    bvh = BVHTree.FromBMesh(bm)
    bm.free()
    return bvh


LIMB_KEYS = {
    "torso": TORSO | NECKHEAD,
    "arm_l": {"upperarm_l", "lowerarm_l", "hand_l"},
    "arm_r": {"upperarm_r", "lowerarm_r", "hand_r"},
    "leg_l": {"thigh_l", "calf_l"},
    "leg_r": {"thigh_r", "calf_r"},
    "foot_l": {"foot_l", "ball_l", "ball_leaf_l"},
    "foot_r": {"foot_r", "ball_r", "ball_leaf_r"},
}


def limb_axes(info):
    bh, bt = info.bone_head, info.bone_tail
    return {
        "torso": (bh["pelvis"], Vector((0, 0, 1))),
        "arm_l": (bh["upperarm_l"], (bt["lowerarm_l"] - bh["upperarm_l"]).normalized()),
        "arm_r": (bh["upperarm_r"], (bt["lowerarm_r"] - bh["upperarm_r"]).normalized()),
        "leg_l": (bh["thigh_l"], (bt["calf_l"] - bh["thigh_l"]).normalized()),
        "leg_r": (bh["thigh_r"], (bt["calf_r"] - bh["thigh_r"]).normalized()),
        "foot_l": (bh["foot_l"], (bt["ball_l"] - bh["foot_l"]).normalized()),
        "foot_r": (bh["foot_r"], (bt["ball_r"] - bh["foot_r"]).normalized()),
    }


def _hull2d(pts):
    pts = sorted(set(pts))
    if len(pts) < 3:
        return pts
    def cross(o, a, b):
        return (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0])
    lo, up = [], []
    for p in pts:
        while len(lo) >= 2 and cross(lo[-2], lo[-1], p) <= 0:
            lo.pop()
        lo.append(p)
    for p in reversed(pts):
        while len(up) >= 2 and cross(up[-2], up[-1], p) <= 0:
            up.pop()
        up.append(p)
    return lo[:-1] + up[:-1]


def _ray_hull(hull, d):
    """Distance from origin along unit dir d to the hull boundary (origin assumed inside)."""
    best = 0.0
    n = len(hull)
    for i in range(n):
        a, b = hull[i], hull[(i + 1) % n]
        ex, ey = b[0] - a[0], b[1] - a[1]
        den = d[0] * ey - d[1] * ex
        if abs(den) < 1e-12:
            continue
        t = (a[0] * ey - a[1] * ex) / den
        s = (a[0] * d[1] - a[1] * d[0]) / den
        if t > 0 and -1e-6 <= s <= 1 + 1e-6:
            best = max(best, t)
    return best


def drape(obj, info, hull_fac=1.0, drape_keep=None, drape_keys=("torso", "leg_l", "leg_r"),
          drape_from=None, bin_size=0.02, sectors=32):
    """Cloth-like silhouette: per slice convex hull around each limb axis (bridges concavities,
    hides muscles/toes), optionally 'hanging' so a slice is never much narrower than the one above."""
    me = obj.data
    gnames = {g.index: g.name for g in obj.vertex_groups}
    axes = limb_axes(info)
    mw = obj.matrix_world
    mwi = mw.inverted()
    groups = {}
    for v in me.vertices:
        sums = {}
        for g in v.groups:
            n = gnames.get(g.group)
            for k, bones in LIMB_KEYS.items():
                if n in bones:
                    sums[k] = sums.get(k, 0) + g.weight
        if not sums:
            continue
        k = max(sums, key=sums.get)
        groups.setdefault(k, []).append(v.index)
    for k, idxs in groups.items():
        origin, ax = axes[k]
        u = ax.cross(Vector((0, 1, 0)) if abs(ax.y) < 0.9 else Vector((1, 0, 0))).normalized()
        w = ax.cross(u).normalized()
        bins = {}
        data = {}
        for i in idxs:
            p = mw @ me.vertices[i].co - origin
            t = p.dot(ax)
            b = int(math.floor(t / bin_size))
            q = (p.dot(u), p.dot(w))
            data[i] = (t, b, q)
            bins.setdefault(b, []).append(i)
        # hull + per-sector target radius per bin
        R = {}
        cen = {}
        for b, ids in bins.items():
            pts = [data[i][2] for i in ids]
            cx = sum(p[0] for p in pts) / len(pts)
            cy = sum(p[1] for p in pts) / len(pts)
            cen[b] = (cx, cy)
            hull = _hull2d([(p[0] - cx, p[1] - cy) for p in pts])
            rs = []
            for s in range(sectors):
                a = 2 * math.pi * s / sectors
                rs.append(_ray_hull(hull, (math.cos(a), math.sin(a))) if len(hull) >= 3 else 0.0)
            R[b] = rs
        if drape_keep and k in drape_keys:
            # walk from the top of the garment downward (torso: decreasing t, legs: increasing t)
            order = sorted(R.keys(), reverse=(k == "torso"))
            prev = None
            for b in order:
                if prev is not None and (drape_from is None or k != "torso" or (b * bin_size + origin.z) < drape_from):
                    R[b] = [max(r, pr * drape_keep) for r, pr in zip(R[b], R[prev])]
                prev = b
        for i, (t, b, q) in data.items():
            cx, cy = cen[b]
            dx, dy = q[0] - cx, q[1] - cy
            r = math.hypot(dx, dy)
            if r < 1e-6:
                continue
            a = math.atan2(dy, dx) % (2 * math.pi)
            s = int(round(a / (2 * math.pi) * sectors)) % sectors
            target = max(R[b][s], r)
            nr = r + (target - r) * hull_fac
            nq = (cx + dx / r * nr, cy + dy / r * nr)
            p = origin + ax * t + u * nq[0] + w * nq[1]
            me.vertices[i].co = mwi @ p
    me.update()


def vertex_keys(obj):
    gnames = {g.index: g.name for g in obj.vertex_groups}
    out = {}
    for v in obj.data.vertices:
        sums = {}
        for g in v.groups:
            n = gnames.get(g.group)
            for k, bones in LIMB_KEYS.items():
                if n in bones:
                    sums[k] = sums.get(k, 0) + g.weight
        if sums:
            out[v.index] = max(sums, key=sums.get)
    return out


def flatten_openings(obj, info, gather=0.0, gather_band=0.05, skip_neck=False):
    """Make every opening (hem, cuffs, waist, neckline) a clean planar ring perpendicular to its limb axis.
    Optionally gather the band above a torso hem toward the body (ribbed hoodie hem)."""
    me = obj.data
    keys = vertex_keys(obj)
    axes = limb_axes(info)
    bm = bmesh.new()
    bm.from_mesh(me)
    bm.verts.ensure_lookup_table()
    mw = obj.matrix_world
    mwi = mw.inverted()
    bverts = {v for v in bm.verts if v.is_boundary}
    seen = set()
    loops = []
    openings = []
    for v in bverts:
        if v in seen:
            continue
        comp, stack = [], [v]
        seen.add(v)
        while stack:
            x = stack.pop()
            comp.append(x)
            for e in x.link_edges:
                if e.is_boundary:
                    o = e.other_vert(x)
                    if o not in seen:
                        seen.add(o)
                        stack.append(o)
        loops.append(comp)
    for comp in loops:
        if len(comp) < 6:
            continue
        ks = {}
        for v in comp:
            k = keys.get(v.index)
            if k:
                ks[k] = ks.get(k, 0) + 1
        if not ks:
            continue
        k = max(ks, key=ks.get)
        if ks[k] < 0.8 * len(comp):
            log(f"    opening skipped (mixed {ks})")
            continue  # mixed loop (e.g. two openings touching at a vertex): leave as is
        origin, ax = axes[k]
        ts = [((mw @ v.co) - origin).dot(ax) for v in comp]
        if max(ts) - min(ts) > 0.16:
            log(f"    opening skipped ({k} spread {max(ts) - min(ts):.3f}, n={len(comp)})")
            continue
        log(f"    opening {k} n={len(comp)} spread {max(ts) - min(ts):.3f}")
        ts_sorted = sorted(ts)
        tm = ts_sorted[len(ts) // 2]
        is_neck = k == "torso" and tm > (info.bone_head["spine_03"].z - origin.z)
        if is_neck and skip_neck:
            continue
        target = tm
        # which side of the opening the garment lies on
        inner = [((mw @ v.co) - origin).dot(ax) for v in bm.verts if keys.get(v.index) == k]
        sign = 1.0 if (sum(inner) / max(len(inner), 1)) > target else -1.0
        openings.append((k, origin, ax, target, sign, is_neck))
        disp = {}
        for v, t in zip(comp, ts):
            d = max(-0.04, min(0.04, target - t))
            disp[v] = d
        # feather the displacement 3 rings into the garment
        frontier = dict(disp)
        done = set(disp)
        for ring_i in range(1, 4):
            nxt = {}
            for v, d in frontier.items():
                for e in v.link_edges:
                    o = e.other_vert(v)
                    if o not in done:
                        nxt.setdefault(o, []).append(d)
            frontier = {o: sum(ds) / len(ds) for o, ds in nxt.items()}
            for o, d in frontier.items():
                disp[o] = d * (1.0 - ring_i / 4.0)
                done.add(o)
        for v, d in disp.items():
            v.co = mwi @ ((mw @ v.co) + ax * d)
        if gather > 0 and k == "torso" and not is_neck:
            # pull the band above the hem toward the axis
            ring_c = sum(((mw @ v.co) for v in comp), Vector()) / len(comp)
            for v in bm.verts:
                if keys.get(v.index) != "torso":
                    continue
                w = mw @ v.co
                dt = (w - origin).dot(ax) - target
                if 0 <= dt < gather_band:
                    f = gather * (1.0 - dt / gather_band)
                    radial = w - (ring_c + ax * ((w - ring_c).dot(ax)))
                    v.co = mwi @ (w - radial * f)
    bm.to_mesh(me)
    bm.free()
    me.update()
    return openings


def shape_garment(obj, bvh, thickness, smooth_iters, smooth_fac=0.5, min_off=None, rim=0.006,
                  trim_rings=2, flatten_sole=False, info=None, drape_cfg=None, gather=0.0,
                  bands=(0.045, 0.03, 0.015)):
    """Inflate, drape, smooth, push out of the body; extrude a rim inwards at openings; tag trims."""
    min_off = thickness if min_off is None else min_off
    me = obj.data
    bm = bmesh.new()
    bm.from_mesh(me)
    bm.verts.ensure_lookup_table()
    mw = obj.matrix_world
    mwi = mw.inverted()
    bm.normal_update()
    for v in bm.verts:
        v.co = v.co + v.normal * thickness
    if drape_cfg is not None:
        bm.to_mesh(me)
        drape(obj, info, **drape_cfg)
        openings = flatten_openings(obj, info, gather=gather)
        vkeys = vertex_keys(obj)
        bm.free()
        bm = bmesh.new()
        bm.from_mesh(me)
        bm.verts.ensure_lookup_table()
    boundary = {v for v in bm.verts if v.is_boundary}
    for _ in range(smooth_iters):
        newco = {}
        for v in bm.verts:
            nb = [e.other_vert(v) for e in v.link_edges]
            if not nb:
                continue
            avg = sum((n.co for n in nb), Vector()) / len(nb)
            if v in boundary:
                # smooth boundaries only along the boundary loop
                bn = [n for n in nb if n in boundary]
                if len(bn) == 2:
                    avg = (bn[0].co + bn[1].co) * 0.5
                    newco[v] = v.co.lerp(avg, smooth_fac * 0.5)
                continue
            newco[v] = v.co.lerp(avg, smooth_fac)
        for v, c in newco.items():
            v.co = c
        # keep outside the body every iteration
        for v in bm.verts:
            wco = mw @ v.co
            loc, nrm, _, _ = bvh.find_nearest(wco)
            if loc is None:
                continue
            d = (wco - loc).dot(nrm)
            if d < min_off:
                v.co = mwi @ (wco + nrm * (min_off - d))
    if flatten_sole:
        zs = [(mw @ v.co).z for v in bm.verts]
        zmin = min(zs)
        for v in bm.verts:
            w = mw @ v.co
            if w.z < zmin + 0.035:
                w.z = max(zmin - 0.012, w.z - 0.018)
                v.co = mwi @ w
    # trims: faces within N rings of an opening
    bm.normal_update()
    ring = set(boundary)
    frontier = set(boundary)
    for _ in range(max(trim_rings - 1, 0)):
        nxt = set()
        for v in frontier:
            for e in v.link_edges:
                o = e.other_vert(v)
                if o not in ring:
                    nxt.add(o)
        ring |= nxt
        frontier = nxt
    # per-vertex trim value (stored in vertex colour G; the in-game cloth shader thresholds it at 0.5,
    # giving straight hem/cuff/collar lines independent of triangle layout)
    ring_idx = {v.index for v in ring}
    tl = bm.verts.layers.float.new("trimv")   # invalidates old BMVert refs
    bm.verts.ensure_lookup_table()
    ring = {bm.verts[i] for i in ring_idx}
    for v in bm.verts:
        v[tl] = 1.0
    if trim_rings > 0:
        if drape_cfg is not None and openings:
            for v in bm.verts:
                k = vkeys.get(v.index)
                c = mw @ v.co
                best = 1.0
                for (ok, origin, ax, target, sign, is_neck) in openings:
                    if ok != k:
                        continue
                    band = bands[2] if is_neck else (bands[0] if k == "torso" else bands[1])
                    d = ((c - origin).dot(ax) - target) * sign
                    best = min(best, max(0.0, min(1.0, (d - band) / 0.012 + 0.5)))
                v[tl] = best
        else:
            for v in ring:
                v[tl] = 0.0
    if False:
            for f in bm.faces:
                if any(v in ring for v in f.verts):
                    f.material_index = 1
    # rim: extrude open edges inwards so openings have thickness
    if rim > 0:
        bedges = [e for e in bm.edges if e.is_boundary]
        if bedges:
            res = bmesh.ops.extrude_edge_only(bm, edges=bedges)
            nv = [g for g in res["geom"] if isinstance(g, bmesh.types.BMVert)]
            bm.normal_update()
            for v in nv:
                # inward = average normal of the adjacent original faces
                n = Vector()
                for f in v.link_faces:
                    n += f.normal
                v.co = v.co - (n.normalized() if n.length > 0 else Vector()) * rim
                v[tl] = 0.0
    bm.to_mesh(me)
    bm.free()
    me.update()
    write_trim_colors(obj)


def smooth_weights(obj, iters=6, fac=0.5, max_influences=4):
    """Laplacian smoothing of skin weights so cloth deforms smoothly (no jagged hems in poses)."""
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    dl = bm.verts.layers.deform.active
    if dl is None:
        bm.free()
        return
    for _ in range(iters):
        new = {}
        for v in bm.verts:
            nb = [e.other_vert(v) for e in v.link_edges]
            if not nb:
                continue
            acc = {}
            for n in nb:
                for g, w in n[dl].items():
                    acc[g] = acc.get(g, 0.0) + w / len(nb)
            cur = dict(v[dl].items())
            res = {g: cur.get(g, 0.0) * (1 - fac) + acc.get(g, 0.0) * fac for g in set(acc) | set(cur)}
            top = sorted(res.items(), key=lambda x: -x[1])[:max_influences]
            s = sum(w for _, w in top) or 1.0
            new[v] = {g: w / s for g, w in top if w / s > 0.002}
        for v, d in new.items():
            dv = v[dl]
            dv.clear()
            for g, w in d.items():
                dv[g] = w
    bm.to_mesh(obj.data)
    bm.free()


def write_trim_colors(obj):
    me = obj.data
    tv = me.attributes.get("trimv")
    if tv is None or not me.color_attributes:
        return
    vals = [d.value for d in tv.data]
    for attr in me.color_attributes:
        if attr.domain == "CORNER":
            for l in me.loops:
                attr.data[l.index].color = (1.0, vals[l.vertex_index], 1.0, 1.0)
        else:
            for i, val in enumerate(vals):
                attr.data[i].color = (1.0, val, 1.0, 1.0)
    me.attributes.remove(me.attributes["trimv"])


def tag_faces(obj, info_fn, mat_index):
    """Assign mat_index to faces whose center satisfies info_fn(world_center)."""
    mw = obj.matrix_world
    for p in obj.data.polygons:
        if info_fn(mw @ p.center, p):
            p.material_index = mat_index


def clean_face_mask(body, info, fmask, allowed, max_hole=600, min_island=60):
    """Fill enclosed holes in a garment face selection and drop tiny islands.
    Hole components that touch a vertex dominated by a non-garment bone (hands, head, feet...) are kept open."""
    me = body.data
    bm = bmesh.new()
    bm.from_mesh(me)
    bm.faces.ensure_lookup_table()
    gnames = {g.index: g.name for g in body.vertex_groups}
    protected_v = set()
    for v in me.vertices:
        best, bw = None, 0.0
        for g in v.groups:
            if g.weight > bw:
                best, bw = gnames.get(g.group), g.weight
        if best is not None and best not in allowed:
            protected_v.add(v.index)

    def comps(val):
        seen, out = set(), []
        for f in bm.faces:
            if fmask[f.index] == val and f.index not in seen:
                stack, comp = [f], []
                seen.add(f.index)
                while stack:
                    x = stack.pop()
                    comp.append(x)
                    for e in x.edges:
                        for y in e.link_faces:
                            if fmask[y.index] == val and y.index not in seen:
                                seen.add(y.index)
                                stack.append(y)
                out.append(comp)
        return out
    # morphological closing: fill notches (faces with >=2 selected edge-neighbours), then trim spikes
    prot_f = [any(v.index in protected_v for v in f.verts) for f in bm.faces]
    for _ in range(2):
        add = []
        for f in bm.faces:
            if not fmask[f.index] and not prot_f[f.index]:
                nsel = sum(1 for e in f.edges for g in e.link_faces if g is not f and fmask[g.index])
                if nsel >= 2:
                    add.append(f.index)
        for i in add:
            fmask[i] = True
    for _ in range(1):
        rem = []
        for f in bm.faces:
            if fmask[f.index]:
                nsel = sum(1 for e in f.edges for g in e.link_faces if g is not f and fmask[g.index])
                if nsel <= 1:
                    rem.append(f.index)
        for i in rem:
            fmask[i] = False
    filled = 0
    for comp in comps(False):
        if len(comp) <= max_hole and not any(v.index in protected_v for f in comp for v in f.verts):
            for f in comp:
                fmask[f.index] = True
            filled += len(comp)
    dropped = 0
    for comp in comps(True):
        if len(comp) < min_island:
            for f in comp:
                fmask[f.index] = False
            dropped += len(comp)
    bm.free()
    log(f"    mask clean: filled {filled}, dropped {dropped}")


def make_sneakers(body, info, slot):
    """Lofted sneakers built from foot cross-sections (clean silhouette, no toes), skinned by
    copying weights from the nearest foot vertices."""
    from mathutils.kdtree import KDTree
    n = len(info.co)
    vmask = [False] * n
    main = ensure_mat(f"Cloth_{slot}", (0.85, 0.85, 0.85))
    trim = ensure_mat(f"Cloth_{slot}Trim", (0.15, 0.15, 0.15))
    up = Vector((0, 0, 1))
    fwd = Vector((info.fwd.x, info.fwd.y, 0)).normalized()
    sax = fwd.cross(up).normalized()
    gnames = [g.name for g in body.vertex_groups]
    out_objs = []
    for side in "lr":
        fb = {f"foot_{side}", f"ball_{side}", f"ball_leaf_{side}"}
        idxs = []
        for i, co in enumerate(info.co):
            d = info.w[i]
            ft = sum(d.get(b, 0) for b in fb)
            ca = d.get(f"calf_{side}", 0)
            if ft > 0.3:
                idxs.append(i)
            elif ca > 0.5 and info.along(i, "calf") > 0.84:
                idxs.append(i)
        for i in idxs:
            vmask[i] = True
        pts = [info.co[i] for i in idxs]
        ground = min(p.z for p in pts)
        ts = [p.dot(fwd) for p in pts]
        t0, t1 = min(ts) - 0.014, max(ts) + 0.02
        N, M = 20, 24
        secs = []
        for k in range(N + 1):
            u = k / N
            t = t0 + (t1 - t0) * u
            w = (t1 - t0) / N * 1.6
            sl = [p for p, tt in zip(pts, ts) if abs(tt - t) < w and p.z < ground + 0.14]
            if len(sl) < 3:
                sl = [p for p, tt in zip(pts, ts) if abs(tt - t) < w * 3 and p.z < ground + 0.14] or pts
            xs = [p.dot(sax) for p in sl]
            zs = [p.z for p in sl]
            secs.append([(min(xs) + max(xs)) * 0.5, (max(xs) - min(xs)) * 0.5, max(zs)])
        # smooth centre / width / height along the foot
        for _ in range(3):
            secs = [[(secs[max(k - 1, 0)][j] + secs[k][j] * 2 + secs[min(k + 1, N)][j]) / 4 for j in range(3)] for k in range(N + 1)]
        bm = bmesh.new()
        dl = bm.verts.layers.deform.verify()
        rings = []
        for k, (xc, hw, zt) in enumerate(secs):
            u = k / N
            heel = 0.62 + 0.38 * math.sin(math.pi / 2 * min(1.0, u / 0.16))
            toe = 0.45 + 0.55 * math.sin(math.pi / 2 * min(1.0, (1 - u) / 0.22))
            a = (hw + 0.013) * heel * toe
            ztop = min(zt + 0.014, ground + 0.12)
            ztop = ground + 0.03 + (ztop - ground - 0.03) * (0.55 + 0.45 * math.sin(math.pi / 2 * min(1.0, (1 - u) / 0.35)))
            zbot = ground - 0.014
            b = (ztop - zbot) * 0.5
            zc = (ztop + zbot) * 0.5
            t = t0 + (t1 - t0) * u
            ring = []
            for j in range(M):
                th = 2 * math.pi * j / M
                c, s_ = math.cos(th), math.sin(th)
                ex = 2.0 / 3.5
                x = a * math.copysign(abs(c) ** ex, c)
                z = b * math.copysign(abs(s_) ** ex, s_)
                if z < 0:
                    z = -b * (abs(s_) ** 0.35)   # flat sole
                p = fwd * t + sax * (xc + x) + up * (zc + z)
                ring.append(bm.verts.new(p))
            rings.append(ring)
        for k in range(N):
            for j in range(M):
                a1, b1 = rings[k][j], rings[k][(j + 1) % M]
                c1, d1 = rings[k + 1][(j + 1) % M], rings[k + 1][j]
                bm.faces.new((a1, b1, c1, d1))
        for ring, rev in ((rings[0], True), (rings[-1], False)):
            ctr = bm.verts.new(sum((v.co for v in ring), Vector()) / M)
            for j in range(M):
                vs = (ring[j], ring[(j + 1) % M], ctr)
                bm.faces.new(vs[::-1] if rev else vs)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
        # skin weights from the nearest foot vertices
        kd = KDTree(len(idxs))
        for i in idxs:
            kd.insert(info.co[i], i)
        kd.balance()
        for v in bm.verts:
            near = kd.find_n(v.co, 4)
            acc, tot = {}, 0.0
            for co, i, dist in near:
                wgt = 1.0 / max(dist, 1e-4)
                tot += wgt
                for gname, gw in info.w[i].items():
                    acc[gname] = acc.get(gname, 0.0) + gw * wgt
            for gname, gw in acc.items():
                if gw / tot > 0.01 and gname in gnames:
                    v[dl][gnames.index(gname)] = gw / tot
        for f in bm.faces:
            zc_ = sum(v.co.z for v in f.verts) / len(f.verts)
            f.material_index = 1 if zc_ < ground + 0.012 else 0
            f.smooth = True
        me = bpy.data.meshes.new(f"Sneaker_{side}")
        bm.to_mesh(me)
        bm.free()
        o = bpy.data.objects.new(f"Sneaker_{side}", me)
        bpy.context.scene.collection.objects.link(o)
        me.materials.append(main)
        me.materials.append(trim)
        for gname in gnames:
            o.vertex_groups.new(name=gname)
        mod = o.modifiers.new("Armature", "ARMATURE")
        mod.object = info.arm
        o.parent = info.arm
        o.matrix_parent_inverse = info.arm.matrix_world.inverted()
        out_objs.append(o)
    set_active(out_objs[0])
    out_objs[1].select_set(True)
    bpy.ops.object.join()
    return out_objs[0], None, vmask


def make_garment(body, info, bvh, kind, slot, cfg):
    """Build one garment object. Returns (object, covered_face_mask)."""
    sex_off = 0.0
    waist_z = info.spine1_z + 0.015
    chest_z = info.bone_head["spine_03"].z
    top_d = lambda keep: dict(hull_fac=1.0, drape_keep=keep, drape_keys=("torso",), drape_from=chest_z)
    leg_d = lambda keep: dict(hull_fac=1.0, drape_keep=keep, drape_keys=("leg_l", "leg_r"))
    G = {
        "tee": dict(spec=dict(kind="top", hem_z=info.pelvis_z + 0.02, sleeve=0.55), th=0.012, it=6, trim=2, d=top_d(0.97)),
        "longsleeve": dict(spec=dict(kind="top", hem_z=info.pelvis_z + 0.01, sleeve=1.85), th=0.010, it=5, trim=2, d=top_d(0.95)),
        "hoodie": dict(spec=dict(kind="top", hem_z=info.pelvis_z - 0.03, sleeve=1.88), th=0.022, it=8, trim=3, d=top_d(0.985), gather=0.10),
        "track_jacket": dict(spec=dict(kind="top", hem_z=info.pelvis_z - 0.01, sleeve=1.88), th=0.016, it=7, trim=3, d=top_d(0.975), gather=0.06),
        "vest": dict(spec=dict(kind="top", hem_z=info.pelvis_z - 0.02, sleeve=0.0, sleeveless=True), th=0.034, it=8, trim=2, d=top_d(0.96), gather=0.04),
        "pants": dict(spec=dict(kind="bottom", waist_z=waist_z, leg=1.93), th=0.012, it=6, trim=2, d=leg_d(0.94)),
        "track_pants": dict(spec=dict(kind="bottom", waist_z=waist_z, leg=1.95), th=0.016, it=6, trim=2, d=leg_d(0.965)),
        "shorts": dict(spec=dict(kind="bottom", waist_z=waist_z, leg=0.72), th=0.014, it=6, trim=2, d=leg_d(0.985)),
        "cargo_shorts": dict(spec=dict(kind="bottom", waist_z=waist_z, leg=0.85), th=0.018, it=6, trim=2, d=leg_d(0.99)),
        "sneakers": dict(spec=dict(kind="shoes", collar=0.86), th=0.014, it=4, trim=1, d=dict(hull_fac=1.0, bin_size=0.015)),
        "socks": dict(spec=dict(kind="socks", lo=0.55), th=0.004, it=2, trim=1, d=None),
    }[kind]
    if kind == "sneakers":
        return make_sneakers(body, info, slot)
    vmask = region_mask(info, G["spec"])
    me = body.data
    fmask = [all(vmask[v] for v in p.vertices) for p in me.polygons]
    allowed = {"top": TORSO | UPPERARM | LOWERARM, "bottom": TORSO | THIGH | CALF,
               "shoes": FOOT | CALF, "socks": FOOT | CALF}[G["spec"]["kind"]]
    clean_face_mask(body, info, fmask, allowed)
    vmask = [False] * len(me.vertices)
    for p in me.polygons:
        if fmask[p.index]:
            for v in p.vertices:
                vmask[v] = True
    obj = duplicate_faces(body, fmask, f"G_{kind}")
    if G["spec"]["kind"] == "top":
        # tops hang from the pelvis: move thigh influence onto the pelvis so hems don't tear between legs
        vg = obj.vertex_groups
        pel = vg.get("pelvis")
        for side in ("l", "r"):
            th = vg.get(f"thigh_{side}")
            if th is None or pel is None:
                continue
            for v in obj.data.vertices:
                for g in v.groups:
                    if g.group == th.index and g.weight > 0:
                        w = g.weight
                        pel.add([v.index], w, "ADD")
                        th.remove([v.index])
                        break
    obj.data.materials.clear()
    main = ensure_mat(f"Cloth_{slot}", (0.5, 0.5, 0.5))
    trim = ensure_mat(f"Cloth_{slot}Trim", (0.3, 0.3, 0.3))
    obj.data.materials.append(main)
    obj.data.materials.append(trim)
    for p in obj.data.polygons:
        p.material_index = 0
    smooth_weights(obj, iters=6, fac=0.5)
    shape_garment(obj, bvh, G["th"], G["it"], min_off=G["th"] * (0.8 if kind != "socks" else 1.0),
                  trim_rings=G["trim"], flatten_sole=False, rim=0.0 if kind == "socks" else 0.006,
                  info=info, drape_cfg=G["d"], gather=G.get("gather", 0.0))
    if kind == "sneakers":
        # rubber sole + toe cap in the trim material
        zmin = min((obj.matrix_world @ v.co).z for v in obj.data.vertices)
        for p in obj.data.polygons:
            c = obj.matrix_world @ p.center
            p.material_index = 1 if c.z < zmin + 0.028 else 0
    if kind in ("pants", "shorts", "cargo_shorts"):
        belt = ensure_mat("Cloth_Belt", (0.08, 0.06, 0.05), 0.5)
        obj.data.materials.append(belt)
        idx = len(obj.data.materials) - 1
        topz = max((obj.matrix_world @ v.co).z for v in obj.data.vertices)
        for p in obj.data.polygons:
            c = obj.matrix_world @ p.center
            if c.z > topz - 0.035:
                p.material_index = idx
    if kind == "cargo_shorts":
        # cargo pockets: lateral thigh patches pushed outward a little
        pocket = ensure_mat("Cloth_BottomTrim", (0.3, 0.3, 0.3))
        for p in obj.data.polygons:
            c = obj.matrix_world @ p.center
            side = "l" if c.x > 0 else "r"
            knee = info.bone_head[f"calf_{side}"].z
            if abs(c.x) > abs(info.bone_head[f"thigh_{side}"].x) + 0.04 and knee + 0.08 < c.z < knee + 0.22:
                p.material_index = 1
                for vi in p.vertices:
                    v = obj.data.vertices[vi]
                    v.co.x += 0.004 if c.x > 0 else -0.004
    return obj, fmask, vmask


def delete_covered(body, covered_vmask, keep_rings=2):
    """Remove body faces fully hidden by opaque garments (keep a margin at openings)."""
    me = body.data
    bm = bmesh.new()
    bm.from_mesh(me)
    bm.verts.ensure_lookup_table()
    cov = {bm.verts[i] for i, c in enumerate(covered_vmask) if c}
    edge = {v for v in cov if any(o not in cov for e in v.link_edges for o in [e.other_vert(v)])}
    margin = set(edge)
    frontier = set(edge)
    for _ in range(keep_rings):
        nxt = set()
        for v in frontier:
            for e in v.link_edges:
                o = e.other_vert(v)
                if o in cov and o not in margin:
                    nxt.add(o)
        margin |= nxt
        frontier = nxt
    inner = cov - margin
    kill = [f for f in bm.faces if all(v in inner for v in f.verts)]
    bmesh.ops.delete(bm, geom=kill, context="FACES_ONLY")
    loose = [v for v in bm.verts if not v.link_faces]
    bmesh.ops.delete(bm, geom=loose, context="VERTS")
    bm.to_mesh(me)
    bm.free()
    log(f"  body: removed {len(kill)} hidden faces")


# ---------------------------------------------------------------- rigid accessories (skinned to one bone)
def skinned_object(name, bm, arm, bone, mat):
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    for p in me.polygons:
        p.use_smooth = True
    o = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(o)
    me.materials.append(mat)
    vg = o.vertex_groups.new(name=bone)
    vg.add(list(range(len(me.vertices))), 1.0, "REPLACE")
    mod = o.modifiers.new("Armature", "ARMATURE")
    mod.object = arm
    o.parent = arm
    o.matrix_parent_inverse = arm.matrix_world.inverted()
    return o


def head_box(info):
    pts = [info.co[i] for i in range(len(info.co)) if info.w[i].get("Head", 0) > 0.6]
    lo = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    hi = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    return lo, hi


def make_cap(info, arm, kind):
    lo, hi = head_box(info)
    c = (lo + hi) * 0.5
    rx = (hi.x - lo.x) * 0.5
    ry = (hi.y - lo.y) * 0.5
    top = hi.z
    fwd = info.fwd
    bm = bmesh.new()
    if kind == "beanie":
        bmesh.ops.create_uvsphere(bm, u_segments=28, v_segments=16, radius=1.0)
        for v in bm.verts:
            if v.co.z < -0.05:
                v.co.z = -0.05
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-4)
        for v in bm.verts:
            v.co = Vector((v.co.x * rx * 1.12, v.co.y * ry * 1.10, v.co.z * (top - c.z) * 1.05))
            v.co += Vector((c.x, c.y - fwd.y * 0.004, c.z + 0.035))
        # folded cuff
        cuff = bmesh.new()
        bmesh.ops.create_cone(cuff, cap_ends=False, segments=28, radius1=1.0, radius2=1.0, depth=1.0)
        mat = ensure_mat("Cloth_Hat", (0.6, 0.2, 0.15))
        o = skinned_object("Beanie", bm, arm, "Head", mat)
        for v in cuff.verts:
            v.co = Vector((v.co.x * rx * 1.18, v.co.y * ry * 1.16, v.co.z * 0.045))
            v.co += Vector((c.x, c.y, c.z + 0.035 - 0.05 * (top - c.z) + 0.012))
        o2 = skinned_object("BeanieCuff", cuff, arm, "Head", ensure_mat("Cloth_HatTrim", (0.5, 0.15, 0.1)))
        return [o, o2]
    if kind == "cap":
        bmesh.ops.create_uvsphere(bm, u_segments=28, v_segments=14, radius=1.0)
        for v in bm.verts:
            if v.co.z < 0.0:
                v.co.z = 0.0
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-4)
        crown_z = c.z + (top - c.z) * 0.18
        for v in bm.verts:
            v.co = Vector((v.co.x * rx * 1.13, v.co.y * ry * 1.10, v.co.z * (top - crown_z) * 1.12))
            v.co += Vector((c.x, c.y, crown_z))
        o = skinned_object("Cap", bm, arm, "Head", ensure_mat("Cloth_Hat", (0.15, 0.25, 0.5)))
        # brim: flattened half disc in front
        br = bmesh.new()
        bmesh.ops.create_circle(br, cap_ends=True, cap_tris=True, segments=24, radius=1.0)
        for v in br.verts:
            p = Vector((v.co.x * rx * 1.0, v.co.y * ry * 0.95, 0.0))
            v.co = p
        # keep the front half
        dele = [v for v in br.verts if v.co.dot(Vector((fwd.x, fwd.y, 0))) < -0.002]
        bmesh.ops.delete(br, geom=dele, context="VERTS")
        bmesh.ops.solidify(br, geom=br.faces[:], thickness=0.008)
        for v in br.verts:
            v.co += Vector((c.x, c.y, crown_z + 0.004)) + Vector((fwd.x, fwd.y, 0)) * (ry * 0.85)
            # slight downward curve
            d = (v.co.xy - Vector((c.x, c.y))).length
            v.co.z -= max(0.0, d - ry) * 0.18
        o2 = skinned_object("CapBrim", br, arm, "Head", ensure_mat("Cloth_HatTrim", (0.1, 0.15, 0.35)))
        return [o, o2]
    if kind == "headband":
        bmesh.ops.create_cone(bm, cap_ends=False, segments=32, radius1=1.0, radius2=1.0, depth=1.0)
        bz = c.z + (top - c.z) * 0.42
        for v in bm.verts:
            v.co = Vector((v.co.x * rx * 1.07, v.co.y * ry * 1.06, v.co.z * 0.035))
            v.co += Vector((c.x, c.y, bz))
        bmesh.ops.solidify(bm, geom=bm.faces[:], thickness=0.006)
        return [skinned_object("Headband", bm, arm, "Head", ensure_mat("Cloth_Hat", (0.8, 0.2, 0.2)))]
    raise ValueError(kind)


def make_glasses(info, arm, eyes_obj):
    pts = [eyes_obj.matrix_world @ v.co for v in eyes_obj.data.vertices]
    left = [p for p in pts if p.x > 0]
    right = [p for p in pts if p.x <= 0]
    fwd = Vector((info.fwd.x, info.fwd.y, 0)).normalized()
    side = Vector((1, 0, 0))
    mat = ensure_mat("Cloth_Glasses", (0.03, 0.03, 0.03), 0.3)
    bm = bmesh.new()
    lo, hi = head_box(info)
    half_w = (hi.x - lo.x) * 0.5
    for grp in (left, right):
        ctr = sum(grp, Vector()) / len(grp)
        front = max(p.dot(fwd) for p in grp)
        ctr = ctr + fwd * (front - ctr.dot(fwd) + 0.012)
        r = bmesh.ops.create_circle(bm, cap_ends=False, segments=20, radius=0.021)
        verts = r["verts"]
        # orient circle facing forward: circle is in XY plane -> rotate into the X-Z plane
        for v in verts:
            x, y = v.co.x, v.co.y
            v.co = ctr + side * x * 1.15 + Vector((0, 0, 1)) * y * 0.85
        edges = list({e for v in verts for e in v.link_edges})
        ext = bmesh.ops.extrude_edge_only(bm, edges=edges)
        for g in ext["geom"]:
            if isinstance(g, bmesh.types.BMVert):
                g.co -= fwd * 0.004
    # temples (arms) to the ears
    for sx in (1, -1):
        ctr = sum(left if sx > 0 else right, Vector()) / len(left)
        a = ctr + side * sx * 0.024 + fwd * 0.012
        b = Vector((sx * half_w * 1.02, a.y, a.z)) - fwd * 0.08
        d = bmesh.ops.create_cube(bm, size=1.0)
        for v in d["verts"]:
            t = (v.co.y + 0.5)
            p = a.lerp(b, t)
            v.co = p + Vector((v.co.x * 0.003, 0, v.co.z * 0.004))
    return [skinned_object("Glasses", bm, arm, "Head", mat)]


def make_ring(info, arm, name, bone_z_bone, radius_scale, mat, tube=0.018, z_off=0.0):
    """Hood / lanyard rings around the neck base."""
    nb = info.bone_head["neck_01"]
    pts = [info.co[i] for i in range(len(info.co)) if info.w[i].get("neck_01", 0) > 0.5]
    rx = (max(p.x for p in pts) - min(p.x for p in pts)) * 0.5
    ry = (max(p.y for p in pts) - min(p.y for p in pts)) * 0.5
    bm = bmesh.new()
    segs, rsegs = 32, 10
    verts = []
    for i in range(segs):
        a = 2 * math.pi * i / segs
        row = []
        for j in range(rsegs):
            b = 2 * math.pi * j / rsegs
            R = 1.0
            x = (R * radius_scale * rx + tube * math.cos(b)) * math.cos(a)
            y = (R * radius_scale * ry + tube * math.cos(b)) * math.sin(a)
            z = tube * math.sin(b) * 0.8
            row.append(bm.verts.new(Vector((x + nb.x, y + nb.y, z + nb.z + z_off))))
        verts.append(row)
    for i in range(segs):
        for j in range(rsegs):
            a = verts[i][j]
            b = verts[(i + 1) % segs][j]
            c = verts[(i + 1) % segs][(j + 1) % rsegs]
            d = verts[i][(j + 1) % rsegs]
            bm.faces.new((a, b, c, d))
    return skinned_object(name, bm, arm, bone_z_bone, mat)


def make_hood(info, arm):
    """Bunched hood lying on the upper back, skinned to spine_03."""
    o = make_ring(info, arm, "Hood", "spine_03", 1.55, ensure_mat("Cloth_TopTrim", (0.3, 0.3, 0.3)), tube=0.035, z_off=-0.035)
    fwd = info.fwd
    # push the back of the ring up/out so it reads as a hood, flatten the front
    for v in o.data.vertices:
        w = o.matrix_world @ v.co
        rel = w - info.bone_head["neck_01"]
        back = -rel.dot(Vector((fwd.x, fwd.y, 0)))
        if back > 0:
            v.co.z += back * 0.25
            v.co -= Vector((fwd.x, fwd.y, 0)) * back * 0.25
        else:
            v.co.z -= 0.015
    # keep only the back half (the hood bunches on the upper back, front is the open neckline)
    bm = bmesh.new()
    bm.from_mesh(o.data)
    nb = info.bone_head["neck_01"]
    f2 = Vector((fwd.x, fwd.y, 0))
    kill = [v for v in bm.verts if (o.matrix_world @ v.co - nb).dot(f2) > -0.02]
    bmesh.ops.delete(bm, geom=kill, context="VERTS")
    bm.to_mesh(o.data)
    bm.free()
    return [o]


def make_whistle(info, arm):
    o = make_ring(info, arm, "Lanyard", "spine_03", 1.45, ensure_mat("Cloth_Accent", (0.8, 0.1, 0.1)), tube=0.004, z_off=-0.06)
    # drape the front down to the sternum
    fwd = Vector((info.fwd.x, info.fwd.y, 0))
    for v in o.data.vertices:
        w = o.matrix_world @ v.co
        rel = w - info.bone_head["neck_01"]
        f = rel.dot(fwd)
        if f > 0:
            v.co.z -= f * 2.2
    lowest = min((o.matrix_world @ v.co for v in o.data.vertices), key=lambda p: p.z)
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        v.co = Vector((v.co.x * 0.016, v.co.y * 0.032, v.co.z * 0.012))
        v.co += lowest + fwd * 0.012 + Vector((0, 0, -0.008))
    w = skinned_object("Whistle", bm, arm, "spine_03", ensure_mat("Cloth_Metal", (0.8, 0.8, 0.8), 0.25))
    return [o, w]


# ---------------------------------------------------------------- hair
def attach_hair(name, arm):
    path = os.path.join(HAIR_DIR, name + ".gltf")
    objs = import_gltf(path)
    harm = next(o for o in objs if o.type == "ARMATURE")
    meshes = [o for o in objs if o.type == "MESH" and o.name.split(".")[0] != "Icosphere"]
    delta = (arm.matrix_world @ arm.data.bones["Head"].head_local) - (harm.matrix_world @ harm.data.bones["Head"].head_local)
    out = []
    for m in meshes:
        mw = m.matrix_world.copy()
        m.parent = None
        m.matrix_world = Matrix.Translation(delta) @ mw
        set_active(m)
        bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
        for mod in m.modifiers:
            if mod.type == "ARMATURE":
                mod.object = arm
        m.parent = arm
        m.matrix_parent_inverse = arm.matrix_world.inverted()
        for s in m.material_slots:
            if s.material:
                s.material.name = "Hair" if "Hair" in s.material.name else s.material.name
        m.name = "Hair_" + name
        out.append(m)
    for o in objs:
        if o not in meshes:
            bpy.data.objects.remove(o, do_unlink=True)
    log(f"  hair {name}: delta {tuple(round(d, 3) for d in delta)}")
    return out


# ---------------------------------------------------------------- main build
def build(ch):
    reset()
    log("building", ch["id"])
    objs = import_gltf(BODY_FILES[ch["sex"]])
    arm = next(o for o in objs if o.type == "ARMATURE")
    arm.name = "Armature"
    arm.data.name = "Armature"
    for o in list(objs):
        if o.type == "MESH" and o.name.startswith("Icosphere"):
            bpy.data.objects.remove(o, do_unlink=True)
    meshes = [o for o in bpy.data.objects if o.type == "MESH"]
    body = next(o for o in meshes if o.name.lower().startswith("superhero"))
    eyes = next(o for o in meshes if o.name.startswith("Eyes"))
    brows = next(o for o in meshes if o.name.startswith("Eyebrows"))
    # skin material: pick texture variant, rename for in-engine lookup
    sm = body.material_slots[0].material
    sm.name = "Skin"
    bsdf = next((n for n in sm.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
    if bsdf and bsdf.inputs["Base Color"].is_linked:
        src = bsdf.inputs["Base Color"].links[0].from_node
        if src.type == "TEX_IMAGE":
            src.image = bpy.data.images.load(SKIN_TEX[(ch["sex"], ch["skin"])], check_existing=True)
    # glTF import splits vertices on UV seams -> fake openings; weld them (UVs/colours are per-corner)
    bm = bmesh.new()
    bm.from_mesh(body.data)
    nv = len(bm.verts)
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-5)
    bm.to_mesh(body.data)
    bm.free()
    body.data.update()
    log(f"  welded seams: {nv} -> {len(body.data.vertices)} verts")
    eyes.material_slots[0].material.name = "Eyes"
    brows.material_slots[0].material.name = "Brows"

    info = BodyInfo(body, arm)
    bvh = body_bvh(body)
    covered = [False] * len(body.data.vertices)
    parts = []
    for kind, slot in ch["garments"]:
        g, fmask, vmask = make_garment(body, info, bvh, kind, slot, ch)
        parts.append(g)
        if kind not in ("socks",):
            for i, c in enumerate(vmask):
                covered[i] = covered[i] or c
        log(f"  garment {kind}: {len(g.data.polygons)} faces")
    for name in ch["hair"]:
        parts += attach_hair(name, arm)
    for a in ch.get("acc", []):
        if a in ("cap", "beanie", "headband"):
            parts += make_cap(info, arm, a)
        elif a == "glasses":
            parts += make_glasses(info, arm, eyes)
        elif a == "hood":
            parts += make_hood(info, arm)
        elif a == "whistle":
            parts += make_whistle(info, arm)
    delete_covered(body, covered)

    # join everything into one skinned mesh (one MeshInstance3D in Godot, surfaces = materials)
    set_active(body)
    for p in parts + [eyes, brows]:
        p.select_set(True)
    bpy.ops.object.join()
    body.name = "Character"
    body.data.name = "Character"
    # vertex colours: the base body multiplies its texture by COLOR_0; clothing/accessories must be white
    me = body.data
    keep = {i for i, m in enumerate(me.materials) if m and m.name.split(".")[0] in ("Skin", "Eyes", "Brows")}
    for attr in me.color_attributes:
        if attr.domain == "CORNER":
            for p in me.polygons:
                if p.material_index not in keep:
                    for li in p.loop_indices:
                        if attr.data[li].color[0] < 0.5:
                            attr.data[li].color = (1, 1, 1, 1)
        elif attr.domain == "POINT":
            for p in me.polygons:
                if p.material_index not in keep:
                    for vi in p.vertices:
                        if attr.data[vi].color[0] < 0.5:
                            attr.data[vi].color = (1, 1, 1, 1)
    # shade smooth + autosmooth-like weighted normals are fine; ensure modifier points at armature
    for m in body.modifiers:
        if m.type == "ARMATURE":
            m.object = arm
    tris = sum(len(p.vertices) - 2 for p in body.data.polygons)
    log(f"  total tris {tris}, materials {[m.name for m in body.data.materials]}")

    os.makedirs(OUT_GLB, exist_ok=True)
    os.makedirs(OUT_BLEND, exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT_BLEND, ch["id"] + ".blend"))
    bpy.ops.object.select_all(action="DESELECT")
    arm.select_set(True)
    body.select_set(True)
    bpy.ops.export_scene.gltf(filepath=os.path.join(OUT_GLB, ch["id"] + ".glb"), export_format="GLB",
                              use_selection=True, export_animations=False, export_skins=True,
                              export_yup=True, export_apply=False, export_image_format="AUTO")
    log("  exported", ch["id"])


if __name__ == "__main__":
    only = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    for ch in CHARACTERS:
        if not only or ch["id"] in only:
            build(ch)
