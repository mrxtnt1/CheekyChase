"""Cheeky Chase cast v2: stylized, clean-shaded adult characters (soft cartoon proportions, flat
skin, big readable eyes, drawn mouths, chunky solid hair) on the CC0 Quaternius base rig, so every
existing animation, the ragdoll and the clothing-colour customization keep working.

The garment generator is reused from build_characters.py; what changes here:
  * body: anatomy smoothed away (Taubin smoothing), per-character build (skinny/average/heavy:
    shoulders, waist, belly, limb thickness), head enlarged ~12-16 %
  * shading: flat skin colour, no realistic texture maps; toon eyes (generated texture); solid
    untextured hair and thick brows; a small drawn mouth mesh
Run:  blender -b --factory-startup --python build_characters_v2.py [-- id ...]
Output: game/assets/characters/<id>.glb  and  blender/source/characters/<id>.blend
"""
import bpy, bmesh, math, os, sys
from mathutils import Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_characters as bc  # noqa: E402  (garments, hair, accessories, export helpers)

OUT_GLB = bc.OUT_GLB
OUT_BLEND = bc.OUT_BLEND

SKIN = {
    "fair": (0.93, 0.74, 0.60), "light": (0.88, 0.66, 0.50), "medium": (0.78, 0.55, 0.38),
    "tan": (0.66, 0.44, 0.28), "brown": (0.48, 0.30, 0.19), "dark": (0.33, 0.20, 0.13),
}
EYE = {"brown": (0.30, 0.17, 0.08), "blue": (0.20, 0.42, 0.68), "green": (0.24, 0.45, 0.24),
       "hazel": (0.45, 0.33, 0.14), "grey": (0.42, 0.46, 0.50)}
# build: chest/arms/legs radial scale, waist/belly/hips add (metres), head scale
BUILD = {
    "skinny":  dict(chest=0.86, arms=0.80, legs=0.84, waist=0.000, belly=0.000, hips=0.000, head=1.16),
    "average": dict(chest=0.90, arms=0.86, legs=0.92, waist=0.012, belly=0.012, hips=0.006, head=1.13),
    "stocky":  dict(chest=0.97, arms=0.94, legs=0.98, waist=0.026, belly=0.030, hips=0.010, head=1.12),
    "heavy":   dict(chest=1.05, arms=1.04, legs=1.05, waist=0.075, belly=0.140, hips=0.035, head=1.12),
}

# ---------------------------------------------------------------- the cast (all adults)
CHARACTERS = [
    dict(id="benny", sex="M", skin="tan", eye="brown", build="heavy", hair=["Hair_Buzzed", "Hair_Beard"],
         hair_col=(0.10, 0.07, 0.05),
         garments=[("tee", "Top"), ("cargo_shorts", "Bottom"), ("socks", "Socks"), ("sneakers", "Shoes")], acc=["cap"]),
    dict(id="lou", sex="M", skin="fair", eye="blue", build="skinny", hair=["Hair_SimpleParted"],
         hair_col=(0.55, 0.22, 0.08),
         garments=[("hoodie", "Top"), ("track_pants", "Bottom"), ("sneakers", "Shoes")], acc=["glasses", "hood"]),
    dict(id="dana", sex="F", skin="dark", eye="brown", build="average", hair=["Hair_Buns"],
         hair_col=(0.06, 0.04, 0.03),
         garments=[("track_jacket", "Top"), ("pants", "Bottom"), ("sneakers", "Shoes")], acc=["headband"]),
    dict(id="rico", sex="M", skin="brown", eye="hazel", build="stocky", hair=["Hair_SimpleParted", "Hair_Beard"],
         hair_col=(0.08, 0.06, 0.05),
         garments=[("longsleeve", "Top"), ("vest", "Vest"), ("pants", "Bottom"), ("sneakers", "Shoes")], acc=[]),
    dict(id="gwen", sex="F", skin="light", eye="green", build="stocky", hair=["Hair_Long"],
         hair_col=(0.62, 0.60, 0.57),
         garments=[("longsleeve", "Top"), ("pants", "Bottom"), ("sneakers", "Shoes")], acc=["glasses"]),
    dict(id="jojo", sex="F", skin="medium", eye="grey", build="skinny", hair=["Hair_BuzzedFemale"],
         hair_col=(0.85, 0.70, 0.38),
         garments=[("tee", "Top"), ("shorts", "Bottom"), ("socks", "Socks"), ("sneakers", "Shoes")], acc=["cap"]),
]

