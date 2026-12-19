"""Cheeky Chase cast v3: "funny-realistic" caricature adults - realistic skin, eyes, hair and fabric,
with exaggerated features (big noses, jug ears, bellies, big heads) - on the CC0 Quaternius base rig,
so every animation, the ragdoll, the hit zones and the clothing-colour customization keep working.

What changes from v2 (flat cartoon):
  * keeps the base body's realistic texture set (skin colour detail, roughness, pore/normal map),
    re-tinted per character, plus a rosy nose / cheeks / ears painted in vertex colour
  * only a light smoothing pass (anatomy kept), then per-character caricature: nose, ears
  * real glossy eyeballs (recoloured iris) instead of painted eyes; textured brows and hair
  * fabric compression folds at elbows, knees and the waist; loose, modest everyday fit
  * one Catmull-Clark subdivision level over the whole character: smooth, not low-poly
Run:  blender -b --factory-startup --python build_characters_v3.py [-- id ...]
Output: game/assets/characters/<id>.glb  and  blender/source/characters/<id>.blend
Godot extracts the embedded maps to game/assets/characters/<id>_*.png on import. Their .import files
are set to lossy WebP (compress/mode=1, lossy_quality=0.85), which keeps the web download small; a
newly named map starts lossless, so set the same two lines in its .import file and re-import.
"""
import bpy, bmesh, math, os, sys
import numpy as np
from mathutils import Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_characters as bc       # noqa: E402  (garments, hair, accessories, export helpers)
import build_characters_v2 as v2    # noqa: E402  (cast, builds, smoothing, reshape, face frame)

log = bc.log
TEX = 1024                          # texture size for the baked skin / hair / brow maps

# per-character caricature: nose (length along the face normal, width), ear scale, smoothing passes
FUN = {
    "benny": dict(nose_len=1.6, nose_w=1.5, ears=1.22, smooth=20),
    "lou":   dict(nose_len=1.8, nose_w=1.2, ears=1.40, smooth=18),
    "dana":  dict(nose_len=1.3, nose_w=1.3, ears=1.12, smooth=18),
    "rico":  dict(nose_len=1.5, nose_w=1.4, ears=1.18, smooth=20),
    "gwen":  dict(nose_len=1.45, nose_w=1.2, ears=1.16, smooth=18),
    "jojo":  dict(nose_len=1.35, nose_w=1.15, ears=1.30, smooth=16),
}
# builds: v2's, with comedy bellies (beer belly on the heavy build, a paunch on the stocky one)
BUILD = {k: dict(v) for k, v in v2.BUILD.items()}
BUILD["heavy"].update(belly=0.20, waist=0.085)
BUILD["stocky"].update(belly=0.06, waist=0.035)
ROSE = np.array((1.0, 0.80, 0.78))          # vertex-colour multiplier on the skin: nose, cheeks, ears


# ---------------------------------------------------------------- image helpers (numpy)
def _pixels(img):
    w, h = img.size
    px = np.empty(w * h * 4, np.float32)
    img.pixels.foreach_get(px)
    return px.reshape(h, w, 4)


def _resize(arr, size):
    h, w = arr.shape[:2]
    if h == size and w == size:
        return arr
    if h % size == 0 and w % size == 0:
        fy, fx = h // size, w // size
        return arr.reshape(size, fy, size, fx, 4).mean(axis=(1, 3))
    ys = (np.arange(size) * h / size).astype(int)
    xs = (np.arange(size) * w / size).astype(int)
    return arr[ys][:, xs]


def _new_image(name, arr, data=False):
    size = arr.shape[0]
    img = bpy.data.images.new(name, size, size, alpha=True, is_data=data)
    if data:
        img.colorspace_settings.name = "Non-Color"
    img.pixels.foreach_set(np.ascontiguousarray(arr, dtype=np.float32).ravel())
    img.file_format = "PNG"
    img.pack()
    return img


def tinted(src, name, target_srgb, keep_chroma=0.35, contrast=1.0, size=TEX):
    """Re-colour a texture to `target_srgb` keeping its light/dark detail (luminance relative to the
    median) and some of its own colour variation (lips, veins, strand highlights). Alpha is kept."""
    a = _resize(_pixels(src), size)
    rgb = a[..., :3]
    lum = rgb @ np.array((0.299, 0.587, 0.114), np.float32)
    mask = a[..., 3] > 0.5
    ref = float(np.median(lum[mask])) if mask.any() else float(np.median(lum))
    d = (lum / max(ref, 1e-3)) ** contrast
    out = np.asarray(target_srgb, np.float32)[None, None, :] * d[..., None]
    out += keep_chroma * (rgb - lum[..., None])
    a[..., :3] = np.clip(out, 0.0, 1.0)
    return _new_image(name, a)


