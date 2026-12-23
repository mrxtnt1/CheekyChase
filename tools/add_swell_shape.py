"""Bakes the "swell" blend shape (the cartoon balloon a Golden Finger leaves behind) into the
character models: a round, clothed bulge at the seat of the pants. Edits the .glb files directly, so
the models do not have to be rebuilt in Blender. Run it once on freshly built models; to change the
shape, restore the originals first (git checkout, or build_characters_v3.py).

  <blender's python> -I tools/add_swell_shape.py [name ...]
"""
import glob, json, os, struct, sys
import numpy as np

DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "game", "assets", "characters")
KIND = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}
TYPE = {5126: np.float32, 5123: np.uint16, 5121: np.uint8, 5125: np.uint32}
SIZE = np.array([1.36, 0.25, 0.25])   # of the balloon at full size: half its width (times the hips), height and depth, metres
PATCH = 0.19          # half the height of the part of the seat that is stretched over it
SEAM = (0.055, 0.032) # the trouser seam down the middle: how deep (share of the size) and how wide
WRAP = np.radians(112)                # how far round the balloon that patch reaches
BACK = 0.10           # how far its centre moves out behind the seat
UP = 0.02
HOLD = 0.8            # how firmly it stays with the hips instead of splitting between the legs


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


class Glb:
    def __init__(self, path):
        b = open(path, "rb").read()
        n = struct.unpack("<I", b[12:16])[0]
        self.j = json.loads(b[20:20 + n])
        self.blob = b[28 + n:]

    def get(self, i):
        a = self.j["accessors"][i]
        v = self.j["bufferViews"][a["bufferView"]]
        t, k = TYPE[a["componentType"]], KIND[a["type"]]
        assert "byteStride" not in v or v["byteStride"] == k * t().nbytes
        return np.frombuffer(self.blob, t, a["count"] * k, v.get("byteOffset", 0) + a.get("byteOffset", 0)).reshape(-1, k)

    def put(self, arr, like=None, target=34962, bounds=False):
        self.blob += b"\0" * (-len(self.blob) % 4)
        self.j["bufferViews"].append({"buffer": 0, "byteOffset": len(self.blob), "byteLength": arr.nbytes, "target": target})
        self.blob += arr.tobytes()
        k = arr.shape[1] if arr.ndim > 1 else 1
        a = {"bufferView": len(self.j["bufferViews"]) - 1, "count": len(arr),
             "componentType": {v: c for c, v in TYPE.items()}[arr.dtype.type], "type": {1: "SCALAR", 2: "VEC2", 3: "VEC3", 4: "VEC4"}[k]}
        if like is not None and self.j["accessors"][like].get("normalized"):
            a["normalized"] = True
        if bounds:
            a["min"], a["max"] = arr.min(0).tolist(), arr.max(0).tolist()
        self.j["accessors"].append(a)
        return len(self.j["accessors"]) - 1

    def save(self, path):
        # drop whatever is no longer used, then write
        used, prim = [], [p for m in self.j["meshes"] for p in m["primitives"]]
        refs = []
        for p in prim:
            refs.append((p, "indices"))
            refs += [(p["attributes"], k) for k in p["attributes"]]
            for t in p.get("targets", []):
                refs += [(t, k) for k in t]
        refs += [(s, "inverseBindMatrices") for s in self.j.get("skins", [])]
        for an in self.j.get("animations", []):
            refs += [(s, k) for s in an["samplers"] for k in ("input", "output")]
        new_acc, new_view, blob, amap, vmap = [], [], b"", {}, {}

        def view(i):
            nonlocal blob
            if i not in vmap:
                v = dict(self.j["bufferViews"][i])
                blob += b"\0" * (-len(blob) % 4)
                o = v.get("byteOffset", 0)
                v["byteOffset"] = len(blob)
                blob += self.blob[o:o + v["byteLength"]]
                new_view.append(v)
                vmap[i] = len(new_view) - 1
            return vmap[i]
        for d, k in refs:
            i = d[k]
            if i not in amap:
                a = dict(self.j["accessors"][i])
                if "bufferView" in a:
                    a["bufferView"] = view(a["bufferView"])
                new_acc.append(a)
                amap[i] = len(new_acc) - 1
            d[k] = amap[i]
        for im in self.j.get("images", []):
            if "bufferView" in im:
                im["bufferView"] = view(im["bufferView"])
        blob += b"\0" * (-len(blob) % 4)
        self.j["accessors"], self.j["bufferViews"] = new_acc, new_view
        self.j["buffers"] = [{"byteLength": len(blob)}]
        t = json.dumps(self.j, separators=(",", ":")).encode()
        t += b" " * (-len(t) % 4)
        with open(path, "wb") as f:
            f.write(struct.pack("<4sII", b"glTF", 2, 28 + len(t) + len(blob)))
            f.write(struct.pack("<I4s", len(t), b"JSON") + t + struct.pack("<I4s", len(blob), b"BIN\0") + blob)