log = bc.log


def smoothstep(a, b, x):
    t = max(0.0, min(1.0, (x - a) / (b - a))) if b != a else (1.0 if x >= b else 0.0)
    return t * t * (3 - 2 * t)


def gauss(x, mu, sigma):
    return math.exp(-0.5 * ((x - mu) / sigma) ** 2)


def finger_weight(d):
    return sum(v for k, v in d.items() if k.startswith(("hand", "index", "middle", "ring", "pinky", "thumb")))


def foot_weight(d):
    return sum(v for k, v in d.items() if k.startswith(("foot", "ball")))


# ---------------------------------------------------------------- body stylization
def taubin_smooth(body, info, iters=32, lam=0.6, mu=-0.62):
    """Remove anatomical detail (muscle definition) without shrinking. Face, hands and feet are kept."""
    bm = bmesh.new()
    bm.from_mesh(body.data)
    bm.verts.ensure_lookup_table()
    lock = []
    for v in bm.verts:
        d = info.w[v.index]
        keep = d.get("Head", 0) + 0.7 * d.get("neck_01", 0) + finger_weight(d) + foot_weight(d)
        lock.append(max(0.0, min(1.0, keep)))
    nbrs = [[e.other_vert(v).index for e in v.link_edges] for v in bm.verts]
    co = [v.co.copy() for v in bm.verts]
    for it in range(iters * 2):
        f = lam if it % 2 == 0 else mu
        new = []
        for i, c in enumerate(co):
            nb = nbrs[i]
            if not nb or bm.verts[i].is_boundary:
                new.append(c)
                continue
            avg = sum((co[j] for j in nb), Vector()) / len(nb)
            new.append(c + (avg - c) * f * (1.0 - lock[i]))
        co = new
    for v, c in zip(bm.verts, co):
        v.co = c
    bm.to_mesh(body.data)
    bm.free()
    body.data.update()


