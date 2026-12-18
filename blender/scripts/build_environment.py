"""Builds the "Old Brookside School" level geometry (abandoned schoolyard recreational complex).

blender -b --factory-startup --python build_environment.py
Outputs: game/assets/level/schoolyard.glb  and  blender/source/level/schoolyard.blend

Conventions
- Blender: X east, Y north, Z up (metres). Godot receives X east, Y up, Z south.
- Every mesh uses world-space box UVs in metres; Godot materials set the texture scale.
- Vertex colour R = grime amount (dark band at wall bases), G = 1 (reserved), B = interior flag.
- "<name>-colonly" objects become static collision in Godot.
- Empties named "<TYPE>__<args>__<n>" are gameplay/prop markers read by level.gd:
  P prop, L light, S spawn, K pickup spot, G decal, D door, T tree, R reflection probe, J jump link,
  B bot waypoint, A ambient zone, X physics prop, Y backdrop building, C camera shot (menu/QC)
"""
import bpy
import bmesh
import math
import random
from pathlib import Path
from mathutils import Vector, Matrix, Euler

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "game" / "assets" / "level"
BLEND = ROOT / "blender" / "source" / "level"
random.seed(7)

F1 = 0.06           # ground floor level of buildings
H = 3.5             # storey height (floor to floor)
F2 = F1 + H         # first floor (upper storey) level = 3.56
ROOF = F2 + H       # main roof top = 7.06
SLAB = 0.3
EXT = 0.3           # exterior wall thickness
INT = 0.15          # interior wall thickness
PARA = 0.95         # parapet height

MATERIALS = {
    # name: preview colour
    "brick": (0.45, 0.22, 0.16), "brick_worn": (0.5, 0.3, 0.25), "concrete": (0.55, 0.55, 0.52),
    "concrete_precast": (0.6, 0.6, 0.57), "plaster_ext": (0.75, 0.72, 0.64), "plaster_int": (0.78, 0.8, 0.74),
    "plaster_lower": (0.36, 0.48, 0.44), "plaster_peel": (0.7, 0.72, 0.66), "ceiling": (0.85, 0.85, 0.83),
    "floor_lino": (0.5, 0.45, 0.35), "floor_tile": (0.6, 0.6, 0.58), "floor_concrete": (0.5, 0.5, 0.48),
    "roof_gravel": (0.35, 0.34, 0.32), "asphalt": (0.2, 0.2, 0.2), "asphalt_court": (0.28, 0.3, 0.33),
    "paving": (0.55, 0.53, 0.5), "cracked_concrete": (0.5, 0.5, 0.47), "dirty_concrete": (0.45, 0.44, 0.4),
    "grass": (0.3, 0.4, 0.18), "grass_dry": (0.45, 0.42, 0.25), "dirt": (0.4, 0.32, 0.22), "sand": (0.7, 0.62, 0.45),
    "corrugated": (0.5, 0.35, 0.25), "corrugated_2": (0.55, 0.57, 0.58), "metal_painted": (0.3, 0.38, 0.4),
    "metal_green": (0.25, 0.4, 0.3), "metal_plate": (0.5, 0.5, 0.5), "shutter": (0.55, 0.55, 0.5),
    "wood_painted": (0.5, 0.45, 0.35), "planks": (0.45, 0.4, 0.3), "rubber": (0.3, 0.15, 0.12),
    "glass": (0.6, 0.7, 0.75), "frame": (0.85, 0.85, 0.82), "frame_wood": (0.4, 0.3, 0.2), "trim": (0.7, 0.7, 0.66),
    "court_lines": (1, 1, 1), "chainlink": (0.6, 0.6, 0.6), "metal_dark": (0.15, 0.15, 0.15), "hoop_orange": (0.9, 0.35, 0.1),
    "backboard": (0.9, 0.9, 0.9), "net": (0.9, 0.9, 0.9), "locker": (0.3, 0.42, 0.5), "rail_yellow": (0.85, 0.65, 0.1),
    "invisible": (1, 0, 1), "tile_wall": (0.85, 0.87, 0.85), "chalk_green": (0.15, 0.25, 0.2),
}


def get_mat(name):
    m = bpy.data.materials.get(name)
    if m is None:
        m = bpy.data.materials.new(name)
        c = MATERIALS.get(name, (0.5, 0.5, 0.5))
        m.diffuse_color = (*c, 1)
    return m


class MB:
    """Mesh builder: accumulates quads with per-face material, world-box UVs and vertex colours."""

    def __init__(self, name, interior=False):
        self.name = name
        self.verts = []
        self.faces = []
        self.fmat = []
        self.uvs = []     # per loop
        self.cols = []    # per loop
        self.mats = []
        self.interior = interior

    def mat_index(self, m):
        if m not in self.mats:
            self.mats.append(m)
        return self.mats.index(m)

    def poly(self, pts, mat, normal=None, grime_base=None, grime_amt=0.9, uv_override=None):
        pts = [Vector(p) for p in pts]
        if normal is None:
            normal = (pts[1] - pts[0]).cross(pts[2] - pts[0]).normalized()
        n = normal
        ax = max(range(3), key=lambda i: abs(n[i]))
        base = len(self.verts)
        self.verts.extend(pts)
        self.faces.append(list(range(base, base + len(pts))))
        self.fmat.append(self.mat_index(mat))
        for i, p in enumerate(pts):
            if uv_override:
                u, v = uv_override[i]
            elif ax == 0:
                u, v = (p.y if n.x > 0 else -p.y), p.z
            elif ax == 1:
                u, v = (-p.x if n.y > 0 else p.x), p.z
            else:
                u, v = p.x, (p.y if n.z > 0 else -p.y)
            self.uvs.append((u, v))
            g = 0.0
            if grime_base is not None and ax != 2:
                h = p.z - grime_base
                g = max(0.0, 1.0 - h / 1.25) ** 1.7 * grime_amt
            self.cols.append((g, 1.0, 1.0 if self.interior else 0.0, 1.0))

    def box(self, lo, hi, mats="concrete", grime_base=None, grime_amt=0.9, skip=(), bands=None):
        """Axis-aligned box. mats: str or dict with keys +x -x +y -y +z -z (missing -> 'side' or first).
        bands: dict face-> list of (z_top, mat) for vertical faces (e.g. plinth / brick / cornice)."""
        lo, hi = Vector(lo), Vector(hi)
        if hi.x - lo.x < 1e-4 or hi.y - lo.y < 1e-4 or hi.z - lo.z < 1e-4:
            return

        def m(face):
            if isinstance(mats, str):
                return mats
            return mats.get(face, mats.get("side", next(iter(mats.values()))))

        x0, y0, z0 = lo
        x1, y1, z1 = hi
        faces = {
            "+x": [(x1, y0, z0), (x1, y1, z0), (x1, y1, z1), (x1, y0, z1)],
            "-x": [(x0, y1, z0), (x0, y0, z0), (x0, y0, z1), (x0, y1, z1)],
            "+y": [(x1, y1, z0), (x0, y1, z0), (x0, y1, z1), (x1, y1, z1)],
            "-y": [(x0, y0, z0), (x1, y0, z0), (x1, y0, z1), (x0, y0, z1)],
            "+z": [(x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1)],
            "-z": [(x0, y1, z0), (x1, y1, z0), (x1, y0, z0), (x0, y0, z0)],
        }
        normals = {"+x": (1, 0, 0), "-x": (-1, 0, 0), "+y": (0, 1, 0), "-y": (0, -1, 0), "+z": (0, 0, 1), "-z": (0, 0, -1)}
        for f, pts in faces.items():
            if f in skip:
                continue
            n = Vector(normals[f])
            if f in ("+z", "-z"):
                self.poly(pts, m(f), n)
                continue
            # vertical face: split at band and grime heights
            cuts = set()
            fb = (bands or {}).get(f) or (bands or {}).get("side")
            if fb:
                for zt, _ in fb:
                    if z0 + 1e-3 < zt < z1 - 1e-3:
                        cuts.add(round(zt, 4))
            if grime_base is not None:
                for c in (0.12, 0.45, 0.9, 1.3):
                    zc = grime_base + c
                    if z0 + 0.02 < zc < z1 - 0.02:
                        cuts.add(round(zc, 4))
            levels = [z0] + sorted(cuts) + [z1]
            (ax, ay, _), (bx, by, _) = pts[0], pts[1]
            for i in range(len(levels) - 1):
                za, zb = levels[i], levels[i + 1]
                mat = m(f)
                if fb:
                    mid = (za + zb) / 2
                    for zt, bm in fb:
                        if mid <= zt:
                            mat = bm
                            break
                self.poly([(ax, ay, za), (bx, by, za), (bx, by, zb), (ax, ay, zb)], mat, n, grime_base, grime_amt)

    def cyl(self, p0, p1, r, mat, segs=10, caps=True):
        p0, p1 = Vector(p0), Vector(p1)
        axis = (p1 - p0)
        L = axis.length
        axis.normalize()
        t = axis.orthogonal().normalized()
        b = axis.cross(t)
        ring0, ring1 = [], []
        for i in range(segs):
            a = 2 * math.pi * i / segs
            d = t * math.cos(a) + b * math.sin(a)
            ring0.append(p0 + d * r)
            ring1.append(p1 + d * r)
        circ = 2 * math.pi * r
        for i in range(segs):
            j = (i + 1) % segs
            u0, u1 = circ * i / segs, circ * (i + 1) / segs
            self.poly([ring0[i], ring0[j], ring1[j], ring1[i]], mat,
                      uv_override=[(u0, 0), (u1, 0), (u1, L), (u0, L)])
        if caps:
            self.poly(list(reversed(ring0)), mat)
            self.poly(ring1, mat)

    def ramp(self, x0, x1, y0, y1, z_lo, z_hi, along="x", rising=+1, thick=0.25, mat="concrete"):
        """Sloped slab for stairs collision / ramps."""
        def z_at(t):
            return z_lo + (z_hi - z_lo) * t
        if along == "x":
            a, b = (0, 1) if rising > 0 else (1, 0)
            tz = {x0: z_at(a), x1: z_at(b)}
            top = [(x0, y0, tz[x0]), (x1, y0, tz[x1]), (x1, y1, tz[x1]), (x0, y1, tz[x0])]
        else:
            a, b = (0, 1) if rising > 0 else (1, 0)
            tz = {y0: z_at(a), y1: z_at(b)}
            top = [(x0, y0, tz[y0]), (x1, y0, tz[y0]), (x1, y1, tz[y1]), (x0, y1, tz[y1])]
        bot = [(p[0], p[1], p[2] - thick) for p in top]
        self.poly(top, mat)
        self.poly(list(reversed(bot)), mat)
        for i in range(4):
            j = (i + 1) % 4
            self.poly([bot[i], bot[j], top[j], top[i]], mat)

    def to_object(self, collection, name=None):
        if not self.faces:
            return None
        me = bpy.data.meshes.new(name or self.name)
        me.from_pydata([tuple(v) for v in self.verts], [], self.faces)
        for mname in self.mats:
            me.materials.append(get_mat(mname))
        for i, p in enumerate(me.polygons):
            p.material_index = self.fmat[i]
        uvl = me.uv_layers.new(name="UVMap")
        for i, l in enumerate(me.loops):
            uvl.data[l.index].uv = self.uvs[i]
        ca = me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
        for i in range(len(me.loops)):
            ca.data[i].color = self.cols[i]
        # merge coincident verts per material region keeps hard edges (box faces flat shaded)
        bm = bmesh.new()
        bm.from_mesh(me)
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-4)
        bm.to_mesh(me)
        bm.free()
        me.validate()
        ob = bpy.data.objects.new(name or self.name, me)
        collection.objects.link(ob)
        return ob