def resized(src, name, size=TEX):
    return _new_image(name, _resize(_pixels(src), min(size, src.size[0])), data=src.colorspace_settings.name != "sRGB")


def recolor_iris(src, name, iris_srgb):
    """Swap the iris colour of the base eye texture (saturated, mid-dark pixels) for `iris_srgb`,
    keeping its fibre detail; upscale to 512 for a crisper eye."""
    a = _pixels(src)
    rgb = a[..., :3]
    mx, mn = rgb.max(axis=2), rgb.min(axis=2)
    sat = (mx - mn) / np.maximum(mx, 1e-3)
    lum = rgb @ np.array((0.299, 0.587, 0.114), np.float32)
    iris = (sat > 0.18) & (lum < 0.75) & (lum > 0.03)
    if iris.any():
        ref = float(np.median(lum[iris]))
        t = np.asarray(iris_srgb, np.float32) * (lum / max(ref, 1e-3))[..., None]
        w = np.clip((sat - 0.18) / 0.12, 0, 1)[..., None] * iris[..., None]
        a[..., :3] = rgb * (1 - w) + np.clip(t, 0, 1) * w
    h = a.shape[0]
    big = np.repeat(np.repeat(a, 512 // h, axis=0), 512 // h, axis=1) if h < 512 else a
    return _new_image(name, big)


def material_images(mat):
    """{'base': img, 'normal': img, 'rough': img} of an imported glTF material (whatever is present)."""
    out = {}
    if not mat or not mat.node_tree:
        return out
    nt = mat.node_tree
    bsdf = next((n for n in nt.nodes if n.type == "BSDF_PRINCIPLED"), None)

    def src_image(sock):
        seen = set()
        stack = [l.from_node for l in sock.links]
        while stack:
            n = stack.pop()
            if n in seen:
                continue
            seen.add(n)
            if n.type == "TEX_IMAGE":
                return n
            for i in n.inputs:
                stack += [l.from_node for l in i.links]
        return None
    if bsdf:
        for key, sock in (("base", "Base Color"), ("rough", "Roughness"), ("normal", "Normal")):
            n = src_image(bsdf.inputs[sock])
            if n:
                out[key] = n
    return out


def retexture(mat, base_fn, name, rough=512, normal=512):
    """Replace a material's base colour image (base_fn(img) -> new image) and shrink its other maps
    (sizes per map keep the web download small: only the skin needs a full-size normal map)."""
    nodes = material_images(mat)
    done = set()
    if "base" in nodes:
        nodes["base"].image = base_fn(nodes["base"].image)
        done.add(nodes["base"])
    for key, size in (("rough", rough), ("normal", normal)):
        n = nodes.get(key)
        if n and n not in done and n.image:
            n.image = resized(n.image, f"{name}_{key}", size)
            done.add(n)
    # any other image left in the node tree (unused extras) is dropped so it is not exported
    for n in list(mat.node_tree.nodes):
        if n.type == "TEX_IMAGE" and n not in done:
            mat.node_tree.nodes.remove(n)


# ---------------------------------------------------------------- caricature
def caricature(body, eyes, info, fun):
    """Big nose and ears, done on the rest pose around landmarks found from the eyeballs."""
    F = v2.face_frame(body, eyes, info)
    fwd, side, nose, mid = F["fwd"], F["side"], F["nose"], F["eye_mid"]
    eye_gap = (F["centres"][0] - F["centres"][1]).length
    mw = body.matrix_world
    mwi = mw.inverted()
    co = [mw @ v.co for v in body.data.vertices]
    head = [i for i, d in enumerate(info.w) if d.get("Head", 0) > 0.6]
    # nose: scale about a point inside the face behind the tip, stronger along the face normal
    base = nose - fwd * eye_gap * 0.42
    r_nose = eye_gap * 0.62
    # ears: the head vertices furthest to each side around eye height
    ears = []
    for sgn in (1, -1):
        cand = [i for i in head if (co[i] - mid).dot(side) * sgn > 0 and abs(co[i].z - (mid.z - eye_gap * 0.25)) < eye_gap * 0.7]
        if cand:
            tip = max(cand, key=lambda i: (co[i] - mid).dot(side) * sgn)
            ears.append((co[tip] - side * sgn * eye_gap * 0.22, sgn))
    r_ear = eye_gap * 0.62
    n_nose = n_ear = 0
    for i in head:
        p = co[i]
        dn = (p - nose).length
        if dn < r_nose:
            w = 0.5 + 0.5 * math.cos(math.pi * dn / r_nose)
            rel = p - base
            along = rel.dot(fwd)
            rest = rel - fwd * along
            rel2 = fwd * along * (1 + (fun["nose_len"] - 1) * w) + rest * (1 + (fun["nose_w"] - 1) * w)
            p = base + rel2
            n_nose += 1
        for c, sgn in ears:
            de = (p - c).length
            if de < r_ear * 1.6 and (p - mid).dot(side) * sgn > eye_gap * 0.55:
                w = max(0.0, 1.0 - de / (r_ear * 1.6)) ** 1.2
                p = c + (p - c) * (1 + (fun["ears"] - 1) * w)
                n_ear += 1
        co[i] = p
    for i in head:
        body.data.vertices[i].co = mwi @ co[i]
    body.data.update()
    log(f"  caricature: nose {n_nose} verts, ears {n_ear} verts ({len(ears)} found)")
    return F


def blush_weights(body, F):
    """Per-vertex rosiness (0..1): nose tip, cheeks, ears."""
    fwd, side, nose, c = F["fwd"], F["side"], F["nose"], F["centres"]
    gap = (c[0] - c[1]).length
    cheeks = [cc - Vector((0, 0, gap * 0.55)) + fwd * gap * 0.05 for cc in c]
    mid = F["eye_mid"]
    mw = body.matrix_world
    out = []
    for v in body.data.vertices:
        p = mw @ v.co
        w = 0.85 * math.exp(-((p - nose).length / (gap * 0.33)) ** 2)
        for ch in cheeks:
            w = max(w, 0.45 * math.exp(-((p - ch).length / (gap * 0.45)) ** 2))
        if abs((p - mid).dot(side)) > gap * 1.05 and abs(p.z - mid.z) < gap * 0.9 and (p - mid).dot(fwd) < 0:
            w = max(w, 0.5)
        out.append(min(1.0, w))
    return out


# ---------------------------------------------------------------- fabric folds
def add_folds(g, info, amp):
    """Compression folds: rippled rings across the limb near elbows and knees, and a few soft
    horizontal folds at the waist / under the hem. Pushes vertices out along the limb's radius."""
    keys = bc.vertex_keys(g)
    axes = bc.limb_axes(info)
    bh = info.bone_head
    joints = {"arm_l": bh["lowerarm_l"], "arm_r": bh["lowerarm_r"], "leg_l": bh["calf_l"], "leg_r": bh["calf_r"]}
    mw = g.matrix_world
    mwi = mw.inverted()
    n = 0
    for v in g.data.vertices:
        k = keys.get(v.index)
        if not k or k.startswith("foot"):
            continue
        origin, ax = axes[k]
        w = mw @ v.co
        rel = w - origin
        t = rel.dot(ax)
        radial = rel - ax * t
        if radial.length < 1e-6:
            continue
        rdir = radial.normalized()
        ang = math.atan2(rdir.dot(info.fwd.cross(ax).normalized() if k != "torso" else Vector((1, 0, 0))),
                         rdir.dot(info.fwd))
        if k in joints:
            tj = (joints[k] - origin).dot(ax)
            dt = t - tj
            fall = math.exp(-(dt / 0.07) ** 2)
            disp = amp * fall * math.sin(dt * 2 * math.pi / 0.032 + 1.6 * math.sin(ang * 2.0 + 0.7))
        else:
            # torso: gentle horizontal folds around the waist
            z = w.z - info.pelvis_z
            fall = math.exp(-((z - 0.10) / 0.09) ** 2)
            disp = amp * 0.6 * fall * math.sin(z * 2 * math.pi / 0.045 + 1.3 * math.sin(ang * 3.0))
        if abs(disp) > 1e-5:
            v.co = mwi @ (w + rdir * disp)
            n += 1
    g.data.update()
    return n


def subdivide(o):
    # quads first (triangles would each turn into 6 faces instead of 4), never across UV seams
    bm = bmesh.new()
    bm.from_mesh(o.data)
    bmesh.ops.join_triangles(bm, faces=bm.faces[:], cmp_seam=True, cmp_uvs=True, cmp_materials=True,
                             angle_face_threshold=math.radians(40), angle_shape_threshold=math.radians(40))
    bm.to_mesh(o.data)
    bm.free()
    o.data.update()
    bpy.ops.object.select_all(action="DESELECT")
    bc.set_active(o)
    sub = o.modifiers.new("Subdiv", "SUBSURF")
    sub.levels = 1
    sub.render_levels = 1
    sub.uv_smooth = "PRESERVE_BOUNDARIES"
    sub.boundary_smooth = "PRESERVE_CORNERS"
    bpy.ops.object.modifier_move_to_index(modifier="Subdiv", index=0)
    bpy.ops.object.modifier_apply(modifier="Subdiv")


# ---------------------------------------------------------------- build
def build(ch):
    fun = FUN[ch["id"]]
    bc.reset()
    log("building v3", ch["id"])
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

    # ---- textures: realistic skin, re-tinted to the character's tone (light or dark source map)
    tone = "light" if ch["skin"] in ("fair", "light", "medium") else "dark"
    sm = body.material_slots[0].material
    sm.name = "Skin"
    src_path = bc.SKIN_TEX[(ch["sex"], tone)]
    skin_src = bpy.data.images.load(src_path, check_existing=True)
    retexture(sm, lambda img: tinted(skin_src, f"{ch['id']}_skin", v2.SKIN[ch["skin"]], keep_chroma=0.55, contrast=0.9), ch["id"] + "_skin", rough=512, normal=1024)
    brm = brows.material_slots[0].material
    brm.name = "Brows"
    brow_col = tuple(c * 0.75 for c in ch["hair_col"])
    retexture(brm, lambda img: tinted(img, f"{ch['id']}_brows", brow_col, keep_chroma=0.1, size=512), ch["id"] + "_brows", normal=256)
    em = eyes.material_slots[0].material
    em.name = "Eyes"
    retexture(em, lambda img: recolor_iris(img, f"{ch['id']}_eyes", v2.EYE[ch["eye"]]), ch["id"] + "_eyes", normal=256)

    # ---- body: light smoothing (anatomy kept), build + bigger head, then the caricature
    info0 = bc.BodyInfo(body, arm)
    v2.taubin_smooth(body, info0, iters=fun["smooth"])
    pivot, hs = v2.reshape(body, eyes, brows, arm, BUILD[ch["build"]])
    info = bc.BodyInfo(body, arm)
    # hats are fitted to the head before the ears grow (or they would sit high like a helmet)
    caps = []
    for a in ch.get("acc", []):
        if a in ("cap", "beanie", "headband"):
            for o in bc.make_cap(info, arm, a):
                for v in o.data.vertices:
                    v.co = o.matrix_world.inverted() @ (o.matrix_world @ v.co + Vector((0, 0, 0.008 if a == "cap" else 0.004)))
                caps.append(o)
    F = caricature(body, eyes, info, fun)
    info = bc.BodyInfo(body, arm)
    # bulgy eyes: each eyeball a little larger about its own centre
    emw = eyes.matrix_world
    emwi = emw.inverted()
    for v in eyes.data.vertices:
        w = emw @ v.co
        c = F["centres"][0] if w.dot(F["side"]) > 0 else F["centres"][1]
        v.co = emwi @ (c + (w - c) * 1.07)
    eyes.data.update()
    bvh = bc.body_bvh(body)

    # ---- garments: closer fit than v2, plus fabric folds
    covered = [False] * len(body.data.vertices)
    parts = []
    for kind, slot in ch["garments"]:
        g, fmask, vmask = bc.make_garment(body, info, bvh, kind, slot, ch)
        parts.append(g)
        if kind != "socks":
            for i, c in enumerate(vmask):
                covered[i] = covered[i] or c
    for g, (kind, _) in zip(parts, ch["garments"]):
        # modest, loose everyday fit (as v2): nothing shrink-wraps the body; then fabric folds
        if kind in v2.TOPS:
            v2.loosen(g, info, (0.014 if ch["sex"] == "F" else 0.011) if kind != "vest" else 0.007, iters=8)
            n = add_folds(g, info, 0.0045)
        elif kind in v2.BOTTOMS:
            v2.loosen(g, info, 0.018, iters=10)
            n = add_folds(g, info, 0.0055)
        else:
            n = 0
        log(f"  garment {kind}: {len(g.data.polygons)} faces, folds on {n} verts")
    v2.tuck_waistbands(parts, ch["garments"], bvh)
    for name in ch["hair"]:
        hair = bc.attach_hair(name, arm)
        v2.scale_about(hair, pivot, hs)
        for h in hair:
            for s in h.material_slots:
                if s.material and not s.material.get("_v3"):
                    s.material["_v3"] = True
                    retexture(s.material, lambda img, n=s.material.name: tinted(img, f"{ch['id']}_{n}", ch["hair_col"], keep_chroma=0.15, contrast=1.15),
                              f"{ch['id']}_{s.material.name}", normal=512)
        parts += hair
    parts += caps
    for a in ch.get("acc", []):
        if a == "glasses":
            parts += bc.make_glasses(info, arm, eyes)
        elif a == "hood":
            parts += bc.make_hood(info, arm)
    bc.delete_covered(body, covered)
    # ---- one Catmull-Clark level on the skin and the eyeballs (face, hands: where smoothness shows);
    # garments and hair keep their density. Weights, UVs and colours are interpolated.
    for o in (body, eyes):
        t0 = sum(len(p.vertices) - 2 for p in o.data.polygons)
        subdivide(o)
        log(f"  subdivided {o.name}: {t0} -> {sum(len(p.vertices) - 2 for p in o.data.polygons)} tris")
    blush = blush_weights(body, F)
    nb = len(body.data.vertices)

    bc.set_active(body)
    for p in parts + [brows, eyes]:
        p.select_set(True)
    bpy.ops.object.join()
    body.name = "Character"
    body.data.name = "Character"
    me = body.data
    # vertex colours: skin gets the rosy multiplier; garments keep their trim mask in G; the rest white
    keep = {i for i, m in enumerate(me.materials) if m and m.name.split(".")[0].startswith("Cloth_")}
    skin_i = {i for i, m in enumerate(me.materials) if m and m.name.split(".")[0] == "Skin"}
    if not me.color_attributes:
        me.color_attributes.new("Col", "BYTE_COLOR", "CORNER")
    me.color_attributes.active_color = me.color_attributes[0]

    def col_for(vi):
        w = blush[vi] if vi < nb else 0.0
        c = 1.0 + (ROSE - 1.0) * w
        return (float(c[0]), float(c[1]), float(c[2]), 1.0)
    for attr in me.color_attributes:
        if attr.domain == "CORNER":
            for p in me.polygons:
                if p.material_index in keep:
                    continue
                for li, vi in zip(p.loop_indices, p.vertices):
                    attr.data[li].color = col_for(vi) if p.material_index in skin_i else (1, 1, 1, 1)
        elif attr.domain == "POINT":
            for p in me.polygons:
                if p.material_index in keep:
                    continue
                for vi in p.vertices:
                    attr.data[vi].color = col_for(vi) if p.material_index in skin_i else (1, 1, 1, 1)
    for p in me.polygons:
        p.use_smooth = True
    for m in body.modifiers:
        if m.type == "ARMATURE":
            m.object = arm
    tris = sum(len(p.vertices) - 2 for p in me.polygons)
    log(f"  total tris {tris}, materials {[m.name for m in me.materials]}")

    os.makedirs(bc.OUT_GLB, exist_ok=True)
    os.makedirs(bc.OUT_BLEND, exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(bc.OUT_BLEND, ch["id"] + ".blend"))
    bpy.ops.object.select_all(action="DESELECT")
    arm.select_set(True)
    body.select_set(True)
    bpy.ops.export_scene.gltf(filepath=os.path.join(bc.OUT_GLB, ch["id"] + ".glb"), export_format="GLB",
                              use_selection=True, export_animations=False, export_skins=True,
                              export_yup=True, export_apply=False, export_image_format="AUTO",
                              export_vertex_color="ACTIVE")
    log("  exported", ch["id"])


if __name__ == "__main__":
    only = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    for ch in v2.CHARACTERS:
        if not only or ch["id"] in only:
            build(ch)