def reshape(body, eyes, brows, arm, b):
    """Per-character silhouette + bigger head. Works in world space on rest-pose vertices."""
    info = bc.BodyInfo(body, arm)
    axes = bc.limb_axes(info)
    keys = bc.vertex_keys(body)
    bh = info.bone_head
    pel_z, s1z, s3z, neck_z = bh["pelvis"].z, bh["spine_01"].z, bh["spine_03"].z, bh["neck_01"].z
    fwd = Vector((info.fwd.x, info.fwd.y, 0)).normalized()
    pivot = bh["Head"].copy()
    mw = body.matrix_world
    mwi = mw.inverted()
    hs = b["head"]
    for i, v in enumerate(body.data.vertices):
        p = info.co[i].copy()
        d = info.w[i]
        k = keys.get(i)
        head_w = min(1.0, d.get("Head", 0) + 0.45 * d.get("neck_01", 0))
        free = (1.0 - min(1.0, finger_weight(d))) * (1.0 - head_w)
        if k and free > 0.0:
            origin, ax = axes[k]
            rel = p - origin
            t = rel.dot(ax)
            radial = rel - ax * t
            rl = radial.length
            if rl > 1e-6:
                dirn = radial / rl
                if k == "torso":
                    z = p.z
                    chest_band = smoothstep(s1z - 0.02, s3z, z) * (1.0 - smoothstep(s3z + 0.08, neck_z + 0.02, z))
                    sc = 1.0 + (b["chest"] - 1.0) * chest_band
                    add = b["waist"] * gauss(z, (pel_z + s1z) * 0.5 + 0.05, 0.11)
                    add += b["hips"] * gauss(z, pel_z - 0.04, 0.08)
                    front = max(0.0, dirn.dot(fwd))
                    belly = b["belly"] * gauss(z, s1z + 0.02, 0.12) * front ** 1.4
                    new_r = rl * sc + add * free
                    p = origin + ax * t + dirn * (rl + (new_r - rl) * free) + fwd * belly * free
                elif k.startswith("arm"):
                    new_r = rl * b["arms"]
                    p = origin + ax * t + dirn * (rl + (new_r - rl) * free)
                elif k.startswith("leg"):
                    # thighs follow the build fully, calves half way (keeps ankles slim for shoes)
                    sc = b["legs"] if "thigh" in max(d, key=d.get) else 1.0 + (b["legs"] - 1.0) * 0.5
                    new_r = rl * sc
                    p = origin + ax * t + dirn * (rl + (new_r - rl) * free)
        if head_w > 0.0:
            p = pivot + (p - pivot) * (1.0 + (hs - 1.0) * head_w)
        v.co = mwi @ p
    body.data.update()
    for o in (eyes, brows):
        omw = o.matrix_world
        omwi = omw.inverted()
        for v in o.data.vertices:
            w = omw @ v.co
            v.co = omwi @ (pivot + (w - pivot) * hs)
        o.data.update()
    # bolder brows: thicker vertically, a touch forward so they read from the gameplay camera
    omw = brows.matrix_world
    omwi = omw.inverted()
    for side in (1, -1):
        idx = [v.index for v in brows.data.vertices if (omw @ v.co).x * side > 0]
        if not idx:
            continue
        c = sum((omw @ brows.data.vertices[i].co for i in idx), Vector()) / len(idx)
        for i in idx:
            w = omw @ brows.data.vertices[i].co
            r = w - c
            w = c + Vector((r.x * 1.06, r.y * 1.06, r.z * 1.35)) + fwd * 0.003 + Vector((0, 0, 0.0045))
            brows.data.vertices[i].co = omwi @ w
    brows.data.update()
    return pivot, hs


def scale_about(objs, pivot, s):
    for o in objs:
        omw = o.matrix_world
        omwi = omw.inverted()
        for v in o.data.vertices:
            v.co = omwi @ (pivot + (omw @ v.co - pivot) * s)
        o.data.update()


# ---------------------------------------------------------------- materials
def flat_material(mat, color, rough=0.75, spec=0.35):
    """Strip every texture from a glTF-imported material and make it a flat colour."""
    nt = mat.node_tree
    bsdf = next((n for n in nt.nodes if n.type == "BSDF_PRINCIPLED"), None)
    for n in list(nt.nodes):
        if n.type in ("TEX_IMAGE", "NORMAL_MAP", "SEPARATE_COLOR", "SEPRGB", "SEPARATE_RGB"):
            nt.nodes.remove(n)
    if bsdf:
        for inp in ("Base Color", "Roughness", "Metallic", "Normal"):
            for l in list(bsdf.inputs[inp].links):
                nt.links.remove(l)
        bsdf.inputs["Base Color"].default_value = (*color, 1.0)
        bsdf.inputs["Roughness"].default_value = rough
        bsdf.inputs["Metallic"].default_value = 0.0
        if "Specular IOR Level" in bsdf.inputs:
            bsdf.inputs["Specular IOR Level"].default_value = spec