# ------------------------------------------------------------------------------ level state
CHUNKS = {}
COLL = {}


def chunk(name, interior=False):
    if name not in CHUNKS:
        CHUNKS[name] = MB(name, interior)
        COLL[name] = MB(name + "-colonly")
    return CHUNKS[name], COLL[name]


def solid(name, lo, hi, mats="concrete", interior=False, collide=True, **kw):
    v, c = chunk(name, interior)
    if "grime" in kw:
        kw["grime_base"] = kw.pop("grime")
    v.box(lo, hi, mats, **kw)
    if collide:
        c.box(lo, hi, "invisible")


MARKERS = []   # (name, location, rotation_euler, scale)


def marker(kind, args, loc, rot_z=0.0, scale=(1, 1, 1), rot=None):
    n = sum(1 for m in MARKERS if m[0].startswith(kind + "__"))
    a = "__".join(str(x) for x in args) if args else ""
    name = f"{kind}__{a}__{n}" if a else f"{kind}__{n}"
    r = rot if rot is not None else (0, 0, math.radians(rot_z))
    MARKERS.append((name, Vector(loc), r, scale))


def wall_decal(tex, loc, normal, w, h):
    """Decal marker: local +Z = outward normal of the wall surface, scale = (w, h, depth)."""
    n = Vector(normal).normalized()
    up = Vector((0, 0, 1)) if abs(n.z) < 0.9 else Vector((0, 1, 0))
    x = up.cross(n).normalized()
    y = n.cross(x)
    m = Matrix((x, y, n)).transposed()
    marker("G", [tex], loc, rot=m.to_euler(), scale=(w, h, 0.6))


# ------------------------------------------------------------------------------ helpers for walls
def z_segments(openings, mid, z0, z1):
    """Solid z ranges of a wall column at horizontal position mid, minus all openings covering it."""
    holes = sorted((o[2], o[3]) for o in openings if o[0] <= mid <= o[1])
    segs = []
    z = z0
    for ha, hb in holes:
        if ha > z + 1e-3:
            segs.append((z, min(ha, z1)))
        z = max(z, hb)
        if z >= z1:
            break
    if z < z1 - 1e-3:
        segs.append((z, z1))
    return [s for s in segs if s[1] - s[0] > 1e-3]


def wall_x(name, y0, y1, x0, x1, z0, z1, openings=(), m_neg="plaster_int", m_pos="plaster_int", reveal=None,
           grime=None, interior=False, bands_neg=None, bands_pos=None, grime_amt=0.9):
    """Wall running along X with thickness y0..y1. openings: (xa, xb, za, zb)."""
    reveal = reveal or "plaster_int"
    xs = sorted({x0, x1, *[o[0] for o in openings], *[o[1] for o in openings]})
    for i in range(len(xs) - 1):
        a, b = xs[i], xs[i + 1]
        mid = (a + b) / 2
        mats = {"-y": m_neg, "+y": m_pos, "+x": reveal, "-x": reveal, "+z": reveal, "-z": reveal}
        bands = {"-y": bands_neg, "+y": bands_pos}
        for za, zb in z_segments(openings, mid, z0, z1):
            solid(name, (a, y0, za), (b, y1, zb), mats, interior, grime_base=grime, bands=bands, grime_amt=grime_amt)


def wall_y(name, x0, x1, y0, y1, z0, z1, openings=(), m_neg="plaster_int", m_pos="plaster_int", reveal=None,
           grime=None, interior=False, bands_neg=None, bands_pos=None, grime_amt=0.9):
    reveal = reveal or "plaster_int"
    ys = sorted({y0, y1, *[o[0] for o in openings], *[o[1] for o in openings]})
    for i in range(len(ys) - 1):
        a, b = ys[i], ys[i + 1]
        mid = (a + b) / 2
        mats = {"-x": m_neg, "+x": m_pos, "+y": reveal, "-y": reveal, "+z": reveal, "-z": reveal}
        bands = {"-x": bands_neg, "+x": bands_pos}
        for za, zb in z_segments(openings, mid, z0, z1):
            solid(name, (x0, a, za), (x1, b, zb), mats, interior, grime_base=grime, bands=bands, grime_amt=grime_amt)


def window(name, axis, c0, c1, wa, wb, za, zb, glass=True, mullions=2, sill_out=-1, frame="frame"):
    """Window frame + glass inside an opening. axis 'x': wall along X spanning y c0..c1, opening x wa..wb.
    sill_out: direction of the exterior (-1 = toward smaller coordinate)."""
    v, c = chunk(name)
    fw = 0.06
    mid = (c0 + c1) / 2
    if axis == "x":
        def B(xa, xb, za_, zb_, d0=mid - 0.04, d1=mid + 0.04, mat=frame, coll=False):
            v.box((xa, d0, za_), (xb, d1, zb_), mat)
            if coll:
                c.box((xa, d0, za_), (xb, d1, zb_), "invisible")
        B(wa, wb, za, za + fw); B(wa, wb, zb - fw, zb); B(wa, wa + fw, za, zb); B(wb - fw, wb, za, zb)
        for k in range(1, mullions + 1):
            x = wa + (wb - wa) * k / (mullions + 1)
            B(x - fw / 2, x + fw / 2, za, zb)
        B(wa, wb, za + (zb - za) * 0.68 - fw / 2, za + (zb - za) * 0.68 + fw / 2)
        if glass:
            B(wa + fw, wb - fw, za + fw, zb - fw, mid - 0.006, mid + 0.006, "glass", coll=True)
        # sill
        s = c0 if sill_out < 0 else c1
        v.box((wa - 0.05, min(s, s + 0.06 * sill_out), za - 0.06), (wb + 0.05, max(s, s + 0.06 * sill_out), za), "trim")
    else:
        def B(ya, yb, za_, zb_, d0=mid - 0.04, d1=mid + 0.04, mat=frame, coll=False):
            v.box((d0, ya, za_), (d1, yb, zb_), mat)
            if coll:
                c.box((d0, ya, za_), (d1, yb, zb_), "invisible")
        B(wa, wb, za, za + fw); B(wa, wb, zb - fw, zb); B(wa, wa + fw, za, zb); B(wb - fw, wb, za, zb)
        for k in range(1, mullions + 1):
            y = wa + (wb - wa) * k / (mullions + 1)
            B(y - fw / 2, y + fw / 2, za, zb)
        B(wa, wb, za + (zb - za) * 0.68 - fw / 2, za + (zb - za) * 0.68 + fw / 2)
        if glass:
            B(wa + fw, wb - fw, za + fw, zb - fw, mid - 0.006, mid + 0.006, "glass", coll=True)
        s = c0 if sill_out < 0 else c1
        v.box((min(s, s + 0.06 * sill_out), wa - 0.05, za - 0.06), (max(s, s + 0.06 * sill_out), wb + 0.05, za), "trim")


def door_frame(name, axis, c0, c1, wa, wb, za, zb, mat="frame_wood"):
    v, _ = chunk(name)
    fw = 0.07
    if axis == "x":
        v.box((wa - fw, c0 - 0.02, za), (wa, c1 + 0.02, zb + fw), mat)
        v.box((wb, c0 - 0.02, za), (wb + fw, c1 + 0.02, zb + fw), mat)
        v.box((wa - fw, c0 - 0.02, zb), (wb + fw, c1 + 0.02, zb + fw), mat)
    else:
        v.box((c0 - 0.02, wa - fw, za), (c1 + 0.02, wa, zb + fw), mat)
        v.box((c0 - 0.02, wb, za), (c1 + 0.02, wb + fw, zb + fw), mat)
        v.box((c0 - 0.02, wa - fw, zb), (c1 + 0.02, wb + fw, zb + fw), mat)


def railing(name, p0, p1, z, h=1.0, mat="metal_painted", posts=1.2):
    v, c = chunk(name)
    p0, p1 = Vector((p0[0], p0[1], z)), Vector((p1[0], p1[1], z))
    L = (p1 - p0).length
    n = max(1, int(L / posts))
    for i in range(n + 1):
        p = p0.lerp(p1, i / n)
        v.cyl(p, p + Vector((0, 0, h)), 0.025, mat, 8)
    v.cyl(p0 + Vector((0, 0, h)), p1 + Vector((0, 0, h)), 0.03, mat, 8)
    v.cyl(p0 + Vector((0, 0, h * 0.5)), p1 + Vector((0, 0, h * 0.5)), 0.018, mat, 6)
    # collision: thin box along the rail
    d = (p1 - p0).normalized()
    side = Vector((-d.y, d.x, 0)) * 0.04
    lo = Vector((min(p0.x, p1.x), min(p0.y, p1.y), z)) - Vector((abs(side.x), abs(side.y), 0))
    hi = Vector((max(p0.x, p1.x), max(p0.y, p1.y), z + h)) + Vector((abs(side.x), abs(side.y), 0))
    c.box(lo, hi, "invisible")


def stairs(name, x0, x1, y0, y1, z_lo, z_hi, along="x", rising=+1, mat="concrete", steps=None, side_mat=None):
    """Visual steps + collision ramp."""
    v, c = chunk(name)
    rise = z_hi - z_lo
    n = steps or max(2, round(rise / 0.18))
    if along == "x":
        L = x1 - x0
        for i in range(n):
            t0, t1 = i / n, (i + 1) / n
            zt = z_lo + rise * (i + 1) / n
            if rising > 0:
                v.box((x0 + L * t0, y0, z_lo), (x0 + L * t1, y1, zt), {"+z": mat, "side": side_mat or mat})
            else:
                v.box((x1 - L * t1, y0, z_lo), (x1 - L * t0, y1, zt), {"+z": mat, "side": side_mat or mat})
    else:
        L = y1 - y0
        for i in range(n):
            t0, t1 = i / n, (i + 1) / n
            zt = z_lo + rise * (i + 1) / n
            if rising > 0:
                v.box((x0, y0 + L * t0, z_lo), (x1, y0 + L * t1, zt), {"+z": mat, "side": side_mat or mat})
            else:
                v.box((x0, y1 - L * t1, z_lo), (x1, y1 - L * t0, zt), {"+z": mat, "side": side_mat or mat})
    c.ramp(x0, x1, y0, y1, z_lo + 0.02, z_hi + 0.01, along, rising, thick=max(0.3, rise), mat="invisible")