def merge_weights(ja, wa, jb, wb):
    """The skin weights halfway between two vertices: the four strongest bones of both."""
    n = len(ja)
    j = np.concatenate([ja, jb], 1).astype(np.int64)
    w = np.concatenate([wa, wb], 1).astype(np.float64) * 0.5
    for a in range(8):                       # add up bones named twice
        for b in range(a + 1, 8):
            same = j[:, a] == j[:, b]
            w[same, a] += w[same, b]
            w[same, b] = 0
    o = np.argsort(-w, 1)[:, :4]
    r = np.arange(n)[:, None]
    j, w = j[r, o], w[r, o]
    j[w == 0] = 0
    return j, w / w.sum(1, keepdims=True)


def subdivide(g, p):
    """Every triangle into four, so the balloon has a round outline. The shape at rest does not change."""
    at = p["attributes"]
    idx = g.get(p["indices"]).reshape(-1, 3).astype(np.int64)
    n = g.j["accessors"][at["POSITION"]]["count"]
    e = np.sort(np.concatenate([idx[:, [0, 1]], idx[:, [1, 2]], idx[:, [2, 0]]]), 1)
    u, inv = np.unique(e, axis=0, return_inverse=True)
    inv = inv.reshape(-1) + n
    k = len(idx)
    ab, bc, ca = inv[:k], inv[k:2 * k], inv[2 * k:]
    a, b, c = idx.T
    tri = np.concatenate([np.stack(t, 1) for t in ((a, ab, ca), (ab, b, bc), (ca, bc, c), (ab, bc, ca))])
    out = {}
    jd, wd = g.get(at["JOINTS_0"]), g.get(at["WEIGHTS_0"])
    ws = 1.0 if wd.dtype == np.float32 else np.iinfo(wd.dtype).max
    mj, mw = merge_weights(jd[u[:, 0]], wd[u[:, 0]] / ws, jd[u[:, 1]], wd[u[:, 1]] / ws)
    for key, i in at.items():
        d = g.get(i)
        if key == "JOINTS_0":
            m = mj.astype(d.dtype)
        elif key == "WEIGHTS_0":
            m = mw.astype(np.float32) if ws == 1.0 else np.round(mw * ws).astype(d.dtype)
        else:
            m = (d[u[:, 0]].astype(np.float64) + d[u[:, 1]]) * 0.5
            if key == "NORMAL":
                m /= np.maximum(np.linalg.norm(m, axis=1, keepdims=True), 1e-9)
            m = np.round(m).astype(d.dtype) if d.dtype != np.float32 else m.astype(np.float32)
        out[key] = g.put(np.concatenate([d, m]), i, bounds=key == "POSITION")
    p["attributes"] = out
    t = tri.reshape(-1)
    p["indices"] = g.put(t.astype(np.uint16 if t.max() < 65535 else np.uint32), target=34963)


def add_lining(g, p, rest):
    """A round piece of the same cloth, just behind the seat, that closes the gap where the trouser legs meet.
    At normal size it is folded up small at `rest`, inside the hips. Returns its place on the patch."""
    rings, around = 9, 28
    uv = [(0.0, 0.0)] + [(0.62 * i / rings * np.cos(a), 0.62 * i / rings * np.sin(a))
                         for i in range(1, rings + 1) for a in np.arange(around) * 2 * np.pi / around]
    uv = np.array(uv)
    ring = lambda i, a: 1 + (i - 1) * around + a % around
    tri = [(0, ring(1, a + 1), ring(1, a)) for a in range(around)]
    for i in range(1, rings):
        for a in range(around):
            tri += [(ring(i, a), ring(i + 1, a + 1), ring(i + 1, a)), (ring(i, a), ring(i, a + 1), ring(i + 1, a + 1))]
    at = p["attributes"]
    pos = g.get(at["POSITION"])
    like = int(np.argmin(np.abs(pos - (rest + [0.09, 0, -0.08])).sum(1)))     # coloured like the seat itself
    out = {}
    for key, i in at.items():
        d = g.get(i)
        if key == "POSITION":
            m = (rest + np.concatenate([uv * 0.03, np.zeros((len(uv), 1))], 1)).astype(np.float32)
        elif key == "NORMAL":
            m = np.tile(np.array([0, 0, -1], np.float32), (len(uv), 1))
        else:
            m = np.repeat(d[like:like + 1], len(uv), 0)
        out[key] = g.put(np.concatenate([d, m]), i, bounds=key == "POSITION")
    idx = np.concatenate([g.get(p["indices"]).reshape(-1), np.array(tri).reshape(-1) + len(pos)])
    p["attributes"] = out
    p["indices"] = g.put(idx.astype(np.uint16 if idx.max() < 65535 else np.uint32), target=34963)
    return uv