def toon_eye_image(name, iris):
    """Big readable cartoon eye: off-white sclera, large iris, dark pupil, one highlight."""
    size = 256
    img = bpy.data.images.new(name, size, size, alpha=False)
    px = [0.0] * (size * size * 4)
    sclera = (0.96, 0.95, 0.92)
    dark_iris = tuple(c * 0.55 for c in iris)
    for y in range(size):
        for x in range(size):
            u, v = (x + 0.5) / size - 0.5, (y + 0.5) / size - 0.5
            r = math.hypot(u, v)
            if r < 0.062:
                c = (0.03, 0.025, 0.02)
            elif r < 0.128:
                t = (r - 0.062) / 0.066
                c = tuple(a + (bb - a) * t for a, bb in zip(iris, dark_iris))
            elif r < 0.138:
                c = (0.08, 0.06, 0.05)
            else:
                c = sclera
            if math.hypot(u - 0.035, v - 0.038) < 0.024:
                c = (1.0, 1.0, 1.0)
            i = (y * size + x) * 4
            px[i:i + 4] = (*c, 1.0)
    img.pixels = px
    img.file_format = "PNG"
    img.pack()
    return img


def set_eye_texture(mat, img):
    nt = mat.node_tree
    bsdf = next((n for n in nt.nodes if n.type == "BSDF_PRINCIPLED"), None)
    for n in list(nt.nodes):
        if n.type in ("TEX_IMAGE", "NORMAL_MAP"):
            nt.nodes.remove(n)
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = img
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 0.25


# ---------------------------------------------------------------- face: painted eyes + mouth
def srgb_to_linear(c):
    return tuple((x / 12.92) if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4 for x in c)


def face_frame(body, eyes, info):
    """Face landmarks on the reshaped head: eye centres, nose tip, forward/side axes and a BVH of
    the face surface (body + eyeballs, so rays at the eyes stop at lid level, not in the socket)."""
    from mathutils.bvhtree import BVHTree
    fwd = Vector((info.fwd.x, info.fwd.y, 0)).normalized()
    side = fwd.cross(Vector((0, 0, 1))).normalized()
    emw = eyes.matrix_world
    pts = [emw @ v.co for v in eyes.data.vertices]
    eye_l = [p for p in pts if p.dot(side) > 0]
    eye_r = [p for p in pts if p.dot(side) <= 0]
    centres = [sum(g, Vector()) / len(g) for g in (eye_l, eye_r)]
    eye_mid = (centres[0] + centres[1]) * 0.5
    mw = body.matrix_world
    live = [mw @ v.co for v in body.data.vertices]
    nose = max((live[i] for i in range(len(live)) if info.w[i].get("Head", 0) > 0.7
                and abs((live[i] - eye_mid).dot(side)) < 0.012 and eye_mid.z - 0.08 < live[i].z < eye_mid.z - 0.01),
               key=lambda p: p.dot(fwd))
    bm = bmesh.new()
    bm.from_mesh(body.data)
    bm.transform(mw)
    bm2 = bmesh.new()
    bm2.from_mesh(eyes.data)
    bm2.transform(emw)
    tmp = bpy.data.meshes.new("tmp_face")
    bm2.to_mesh(tmp)
    bm.from_mesh(tmp)  # appends the transformed eyeballs
    bpy.data.meshes.remove(tmp)
    bm2.free()
    bvh = BVHTree.FromBMesh(bm)
    bm.free()
    # each eyeball's front-most point: where the painted eye sits (lid level)
    fronts = [max(g, key=lambda p: p.dot(fwd)) for g in (eye_l, eye_r)]
    return dict(fwd=fwd, side=side, centres=centres, fronts=fronts, eye_mid=eye_mid, nose=nose, bvh=bvh)