def steel_stairs(name, x0, x1, y0, y1, z_lo, z_hi, along="y", rising=+1):
    """Open steel exterior staircase with stringers and handrails."""
    v, c = chunk(name)
    rise = z_hi - z_lo
    n = max(2, round(rise / 0.19))
    if along == "y":
        L = y1 - y0
        for i in range(n):
            t = (i + 0.5) / n
            yy = y0 + L * (t if rising > 0 else 1 - t)
            zz = z_lo + rise * (i + 1) / n
            v.box((x0 + 0.05, yy - L / n / 2, zz - 0.04), (x1 - 0.05, yy + L / n / 2, zz), "metal_plate")
        for xs in (x0, x1 - 0.05):
            pa = Vector((xs + 0.025, y0 if rising > 0 else y1, z_lo))
            pb = Vector((xs + 0.025, y1 if rising > 0 else y0, z_hi))
            v.cyl(pa + Vector((0, 0, -0.05)), pb + Vector((0, 0, -0.05)), 0.06, "metal_painted", 6)
            v.cyl(pa + Vector((0, 0, 1.0)), pb + Vector((0, 0, 1.0)), 0.025, "metal_painted", 6)
            for k in range(0, 5):
                p = pa.lerp(pb, k / 4)
                v.cyl(p, p + Vector((0, 0, 1.0)), 0.02, "metal_painted", 6)
    else:
        L = x1 - x0
        for i in range(n):
            t = (i + 0.5) / n
            xx = x0 + L * (t if rising > 0 else 1 - t)
            zz = z_lo + rise * (i + 1) / n
            v.box((xx - L / n / 2, y0 + 0.05, zz - 0.04), (xx + L / n / 2, y1 - 0.05, zz), "metal_plate")
        for ys in (y0, y1 - 0.05):
            pa = Vector((x0 if rising > 0 else x1, ys + 0.025, z_lo))
            pb = Vector((x1 if rising > 0 else x0, ys + 0.025, z_hi))
            v.cyl(pa + Vector((0, 0, -0.05)), pb + Vector((0, 0, -0.05)), 0.06, "metal_painted", 6)
            v.cyl(pa + Vector((0, 0, 1.0)), pb + Vector((0, 0, 1.0)), 0.025, "metal_painted", 6)
            for k in range(0, 5):
                p = pa.lerp(pb, k / 4)
                v.cyl(p, p + Vector((0, 0, 1.0)), 0.02, "metal_painted", 6)
    c.ramp(x0, x1, y0, y1, z_lo + 0.02, z_hi + 0.01, along, rising, thick=0.2, mat="invisible")
    # side rails collision so players don't fall off accidentally
    if along == "y":
        c.ramp(x0 - 0.05, x0 + 0.02, y0, y1, z_lo + 1.0, z_hi + 1.0, along, rising, thick=1.0, mat="invisible")
        c.ramp(x1 - 0.02, x1 + 0.05, y0, y1, z_lo + 1.0, z_hi + 1.0, along, rising, thick=1.0, mat="invisible")
    else:
        c.ramp(x0, x1, y0 - 0.05, y0 + 0.02, z_lo + 1.0, z_hi + 1.0, along, rising, thick=1.0, mat="invisible")
        c.ramp(x0, x1, y1 - 0.02, y1 + 0.05, z_lo + 1.0, z_hi + 1.0, along, rising, thick=1.0, mat="invisible")


def chainlink_run(name, p0, p1, h=2.4, gaps=(), post_every=2.5, top_rail=True):
    """Chain-link fence: steel posts + rails + alpha mesh quad. gaps: list of (t0, t1) fractions open."""
    v, c = chunk(name)
    p0 = Vector((p0[0], p0[1], 0))
    p1 = Vector((p1[0], p1[1], 0))
    L = (p1 - p0).length
    d = (p1 - p0).normalized()
    nrm = Vector((-d.y, d.x, 0))
    segs = []
    t = 0.0
    for g0, g1 in sorted(gaps):
        if g0 > t:
            segs.append((t, g0))
        t = g1
    if t < 1:
        segs.append((t, 1))
    for s0, s1 in segs:
        a = p0 + d * L * s0
        b = p0 + d * L * s1
        sl = (b - a).length
        n = max(1, round(sl / post_every))
        for i in range(n + 1):
            p = a.lerp(b, i / n)
            v.cyl(p + Vector((0, 0, -0.05)), p + Vector((0, 0, h + 0.05)), 0.03, "metal_painted", 8)
        if top_rail:
            v.cyl(a + Vector((0, 0, h)), b + Vector((0, 0, h)), 0.02, "metal_painted", 6)
        v.cyl(a + Vector((0, 0, 0.08)), b + Vector((0, 0, 0.08)), 0.012, "metal_painted", 6)
        # mesh: double sided quad (two faces), UV u along fence, v up (texture tile = 1m)
        q = [a + Vector((0, 0, 0.05)), b + Vector((0, 0, 0.05)), b + Vector((0, 0, h)), a + Vector((0, 0, h))]
        uv = [(0, 0.05), (sl, 0.05), (sl, h), (0, h)]
        v.poly(q, "chainlink", nrm, uv_override=uv)
        v.poly(list(reversed(q)), "chainlink", -nrm, uv_override=list(reversed(uv)))
        lo = Vector((min(a.x, b.x), min(a.y, b.y), 0)) - Vector((abs(nrm.x), abs(nrm.y), 0)) * 0.05
        hi = Vector((max(a.x, b.x), max(a.y, b.y), h)) + Vector((abs(nrm.x), abs(nrm.y), 0)) * 0.05
        c.box(lo, hi, "invisible")


# ------------------------------------------------------------------------------ BUILDING A (2 storeys)
AX0, AX1, AY0, AY1 = -36.0, -8.0, 10.0, 22.0
CY0, CY1 = 14.5, 17.5        # corridor
ext_bands = [(0.55, "concrete"), (F2 - 0.15, "brick"), (F2 + 0.25, "concrete_precast"), (ROOF - 0.1, "brick"), (99, "concrete_precast")]
int_bands1 = [(F1 + 1.15, "plaster_lower"), (F1 + 1.22, "trim"), (99, "plaster_int")]
int_bands2 = [(F2 + 1.15, "plaster_lower"), (F2 + 1.22, "trim"), (99, "plaster_int")]