def normals(pos, tri):
    _, weld = np.unique(np.round(pos, 5), axis=0, return_inverse=True)
    weld = weld.reshape(-1)
    f = np.cross(pos[tri[:, 1]] - pos[tri[:, 0]], pos[tri[:, 2]] - pos[tri[:, 0]])
    s = np.zeros((weld.max() + 1, 3))
    for c in range(3):
        np.add.at(s, weld[tri[:, c]], f)
    v = s[weld]
    return v / np.maximum(np.linalg.norm(v, axis=1, keepdims=True), 1e-12)


def bake(path):
    g = Glb(path)
    names = [n.get("name") for n in g.j["nodes"]]
    skin = g.j["skins"][0]
    joints = [names[i] for i in skin["joints"]]
    ibm = g.get(skin["inverseBindMatrices"]).reshape(-1, 4, 4)
    pelvis = np.linalg.inv(ibm[joints.index("pelvis")].T.astype(np.float64))[:3, 3]
    hips = joints.index("pelvis")
    body = np.array([n.split("_")[0] in ("root", "pelvis", "spine", "thigh", "calf") for n in joints], float)
    mesh = g.j["meshes"][0]
    if mesh.get("extras", {}).get("targetNames") == ["swell"]:
        print("%s already has the shape, skipped" % os.path.basename(path))
        return
    mat = lambda p: g.j["materials"][p["material"]]["name"]
    for p in mesh["primitives"]:
        if mat(p).split("_")[-1].startswith(("Bottom", "Top", "Vest")):
            subdivide(g, p)
    seat = np.concatenate([g.get(p["attributes"]["POSITION"]) for p in mesh["primitives"] if mat(p) == "Cloth_Bottom"])
    near = seat[(np.abs(np.abs(seat[:, 0]) - 0.09) < 0.05) & (np.abs(seat[:, 1] - pelvis[1] + 0.07) < 0.05)]
    zb = float(near[:, 2].min())
    yc = pelvis[1] - 0.07
    centre = np.array([0, yc + UP, zb - BACK])
    hip = seat[(np.abs(seat[:, 1] - yc) < 0.06) & (seat[:, 2] < zb + 0.16), 0]
    patch = np.array([np.clip(np.percentile(np.abs(hip), 97), 0.19, 0.24), PATCH])
    size = np.array([patch[0] * SIZE[0], SIZE[1], SIZE[2]])
    # which clothes lie over which, and where the hem of the layer above ends at the back
    rank = lambda p: next((i for i, n in enumerate(("Bottom", "Top", "Vest")) if mat(p).startswith("Cloth_" + n)), None)
    hem = {}
    for p in mesh["primitives"]:
        q = g.get(p["attributes"]["POSITION"])
        q = q[(np.abs(q[:, 0]) < 0.12) & (q[:, 2] < zb + 0.12)]
        if rank(p) and len(q):
            hem[rank(p)] = min(hem.get(rank(p), 9), float(q[:, 1].min()))
    moved = 0
    for p in mesh["primitives"]:
        extra = add_lining(g, p, np.array([0, yc + 0.07, zb + 0.08])) if mat(p) == "Cloth_Bottom" else None
        at = p["attributes"]
        pos = g.get(at["POSITION"]).astype(np.float64)
        nrm = g.get(at["NORMAL"]).astype(np.float64)
        jo, wo = g.get(at["JOINTS_0"]), g.get(at["WEIGHTS_0"])
        w = wo.astype(np.float64)
        w /= w.sum(1, keepdims=True)
        # stretch the patch over a ball, like an azimuthal map: neighbours stay neighbours, so it cannot fold
        u = (pos[:, :2] - [0, yc]) / patch
        if extra is not None:
            u[-len(extra):] = extra
        rho = np.linalg.norm(u, axis=1)
        u /= np.maximum(rho, 1e-9)[:, None]
        phi = np.minimum(rho, 1.25) * WRAP
        ray = np.stack([np.sin(phi) * u[:, 0], np.sin(phi) * u[:, 1], -np.cos(phi)], 1)
        # every layer of clothing has its own distance from the ball, and what is under another one tucks in
        level = rank(p)
        if level is None:
            level = 0 if mat(p).startswith("Cloth_Belt") else None
        off = np.full(len(pos), 0.022 * (level or 0) + (0.004 if "Trim" in mat(p) or "Belt" in mat(p) else 0))
        over = [y for l, y in hem.items() if level is not None and l > level]
        if over:
            off -= 0.045 * smooth(min(over) + 0.005, min(over) + 0.035, pos[:, 1])
        # cloth facing forward is either the front of the trousers (stays) or the lining (tucks in)
        front = smooth(-0.1, 0.35, nrm[:, 2])
        off -= 0.025 * front
        if extra is not None:
            off[-len(extra):] = -0.007 - 0.02 * smooth(0.35, 0.62, rho[-len(extra):])
        dent = SEAM[0] * np.exp(-(ray[:, 0] * size[0] / SEAM[1]) ** 2) * smooth(0.0, 0.25, 0.95 - np.abs(ray[:, 1]))
        to = centre + ray * (size * (1 - dent)[:, None] + off[:, None])
        round_n = ray / size
        round_n /= np.linalg.norm(round_n, axis=1, keepdims=True)
        round_n[:, 0] -= 2 * ray[:, 0] * size[0] / SEAM[1] ** 2 * dent * size[2]
        round_n /= np.linalg.norm(round_n, axis=1, keepdims=True)
        # decided by place alone (arms excepted), so every layer of clothing moves the same way
        k = ((body[jo] * w).sum(1) > 0.5) * (1 - smooth(0.85, 1.35, rho)) * (1 - smooth(0.11, 0.20, pos[:, 2] - zb - 0.13 * (1 - smooth(0.5, 0.95, rho))))
        k = k * (1 - front * smooth(0.10, 0.16, pos[:, 2] - zb))
        if extra is not None:
            k[-len(extra):] = 1
        hold = np.minimum(k * 1.4, 1) * (HOLD + (0.97 - HOLD) * (1 - smooth(0.5, 0.95, rho)))
        if level is None:
            k = k * 0.0                       # the body itself never changes, only the clothes stretch
        new = pos + (to - pos) * k[:, None]
        if hold.max() > 0:
            j2, w2 = merge_weights(jo, w * 2 * (1 - hold)[:, None], np.full_like(jo, hips), np.eye(1, 4).repeat(len(pos), 0) * 2 * hold[:, None])
            top = 1.0 if wo.dtype == np.float32 else np.iinfo(wo.dtype).max
            at["JOINTS_0"] = g.put(j2.astype(jo.dtype), at["JOINTS_0"])
            at["WEIGHTS_0"] = g.put(w2.astype(np.float32) if top == 1.0 else np.round(w2 * top).astype(wo.dtype), at["WEIGHTS_0"])
        dp = (new - pos).astype(np.float32)
        if np.abs(dp).max() < 1e-4:
            z = {"componentType": 5126, "count": len(pos), "type": "VEC3", "min": [0, 0, 0], "max": [0, 0, 0]}
            g.j["accessors"].append(z)
            i = len(g.j["accessors"]) - 1
            p["targets"] = [{"POSITION": i, "NORMAL": i}]
            continue
        moved += int((np.abs(dp).max(1) > 1e-3).sum())
        tri = g.get(p["indices"]).reshape(-1, 3).astype(np.int64)
        turn = normals(new, tri) - normals(pos, tri)
        n2 = nrm + turn
        n2 /= np.maximum(np.linalg.norm(n2, axis=1, keepdims=True), 1e-9)
        # on the ball itself, shade it as the round shape it is: no wrinkles from the folds underneath
        on = smooth(0.45, 0.85, k)[:, None]
        n2 = n2 * (1 - on) + round_n * on
        n2 /= np.maximum(np.linalg.norm(n2, axis=1, keepdims=True), 1e-9)
        p["targets"] = [{"POSITION": g.put(dp, bounds=True), "NORMAL": g.put((n2 - nrm).astype(np.float32))}]
    mesh["weights"] = [0.0]
    mesh.setdefault("extras", {})["targetNames"] = ["swell"]
    g.save(path)
    print("%s: seat at z=%.3f, %d vertices move, %d KB" % (os.path.basename(path), zb, moved, os.path.getsize(path) // 1024))


for f in sorted(glob.glob(os.path.join(DIR, "*.glb"))):
    if len(sys.argv) < 2 or os.path.basename(f)[:-4] in sys.argv[1:]:
        bake(f)