def _project_patch(bm, F, centre, rx, rz, off, n_ring=20, n_rad=4, z_shift=0.0):
    """Elliptic patch (fan of rings) projected onto the face along -fwd, lifted by `off`."""
    fwd, side, bvh = F["fwd"], F["side"], F["bvh"]
    def place(x, z):
        o = centre + side * x + fwd * 0.25
        o.z = centre.z + z + z_shift
        hit, nrm, _, _ = bvh.ray_cast(o, -fwd, 0.5)
        if hit is None:
            return o - fwd * 0.25
        return hit + (nrm * 0.6 + fwd * 0.4).normalized() * off
    ctr = bm.verts.new(place(0.0, 0.0))
    rings = []
    for k in range(1, n_rad + 1):
        f = k / n_rad
        rings.append([bm.verts.new(place(math.cos(a) * rx * f, math.sin(a) * rz * f))
                      for a in (2 * math.pi * j / n_ring for j in range(n_ring))])
    for j in range(n_ring):
        bm.faces.new((ctr, rings[0][j], rings[0][(j + 1) % n_ring]))
    for k in range(n_rad - 1):
        for j in range(n_ring):
            a, b = rings[k][j], rings[k][(j + 1) % n_ring]
            c, d = rings[k + 1][(j + 1) % n_ring], rings[k + 1][j]
            bm.faces.new((a, d, c, b))


def make_eyes(F, arm, iris, scale=1.0):
    """Schedule-style painted eyes: tall white ovals, big dark pupils, a highlight dot each."""
    out = []
    specs = [("EyeWhite", srgb_to_linear((0.97, 0.96, 0.93)), 0.0190, 0.0225, 0.0026, 0.0, 0.0),
             ("Iris", srgb_to_linear(iris), 0.0112, 0.0134, 0.0034, 0.0, -0.0014),
             ("Pupil", srgb_to_linear((0.04, 0.03, 0.03)), 0.0066, 0.0080, 0.0041, 0.0, -0.0014),
             ("EyeShine", srgb_to_linear((1.0, 1.0, 1.0)), 0.0026, 0.0026, 0.0048, 0.0038, 0.0028)]
    for name, col, rx, rz, off, dx, dz in specs:
        bm = bmesh.new()
        for k, centre in enumerate(F["fronts"]):
            c = F["centres"][k].copy()
            c += F["side"] * (dx * scale)
            _project_patch(bm, F, c, rx * scale, rz * scale, off, z_shift=dz * scale + 0.002)
        mat = bc.ensure_mat(name, col, 0.35 if name != "EyeWhite" else 0.5)
        out.append(bc.skinned_object(name, bm, arm, "Head", mat))
    return out


def make_mouth(F, arm, width=0.046, smile=0.005):
    """Small drawn smile under the nose, conforming to the face surface (skinned to the head)."""
    fwd, side, bvh = F["fwd"], F["side"], F["bvh"]
    nose, eye_mid = F["nose"], F["eye_mid"]
    mouth_z = nose.z - max(0.018, (eye_mid.z - nose.z) * 0.62)
    N = 16
    bm = bmesh.new()
    rows = []
    for half in (1, -1):
        r = []
        for k in range(N + 1):
            s = (k / N - 0.5) * 2.0
            thick = 0.0034 * (1.0 - s * s) ** 0.7 + 0.0007
            o = eye_mid + side * (s * width * 0.5) + fwd * 0.3
            o.z = mouth_z + smile * s * s + half * thick
            hit, nrm, _, _ = bvh.ray_cast(o, -fwd, 0.6)
            if hit is None:
                hit, nrm = o - fwd * 0.3, fwd
            r.append(bm.verts.new(hit + nrm * 0.0013))
        rows.append(r)
    for k in range(N):
        bm.faces.new((rows[1][k], rows[1][k + 1], rows[0][k + 1], rows[0][k]))
    mat = bc.ensure_mat("Mouth", srgb_to_linear((0.30, 0.09, 0.09)), 0.6)
    return bc.skinned_object("Mouth", bm, arm, "Head", mat)


TOPS = {"tee", "longsleeve", "hoodie", "track_jacket", "vest"}
BOTTOMS = {"pants", "track_pants", "shorts", "cargo_shorts"}