def building_a():
    N = "bldA"
    NI = "bldA_int"
    # --- slabs
    solid(N, (AX0, AY0, -0.3), (AX1, AY1, F1), {"+z": "floor_concrete", "side": "concrete"})
    # floor finishes (thin plates, visual only)
    v, _ = chunk(NI, True)
    v.box((AX0 + EXT, CY0, F1), (AX1 - EXT, CY1, F1 + 0.005), "floor_tile")
    v.box((AX0 + EXT, CY1, F1), (-18, AY1 - EXT, F1 + 0.005), "floor_lino")
    v.box((AX0 + EXT, AY0 + EXT, F1), (-20, CY0, F1 + 0.005), "floor_lino")
    v.box((-20, AY0 + EXT, F1), (AX1 - EXT, CY0, F1 + 0.005), "floor_tile")
    # upper slab with stair opening x[-16,-9.3] y[19.5, AY1-EXT]
    so_x0, so_x1, so_y0 = -16.0, -9.3, 19.5
    slab_m = {"+z": "floor_lino", "-z": "ceiling", "side": "plaster_int"}
    solid(NI, (AX0 + EXT, AY0 + EXT, F2 - SLAB), (so_x0, AY1 - EXT, F2), slab_m, True)
    solid(NI, (so_x1, AY0 + EXT, F2 - SLAB), (AX1 - EXT, AY1 - EXT, F2), slab_m, True)
    solid(NI, (so_x0, AY0 + EXT, F2 - SLAB), (so_x1, so_y0, F2), slab_m, True)
    v.box((AX0 + EXT, CY0, F2), (AX1 - EXT, CY1, F2 + 0.005), "floor_tile")
    # roof slab
    solid(N, (AX0, AY0, ROOF - SLAB), (AX1, AY1, ROOF), {"+z": "roof_gravel", "-z": "ceiling", "side": "concrete_precast"})
    # --- exterior walls (full height incl. parapet)
    top = ROOF + PARA
    door_h = 2.3
    # south wall (y = AY0 .. AY0+EXT), exterior side = -y
    s_open = [
        (-34.2, -32.2, F1 + 0.9, F1 + 2.6), (-30.2, -28.2, F1 + 0.9, F1 + 2.6),        # classroom 3
        (-24.6, -21.4, F1, F1 + 2.6),                                                  # lobby doors
        (-18.6, -16.6, F1 + 0.9, F1 + 2.6), (-12.4, -10.4, F1 + 0.42, F1 + 2.6),      # lockers (2nd = broken low window)
        (-34.2, -32.2, F2 + 0.5, F2 + 2.6), (-30.2, -28.2, F2 + 0.9, F2 + 2.6), (-25.0, -23.0, F2 + 0.9, F2 + 2.6),
        (-18.6, -16.6, F2 + 0.9, F2 + 2.6), (-12.4, -10.4, F2 + 0.9, F2 + 2.6),
    ]
    wall_x(N, AY0, AY0 + EXT, AX0, AX1, 0, top, s_open, m_neg="brick", m_pos="plaster_int", reveal="concrete",
           grime=0.0, bands_neg=ext_bands, bands_pos=[(F1 + 1.15, "plaster_lower"), (F1 + 1.22, "trim"), (F2 - SLAB, "plaster_int"), (F2, "ceiling"), (F2 + 1.15, "plaster_lower"), (F2 + 1.22, "trim"), (ROOF - SLAB, "plaster_int"), (99, "concrete_precast")])
    for o in s_open:
        if o[1] - o[0] > 3:
            continue
        broken = (o[0] == -12.4 and o[2] < F2) or (o[0] == -34.2 and o[2] > F2)
        window(N, "x", AY0, AY0 + EXT, o[0], o[1], o[2], o[3], glass=not broken, sill_out=-1)
    door_frame(N, "x", AY0, AY0 + EXT, -24.6, -21.4, F1, F1 + 2.6, "frame")
    marker("D", ["double", 3.2], (-24.6, AY0 + EXT / 2, F1), 0)
    # north wall (exterior +y)
    n_open = [
        (-34.0, -32.0, F1 + 0.9, F1 + 2.6), (-30.0, -28.0, F1 + 0.9, F1 + 2.6), (-24.0, -22.0, F1 + 0.9, F1 + 2.6),
        (-20.5, -19.0, F1 + 0.9, F1 + 2.6), (-12.0, -10.0, F1 + 1.4, F1 + 2.6),
        (-34.0, -32.0, F2 + 0.9, F2 + 2.6), (-30.0, -28.0, F2 + 0.9, F2 + 2.6), (-24.0, -22.0, F2 + 0.9, F2 + 2.6),
        (-20.5, -19.0, F2 + 0.9, F2 + 2.6), (-13.0, -11.0, F2 + 1.1, F2 + 2.6),
    ]
    wall_x(N, AY1 - EXT, AY1, AX0, AX1, 0, top, n_open, m_neg="plaster_int", m_pos="brick", reveal="concrete",
           grime=0.0, bands_pos=ext_bands, bands_neg=[(F1 + 1.15, "plaster_lower"), (F1 + 1.22, "trim"), (F2 - SLAB, "plaster_int"), (F2, "ceiling"), (F2 + 1.15, "plaster_lower"), (F2 + 1.22, "trim"), (ROOF - SLAB, "plaster_int"), (99, "concrete_precast")])
    for o in n_open:
        window(N, "x", AY1 - EXT, AY1, o[0], o[1], o[2], o[3], glass=True, sill_out=+1)
    # west wall (exterior -x): corridor door GF, window 2F
    w_open = [(15.2, 16.8, F1, F1 + door_h), (15.0, 17.0, F2 + 0.9, F2 + 2.6), (11.5, 13.3, F1 + 0.9, F1 + 2.6), (19.0, 20.8, F1 + 0.9, F1 + 2.6)]
    wall_y(N, AX0, AX0 + EXT, AY0, AY1, 0, top, w_open, m_neg="brick", m_pos="plaster_int", reveal="concrete",
           grime=0.0, bands_neg=ext_bands)
    door_frame(N, "y", AX0, AX0 + EXT, 15.2, 16.8, F1, F1 + door_h, "frame")
    marker("D", ["single", 1.6], (AX0 + EXT / 2, 15.2, F1), 90)
    window(N, "y", AX0, AX0 + EXT, 15.0, 17.0, F2 + 0.9, F2 + 2.6, sill_out=-1)
    window(N, "y", AX0, AX0 + EXT, 11.5, 13.3, F1 + 0.9, F1 + 2.6, sill_out=-1)
    window(N, "y", AX0, AX0 + EXT, 19.0, 20.8, F1 + 0.9, F1 + 2.6, sill_out=-1)
    # east wall (shared with annex; annex roof at F2): GF door into annex, 2F door onto annex roof
    e_open = [(15.2, 16.8, F1, F1 + door_h), (15.2, 16.8, F2, F2 + door_h)]
    wall_y(N, AX1 - EXT, AX1, AY0, AY1, 0, top, e_open, m_neg="plaster_int", m_pos="brick", reveal="concrete",
           grime=F2, bands_pos=[(F2, "plaster_int"), (F2 + 0.25, "concrete_precast"), (ROOF - 0.1, "brick"), (99, "concrete_precast")])
    door_frame(N, "y", AX1 - EXT, AX1, 15.2, 16.8, F1, F1 + door_h, "frame")
    door_frame(N, "y", AX1 - EXT, AX1, 15.2, 16.8, F2, F2 + door_h, "frame")
    marker("D", ["single", 1.6], (AX1 - EXT / 2, 15.2, F2), 90)
    # parapet gap for the steel stairs from annex roof (y 19.6..21.4) handled by cutting the east parapet:
    # (the stairs land on the roof slab; we carve the parapet by an extra opening)
    # simpler: rebuild east wall top section with an opening above ROOF
    # -> done by adding the opening in e_open is impossible because wall_y builds full height; patch below.

    # --- interior walls, both storeys
    for lvl, z0, z1, bands in ((1, F1, F2 - SLAB, int_bands1), (2, F2, ROOF - SLAB, int_bands2)):
        dh = z0 + 2.2
        # corridor north wall y CY1..CY1+INT
        nd = [(-31.5, -30.3, z0, dh), (-22.5, -21.3, z0, dh), (-16.0, -14.0, z0, z0 + 2.6)]
        wall_x(NI, CY1, CY1 + INT, AX0 + EXT, AX1 - EXT, z0, z1, nd, interior=True, grime=z0, grime_amt=0.45,
               bands_neg=bands, bands_pos=bands)
        # corridor south wall
        sd = [(-31.5, -30.3, z0, dh), (-25.5, -20.5, z0, z0 + 2.6) if lvl == 1 else (-27.5, -26.3, z0, dh), (-15.0, -13.8, z0, dh)]
        wall_x(NI, CY0 - INT, CY0, AX0 + EXT, AX1 - EXT, z0, z1, sd, interior=True, grime=z0, grime_amt=0.45,
               bands_neg=bands, bands_pos=bands)
        # dividers north side
        for x in (-26.0, -18.0):
            wall_y(NI, x - INT / 2, x + INT / 2, CY1 + INT, AY1 - EXT, z0, z1, [], interior=True, grime=z0,
                   grime_amt=0.45, bands_neg=bands, bands_pos=bands)
        # dividers south side
        xs = (-26.0, -20.0) if lvl == 1 else (-20.0,)
        for x in xs:
            wall_y(NI, x - INT / 2, x + INT / 2, AY0 + EXT, CY0 - INT, z0, z1, [], interior=True, grime=z0,
                   grime_amt=0.45, bands_neg=bands, bands_pos=bands)
        for (xa, xb, za, zb) in nd[:2]:
            door_frame(NI, "x", CY1, CY1 + INT, xa, xb, za, zb)
        for (xa, xb, za, zb) in sd:
            if xb - xa < 2:
                door_frame(NI, "x", CY0 - INT, CY0, xa, xb, za, zb)
        # interactive doors on classroom doors
        marker("D", ["single", 1.2], (-31.5, CY1 + INT / 2, z0), 0)
        marker("D", ["single", 1.2], (-22.5, CY1 + INT / 2, z0), 0)
        marker("D", ["single", 1.2], (-15.0, CY0 - INT / 2, z0), 0)
    # stairs GF -> 2F (rising toward -x), along north wall
    stairs(NI, so_x0, so_x1 + 0.0, 19.7, AY1 - EXT, F1, F2, along="x", rising=-1, mat="floor_concrete", side_mat="plaster_int")
    railing(NI, (so_x0, so_y0), (so_x1, so_y0), F2, 1.0, "metal_painted")
    railing(NI, (so_x1, so_y0), (so_x1, AY1 - EXT), F2, 1.0, "metal_painted")
    # interior props / lights
    for lvl, z0 in ((1, F1), (2, F2)):
        zc = z0 + H - SLAB - 0.05
        for x in (-32, -26, -20, -14):
            marker("L", ["fluo"], (x, 16.0, zc), 0)
        for x in (-31, -22):
            marker("L", ["fluo_room"], (x, 19.8, zc), 0)
        marker("L", ["fluo_room"], (-31, 12.2, zc), 0)
        marker("L", ["fluo_room"], (-14, 12.2, zc), 0)
    # reflection probes (interior ambient): (center, size)
    for (cx, cy, sx, sy) in ((-22, 16, 27.4, 3.0), (-31, 19.8, 9.7, 4.2), (-22, 19.8, 7.8, 4.2), (-13, 19.8, 9.5, 4.2),
                             (-31, 12.2, 9.7, 4.2), (-23, 12.2, 5.8, 4.2), (-14, 12.2, 11.5, 4.2)):
        for z0 in (F1, F2):
            marker("R", ["interior"], (cx, cy, z0 + 1.6), 0, (sx, sy, 3.3))
    # classroom furniture
    for (cx, cy, rot) in ((-31, 19.8, 0), (-22, 19.8, 0), (-31, 12.2, 180)):
        for i in range(3):
            for j in range(2):
                if random.random() < 0.8:
                    x = cx - 2.4 + i * 2.0 + random.uniform(-0.15, 0.15)
                    y = cy - 0.7 + j * 1.5 + random.uniform(-0.1, 0.1)
                    marker("P", ["school_desk"], (x, y, F1), rot + random.uniform(-8, 8))
                    if random.random() < 0.7:
                        marker("X", ["school_chair"], (x + random.uniform(-0.1, 0.1), y + (0.55 if rot == 0 else -0.55), F1),
                               rot + random.uniform(-25, 25))
        marker("P", ["chalkboard"], (cx + 3.4, cy + (1.2 if rot == 0 else -1.2), F1), rot + 200)
    for (cx, cy, rot) in ((-31, 19.8, 0), (-22, 19.8, 0)):
        for i in range(3):
            if random.random() < 0.7:
                marker("P", ["school_desk"], (cx - 2 + i * 2, cy, F2), rot + random.uniform(-12, 12))
                marker("X", ["school_chair"], (cx - 2 + i * 2, cy + 0.55, F2), random.uniform(-40, 40))
    # lockers room: lockers along the inner south wall and centre
    for i in range(10):
        marker("P", ["locker"], (-19.4 + i * 0.62, AY0 + EXT + 0.25, F1), 0)
    for i in range(8):
        marker("P", ["locker"], (-17.5 + i * 0.62, 12.6, F1), 180)
    marker("P", ["steel_shelves"], (-9.0, 13.5, F1), 90)
    marker("P", ["wet_floor_sign"], (-23, 16.2, F1), 30)
    marker("P", ["fire_extinguisher"], (-35.4, 14.8, F1), 90)
    marker("P", ["fire_extinguisher"], (-8.7, 17.2, F2), -90)
    marker("P", ["wall_clock"], (-20.5, CY1 - 0.02, F1 + 2.4), 180)
    marker("P", ["fire_alarm"], (-27.5, CY0 + 0.02, F1 + 1.5), 0)
    marker("P", ["office_desk"], (-33.5, 13.0, F2), 0)
    marker("P", ["drawer_cabinet"], (-21.0, 11.0, F2), 0)
    marker("P", ["cardboard_box"], (-12.0, 12.0, F2), 15)
    marker("P", ["cardboard_box"], (-11.6, 12.4, F2 + 0.34), 40)
    marker("X", ["cardboard_box"], (-10.5, 11.2, F2), 70)
    marker("P", ["steel_shelves"], (-15.0, 10.6, F2), 0)
    marker("P", ["wooden_crate"], (-31.0, 11.2, F2), 10)