def loosen(obj, info, amount, iters=8):
    """Cartoon fit: push a garment out from its limb axes and relax it, so tops and trousers hang
    loose and simple instead of shrink-wrapping the athletic base body (no visible muscles)."""
    keys = bc.vertex_keys(obj)
    axes = bc.limb_axes(info)
    mw = obj.matrix_world
    mwi = mw.inverted()
    me = obj.data
    for v in me.vertices:
        k = keys.get(v.index)
        if not k or k.startswith("foot"):
            continue
        origin, ax = axes[k]
        w = mw @ v.co
        rel = w - origin
        radial = rel - ax * rel.dot(ax)
        if radial.length > 1e-6:
            v.co = mwi @ (w + radial.normalized() * amount)
    bm = bmesh.new()
    bm.from_mesh(me)
    bm.verts.ensure_lookup_table()
    nbrs = [[e.other_vert(v).index for e in v.link_edges] for v in bm.verts]
    edge = [v.is_boundary for v in bm.verts]
    co = [v.co.copy() for v in bm.verts]
    for it in range(iters * 2):
        f = 0.55 if it % 2 == 0 else -0.58
        co = [c if edge[i] or not nbrs[i] else c + (sum((co[j] for j in nbrs[i]), Vector()) / len(nbrs[i]) - c) * f
              for i, c in enumerate(co)]
    for v, c in zip(bm.verts, co):
        v.co = c
    bm.to_mesh(me)
    bm.free()
    me.update()


def tuck_waistbands(parts, garments, bvh):
    """Pull the waistband (and belt) of trousers under the top so it can never poke through it."""
    tops = [p for p, (kind, _) in zip(parts, garments) if kind in TOPS]
    bottoms = [p for p, (kind, _) in zip(parts, garments) if kind in BOTTOMS]
    if not tops or not bottoms:
        return
    hem = min(min((t.matrix_world @ v.co).z for v in t.data.vertices) for t in tops)
    for b in bottoms:
        mw = b.matrix_world
        mwi = mw.inverted()
        n = 0
        for v in b.data.vertices:
            w = mw @ v.co
            if w.z > hem + 0.006:
                loc, nrm, _, _ = bvh.find_nearest(w)
                if loc is not None:
                    v.co = mwi @ (loc + nrm * 0.004)
                    n += 1
        b.data.update()
        log(f"  tucked {n} waistband verts of {b.name} under the top")


def face_forward(o, fwd):
    """Flip an open face patch so its normals point out of the face (towards +fwd)."""
    me = o.data
    me.update()
    n = sum((p.normal for p in me.polygons), Vector())
    if n.dot(o.matrix_world.inverted().to_3x3() @ fwd) < 0:
        bm = bmesh.new()
        bm.from_mesh(me)
        bmesh.ops.reverse_faces(bm, faces=bm.faces[:])
        bm.to_mesh(me)
        bm.free()
        me.update()


# ---------------------------------------------------------------- main build
def build(ch):
    bc.reset()
    log("building v2", ch["id"])
    objs = bc.import_gltf(bc.BODY_FILES[ch["sex"]])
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
    bm = bmesh.new()
    bm.from_mesh(body.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-5)
    bm.to_mesh(body.data)
    bm.free()
    body.data.update()

    # materials: flat skin, toon eyes, solid brows
    sm = body.material_slots[0].material
    sm.name = "Skin"
    flat_material(sm, srgb_to_linear(SKIN[ch["skin"]]), rough=0.72, spec=0.3)
    brm = brows.material_slots[0].material
    brm.name = "Brows"
    flat_material(brm, srgb_to_linear(tuple(c * 0.7 for c in ch["hair_col"])), rough=0.9)

    # stylize the body before any garment is derived from it
    info0 = bc.BodyInfo(body, arm)
    taubin_smooth(body, info0)
    pivot, hs = reshape(body, eyes, brows, arm, BUILD[ch["build"]])
    info = bc.BodyInfo(body, arm)
    bvh = bc.body_bvh(body)

    covered = [False] * len(body.data.vertices)
    parts = []
    for kind, slot in ch["garments"]:
        g, fmask, vmask = bc.make_garment(body, info, bvh, kind, slot, ch)
        parts.append(g)
        if kind != "socks":
            for i, c in enumerate(vmask):
                covered[i] = covered[i] or c
        log(f"  garment {kind}: {len(g.data.polygons)} faces")
    for g, (kind, _) in zip(parts, ch["garments"]):
        if kind in TOPS:
            loosen(g, info, 0.010 if kind != "vest" else 0.006, iters=8)
        elif kind in BOTTOMS:
            loosen(g, info, 0.016, iters=8)
    tuck_waistbands(parts, ch["garments"], bvh)
    for name in ch["hair"]:
        hair = bc.attach_hair(name, arm)
        scale_about(hair, pivot, hs)
        for h in hair:
            for s in h.material_slots:
                if s.material:
                    flat_material(s.material, srgb_to_linear(ch["hair_col"]), rough=0.8, spec=0.25)
        parts += hair
    # face: painted eyes replace the realistic eyeballs; drawn mouth
    F = face_frame(body, eyes, info)
    for o in make_eyes(F, arm, EYE[ch["eye"]], scale=hs) + [make_mouth(F, arm)]:
        face_forward(o, F["fwd"])
        parts.append(o)
    for a in ch.get("acc", []):
        if a in ("cap", "beanie", "headband"):
            caps = bc.make_cap(info, arm, a)
            # sit hats a little higher: the enlarged head keeps its eyes visible under the brim
            for o in caps:
                for v in o.data.vertices:
                    v.co = o.matrix_world.inverted() @ (o.matrix_world @ v.co + Vector((0, 0, 0.042 if a == "cap" else 0.014)))
            parts += caps
        elif a == "glasses":
            parts += bc.make_glasses(info, arm, eyes)
        elif a == "hood":
            parts += bc.make_hood(info, arm)
        elif a == "whistle":
            parts += bc.make_whistle(info, arm)
    bpy.data.objects.remove(eyes, do_unlink=True)   # realistic eyeballs replaced by painted eyes
    bc.delete_covered(body, covered)

    bc.set_active(body)
    for p in parts + [brows]:
        p.select_set(True)
    bpy.ops.object.join()
    body.name = "Character"
    body.data.name = "Character"
    me = body.data
    # vertex colours: skin/eyes/brows/mouth/hair render plain (white); garments keep the trim mask in G
    keep = {i for i, m in enumerate(me.materials) if m and m.name.split(".")[0].startswith("Cloth_")}
    for attr in me.color_attributes:
        if attr.domain == "CORNER":
            for p in me.polygons:
                if p.material_index not in keep:
                    for li in p.loop_indices:
                        attr.data[li].color = (1, 1, 1, 1)
        elif attr.domain == "POINT":
            for p in me.polygons:
                if p.material_index not in keep:
                    for vi in p.vertices:
                        attr.data[vi].color = (1, 1, 1, 1)
    for p in me.polygons:
        p.use_smooth = True
    for m in body.modifiers:
        if m.type == "ARMATURE":
            m.object = arm
    tris = sum(len(p.vertices) - 2 for p in me.polygons)
    log(f"  total tris {tris}, materials {[m.name for m in me.materials]}")

    os.makedirs(OUT_GLB, exist_ok=True)
    os.makedirs(OUT_BLEND, exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT_BLEND, ch["id"] + ".blend"))
    bpy.ops.object.select_all(action="DESELECT")
    arm.select_set(True)
    body.select_set(True)
    bpy.ops.export_scene.gltf(filepath=os.path.join(OUT_GLB, ch["id"] + ".glb"), export_format="GLB",
                              use_selection=True, export_animations=False, export_skins=True,
                              export_yup=True, export_apply=False, export_image_format="AUTO",
                              # the garment trim mask lives in COLOR_0.g and is read by the in-game
                              # cloth shader, not by any Blender material: export it explicitly
                              export_vertex_color="ACTIVE")
    log("  exported", ch["id"])


if __name__ == "__main__":
    only = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    for ch in CHARACTERS:
        if not only or ch["id"] in only:
            build(ch)