def building_a_roof():
    N = "bldA_roof"
    # parapet gap for annex stairs: we build an extra low parapet section later; marker for bots
    # roof clutter
    marker("P", ["aircon_unit"], (-30, 18, ROOF), 0)
    marker("P", ["aircon_unit"], (-26, 18, ROOF), 0)
    marker("P", ["airduct_single"], (-28, 14.5, ROOF), 0)
    marker("P", ["airduct_bend"], (-28, 15.2, ROOF), 90)
    marker("P", ["airduct_vent"], (-20, 13.0, ROOF), 0)
    # roof hatch / stair bulkhead (decorative block)
    solid(N, (-24.0, 19.0, ROOF), (-21.5, 21.0, ROOF + 2.3), {"side": "concrete_precast", "+z": "metal_plate"}, grime=ROOF, grime_amt=0.6)
    v, _ = chunk(N)
    v.box((-23.4, 18.98, ROOF), (-22.1, 19.0, ROOF + 2.0), "shutter")
    # skylights
    for x in (-33, -15):
        solid(N, (x - 1.0, 13.0, ROOF), (x + 1.0, 15.5, ROOF + 0.45), {"side": "metal_painted", "+z": "glass"})
    # water tank on legs
    for (dx, dy) in ((0, 0), (1.6, 0), (0, 1.6), (1.6, 1.6)):
        v.cyl((-12 + dx, 12 + dy, ROOF), (-12 + dx, 12 + dy, ROOF + 1.0), 0.06, "metal_painted", 6)
    v.cyl((-11.2, 12.8, ROOF + 1.0), (-11.2, 12.8, ROOF + 2.6), 1.0, "metal_green", 14)
    _, c = chunk(N)
    c.box((-12.2, 11.8, ROOF), (-10.2, 13.8, ROOF + 2.6), "invisible")
    marker("P", ["security_camera"], (-35.8, 10.2, F2 - 0.5), 225)
    marker("P", ["security_light"], (-22.5, AY0 - 0.05, F1 + 3.0), 180)
    marker("P", ["wall_lamp"], (-36.05, 16.0, F1 + 2.6), 270)
    marker("P", ["wall_lamp"], (-30.0, AY1 + 0.05, F1 + 2.8), 0)
    marker("L", ["wall_lamp"], (-36.4, 16.0, F1 + 2.5), 0)
    marker("L", ["wall_lamp"], (-30.0, AY1 + 0.4, F1 + 2.7), 0)


# ------------------------------------------------------------------------------ ANNEX (gym, 1 storey)
BX0, BX1 = -8.0, 4.0


def annex():
    N = "annex"
    NI = "annex_int"
    solid(N, (BX0, AY0, -0.3), (BX1, AY1, F1), {"+z": "floor_concrete", "side": "concrete"})
    v, _ = chunk(NI, True)
    v.box((BX0, AY0 + EXT, F1), (BX1 - EXT, AY1 - EXT, F1 + 0.005), "rubber")
    solid(N, (BX0, AY0, F2 - SLAB), (BX1, AY1, F2), {"+z": "roof_gravel", "-z": "ceiling", "side": "concrete_precast"})
    top = F2 + 0.6
    bands = [(0.5, "concrete"), (F2 - 0.1, "brick_worn"), (99, "concrete_precast")]
    ibands = [(F1 + 1.3, "tile_wall"), (99, "plaster_peel")]
    # south wall: door + high windows; parapet gap x[-6.5,-3.5] above F2
    s_open = [(-2.9, -1.3, F1, F1 + 2.3), (-6.8, -4.0, F1 + 2.0, F2 - 0.6), (0.0, 2.8, F1 + 2.0, F2 - 0.6), (-6.5, -3.5, F2, top + 1)]
    wall_x(N, AY0, AY0 + EXT, BX0, BX1, 0, top, s_open, m_neg="brick_worn", m_pos="plaster_peel", reveal="concrete",
           grime=0.0, bands_neg=bands, bands_pos=ibands)
    door_frame(N, "x", AY0, AY0 + EXT, -2.9, -1.3, F1, F1 + 2.3, "frame")
    marker("D", ["single", 1.6], (-2.9, AY0 + EXT / 2, F1), 0)
    window(N, "x", AY0, AY0 + EXT, -6.8, -4.0, F1 + 2.0, F2 - 0.6, sill_out=-1)
    window(N, "x", AY0, AY0 + EXT, 0.0, 2.8, F1 + 2.0, F2 - 0.6, glass=False, sill_out=-1)
    # north wall
    n_open = [(-6.0, -3.0, F1 + 2.0, F2 - 0.6), (-1.0, 2.0, F1 + 2.0, F2 - 0.6)]
    wall_x(N, AY1 - EXT, AY1, BX0, BX1, 0, top, n_open, m_neg="plaster_peel", m_pos="brick_worn", reveal="concrete",
           grime=0.0, bands_pos=bands, bands_neg=ibands)
    for o in n_open:
        window(N, "x", AY1 - EXT, AY1, o[0], o[1], o[2], o[3], sill_out=+1)
    # east wall: door GF, parapet gap at y[17.6, 19.4] for exterior stairs
    e_open = [(19.8, 21.4, F1, F1 + 2.3), (17.6, 19.4, F2, top + 1)]
    wall_y(N, BX1 - EXT, BX1, AY0, AY1, 0, top, e_open, m_neg="plaster_peel", m_pos="brick_worn", reveal="concrete",
           grime=0.0, bands_pos=bands, bands_neg=ibands)
    door_frame(N, "y", BX1 - EXT, BX1, 19.8, 21.4, F1, F1 + 2.3, "frame")
    marker("D", ["single", 1.6], (BX1 - EXT / 2, 19.8, F1), 90)
    # gym interior
    marker("L", ["fluo_room"], (-2, 13.5, F2 - SLAB - 0.05), 0)
    marker("L", ["fluo_room"], (-2, 18.5, F2 - SLAB - 0.05), 0)
    marker("R", ["interior"], (-2, 16, F1 + 1.6), 0, (11.4, 11.4, 3.2))
    for (x, y, r) in ((-6.5, 20.5, 0), (-5.6, 20.5, 0), (2.8, 11.2, 90)):
        marker("P", ["wooden_crate"], (x, y, F1), r)
    marker("X", ["football"], (-1.0, 17.0, F1 + 0.12), 0)
    marker("X", ["football"], (1.5, 15.0, F1 + 0.12), 0)
    marker("P", ["steel_shelves"], (2.9, 19.5, F1), 270)
    marker("P", ["bench_wood"], (-4.0, 11.0, F1), 0)
    marker("P", ["bench_wood"], (0.0, 11.0, F1), 0)
    # basketball hoop on gym wall (decorative)
    hoop(N, (-2.0, AY1 - EXT - 0.05), facing=(0, -1), wall_mounted=True)
    # steel stairs: annex roof -> main roof (rising toward -x) at y[19.6, 21.4]
    steel_stairs(N, -7.6, -1.2, 19.6, 21.4, F2, ROOF + PARA, along="x", rising=-1)
    # exterior stairs ground -> annex roof on east side (rising toward +y), x[4.3, 5.9]
    steel_stairs(N, 4.3, 5.9, 11.2, 17.6, 0.0, F2, along="y", rising=+1)
    # landing platform
    solid(N, (4.0, 17.6, F2 - 0.12), (5.9, 19.4, F2), "metal_plate")
    railing(N, (5.9, 17.6), (5.9, 19.4), F2, 1.0)
    railing(N, (4.3, 19.4), (5.9, 19.4), F2, 1.0)
    # roof props
    marker("P", ["aircon_unit"], (0.5, 14.0, F2), 90)
    marker("P", ["airduct_single"], (-3.0, 12.5, F2), 0)
    marker("P", ["propane_tank"], (2.8, 21.2, F2), 0)
    marker("J", ["drop"], (-5.0, AY0 + 0.4, F2), 180)   # jump-down link onto shed roof


def hoop(name, pos, facing=(0, 1), wall_mounted=False, z_rim=3.05):
    """Basketball hoop: pole (unless wall mounted), backboard, rim, net."""
    v, c = chunk(name)
    fx, fy = facing
    px, py = pos
    if not wall_mounted:
        base = Vector((px - fx * 1.2, py - fy * 1.2, 0))
        v.cyl(base, base + Vector((0, 0, z_rim + 0.6)), 0.08, "metal_painted", 10)
        top = base + Vector((0, 0, z_rim + 0.6))
        arm_end = Vector((px, py, z_rim + 0.6))
        v.cyl(top, arm_end, 0.06, "metal_painted", 8)
        c.box(base - Vector((0.12, 0.12, 0)), base + Vector((0.12, 0.12, z_rim + 0.6)), "invisible")
    bb = Vector((px, py, z_rim + 0.45))
    w, h, t = 1.8, 1.05, 0.04
    if abs(fx) > abs(fy):
        v.box((bb.x - t, bb.y - w / 2, bb.z - h / 2), (bb.x + t, bb.y + w / 2, bb.z + h / 2), "backboard")
        c.box((bb.x - t, bb.y - w / 2, bb.z - h / 2), (bb.x + t, bb.y + w / 2, bb.z + h / 2), "invisible")
    else:
        v.box((bb.x - w / 2, bb.y - t, bb.z - h / 2), (bb.x + w / 2, bb.y + t, bb.z + h / 2), "backboard")
        c.box((bb.x - w / 2, bb.y - t, bb.z - h / 2), (bb.x + w / 2, bb.y + t, bb.z + h / 2), "invisible")
    rc = Vector((px + fx * 0.35, py + fy * 0.35, z_rim))
    segs = 14
    for i in range(segs):
        a0 = 2 * math.pi * i / segs
        a1 = 2 * math.pi * (i + 1) / segs
        p0 = rc + Vector((math.cos(a0), math.sin(a0), 0)) * 0.23
        p1 = rc + Vector((math.cos(a1), math.sin(a1), 0)) * 0.23
        v.cyl(p0, p1, 0.012, "hoop_orange", 5, caps=False)
    # net: tapered open cylinder with net texture
    for i in range(segs):
        a0 = 2 * math.pi * i / segs
        a1 = 2 * math.pi * (i + 1) / segs
        q = [rc + Vector((math.cos(a0) * 0.22, math.sin(a0) * 0.22, 0)),
             rc + Vector((math.cos(a1) * 0.22, math.sin(a1) * 0.22, 0)),
             rc + Vector((math.cos(a1) * 0.14, math.sin(a1) * 0.14, -0.42)),
             rc + Vector((math.cos(a0) * 0.14, math.sin(a0) * 0.14, -0.42))]
        v.poly(list(reversed(q)), "net", uv_override=[(i / segs * 4, 1), (i / segs * 4, 0), ((i + 1) / segs * 4, 0), ((i + 1) / segs * 4, 1)])


# ------------------------------------------------------------------------------ sheds and container
def shed1():
    N = "shed1"
    x0, x1, y0, y1, h = -6.5, 0.5, 2.0, 7.4, 2.7
    t = 0.12
    solid(N, (x0, y0, 0), (x1, y1, 0.05), {"+z": "floor_concrete", "side": "concrete"})
    # walls: corrugated metal; north door x[-4.2,-2.8]; south half-open roller shutter x[-5.5,-1.5] top 1.25 (crouch/slide)
    wall_x(N, y0, y0 + t, x0, x1, 0.05, h, [(-5.5, -1.5, 0.05, 1.25)], m_neg="corrugated", m_pos="corrugated",
           reveal="metal_painted", grime=0.05)
    wall_x(N, y1 - t, y1, x0, x1, 0.05, h, [(-4.2, -2.8, 0.05, 2.2)], m_neg="corrugated", m_pos="corrugated",
           reveal="metal_painted", grime=0.05)
    wall_y(N, x0, x0 + t, y0, y1, 0.05, h, [], m_neg="corrugated", m_pos="corrugated", reveal="metal_painted", grime=0.05)
    wall_y(N, x1 - t, x1, y0, y1, 0.05, h, [(4.0, 5.2, 0.9, 1.8)], m_neg="corrugated", m_pos="corrugated", reveal="metal_painted", grime=0.05)
    v, _ = chunk(N)
    v.box((-5.55, y0 - 0.12, 1.25), (-1.45, y0 - 0.02, 1.5), "shutter")       # rolled-up shutter drum
    # roof (slight overhang)
    solid(N, (x0 - 0.25, y0 - 0.3, h), (x1 + 0.25, y1 + 0.3, h + 0.12), {"+z": "corrugated_2", "-z": "metal_plate", "side": "metal_painted"})
    door_frame(N, "x", y1 - t, y1, -4.2, -2.8, 0.05, 2.2, "frame")
    marker("L", ["bulb"], ((x0 + x1) / 2, (y0 + y1) / 2, h - 0.1), 0)
    marker("R", ["interior"], ((x0 + x1) / 2, (y0 + y1) / 2, 1.3), 0, (x1 - x0, y1 - y0, 2.6))
    marker("P", ["steel_shelves"], (x0 + 0.4, 4.7, 0.05), 90)
    marker("P", ["hand_truck"], (-0.5, 3.0, 0.05), 200)
    marker("P", ["barrel"], (-0.4, 6.6, 0.05), 0)
    marker("X", ["plastic_crate"], (-1.5, 6.8, 0.05), 20)
    marker("P", ["broom_wood"], (x1 - 0.2, 5.8, 0.05), 90)


def shed2():
    N = "shed2"
    x0, x1, y0, y1, h = 30.0, 38.0, 12.0, 20.0, 3.3
    t = 0.25
    solid(N, (x0, y0, 0), (x1, y1, 0.06), {"+z": "floor_concrete", "side": "concrete"})
    b = [(0.4, "concrete"), (99, "brick_worn")]
    wall_x(N, y0, y0 + t, x0, x1, 0, h, [(32.0, 35.0, 0.06, 2.6)], m_neg="brick_worn", m_pos="plaster_peel", reveal="concrete", grime=0.0, bands_neg=b)
    wall_x(N, y1 - t, y1, x0, x1, 0, h, [(33.0, 35.0, 1.4, 2.4)], m_neg="plaster_peel", m_pos="brick_worn", reveal="concrete", grime=0.0, bands_pos=b)
    wall_y(N, x0, x0 + t, y0, y1, 0, h, [(15.0, 16.8, 0.06, 2.3)], m_neg="brick_worn", m_pos="plaster_peel", reveal="concrete", grime=0.0, bands_neg=b)
    wall_y(N, x1 - t, x1, y0, y1, 0, h, [(15.4, 17.2, 0.06, 2.3)], m_neg="plaster_peel", m_pos="brick_worn", reveal="concrete", grime=0.0, bands_pos=b)
    window(N, "x", y1 - t, y1, 33.0, 35.0, 1.4, 2.4, glass=False, sill_out=+1)
    door_frame(N, "y", x0, x0 + t, 15.0, 16.8, 0.06, 2.3, "frame")
    door_frame(N, "y", x1 - t, x1, 15.4, 17.2, 0.06, 2.3, "frame")
    marker("D", ["single", 1.8], (x0 + t / 2, 15.0, 0.06), 90)
    marker("P", ["rollershutter"], (33.5, y0 - 0.02, 0.06), 0)
    solid(N, (x0 - 0.3, y0 - 0.3, h), (x1 + 0.3, y1 + 0.3, h + 0.15), {"+z": "corrugated", "-z": "metal_plate", "side": "metal_painted"})
    marker("L", ["bulb"], (34, 16, h - 0.1), 0)
    marker("R", ["interior"], (34, 16, 1.6), 0, (7.5, 7.5, 3.2))
    marker("P", ["steel_shelves"], (31.0, 13.2, 0.06), 0)
    marker("P", ["steel_shelves"], (36.9, 18.8, 0.06), 180)
    marker("P", ["wooden_crate"], (35.6, 13.0, 0.06), 5)
    marker("P", ["wooden_crate"], (35.7, 13.1, 0.41), 80)
    marker("X", ["cardboard_box"], (31.2, 18.5, 0.06), 30)
    marker("X", ["trash_can"], (36.8, 13.2, 0.06), 0)
    marker("P", ["boombox"], (35.6, 13.0, 0.76), 200)
    # stacked crates outside to climb onto shed roof (east side)
    for i, (x, y, z) in enumerate(((38.6, 13.0, 0), (38.6, 13.9, 0), (38.6, 13.4, 0.82), (39.3, 13.4, 0))):
        pass
    solid(N, (38.2, 12.4, 0), (39.4, 13.6, 1.1), {"side": "wood_painted", "+z": "planks"})
    solid(N, (38.2, 13.6, 0), (39.0, 14.4, 2.15), {"side": "wood_painted", "+z": "planks"})


def container():
    N = "container"
    x0, x1, y0, y1, h = -32.0, -26.0, -26.5, -24.1, 2.6
    t = 0.08
    solid(N, (x0, y0, 0), (x1, y1, 0.12), {"+z": "planks", "side": "metal_painted"})
    wall_x(N, y0, y0 + t, x0, x1, 0.12, h, [], m_neg="corrugated_2", m_pos="corrugated_2", reveal="metal_painted")
    wall_x(N, y1 - t, y1, x0, x1, 0.12, h, [(-29.5, -28.3, 0.12, 2.1)], m_neg="corrugated_2", m_pos="corrugated_2", reveal="metal_painted")
    solid(N, (x0, y0, h), (x1, y1, h + 0.08), {"side": "metal_painted", "+z": "corrugated_2", "-z": "corrugated_2"})
    # open ends with doors swung open
    v, c = chunk(N)
    v.box((x0 - 1.15, y0 - 0.05, 0.12), (x0 - 0.05, y0, h - 0.05), "corrugated_2")
    c.box((x0 - 1.15, y0 - 0.05, 0.12), (x0 - 0.05, y0, h - 0.05), "invisible")
    v.box((x1 + 0.05, y0 - 0.05, 0.12), (x1 + 1.15, y0, h - 0.05), "corrugated_2")
    c.box((x1 + 0.05, y0 - 0.05, 0.12), (x1 + 1.15, y0, h - 0.05), "invisible")
    marker("R", ["interior"], ((x0 + x1) / 2, (y0 + y1) / 2, 1.3), 0, (6, 2.4, 2.5))


# ------------------------------------------------------------------------------ court, bleachers, grounds
CX0, CX1, CY_0, CY_1 = 4.0, 32.0, -13.5, 1.5


def court():
    N = "court"
    solid(N, (CX0 - 1.5, CY_0 - 1.5, -0.1), (CX1 + 1.5, CY_1 + 1.5, 0.03), {"+z": "asphalt_court", "side": "concrete"})
    v, _ = chunk(N)
    # painted lines quad (alpha texture generated by tools/gen_textures.py, UV 0..1 over the court)
    q = [(CX0, CY_0, 0.034), (CX1, CY_0, 0.034), (CX1, CY_1, 0.034), (CX0, CY_1, 0.034)]
    v.poly(q, "court_lines", (0, 0, 1), uv_override=[(0, 0), (1, 0), (1, 1), (0, 1)])
    cy = (CY_0 + CY_1) / 2
    hoop(N, (CX0 + 1.2, cy), facing=(1, 0))
    hoop(N, (CX1 - 1.2, cy), facing=(-1, 0))
    # fence around the court with gaps (gate north, torn gap east, open south-west corner)
    fx0, fx1, fy0, fy1 = CX0 - 1.4, CX1 + 1.4, CY_0 - 1.4, CY_1 + 1.4
    chainlink_run(N, (fx0, fy1), (fx1, fy1), 3.0, gaps=[(0.38, 0.47), (0.78, 0.84)])
    chainlink_run(N, (fx1, fy1), (fx1, fy0), 3.0, gaps=[(0.42, 0.52)])
    chainlink_run(N, (fx1, fy0), (fx0, fy0), 3.0, gaps=[(0.12, 0.2), (0.55, 0.62)])
    chainlink_run(N, (fx0, fy0), (fx0, fy1), 3.0, gaps=[(0.0, 0.18), (0.6, 0.7)])
    marker("P", ["bench_wood"], (8.0, CY_1 + 0.6, 0.03), 180)
    marker("P", ["bench_wood"], (24.0, CY_1 + 0.6, 0.03), 180)
    marker("X", ["football"], (14.0, -4.0, 0.15), 0)
    marker("X", ["football"], (27.0, -10.0, 0.15), 0)
    marker("P", ["flood_light"], (fx0 + 0.2, fy1 - 0.2, 0.03), 135)
    for x in (6.0, 30.0):
        for y in (fy0 - 0.4, fy1 + 0.4):
            marker("P", ["street_lamp_01"], (x, y, 0.0), 0 if y > 0 else 180)
            marker("L", ["street_lamp"], (x, y, 3.7), 0)
    marker("R", ["outdoor"], ((CX0 + CX1) / 2, cy, 4), 0, (34, 21, 10))
    # bleachers north of the court
    bx0, bx1, by0 = 9.0, 27.0, 4.0
    for i in range(3):
        solid(N, (bx0, by0 + i * 0.75, 0), (bx1, by0 + 3 * 0.75, 0.45 * (i + 1)), {"+z": "concrete_precast", "side": "concrete"}, grime=0.0, grime_amt=0.6)
    for x in (bx0 + 0.3, bx1 - 0.3):
        railing(N, (x, by0 + 0.2), (x, by0 + 2.2), 1.35, 1.0, "metal_painted")


def ground():
    N = "ground"
    # outer ground (beyond the map) and inside base grass
    solid(N, (-140, -140, -0.4), (140, 140, -0.02), {"+z": "grass_dry", "side": "dirt"})
    solid(N, (-40, -32, -0.4), (40, 30, 0.0), {"+z": "grass", "side": "dirt"})
    # paved forecourt in front of the school + around annex
    solid(N, (-38, 0.0, -0.2), (6.0, 10.0, 0.02), {"+z": "paving", "side": "concrete"}, collide=True)
    solid(N, (6.0, 6.5, -0.2), (40.0, 10.5, 0.02), {"+z": "paving", "side": "concrete"})
    solid(N, (4.0, 10.0, -0.2), (12.0, 24.5, 0.02), {"+z": "cracked_concrete", "side": "concrete"})
    solid(N, (-38, 22.0, -0.2), (12.0, 24.5, 0.02), {"+z": "dirty_concrete", "side": "concrete"})
    solid(N, (12.0, 20.5, -0.2), (40.0, 24.5, 0.02), {"+z": "dirty_concrete", "side": "concrete"})
    solid(N, (26.0, 10.5, -0.2), (40.0, 20.5, 0.02), {"+z": "cracked_concrete", "side": "concrete"})
    # parking lot south
    solid(N, (-12.0, -31.5, -0.2), (34.0, -18.0, 0.02), {"+z": "asphalt", "side": "concrete"})
    # paths
    solid(N, (-24.0, -18.0, -0.2), (-21.5, 0.0, 0.02), {"+z": "paving", "side": "concrete"})
    solid(N, (-38.0, -8.0, -0.2), (-24.0, -5.8, 0.02), {"+z": "paving", "side": "concrete"})
    solid(N, (0.5, -18.0, -0.2), (2.5, 0.0, 0.02), {"+z": "paving", "side": "concrete"})
    solid(N, (34.0, -31.5, -0.2), (37.0, 6.5, 0.02), {"+z": "cracked_concrete", "side": "concrete"})
    # dirt patches & playground sand
    solid(N, (-36.0, -22.0, -0.2), (-28.0, -12.0, 0.005), {"+z": "dirt", "side": "dirt"})
    solid(N, (-19.0, -16.0, -0.2), (-9.0, -6.0, 0.012), {"+z": "sand", "side": "concrete"})
    # parking lines -> decals; car stops
    for i in range(8):
        x = -8.0 + i * 3.0
        solid(N, (x, -30.6, 0.02), (x + 1.6, -30.4, 0.14), "concrete")
    # bot waypoints / outdoor probe
    marker("R", ["outdoor"], (0, 0, 5), 0, (80, 64, 14))


def perimeter():
    N = "perimeter"
    wb = [(0.35, "concrete"), (2.55, "brick"), (99, "concrete_precast")]
    # north wall y 30..30.35, pillars every 5m
    wall_x(N, 30.0, 30.35, -40.35, 40.0, -0.1, 2.8, [], m_neg="brick", m_pos="brick", reveal="concrete_precast", grime=0.0, bands_neg=wb, bands_pos=wb)
    wall_y(N, -40.35, -40.0, -32.0, 30.0, -0.1, 2.8, [(-20.0, -17.0, -0.1, 2.2)], m_neg="brick", m_pos="brick", reveal="concrete_precast", grime=0.0, bands_neg=wb, bands_pos=wb)
    for x in range(-40, 41, 5):
        solid(N, (x - 0.25, 29.9, -0.1), (x + 0.25, 30.45, 3.05), {"side": "brick", "+z": "concrete_precast"}, grime=0.0, bands={"side": wb})
    for y in range(-30, 31, 5):
        solid(N, (-40.45, y - 0.25, -0.1), (-39.9, y + 0.25, 3.05), {"side": "brick", "+z": "concrete_precast"}, grime=0.0, bands={"side": wb})
    # rusty gate filling the west wall opening (decorative bars, collides)
    v, c = chunk(N)
    for k in range(13):
        y = -20.0 + k * 0.25
        v.cyl((-40.18, y, 0), (-40.18, y, 2.2), 0.015, "metal_green", 6)
    v.box((-40.22, -20.0, 1.0), (-40.14, -17.0, 1.06), "metal_green")
    c.box((-40.3, -20.0, 0), (-40.05, -17.0, 2.2), "invisible")
    # south and east chain-link fences
    chainlink_run(N, (-40.0, -32.0), (40.0, -32.0), 2.6)
    chainlink_run(N, (40.0, -32.0), (40.0, 30.0), 2.6)
    # invisible boundary walls (tall)
    for lo, hi in (((-41, 30.4, 0), (41, 31, 14)), ((-41, -33, 0), (41, -32.1, 14)), ((-41, -33, 0), (-40.4, 31, 14)), ((40.1, -33, 0), (41, 31, 14))):
        COLL[N].box(lo, hi, "invisible")
    # outside world: streets and sidewalks (south & east), backdrop buildings
    O = "outside"
    solid(O, (-140, -46, -0.1), (140, -36, 0.0), {"+z": "asphalt", "side": "concrete"}, collide=False)
    solid(O, (-140, -36, -0.1), (140, -32.2, 0.12), {"+z": "paving", "side": "concrete"}, collide=False)
    solid(O, (-140, -50, -0.1), (140, -46, 0.12), {"+z": "paving", "side": "concrete"}, collide=False)
    solid(O, (44, -140, -0.1), (54, 140, 0.0), {"+z": "asphalt", "side": "concrete"}, collide=False)
    solid(O, (40.2, -140, -0.1), (44, 140, 0.12), {"+z": "paving", "side": "concrete"}, collide=False)
    solid(O, (54, -140, -0.1), (58, 140, 0.12), {"+z": "paving", "side": "concrete"}, collide=False)
    # north alley and west street
    solid(O, (-140, 31.5, -0.1), (140, 38, 0.0), {"+z": "asphalt", "side": "concrete"}, collide=False)
    solid(O, (-140, 30.4, -0.1), (140, 31.5, 0.12), {"+z": "paving", "side": "concrete"}, collide=False)
    solid(O, (-50, -140, -0.1), (-42, 140, 0.0), {"+z": "asphalt", "side": "concrete"}, collide=False)
    solid(O, (-42, -140, -0.1), (-40.5, 140, 0.12), {"+z": "paving", "side": "concrete"}, collide=False)
    kinds = ["Building_Large_2", "Building_Medium_2_001", "Building_Small_1", "Building_Medium_2_001", "Building_Large_2", "Building_Small_1"]
    # backdrop rows: models face +Z (Godot) = -Y (Blender); rotate so their fronts face the schoolyard
    for i, x in enumerate(range(-62, 70, 21)):
        marker("Y", [kinds[i % 6]], (x, -50.5, 0), 180)
    for i, y in enumerate(range(-52, 52, 21)):
        marker("Y", [kinds[(i + 2) % 6]], (58.5, y, 0), -90)
    for i, x in enumerate(range(-62, 70, 21)):
        marker("Y", [kinds[(i + 4) % 6]], (x, 38.5, 0), 0)
    for i, y in enumerate(range(-52, 52, 21)):
        marker("Y", [kinds[(i + 1) % 6]], (-50.5, y, 0), 90)
    for x in range(-36, 40, 9):
        marker("P", ["street_lamp_01"], (x, -35.2, 0.12), 0)
        marker("L", ["street_lamp"], (x, -35.2, 3.8), 0)
    marker("P", ["covered_car"], (12, -41, 0.0), 90)
    marker("P", ["covered_car"], (49, 8, 0.0), 0)
    marker("P", ["fire_hydrant"], (-10.0, -34.0, 0.12), 0)
    marker("P", ["utility_box"], (42.6, -5.0, 0.12), 90)


def yard_props():
    # trees (Quaternius models, toned in Godot): west yard, north strip, parking edges, outside the walls
    trees = [(-34, -4), (-30, 3.5), (-17, -26), (-35, -28), (-12, -2), (-26, -14), (-37, 26), (-20, 27), (16, 27), (28, 27),
             (38, -14), (38, 2), (-3, -28), (20, -28.5)]
    for i, (x, y) in enumerate(trees):
        kind = "dead" if i % 4 == 3 else "common"
        marker("T", [kind], (x + random.uniform(-0.4, 0.4), y + random.uniform(-0.4, 0.4), 0), random.uniform(0, 360),
               (1, 1, 1))
    for (x, y) in ((-41.3, -10), (-41.3, 6), (-41.3, 20), (-20, 31.0), (0, 31.0), (20, 31.0), (-41.3, -24), (42.2, -20), (42.2, 12), (5, -34.5), (-25, -34.5)):
        marker("T", ["common"], (x, y, 0), random.uniform(0, 360))
    # picnic area west yard
    for (x, y, r) in ((-33, -9.5, 10), (-29, -12.5, -20), (-34.5, -17, 75)):
        marker("P", ["picnic_table"], (x, y, 0.0), r)
    for (x, y, r) in ((-24.8, -3, 90), (-20.7, -10, -90), (-36, 8.5, 180), (-28, 8.5, 180), (-6, 8.6, 180), (14, -17, 0)):
        marker("P", ["bench_wood"], (x, y, 0.02), r)
    # trash cans (knockable), bags, planters
    for (x, y) in ((-25.2, -0.6), (-14, 8.8), (3.6, 9.2), (7, 2.8), (29, 4.8), (36, 5), (-37.5, 0.8), (-21, -17.4), (33, -19), (-9, -19)):
        marker("X", ["trash_can"], (x, y, 0.02), random.uniform(0, 360))
    for (x, y) in ((37.2, 21.5), (37.8, 22.4), (36.6, 22.8), (-7.5, 23.2), (-6.8, 23.6), (15.5, 23.5)):
        marker("X", ["trashbag"], (x, y, 0.02), random.uniform(0, 360))
    for (x, y) in ((-30, 0.6), (-18, 0.6), (-6, 0.6)):
        marker("P", ["planter_box"], (x, y, 0.02), 0)
    marker("P", ["covered_car"], (-2.0, -24.5, 0.02), 75)
    for (x, y, r) in ((14, -20.5, 0), (15.6, -20.5, 0), (17.2, -20.5, 0), (-10.5, -26, 90), (30, -25, 90)):
        marker("P", ["road_barrier"], (x, y, 0.02), r)
    for (x, y) in ((-12.5, -27.5), (8, -27), (25, -23.5)):
        marker("X", ["old_tyre"], (x, y, 0.3), random.uniform(0, 360), rot=(math.radians(90), 0, math.radians(random.uniform(0, 360))))
    marker("P", ["old_tyre"], (-14.2, -9.5, 0.08), 0)
    marker("P", ["old_tyre"], (-13.6, -9.2, 0.25), 30)
    for (x, y) in ((-32.5, -25.3), (-27.0, -25.0)):
        marker("X", ["cardboard_box"], (x, y, 0.12), random.uniform(0, 360))
    marker("P", ["fire_hydrant"], (-37.5, -2.5, 0.0), 0)
    marker("P", ["manhole_cover"], (-15.0, 4.5, 0.021), 0)
    marker("P", ["manhole_cover"], (20.0, -24.0, 0.021), 0)
    marker("P", ["utility_box"], (-7.6, 9.4, 0.02), 180)
    marker("P", ["power_box"], (-36.15, 13.0, 1.3), 270)
    marker("P", ["garden_hose"], (3.0, 9.85, 0.6), 180)
    marker("P", ["ladder_wood"], (-36.6, 21.0, 0.02), 270)
    marker("P", ["security_camera"], (4.2, 22.0, 3.2), 45)
    marker("P", ["spray_cans"], (-27.8, -24.9, 0.12), 30)
    marker("P", ["can_rusted"], (-20.2, -9.4, 0.02), 0)
    marker("X", ["can_rusted"], (8.3, 3.2, 0.02), 0)
    marker("P", ["wet_floor_sign"], (-0.5, 9.0, 0.02), 140)
    marker("X", ["monobloc_chair"], (-3.5, -3.0, 0.02), 40)
    marker("X", ["monobloc_chair"], (-2.4, -3.8, 0.02), -60)
    marker("X", ["barrel"], (-7.0, 1.0, 0.02), 0)
    marker("X", ["barrel"], (37.0, 9.0, 0.02), 0)
    marker("P", ["shrub_a"], (-37.0, 4.0, 0.0), 0)
    marker("P", ["shrub_b"], (-37.5, -20.0, 0.0), 60)
    marker("P", ["shrub_c"], (-15.0, 24.0, 0.0), 120)
    marker("P", ["shrub_a"], (8.0, 26.5, 0.0), 200)
    marker("P", ["shrub_c"], (38.5, -28.0, 0.0), 10)
    marker("P", ["shrub_b"], (-38.0, 28.0, 0.0), 90)
    for i in range(14):
        marker("P", [random.choice(["fern_a", "fern_b"])], (random.uniform(-39, -26), random.uniform(-30, 8), 0.0), random.uniform(0, 360))
    for i in range(10):
        marker("P", [random.choice(["fern_a", "fern_b"])], (random.uniform(-39, 39), random.uniform(25, 29.5), 0.0), random.uniform(0, 360))
    # foliage scatter regions for grass tufts (Godot MultiMesh): (center, size)
    for (cx, cy, sx, sy) in ((-31, -11, 17, 38), (-9.5, -9, 16, 17), (37.5, -13, 4.5, 36), (0, 27, 78, 5), (-38.5, 15, 3, 28),
                             (-10, -31.6, 60, 1.2), (19, -16.2, 26, 2.0)):
        marker("F", ["grass"], (cx, cy, 0), 0, (sx, sy, 1))


def decals():
    # graffiti (textures generated by tools/gen_textures.py) on walls: (texture, location, normal, w, h)
    g = [
        ("graffiti_cheeky", (-20.0, AY0 - 0.01, 1.9), (0, -1, 0), 4.2, 1.6),
        ("graffiti_tag1", (-34.0, AY0 - 0.01, 1.4), (0, -1, 0), 2.2, 1.0),
        ("graffiti_tag2", (-1.0, AY0 - 0.01, 1.2), (0, -1, 0), 2.6, 1.1),
        ("graffiti_bubble", (20.0, 30.0 - 0.01, 1.3), (0, -1, 0), 5.0, 1.8),
        ("graffiti_tag3", (-40.0 + 0.01, 0.0, 1.3), (1, 0, 0), 3.0, 1.2),
        ("graffiti_arrow", (30.0 - 0.01, 18.5, 1.5), (-1, 0, 0), 1.8, 1.2),
        ("graffiti_tag1", (BX1 + 0.01, 20.5, 1.4), (1, 0, 0), 2.2, 1.0),
        ("graffiti_crown", (-31.0, -24.1 + 0.01, 1.5), (0, 1, 0), 2.0, 1.4),
        ("graffiti_tag2", (-8.0, 30.0 - 0.01, 1.3), (0, -1, 0), 2.6, 1.1),
        ("graffiti_bubble2", (-40.0 + 0.01, -26.0, 1.4), (1, 0, 0), 4.0, 1.6),
        ("graffiti_tag3", (38.0 + 0.01, 13.0, 2.4), (1, 0, 0), 2.0, 0.8),
        ("graffiti_chase", (-22.0, AY1 + 0.01, 1.6), (0, 1, 0), 3.4, 1.3),
    ]
    for tex, loc, n, w, h in g:
        wall_decal(tex, loc, n, w, h)
    # leaks below windows & roof edges
    for x in (-33.2, -29.2, -17.6, -11.4):
        wall_decal("leak", (x, AY0 - 0.01, F2 - 0.4), (0, -1, 0), 1.6, 2.6)
    for x in (-33.0, -23.0, -12.0):
        wall_decal("leak", (x, AY1 + 0.01, ROOF - 0.6), (0, 1, 0), 2.0, 3.0)
    wall_decal("leak", (-4.0, AY0 - 0.01, F2 - 0.3), (0, -1, 0), 2.0, 2.4)
    wall_decal("leak", (34.0, 12.0 - 0.01, 2.6), (0, -1, 0), 2.4, 2.4)
    # floor decals

    for i in range(8):
        marker("G", ["gum"], (random.uniform(-36, 4), random.uniform(0.5, 9.5), 0.04), random.uniform(0, 360), (1.2, 1.2, 0.3))

    # parking bay lines
    for i in range(9):
        x = -8.5 + i * 3.0
        marker("G", ["paint_line"], (x, -27.5, 0.05), 0, (0.12, 6.0, 0.3))


def spawns_and_pickups():
    spawns = [(-30, -5), (-16, -12), (2, -22), (18, -5), (26, -24), (36, 0), (20, 14), (-2, 5), (-22, 26.5), (-28, 16.0),
              (8, 22), (-36, -26)]
    for i, (x, y) in enumerate(spawns):
        z = F1 if (AX0 < x < AX1 and AY0 < y < AY1) else 0.1
        marker("S", [], (x, y, z), random.uniform(0, 360))
    pickups = [(-14, -11), (18, -6), (33, 16), (-30, 16), (-22, 16, F2), (-3, 16), (-2, 18, F2), (-28, 16, ROOF), (-3.5, 4.5),
               (-29, -25.3), (12, -24), (36, -20), (18, 5.0, 1.35), (-36, -14)]
    for p in pickups:
        z = p[2] if len(p) > 2 else 0.05
        marker("K", [], (p[0], p[1], z + 0.05), 0)


def bot_links():
    # navigation jump/drop links: from -> to (bots can drop off ledges)
    links = [
        ((-5.0, 10.4, F2), (-5.0, 7.0, 2.85)),     # annex roof -> shed roof
        ((-3.0, 2.6, 2.85), (-3.0, 1.2, 0.05)),     # shed roof -> ground (south)
        ((-34.0, 9.6, F2 + 0.6), (-34.0, 8.2, 0.05)),  # broken 2F window -> forecourt
        ((-11.4, 10.2, F1 + 0.5), (-11.4, 9.0, 0.05)),  # broken GF window
        ((-11.4, 9.0, 0.05), (-11.4, 11.0, F1)),
        ((3.8, 21.8, F2), (3.8, 23.4, 0.05)),       # annex roof north edge drop
        ((38.6, 14.0, 2.15), (37.5, 14.0, 3.45)),   # crates -> shed2 roof
        ((37.6, 14.0, 3.45), (38.8, 12.9, 1.1)),
        ((38.8, 12.9, 1.1), (39.8, 12.0, 0.05)),
    ]
    for (a, b) in links:
        marker("J", [f"{b[0]:.2f}", f"{b[1]:.2f}", f"{b[2]:.2f}"], a, 0)


def cameras():
    # (name, location, look_at) for menu backdrop & QC screenshots
    shots = [
        ("menu", (2.0, -9.5, 2.2), (-14, 8, 3.5)),
        ("court", (2.5, -15.5, 4.0), (18, -4, 0.5)),
        ("school", (-14, -6, 5.5), (-24, 14, 3)),
        ("roof", (-30, 12, ROOF + 3), (-10, 18, ROOF)),
        ("corridor", (-34.5, 16, F1 + 1.7), (-10, 16, F1 + 1.4)),
        ("yard", (-10, -28, 3.0), (-30, -5, 1.0)),
        ("aerial", (40, -40, 32), (0, 0, 0)),
        ("sheds", (24, 6, 3.0), (36, 17, 1.5)),
        ("classroom", (-35, 21.2, F1 + 1.8), (-27, 18, F1 + 0.6)),
    ]
    for n, loc, tgt in shots:
        d = Vector(tgt) - Vector(loc)
        rot = d.to_track_quat("-Z", "Y").to_euler()
        marker("C", [n], loc, rot=rot)


def east_roof_parapet_gap():
    """Cut the main-roof parapet where the annex steel stairs arrive: rebuild the east wall top."""
    # The east wall of building A was built full height; carve the gap by replacing the parapet
    # portion with collision-free space is not possible post hoc, so the steel stairs end on a small
    # landing that clears the parapet (top of parapet = ROOF + PARA). We add a landing + 2 steps down.
    N = "annex"
    solid(N, (-8.3 - 0.0, 19.6, ROOF + PARA - 0.02), (-7.6, 21.4, ROOF + PARA + 0.06), "metal_plate")
    stairs(N, -9.6, -8.3, 19.6, 21.4, ROOF, ROOF + PARA, along="x", rising=+1, mat="metal_plate")


def build():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    building_a()
    building_a_roof()
    annex()
    east_roof_parapet_gap()
    shed1()
    shed2()
    container()
    court()
    ground()
    perimeter()
    yard_props()
    decals()
    spawns_and_pickups()
    bot_links()
    cameras()
    col = bpy.context.scene.collection
    for name in CHUNKS:
        CHUNKS[name].to_object(col)
        COLL[name].to_object(col)
    for (name, loc, rot, scale) in MARKERS:
        e = bpy.data.objects.new(name, None)
        e.location = loc
        e.rotation_euler = rot
        e.scale = scale
        e.empty_display_type = "ARROWS"
        col.objects.link(e)
    OUT.mkdir(parents=True, exist_ok=True)
    BLEND.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=str(BLEND / "schoolyard.blend"))
    bpy.ops.export_scene.gltf(filepath=str(OUT / "schoolyard.glb"), export_format="GLB", export_yup=True,
                              export_apply=True, export_animations=False, export_vertex_color="ACTIVE",
                              export_all_vertex_colors=True, export_materials="EXPORT")
    tris = sum(sum(len(p.vertices) - 2 for p in o.data.polygons) for o in bpy.data.objects if o.type == "MESH" and not o.name.endswith("-colonly"))
    print(f"LEVEL BUILT: {len(CHUNKS)} chunks, {len(MARKERS)} markers, {tris} visual tris")


build()
