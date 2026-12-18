"""Procedural, original furniture / prop library for the Old Campus Rec Club arena.

Every function builds into a Placer (local frame: origin on the floor, FRONT = -Y, up = +Z) and
adds simple collision boxes for anything a player should bump into. Materials are names resolved
in Godot by game/level/arena_materials.gd (procedural stylised shaders, no big textures).
"""
import math
import random
from mathutils import Vector


# ------------------------------------------------------------------------------ placer

class Placer:
    """Pushes the same local transform on a visual builder and a collision builder."""

    def __init__(self, W, group, surface="concrete", loc=(0, 0, 0), rot=0.0, scale=1.0, interior=False):
        self.W = W
        self.vb = W.v(group, interior)
        self.cb = W.c(surface)
        self.args = (tuple(loc), rot, scale)

    def __enter__(self):
        self._ca = self.vb.at(*self.args)
        self._ca.__enter__()
        self._cc = self.cb.at(*self.args)
        self._cc.__enter__()
        return self

    def __exit__(self, *exc):
        self._cc.__exit__(*exc)
        self._ca.__exit__(*exc)
        return False

    # visual
    def box(self, lo, hi, mats, **kw):
        self.vb.box(lo, hi, mats, **kw)

    def bbox(self, lo, hi, mats, r=0.03):
        bevel_box(self.vb, lo, hi, mats, r)

    def cyl(self, p0, p1, r, mat, segs=12, **kw):
        self.vb.cyl(p0, p1, r, mat, segs=segs, **kw)

    def sphere(self, c, r, mat, segs=12, rings=7, squash=1.0):
        self.vb.sphere(c, r, mat, segs=segs, rings=rings, squash=squash)

    def poly(self, pts, mat, **kw):
        self.vb.poly(pts, mat, **kw)

    def poly2(self, pts, mat):
        """Double-sided polygon (two faces)."""
        self.vb.poly(pts, mat, subdivide=False)
        self.vb.poly(list(reversed(pts)), mat, subdivide=False)

    def prism(self, outline, z0, z1, mat, **kw):
        self.vb.prism(outline, z0, z1, mat, **kw)

    def ngon(self, c, r, z, mat, segs=16, up=True):
        pts = [(c[0] + math.cos(2 * math.pi * i / segs) * r, c[1] + math.sin(2 * math.pi * i / segs) * r, z) for i in range(segs)]
        self.vb.poly(pts if up else list(reversed(pts)), mat, subdivide=False)

    def extrude_x(self, prof, x0, x1, mat, side_mat=None, edge_mats=None):
        """Extrude a CCW (y, z) profile between x0 and x1."""
        n = len(prof)
        self.vb.poly([(x1, y, z) for y, z in prof], side_mat or mat, subdivide=False)
        self.vb.poly([(x0, y, z) for y, z in reversed(prof)], side_mat or mat, subdivide=False)
        for i in range(n):
            a, b = prof[i], prof[(i + 1) % n]
            m = edge_mats[i] if edge_mats and i < len(edge_mats) and edge_mats[i] else mat
            self.vb.poly([(x0, a[0], a[1]), (x0, b[0], b[1]), (x1, b[0], b[1]), (x1, a[0], a[1])], m, subdivide=False)

    # collision
    def col(self, lo, hi):
        self.cb.box(lo, hi, "col")

    def colc(self, cx, cy, r, z0, z1, n=8):
        pts = [(cx + math.cos(2 * math.pi * (i + 0.5) / n) * r, cy + math.sin(2 * math.pi * (i + 0.5) / n) * r) for i in range(n)]
        self.cb.prism(pts, z0, z1, "col")

    def col_ramp(self, x0, x1, y0, y1, z_lo, z_hi, along="x", rising=1):
        self.cb.ramp(x0, x1, y0, y1, z_lo, z_hi, along=along, rising=rising, thick=max(0.05, min(z_lo, z_hi) + 0.05), mat="col")

    # markers
    def mark(self, kind, args, p=(0, 0, 0), rot=0.0):
        wp = self.vb.tp(p)
        rz = self.vb.M.to_euler("XYZ").z
        self.W.marker(kind, args, tuple(wp), math.degrees(rz) + rot)


# ------------------------------------------------------------------------------ geometry helpers

def bevel_box(vb, lo, hi, mats, r=0.03):
    lo, hi = Vector(lo), Vector(hi)
    r = max(0.0005, min(r, (hi.x - lo.x) * 0.45, (hi.y - lo.y) * 0.45, (hi.z - lo.z) * 0.45))
    c = (lo + hi) / 2
    X, Y, Z = (lo.x, hi.x), (lo.y, hi.y), (lo.z, hi.z)

    def m(face):
        if isinstance(mats, str):
            return mats
        if face == "+z" and "top" in mats:
            return mats["top"]
        if face == "-z" and "bottom" in mats:
            return mats["bottom"]
        return mats.get(face, mats.get("side", next(iter(mats.values()))))

    def v(ix, iy, iz, axis):
        sx, sy, sz = (1 if ix else -1), (1 if iy else -1), (1 if iz else -1)
        x, y, z = X[ix], Y[iy], Z[iz]
        if axis == 0:
            return Vector((x, y - sy * r, z - sz * r))
        if axis == 1:
            return Vector((x - sx * r, y, z - sz * r))
        return Vector((x - sx * r, y - sy * r, z))

    def emit(pts, mat):
        n = (pts[1] - pts[0]).cross(pts[2] - pts[0])
        cen = sum(pts, Vector()) / len(pts)
        if n.dot(cen - c) < 0:
            pts = list(reversed(pts))
        vb.poly([tuple(p) for p in pts], mat, subdivide=len(pts) == 4)

    for axis, name in ((0, "x"), (1, "y"), (2, "z")):
        others = [a for a in (0, 1, 2) if a != axis]
        for side in (0, 1):
            pts = []
            for a, b in ((0, 0), (1, 0), (1, 1), (0, 1)):
                idx = [0, 0, 0]
                idx[axis] = side
                idx[others[0]] = a
                idx[others[1]] = b
                pts.append(v(*idx, axis))
            emit(pts, m(("+" if side else "-") + name))
    side_mat = None if isinstance(mats, str) else mats.get("side")
    for a1, a2 in ((0, 1), (0, 2), (1, 2)):
        a3 = 3 - a1 - a2
        for s1 in (0, 1):
            for s2 in (0, 1):
                pts = []
                for s3, first in ((0, a1), (0, a2), (1, a2), (1, a1)):
                    idx = [0, 0, 0]
                    idx[a1] = s1
                    idx[a2] = s2
                    idx[a3] = s3
                    pts.append(v(*idx, first))
                face = ("+" if s1 else "-") + "xyz"[a1]
                if a2 == 2:
                    face = "+z" if s2 else "-z"
                emit(pts, side_mat or m(face))
    for ix in (0, 1):
        for iy in (0, 1):
            for iz in (0, 1):
                emit([v(ix, iy, iz, 0), v(ix, iy, iz, 1), v(ix, iy, iz, 2)], side_mat or m("+z" if iz else "-z"))


# ------------------------------------------------------------------------------ seating / tables

def bench(P, L=1.8, wood="wood_bench", metal="metal_dark", back=True):
    h, d = 0.45, 0.48
    for sx in (-1, 1):
        x = sx * (L / 2 - 0.2)
        P.box((x - 0.03, -d / 2 + 0.03, 0), (x + 0.03, -d / 2 + 0.09, h - 0.04), metal)
        P.box((x - 0.03, d / 2 - 0.12, 0), (x + 0.03, d / 2 - 0.06, h - 0.04), metal)
        P.box((x - 0.035, -d / 2 + 0.02, h - 0.08), (x + 0.035, d / 2 - 0.02, h - 0.04), metal)
        if back:
            P.box((x - 0.03, d / 2 - 0.07, h - 0.04), (x + 0.03, d / 2 - 0.01, 0.9), metal)
    for i in range(3):
        y0 = -d / 2 + i * d / 3
        P.bbox((-L / 2, y0 + 0.012, h - 0.04), (L / 2, y0 + d / 3 - 0.012, h), wood, 0.012)
    if back:
        for zc in (0.62, 0.8):
            P.bbox((-L / 2, d / 2 - 0.05, zc - 0.055), (L / 2, d / 2 + 0.0, zc + 0.055), wood, 0.012)
    P.col((-L / 2, -d / 2, 0), (L / 2, d / 2, h))
    if back:
        P.col((-L / 2, d / 2 - 0.07, h), (L / 2, d / 2, 0.9))


def picnic_table(P, wood="wood_bench", metal="metal_dark", L=1.9):
    P.bbox((-L / 2, -0.38, 0.72), (L / 2, 0.38, 0.77), wood, 0.015)
    for sy in (-1, 1):
        P.bbox((-L / 2, sy * 0.62 - 0.15, 0.42), (L / 2, sy * 0.62 + 0.15, 0.46), wood, 0.012)
    for sx in (-1, 1):
        x = sx * (L / 2 - 0.25)
        P.box((x - 0.035, -0.8, 0.36), (x + 0.035, 0.8, 0.42), metal)
        for sy in (-1, 1):
            P.box((x - 0.03, sy * 0.32 - 0.03, 0), (x + 0.03, sy * 0.32 + 0.03, 0.72), metal)
            P.box((x - 0.03, sy * 0.66 - 0.03, 0), (x + 0.03, sy * 0.66 + 0.03, 0.36), metal)
    P.col((-L / 2, -0.38, 0), (L / 2, 0.38, 0.77))
    for sy in (-1, 1):
        P.col((-L / 2, sy * 0.62 - 0.15, 0), (L / 2, sy * 0.62 + 0.15, 0.46))


def chair(P, seat="plastic_white", frame="metal_dark"):
    P.bbox((-0.22, -0.22, 0.42), (0.22, 0.22, 0.46), seat, 0.015)
    P.bbox((-0.22, 0.17, 0.46), (0.22, 0.22, 0.86), seat, 0.015)
    for sx in (-1, 1):
        for sy in (-1, 1):
            P.box((sx * 0.19 - 0.015, sy * 0.19 - 0.015, 0), (sx * 0.19 + 0.015, sy * 0.19 + 0.015, 0.42), frame)
    P.col((-0.22, -0.22, 0), (0.22, 0.22, 0.46))


def round_table_set(P, fabric=("fabric_red", "fabric_cream"), top="plastic_white", chairs=4, umbrella=True, seat="plastic_white"):
    P.cyl((0, 0, 0.71), (0, 0, 0.75), 0.48, top, segs=20)
    P.cyl((0, 0, 0.0), (0, 0, 0.71), 0.04, "metal_dark", segs=8)
    P.cyl((0, 0, 0.0), (0, 0, 0.04), 0.3, "metal_dark", segs=12)
    P.colc(0, 0, 0.48, 0, 0.75, 10)
    if umbrella:
        P.cyl((0, 0, 0.75), (0, 0, 2.5), 0.025, "metal_galv", segs=6, caps=False)
        n = 10
        apex = (0, 0, 2.5)
        for i in range(n):
            a0 = 2 * math.pi * i / n
            a1 = 2 * math.pi * (i + 1) / n
            p0 = (math.cos(a0) * 1.4, math.sin(a0) * 1.4, 2.08)
            p1 = (math.cos(a1) * 1.4, math.sin(a1) * 1.4, 2.08)
            mat = fabric[i % 2]
            P.poly([p0, p1, apex], mat, subdivide=False)
            P.poly([apex, p1, p0], mat, subdivide=False)
            # valance flap
            q0 = (p0[0], p0[1], 1.96)
            q1 = (p1[0], p1[1], 1.96)
            P.poly2([q0, q1, p1, p0], mat)
        P.sphere((0, 0, 2.53), 0.05, "metal_galv", segs=8, rings=4)
    for i in range(chairs):
        a = 2 * math.pi * i / chairs + math.pi / 4
        x, y = math.cos(a) * 0.85, math.sin(a) * 0.85
        with P.vb.at((x, y, 0), math.degrees(a) - 90 + 180):
            with P.cb.at((x, y, 0), math.degrees(a) - 90 + 180):
                chair(P, seat=seat)


def long_table(P, L=4.2, top="plastic_white", seat="plastic_teal", metal="metal_galv"):
    P.bbox((-L / 2, -0.42, 0.72), (L / 2, 0.42, 0.76), {"top": top, "side": metal}, 0.012)
    for sy in (-1, 1):
        P.bbox((-L / 2 + 0.1, sy * 0.72 - 0.16, 0.42), (L / 2 - 0.1, sy * 0.72 + 0.16, 0.46), seat, 0.02)
    for sx in (-1, 0, 1):
        x = sx * (L / 2 - 0.4)
        P.box((x - 0.04, -0.8, 0.36), (x + 0.04, 0.8, 0.42), metal)
        P.box((x - 0.04, -0.05, 0), (x + 0.04, 0.05, 0.72), metal)
        P.box((x - 0.04, -0.6, 0), (x + 0.04, 0.6, 0.05), metal)
    P.col((-L / 2, -0.42, 0), (L / 2, 0.42, 0.76))
    for sy in (-1, 1):
        P.col((-L / 2 + 0.1, sy * 0.72 - 0.16, 0), (L / 2 - 0.1, sy * 0.72 + 0.16, 0.46))


def sofa(P, W=2.0, fabric="fabric_red", feet="wood_dark"):
    P.bbox((-W / 2, -0.45, 0.1), (W / 2, 0.45, 0.4), fabric, 0.05)
    n = 3 if W > 1.6 else 2
    cw = (W - 0.3) / n
    for i in range(n):
        x0 = -W / 2 + 0.15 + i * cw
        P.bbox((x0 + 0.01, -0.42, 0.4), (x0 + cw - 0.01, 0.25, 0.53), fabric, 0.06)
        P.bbox((x0 + 0.01, 0.12, 0.45), (x0 + cw - 0.01, 0.4, 0.92), fabric, 0.07)
    for sx in (-1, 1):
        P.bbox((sx * W / 2 - 0.15 if sx > 0 else -W / 2, -0.45, 0.1), (W / 2 if sx > 0 else -W / 2 + 0.15, 0.45, 0.68), fabric, 0.06)
    for sx in (-1, 1):
        for sy in (-1, 1):
            P.cyl((sx * (W / 2 - 0.08), sy * 0.36, 0), (sx * (W / 2 - 0.08), sy * 0.36, 0.1), 0.035, feet, segs=8)
    P.col((-W / 2, -0.45, 0), (W / 2, 0.45, 0.53))
    P.col((-W / 2, 0.12, 0.53), (W / 2, 0.45, 0.92))


def coffee_table(P, W=1.1, D=0.6):
    P.bbox((-W / 2, -D / 2, 0.36), (W / 2, D / 2, 0.41), "wood_light", 0.015)
    for sx in (-1, 1):
        for sy in (-1, 1):
            P.box((sx * (W / 2 - 0.06) - 0.02, sy * (D / 2 - 0.06) - 0.02, 0), (sx * (W / 2 - 0.06) + 0.02, sy * (D / 2 - 0.06) + 0.02, 0.36), "metal_dark")
    P.box((-0.2, -0.1, 0.41), (0.05, 0.12, 0.425), "plastic_red")
    P.box((0.1, -0.05, 0.41), (0.32, 0.14, 0.43), "plastic_yellow")
    P.col((-W / 2, -D / 2, 0), (W / 2, D / 2, 0.41))


def bean_bag(P, fabric="fabric_mustard"):
    P.sphere((0, 0, 0.3), 0.45, fabric, segs=12, rings=7, squash=0.66)
    P.sphere((0, 0.18, 0.5), 0.3, fabric, segs=10, rings=6, squash=0.7)
    P.colc(0, 0, 0.42, 0, 0.5, 8)


def rug(P, W, D, mat="carpet_rug"):
    P.box((-W / 2, -D / 2, 0.0), (W / 2, D / 2, 0.012), mat)


# ------------------------------------------------------------------------------ outdoor furniture

def trash_bin(P, body="metal_green"):
    P.cyl((0, 0, 0), (0, 0, 0.86), 0.27, body, segs=14)
    P.cyl((0, 0, 0.86), (0, 0, 0.94), 0.3, "metal_dark", segs=14)
    P.cyl((0, 0, 0.94), (0, 0, 1.0), 0.16, "metal_dark", segs=10)
    for i in range(3):
        z = 0.2 + i * 0.25
        P.cyl((0, 0, z), (0, 0, z + 0.03), 0.28, "metal_dark", segs=14, caps=False)
    P.colc(0, 0, 0.3, 0, 0.95, 8)


def lamp_post(P, h=4.2, head="emit_lamp"):
    P.cyl((0, 0, 0), (0, 0, 0.35), 0.16, "metal_dark", segs=10)
    P.cyl((0, 0, 0.35), (0, 0, h), 0.06, "metal_dark", segs=8, r1=0.045)
    P.cyl((0, 0, h), (0, 0, h + 0.06), 0.14, "metal_dark", segs=8)
    P.bbox((-0.14, -0.14, h + 0.06), (0.14, 0.14, h + 0.46), head, 0.02)
    for sx in (-1, 1):
        for sy in (-1, 1):
            P.box((sx * 0.15 - 0.015, sy * 0.15 - 0.015, h + 0.06), (sx * 0.15 + 0.015, sy * 0.15 + 0.015, h + 0.46), "metal_dark")
    P.prism([(-0.2, -0.2), (0.2, -0.2), (0.2, 0.2), (-0.2, 0.2)], h + 0.46, h + 0.5, "metal_dark")
    P.vb.poly([(-0.2, -0.2, h + 0.5), (0.2, -0.2, h + 0.5), (0, 0, h + 0.68)], "metal_dark", subdivide=False)
    P.vb.poly([(0.2, -0.2, h + 0.5), (0.2, 0.2, h + 0.5), (0, 0, h + 0.68)], "metal_dark", subdivide=False)
    P.vb.poly([(0.2, 0.2, h + 0.5), (-0.2, 0.2, h + 0.5), (0, 0, h + 0.68)], "metal_dark", subdivide=False)
    P.vb.poly([(-0.2, 0.2, h + 0.5), (-0.2, -0.2, h + 0.5), (0, 0, h + 0.68)], "metal_dark", subdivide=False)
    P.col((-0.16, -0.16, 0), (0.16, 0.16, 3.0))


def drinking_fountain(P):
    P.bbox((-0.2, -0.2, 0), (0.2, 0.2, 0.86), "stone", 0.03)
    P.cyl((0, -0.05, 0.86), (0, -0.05, 0.92), 0.22, "metal_galv", segs=14, r1=0.25)
    P.cyl((0, 0.1, 0.92), (0, 0.06, 1.0), 0.02, "metal_galv", segs=6)
    P.col((-0.25, -0.25, 0), (0.25, 0.25, 0.95))


def planter_box(P, W, D, H=0.5, mat="planter_wood", plants="leaves_b", seed=1, flowers=None):
    P.bbox((-W / 2, -D / 2, 0), (W / 2, D / 2, H), {"top": mat, "side": mat}, 0.03)
    P.box((-W / 2 + 0.08, -D / 2 + 0.08, H - 0.06), (W / 2 - 0.08, D / 2 - 0.08, H - 0.02), "soil")
    rng = random.Random(seed)
    n = max(2, int(W * D * 4))
    for i in range(n):
        x = rng.uniform(-W / 2 + 0.25, W / 2 - 0.25)
        y = rng.uniform(-D / 2 + 0.2, D / 2 - 0.2)
        r = rng.uniform(0.2, 0.32)
        P.sphere((x, y, H + r * 0.6), r, plants, segs=9, rings=5, squash=0.85)
    if flowers:
        for i in range(n):
            x = rng.uniform(-W / 2 + 0.2, W / 2 - 0.2)
            y = rng.uniform(-D / 2 + 0.15, D / 2 - 0.15)
            P.sphere((x, y, H + 0.32), 0.06, flowers, segs=6, rings=3)
    P.col((-W / 2, -D / 2, 0), (W / 2, D / 2, H))


def planter_round(P, r=0.9, H=0.5, mat="terracotta", top="stone_light"):
    P.vb.tube_ring((0, 0), r - 0.14, r, 0, H, mat, segs=20, top_mat=top)
    P.ngon((0, 0), r - 0.14, H - 0.05, "soil", segs=20)
    P.colc(0, 0, r, 0, H, 10)


def plant_pot(P, r=0.28, h=0.45, leaves="leaves_b", seed=3):
    P.cyl((0, 0, 0), (0, 0, h), r * 0.8, "terracotta", segs=12, r1=r)
    P.ngon((0, 0), r * 0.95, h - 0.03, "soil", segs=12)
    rng = random.Random(seed)
    for i in range(5):
        a = rng.uniform(0, math.tau)
        rr = rng.uniform(0.0, r * 0.6)
        s = rng.uniform(0.2, 0.3)
        P.sphere((math.cos(a) * rr, math.sin(a) * rr, h + 0.2 + rng.uniform(0, 0.35)), s, leaves, segs=8, rings=5)
    P.colc(0, 0, r, 0, h + 0.4, 8)


def bike_rack(P, n=4):
    for i in range(n):
        x = (i - (n - 1) / 2) * 0.7
        P.cyl((x, -0.35, 0), (x, -0.35, 0.7), 0.025, "metal_galv", segs=6, caps=False)
        P.cyl((x, 0.35, 0), (x, 0.35, 0.7), 0.025, "metal_galv", segs=6, caps=False)
        P.cyl((x, -0.35, 0.7), (x, 0.35, 0.7), 0.025, "metal_galv", segs=6, caps=False)
    P.col((-(n - 1) * 0.35 - 0.05, -0.38, 0), ((n - 1) * 0.35 + 0.05, 0.38, 0.75))


def string_lights(P, a, b, sag=0.5, n=10):
    """Catenary of bulbs between two local points."""
    a, b = Vector(a), Vector(b)
    prev = None
    for i in range(n + 1):
        t = i / n
        p = a.lerp(b, t)
        p.z -= sag * 4 * t * (1 - t)
        if prev is not None:
            P.cyl(tuple(prev), tuple(p), 0.006, "metal_dark", segs=4, caps=False, smooth=False)
        if 0 < i < n:
            P.sphere((p.x, p.y, p.z - 0.06), 0.045, "emit_bulb", segs=6, rings=4)
        prev = p


def wood_post(P, h=3.0):
    P.bbox((-0.07, -0.07, 0), (0.07, 0.07, h), "wood_dark", 0.01)
    P.col((-0.08, -0.08, 0), (0.08, 0.08, h))


# ------------------------------------------------------------------------------ vegetation

def tree(P, h=4.6, r=2.4, seed=1, leaves="leaves_a", bark="bark"):
    rng = random.Random(seed)
    trunk_top = h * 0.55
    P.cyl((0, 0, 0), (0, 0, trunk_top), 0.24, bark, segs=10, r1=0.15)
    P.cyl((0, 0, -0.02), (0, 0, 0.12), 0.36, bark, segs=10, r1=0.24)
    cz = trunk_top + r * 0.55
    blobs = [(0, 0, cz, r)]
    for i in range(6):
        a = i * math.tau / 6 + rng.uniform(-0.3, 0.3)
        d = r * rng.uniform(0.5, 0.68)
        blobs.append((math.cos(a) * d, math.sin(a) * d, cz + rng.uniform(-r * 0.3, r * 0.15), r * rng.uniform(0.55, 0.72)))
    blobs.append((rng.uniform(-0.3, 0.3), rng.uniform(-0.3, 0.3), cz + r * 0.6, r * 0.62))
    for i, (x, y, z, br) in enumerate(blobs[1:4]):
        P.cyl((0, 0, trunk_top - 0.4), (x * 0.6, y * 0.6, z - br * 0.2), 0.09, bark, segs=6, r1=0.05)
    for (x, y, z, br) in blobs:
        P.sphere((x, y, z), br, leaves, segs=12, rings=8, squash=0.82)
    P.colc(0, 0, 0.26, 0, 2.4, 8)


def bush(P, r=0.6, leaves="leaves_b", seed=2):
    rng = random.Random(seed)
    P.sphere((0, 0, r * 0.6), r, leaves, segs=10, rings=6, squash=0.8)
    for i in range(3):
        a = rng.uniform(0, math.tau)
        P.sphere((math.cos(a) * r * 0.55, math.sin(a) * r * 0.55, r * 0.45), r * 0.65, leaves, segs=9, rings=5, squash=0.8)
    P.colc(0, 0, r * 0.9, 0, r * 1.1, 8)


def hedge(P, L, h=0.75, w=0.7, leaves="hedge"):
    P.bbox((-L / 2, -w / 2, 0), (L / 2, w / 2, h), leaves, 0.14)
    P.col((-L / 2, -w / 2, 0), (L / 2, w / 2, h))


def palm(P, h=5.6, lean=(0.5, 0.2), seed=4, fronds=11):
    rng = random.Random(seed)
    segs = 10
    pts = []
    for i in range(segs + 1):
        t = i / segs
        pts.append(Vector((lean[0] * t * t, lean[1] * t * t, h * t)))
    for i in range(segs):
        r0 = 0.21 - 0.07 * i / segs
        r1 = 0.21 - 0.07 * (i + 1) / segs
        P.cyl(tuple(pts[i]), tuple(pts[i + 1]), r0 * 1.1, "palm_trunk", segs=9, r1=r1 * 0.92, caps=False)
    top = pts[-1]
    P.sphere(tuple(top + Vector((0, 0, 0.05))), 0.24, "palm_trunk", segs=8, rings=5)
    for i in range(3):
        a = i * math.tau / 3 + 0.4
        P.sphere(tuple(top + Vector((math.cos(a) * 0.17, math.sin(a) * 0.17, -0.12))), 0.1, "coconut", segs=7, rings=4)
    for k in range(fronds):
        a = k * math.tau / fronds + rng.uniform(-0.15, 0.15)
        d = Vector((math.cos(a), math.sin(a), 0))
        perp = Vector((-d.y, d.x, 0))
        L = rng.uniform(2.3, 2.9)
        elev = rng.uniform(0.35, 0.85)
        droop = rng.uniform(1.4, 2.0)
        n = 9
        spine = []
        for j in range(n + 1):
            u = j / n
            spine.append(top + d * (L * u) + Vector((0, 0, math.sin(elev) * L * u - droop * u * u)))
        for side in (-1, 1):
            for j in range(n):
                u0, u1 = j / n, (j + 1) / n
                w0 = 0.62 * math.sin(math.pi * min(1.0, u0 * 1.08 + 0.05)) + 0.04
                w1 = 0.62 * math.sin(math.pi * min(1.0, u1 * 1.08 + 0.05)) + 0.04
                e0 = spine[j] + perp * side * w0 + Vector((0, 0, -0.22 * w0))
                e1 = spine[j + 1] + perp * side * w1 + Vector((0, 0, -0.22 * w1))
                quad = [tuple(spine[j]), tuple(spine[j + 1]), tuple(e1), tuple(e0)]
                uv = [(u0, 0.0), (u1, 0.0), (u1, 1.0), (u0, 1.0)]
                if side < 0:
                    quad = [quad[1], quad[0], quad[3], quad[2]]
                    uv = [uv[1], uv[0], uv[3], uv[2]]
                P.vb.poly(quad, "palm_leaf", uv=uv, subdivide=False)
    P.colc(0, 0, 0.24, 0, 2.4, 8)


# ------------------------------------------------------------------------------ machines / appliances

def vending(P, body="plastic_red", glow="emit_vend_warm", seed=5):
    P.bbox((-0.5, -0.4, 0), (0.5, 0.4, 1.95), body, 0.04)
    P.box((-0.43, -0.415, 0.5), (0.2, -0.38, 1.82), glow)
    rng = random.Random(seed)
    cols = ["plastic_yellow", "plastic_blue", "plastic_green", "plastic_white", "plastic_orange", "plastic_red"]
    for row in range(5):
        z = 0.62 + row * 0.24
        P.box((-0.41, -0.43, z - 0.02), (0.18, -0.415, z), "metal_galv")
        for c in range(5):
            x = -0.36 + c * 0.11
            P.box((x - 0.035, -0.428, z), (x + 0.035, -0.418, z + 0.13), cols[rng.randrange(len(cols))])
    P.box((0.25, -0.415, 0.95), (0.45, -0.39, 1.6), "plastic_black")
    for i in range(6):
        P.box((0.29 + (i % 2) * 0.09, -0.425, 1.15 + (i // 2) * 0.12), (0.34 + (i % 2) * 0.09, -0.41, 1.2 + (i // 2) * 0.12), "emit_button")
    P.box((-0.4, -0.42, 0.18), (0.15, -0.39, 0.4), "plastic_black")
    P.col((-0.5, -0.4, 0), (0.5, 0.4, 1.95))


def arcade_cabinet(P, body="plastic_blue", marquee="emit_marquee_pink", screen="emit_screen"):
    prof = [(0.38, 0.0), (0.38, 1.9), (-0.28, 1.9), (-0.28, 1.66), (-0.1, 1.62), (-0.3, 1.08), (-0.46, 1.0),
            (-0.46, 0.88), (-0.3, 0.86), (-0.3, 0.0)]
    blk = "plastic_black"
    edge = [body, body, blk, blk, blk, blk, body, body, body, body]
    P.extrude_x(prof, -0.34, 0.34, body, side_mat=body, edge_mats=edge)
    P.poly([(-0.3, -0.29, 1.68), (0.3, -0.29, 1.68), (0.3, -0.29, 1.88), (-0.3, -0.29, 1.88)], marquee, subdivide=False)
    a, b = Vector((-0.1, 1.62)), Vector((-0.3, 1.08))
    n = Vector((-(b.y - a.y), (b.x - a.x))).normalized() * -1.0
    top = a + (b - a) * 0.08 + n * 0.01
    bot = a + (b - a) * 0.92 + n * 0.01
    P.poly([(-0.28, bot.x, bot.y), (0.28, bot.x, bot.y), (0.28, top.x, top.y), (-0.28, top.x, top.y)], screen, subdivide=False)
    for i, m in enumerate(["emit_button", "plastic_yellow", "plastic_red", "plastic_blue"]):
        x = -0.12 + i * 0.1
        P.box((x - 0.025, -0.4, 1.02), (x + 0.025, -0.35, 1.06), m)
    P.cyl((-0.24, -0.38, 1.02), (-0.24, -0.38, 1.12), 0.012, "metal_dark", segs=6)
    P.sphere((-0.24, -0.38, 1.14), 0.03, "plastic_red", segs=8, rings=4)
    P.col((-0.34, -0.46, 0), (0.34, 0.38, 1.9))

def tv(P, W=1.4, H=0.8, screen="emit_tv"):
    P.bbox((-W / 2, -0.06, -H / 2), (W / 2, 0.0, H / 2), "plastic_black", 0.01)
    P.box((-W / 2 + 0.04, -0.065, -H / 2 + 0.04), (W / 2 - 0.04, -0.06, H / 2 - 0.04), screen)


def ac_split_indoor(P):
    P.bbox((-0.45, -0.22, -0.15), (0.45, 0.0, 0.15), "plastic_white", 0.04)
    P.box((-0.4, -0.225, -0.13), (0.4, -0.2, -0.08), "plastic_grey")
    P.box((0.3, -0.225, 0.06), (0.36, -0.22, 0.09), "emit_button")


def ac_condenser(P, mount="ground"):
    """Outdoor AC condenser. mount: 'ground' (rubber feet on a pad), 'wall' (brackets into the +Y wall)."""
    P.bbox((-0.45, -0.17, 0.08), (0.45, 0.17, 0.78), "metal_white", 0.025)
    P.cyl((-0.12, -0.172, 0.43), (-0.12, -0.19, 0.43), 0.27, "metal_dark", segs=18)
    P.cyl((-0.12, -0.19, 0.43), (-0.12, -0.2, 0.43), 0.07, "metal_galv", segs=10)
    P.box((-0.38, -0.2, 0.425), (0.14, -0.195, 0.435), "metal_galv")
    P.box((-0.125, -0.2, 0.17), (-0.115, -0.195, 0.69), "metal_galv")
    for i in range(7):
        z = 0.15 + i * 0.085
        P.box((0.22, -0.175, z), (0.42, -0.168, z + 0.04), "metal_galv")
    if mount == "ground":
        for sx in (-1, 1):
            P.box((sx * 0.35 - 0.06, -0.2, 0), (sx * 0.35 + 0.06, 0.2, 0.08), "rubber_black")
        P.col((-0.46, -0.2, 0), (0.46, 0.2, 0.8))
    else:
        for sx in (-1, 1):
            P.box((sx * 0.32 - 0.02, -0.2, 0.04), (sx * 0.32 + 0.02, 0.4, 0.08), "metal_dark")
            P.box((sx * 0.32 - 0.02, 0.34, 0.04), (sx * 0.32 + 0.02, 0.4, 0.6), "metal_dark")
        P.cyl((0.3, 0.17, 0.3), (0.3, 0.42, 0.3), 0.02, "copper", segs=6)
        P.cyl((0.36, 0.17, 0.25), (0.36, 0.42, 0.25), 0.012, "copper", segs=6)


def water_cooler(P):
    P.bbox((-0.18, -0.18, 0), (0.18, 0.18, 1.0), "plastic_white", 0.03)
    P.cyl((0, 0, 1.0), (0, 0, 1.45), 0.15, "water_jug", segs=12)
    P.box((-0.08, -0.19, 0.75), (0.08, -0.17, 0.85), "plastic_blue")
    P.col((-0.2, -0.2, 0), (0.2, 0.2, 1.45))


# ------------------------------------------------------------------------------ games / sports

def ping_pong(P, top="table_blue"):
    P.bbox((-1.37, -0.76, 0.73), (1.37, 0.76, 0.76), top, 0.01)
    for x0, x1, y0, y1 in ((-1.37, 1.37, -0.76, -0.74), (-1.37, 1.37, 0.74, 0.76), (-1.37, -1.35, -0.76, 0.76), (1.35, 1.37, -0.76, 0.76), (-1.37, 1.37, -0.01, 0.01)):
        P.box((x0, y0, 0.76), (x1, y1, 0.763), "paint_white")
    P.box((-0.005, -0.85, 0.76), (0.005, 0.85, 0.915), "net")
    P.box((-0.01, -0.85, 0.9), (0.01, 0.85, 0.915), "plastic_white")
    for sx in (-1, 1):
        for sy in (-1, 1):
            P.box((sx * 1.15 - 0.03, sy * 0.6 - 0.03, 0), (sx * 1.15 + 0.03, sy * 0.6 + 0.03, 0.73), "metal_dark")
    P.col((-1.37, -0.76, 0), (1.37, 0.76, 0.76))


def pool_table(P):
    P.bbox((-1.3, -0.75, 0.55), (1.3, 0.75, 0.82), {"top": "wood_dark", "side": "wood_dark"}, 0.04)
    P.box((-1.15, -0.6, 0.82), (1.15, 0.6, 0.83), "felt_green")
    for x0, x1, y0, y1 in ((-1.2, 1.2, -0.68, -0.6), (-1.2, 1.2, 0.6, 0.68), (-1.2, -1.15, -0.6, 0.6), (1.15, 1.2, -0.6, 0.6)):
        P.box((x0, y0, 0.82), (x1, y1, 0.87), "felt_green")
    for x in (-1.17, 0.0, 1.17):
        for y in (-0.63, 0.63):
            P.cyl((x, y, 0.83), (x, y, 0.875), 0.055, "plastic_black", segs=10)
    for sx in (-1, 1):
        for sy in (-1, 1):
            P.cyl((sx * 1.1, sy * 0.58, 0), (sx * 1.1, sy * 0.58, 0.55), 0.07, "wood_dark", segs=8, r1=0.09)
    balls = ["plastic_white", "plastic_red", "plastic_yellow", "plastic_blue", "plastic_black", "plastic_orange", "plastic_green"]
    for i, m in enumerate(balls):
        x = 0.5 + (i % 3) * 0.06
        y = -0.06 + (i // 3) * 0.06 - (i % 3) * 0.03
        P.sphere((x if i else -0.6, y if i else 0.0, 0.858), 0.028, m, segs=8, rings=4)
    P.col((-1.3, -0.75, 0), (1.3, 0.75, 0.87))


def foosball(P):
    P.bbox((-0.7, -0.38, 0.62), (0.7, 0.38, 0.92), "wood_light", 0.02)
    P.box((-0.62, -0.3, 0.88), (0.62, 0.3, 0.885), "felt_green")
    for i in range(8):
        x = -0.52 + i * 0.148
        P.cyl((x, -0.6, 0.86), (x, 0.6, 0.86), 0.01, "metal_galv", segs=6)
        P.cyl((x, 0.6, 0.86), (x, 0.7, 0.86), 0.025, "plastic_black", segs=6)
        m = "plastic_red" if i % 2 else "plastic_blue"
        for j in range(3):
            P.box((x - 0.012, -0.2 + j * 0.2 - 0.02, 0.84), (x + 0.012, -0.2 + j * 0.2 + 0.02, 0.92), m)
    for sx in (-1, 1):
        for sy in (-1, 1):
            P.box((sx * 0.62 - 0.04, sy * 0.3 - 0.04, 0), (sx * 0.62 + 0.04, sy * 0.3 + 0.04, 0.62), "wood_dark")
    P.col((-0.7, -0.4, 0), (0.7, 0.4, 0.92))


def stage(P, W=4.0, D=3.0, H=0.32):
    P.bbox((-W / 2, -D / 2, 0), (W / 2, D / 2, H), {"top": "wood_stage", "side": "fabric_red"}, 0.02)
    for sx in (-1, 1):
        P.bbox((sx * (W / 2 - 0.35) - 0.25, D / 2 - 0.7, H), (sx * (W / 2 - 0.35) + 0.25, D / 2 - 0.25, H + 1.1), "plastic_black", 0.03)
        P.cyl((sx * (W / 2 - 0.35), D / 2 - 0.705, H + 0.75), (sx * (W / 2 - 0.35), D / 2 - 0.71, H + 0.75), 0.16, "metal_dark", segs=14)
        P.cyl((sx * (W / 2 - 0.35), D / 2 - 0.705, H + 0.32), (sx * (W / 2 - 0.35), D / 2 - 0.71, H + 0.32), 0.1, "metal_dark", segs=12)
    P.cyl((0, 0, H), (0, 0, H + 1.45), 0.012, "metal_dark", segs=6)
    P.cyl((0, 0, H), (0, 0, H + 0.02), 0.16, "metal_dark", segs=10)
    P.sphere((0, -0.02, H + 1.5), 0.04, "metal_galv", segs=8, rings=4)
    P.col((-W / 2, -D / 2, 0), (W / 2, D / 2, H))


def bar_counter(P, L=6.0):
    P.bbox((-L / 2, -0.35, 0), (L / 2, 0.35, 1.05), {"top": "stone_dark", "side": "wood_dark"}, 0.02)
    P.box((-L / 2, -0.37, 0.15), (L / 2, -0.35, 0.2), "metal_galv")
    for i in range(int(L / 0.9)):
        x = -L / 2 + 0.45 + i * 0.9
        P.cyl((x, -0.75, 0), (x, -0.75, 0.72), 0.03, "metal_galv", segs=6)
        P.cyl((x, -0.75, 0), (x, -0.75, 0.03), 0.2, "metal_galv", segs=10)
        P.cyl((x, -0.75, 0.72), (x, -0.75, 0.78), 0.19, "fabric_red", segs=12)
        P.colc(x, -0.75, 0.2, 0, 0.78, 6)
    P.col((-L / 2, -0.35, 0), (L / 2, 0.35, 1.05))


def back_shelf(P, L=5.0, seed=9):
    rng = random.Random(seed)
    P.box((-L / 2, -0.3, 0), (L / 2, 0.0, 0.9), "wood_dark")
    for z in (1.3, 1.75):
        P.box((-L / 2, -0.25, z), (L / 2, 0.0, z + 0.03), "wood_light")
        x = -L / 2 + 0.15
        while x < L / 2 - 0.15:
            m = rng.choice(["glass_green", "glass_amber", "plastic_white", "glass_green", "plastic_red"])
            h = rng.uniform(0.18, 0.3)
            P.cyl((x, -0.12, z + 0.03), (x, -0.12, z + 0.03 + h), 0.035, m, segs=8)
            x += rng.uniform(0.1, 0.18)
    P.col((-L / 2, -0.3, 0), (L / 2, 0.0, 0.9))


def bleachers(P, L=9.0, tiers=3, depth=0.66, rise=0.4):
    for i in range(tiers):
        z = rise * (i + 1)
        y0 = i * depth
        P.bbox((-L / 2, y0 + 0.05, z - 0.05), (L / 2, y0 + 0.4, z), "metal_alu", 0.01)
        P.box((-L / 2, y0 + 0.4, z - 0.25), (L / 2, y0 + depth, z - 0.21), "metal_alu")
        P.col((-L / 2, y0, 0), (L / 2, y0 + depth, z))
    nseg = int(L / 2.0) + 1
    for k in range(nseg):
        x = -L / 2 + 0.1 + k * (L - 0.2) / (nseg - 1)
        prof = [(tiers * depth, 0.0), (tiers * depth, rise * tiers - 0.05), (0.0, rise - 0.05), (0.0, 0.0)]
        P.extrude_x(prof, x - 0.04, x + 0.04, "metal_dark")
    # rear guard rail
    yb = tiers * depth
    P.box((-L / 2, yb - 0.04, rise * tiers), (L / 2, yb, rise * tiers + 0.9), "metal_dark")
    P.col((-L / 2, yb - 0.06, rise * tiers), (L / 2, yb, rise * tiers + 1.05))


def hoop(P):
    """Basketball hoop. Pole at the origin, the board faces +X."""
    P.bbox((-0.12, -0.12, 0), (0.12, 0.12, 3.45), "metal_orange", 0.02)
    P.bbox((-0.17, -0.17, 0), (0.17, 0.17, 1.9), "fabric_blue", 0.05)
    P.box((0.0, -0.06, 3.3), (1.55, 0.06, 3.42), "metal_orange")
    P.box((0.0, -0.05, 2.75), (1.2, 0.05, 2.83), "metal_orange")
    P.bbox((1.55, -0.9, 2.9), (1.6, 0.9, 3.95), "backboard", 0.012)
    for (y0, y1, z0, z1) in ((-0.3, 0.3, 3.05, 3.1), (-0.3, 0.3, 3.45, 3.5), (-0.3, -0.25, 3.05, 3.5), (0.25, 0.3, 3.05, 3.5)):
        P.box((1.601, y0, z0), (1.605, y1, z1), "paint_orange")
    for (y0, y1, z0, z1) in ((-0.9, 0.9, 2.9, 2.95), (-0.9, 0.9, 3.9, 3.95), (-0.9, -0.85, 2.9, 3.95), (0.85, 0.9, 2.9, 3.95)):
        P.box((1.601, y0, z0), (1.605, y1, z1), "paint_orange")
    cx = 1.6 + 0.15 + 0.23
    P.box((1.6, -0.08, 3.02), (cx - 0.2, 0.08, 3.06), "hoop_orange")
    n = 14
    for i in range(n):
        a0, a1 = math.tau * i / n, math.tau * (i + 1) / n
        P.cyl((cx + math.cos(a0) * 0.23, math.sin(a0) * 0.23, 3.05), (cx + math.cos(a1) * 0.23, math.sin(a1) * 0.23, 3.05), 0.012, "hoop_orange", segs=5, caps=False)
    P.cyl((cx, 0, 3.05), (cx, 0, 2.62), 0.23, "net", segs=12, r1=0.15, caps=False)
    P.cyl((cx, 0, 2.62), (cx, 0, 3.05), 0.15, "net", segs=12, r1=0.23, caps=False)
    P.col((-0.18, -0.18, 0), (0.18, 0.18, 3.45))


def goal(P, W=3.0, H=2.0, D=1.1):
    """Small-sided football goal, mouth facing +X, goal line at x = 0."""
    r = 0.05
    for sy in (-1, 1):
        P.cyl((0, sy * W / 2, 0), (0, sy * W / 2, H), r, "metal_white", segs=8)
        P.cyl((0, sy * W / 2, 0), (-D, sy * W / 2, 0), 0.03, "metal_white", segs=6)
        P.cyl((0, sy * W / 2, H), (-0.6, sy * W / 2, H), 0.03, "metal_white", segs=6)
        P.cyl((-0.6, sy * W / 2, H), (-D, sy * W / 2, 0), 0.03, "metal_white", segs=6)
    P.cyl((0, -W / 2, H), (0, W / 2, H), r, "metal_white", segs=8)
    P.cyl((-D, -W / 2, 0), (-D, W / 2, 0), 0.03, "metal_white", segs=6)
    P.cyl((-0.6, -W / 2, H), (-0.6, W / 2, H), 0.03, "metal_white", segs=6)
    P.poly2([(-0.6, -W / 2, H), (-0.6, W / 2, H), (-D, W / 2, 0), (-D, -W / 2, 0)], "net")
    P.poly2([(0, -W / 2, H), (0, W / 2, H), (-0.6, W / 2, H), (-0.6, -W / 2, H)], "net")
    for sy in (-1, 1):
        P.poly2([(0, sy * W / 2, 0), (-D, sy * W / 2, 0), (-0.6, sy * W / 2, H), (0, sy * W / 2, H)], "net")
        P.col((-D, sy * W / 2 - 0.06, 0), (0.06, sy * W / 2 + 0.06, H))
    P.col((-D - 0.06, -W / 2, 0), (-D + 0.3, W / 2, 1.0))
    P.col((-0.7, -W / 2, 1.0), (-0.4, W / 2, H))


def corner_flag(P, flag="fabric_orange"):
    P.cyl((0, 0, 0), (0, 0, 1.5), 0.015, "plastic_yellow", segs=6)
    P.poly2([(0, 0, 1.5), (0.35, 0.0, 1.38), (0, 0, 1.25)], flag)


def fence(P, L, H=3.0, kick=0.4, posts=2.5, gate_posts=True):
    """Chain-link fence along +X from 0 to L at y = 0."""
    n = max(1, int(round(L / posts)))
    for i in range(n + 1):
        x = L * i / n
        P.cyl((x, 0, 0), (x, 0, H + 0.05), 0.04, "metal_galv", segs=8)
    P.cyl((0, 0, H), (L, 0, H), 0.028, "metal_galv", segs=6, caps=False)
    P.cyl((0, 0, 1.6), (L, 0, 1.6), 0.02, "metal_galv", segs=6, caps=False)
    P.poly2([(0, 0, kick), (L, 0, kick), (L, 0, H), (0, 0, H)], "chainlink")
    if kick > 0:
        P.bbox((0, -0.03, 0), (L, 0.03, kick), "wood_painted_green", 0.008)
    P.col((0, -0.06, 0), (L, 0.06, H + 0.05))


def dugout(P, L=4.4):
    """Team shelter: back panel + roof + bench, opening towards -Y."""
    P.box((-L / 2, 0.3, 0), (L / 2, 0.36, 2.2), "polycarb")
    for sx in (-1, 1):
        P.box((sx * L / 2 - 0.03, -0.55, 0), (sx * L / 2 + 0.03, 0.36, 2.2), "metal_galv")
        P.box((sx * L / 2 - 0.02, -0.55, 0.3), (sx * L / 2 + 0.02, 0.33, 2.1), "polycarb")
    P.box((-L / 2 - 0.05, -0.65, 2.2), (L / 2 + 0.05, 0.42, 2.26), "metal_galv")
    P.box((-L / 2 + 0.1, -0.05, 0.42), (L / 2 - 0.1, 0.28, 0.46), "plastic_blue")
    for i in range(int(L / 0.5)):
        x = -L / 2 + 0.3 + i * 0.5
        P.bbox((x - 0.2, -0.05, 0.46), (x + 0.2, 0.28, 0.52), "plastic_blue", 0.02)
        P.bbox((x - 0.2, 0.22, 0.52), (x + 0.2, 0.28, 0.85), "plastic_blue", 0.02)
    P.col((-L / 2, 0.28, 0), (L / 2, 0.4, 2.26))
    for sx in (-1, 1):
        P.col((sx * L / 2 - 0.05, -0.55, 0), (sx * L / 2 + 0.05, 0.4, 2.26))
    P.col((-L / 2 + 0.1, -0.05, 0), (L / 2 - 0.1, 0.28, 0.52))


def pullup_bar(P):
    for sx in (-1, 1):
        P.cyl((sx * 0.8, 0, 0), (sx * 0.8, 0, 2.3), 0.05, "metal_green", segs=8)
        P.colc(sx * 0.8, 0, 0.07, 0, 2.3, 6)
    P.cyl((-0.8, 0, 2.2), (0.8, 0, 2.2), 0.025, "metal_galv", segs=6)
    P.cyl((-0.8, 0, 1.3), (0.8, 0, 1.3), 0.025, "metal_galv", segs=6)


def concrete_pingpong(P):
    P.bbox((-1.37, -0.76, 0.66), (1.37, 0.76, 0.76), {"top": "table_green", "side": "concrete"}, 0.03)
    P.box((-1.37, -0.01, 0.76), (1.37, 0.01, 0.762), "paint_white")
    P.box((-0.03, -0.85, 0.76), (0.03, 0.85, 0.92), "metal_galv")
    for sx in (-1, 1):
        P.bbox((sx * 0.85 - 0.12, -0.55, 0), (sx * 0.85 + 0.12, 0.55, 0.66), "concrete", 0.02)
    P.col((-1.37, -0.76, 0), (1.37, 0.76, 0.92))


def chess_piece(P, kind="pawn", mat="plastic_white"):
    h = {"pawn": 0.75, "rook": 0.95, "knight": 1.0, "bishop": 1.1, "queen": 1.25, "king": 1.35}[kind]
    P.cyl((0, 0, 0), (0, 0, 0.08), 0.34, mat, segs=16)
    P.cyl((0, 0, 0.08), (0, 0, 0.16), 0.3, mat, segs=16, r1=0.24)
    P.cyl((0, 0, 0.16), (0, 0, h * 0.72), 0.2, mat, segs=14, r1=0.12)
    P.cyl((0, 0, h * 0.72), (0, 0, h * 0.77), 0.22, mat, segs=14)
    if kind == "pawn":
        P.sphere((0, 0, h * 0.9), 0.17, mat, segs=12, rings=7)
    elif kind == "rook":
        P.cyl((0, 0, h * 0.77), (0, 0, h), 0.2, mat, segs=14)
    elif kind == "knight":
        P.bbox((-0.12, -0.1, h * 0.75), (0.12, 0.25, h), mat, 0.05)
        P.bbox((-0.1, -0.28, h * 0.78), (0.1, 0.0, h * 0.92), mat, 0.04)
    elif kind == "bishop":
        P.sphere((0, 0, h * 0.88), 0.17, mat, segs=12, rings=7, squash=1.4)
        P.sphere((0, 0, h * 1.03), 0.05, mat, segs=8, rings=4)
    else:
        P.cyl((0, 0, h * 0.77), (0, 0, h * 0.95), 0.16, mat, segs=14, r1=0.22)
        P.sphere((0, 0, h * 0.98), 0.09 if kind == "queen" else 0.05, mat, segs=10, rings=5)
        if kind == "king":
            P.box((-0.025, -0.025, h * 0.98), (0.025, 0.025, h * 1.12), mat)
            P.box((-0.07, -0.025, h * 1.04), (0.07, 0.025, h * 1.08), mat)
    P.colc(0, 0, 0.3, 0, h, 8)


# ------------------------------------------------------------------------------ storage / interior

def shelf_unit(P, W=1.8, D=0.5, H=2.0, seed=11):
    rng = random.Random(seed)
    for sx in (-1, 1):
        for sy in (-1, 1):
            P.box((sx * W / 2 - 0.03 * (sx > 0) - 0.0, sy * D / 2 - 0.03 * (sy > 0), 0), (sx * W / 2 + 0.03 * (sx < 0), sy * D / 2 + 0.03 * (sy < 0), H), "metal_orange")
    for k in range(4):
        z = 0.1 + k * (H - 0.2) / 3
        P.box((-W / 2, -D / 2, z), (W / 2, D / 2, z + 0.03), "metal_galv")
        if k < 3:
            x = -W / 2 + 0.05
            while x < W / 2 - 0.25:
                w = rng.uniform(0.25, 0.5)
                h = rng.uniform(0.2, 0.42)
                m = rng.choice(["cardboard", "cardboard", "plastic_blue", "plastic_green", "cardboard"])
                P.bbox((x, -D / 2 + 0.04, z + 0.03), (min(x + w, W / 2 - 0.04), D / 2 - 0.04, z + 0.03 + h), m, 0.01)
                x += w + rng.uniform(0.02, 0.08)
    P.col((-W / 2, -D / 2, 0), (W / 2, D / 2, H))


def ball_cage(P):
    for sx in (-1, 1):
        for sy in (-1, 1):
            P.box((sx * 0.5 - 0.02, sy * 0.35 - 0.02, 0.05), (sx * 0.5 + 0.02, sy * 0.35 + 0.02, 1.0), "metal_galv")
            P.cyl((sx * 0.5, sy * 0.35, 0.05), (sx * 0.5, sy * 0.35, 0.0), 0.04, "rubber_black", segs=6)
    for z in (0.08, 1.0):
        P.box((-0.52, -0.37, z), (0.52, 0.37, z + 0.025), "metal_galv")
    for y in (-0.35, 0.35):
        P.poly2([(-0.5, y, 0.1), (0.5, y, 0.1), (0.5, y, 1.0), (-0.5, y, 1.0)], "chainlink")
    for x in (-0.5, 0.5):
        P.poly2([(x, -0.35, 0.1), (x, 0.35, 0.1), (x, 0.35, 1.0), (x, -0.35, 1.0)], "chainlink")
    rng = random.Random(3)
    for i in range(10):
        P.sphere((rng.uniform(-0.35, 0.35), rng.uniform(-0.22, 0.22), 0.25 + (i // 5) * 0.22 + rng.uniform(0, 0.05)), 0.12,
                 rng.choice(["ball_orange", "ball_orange", "plastic_white"]), segs=10, rings=6)
    P.col((-0.52, -0.37, 0), (0.52, 0.37, 1.03))


def mats_stack(P, n=6):
    for i in range(n):
        P.bbox((-0.9 + (i % 2) * 0.03, -0.6, i * 0.06), (0.9 + (i % 2) * 0.03, 0.6, i * 0.06 + 0.058), "fabric_blue", 0.02)
    P.col((-0.93, -0.6, 0), (0.93, 0.6, n * 0.06))


def mop_bucket(P):
    P.cyl((0, 0, 0.05), (0, 0, 0.4), 0.2, "plastic_yellow", segs=12, r1=0.22)
    P.cyl((0.05, 0, 0.3), (0.12, 0.05, 1.3), 0.015, "wood_light", segs=6)
    P.colc(0, 0, 0.23, 0, 0.42, 8)


def reception_desk(P, W=3.2):
    P.bbox((-W / 2, -0.4, 0), (W / 2, 0.4, 1.05), {"top": "stone_light", "side": "wood_light"}, 0.02)
    P.box((-W / 2, -0.405, 0.55), (W / 2, -0.4, 0.68), "plastic_teal")
    P.box((-0.4, 0.05, 1.05), (0.1, 0.35, 1.35), "plastic_black")
    P.box((-0.38, 0.04, 1.07), (0.08, 0.045, 1.33), "emit_tv")
    P.col((-W / 2, -0.4, 0), (W / 2, 0.4, 1.05))


def trophy_case(P, W=2.0):
    P.bbox((-W / 2, -0.25, 0), (W / 2, 0.25, 2.0), {"side": "wood_dark", "top": "wood_dark"}, 0.02)
    P.box((-W / 2 + 0.06, -0.255, 0.9), (W / 2 - 0.06, -0.25, 1.9), "glass")
    for z in (1.0, 1.45):
        P.box((-W / 2 + 0.06, -0.2, z), (W / 2 - 0.06, 0.2, z + 0.02), "glass")
        for i in range(4):
            x = -W / 2 + 0.3 + i * (W - 0.6) / 3
            P.cyl((x, -0.05, z + 0.02), (x, -0.05, z + 0.08), 0.06, "gold", segs=8)
            P.cyl((x, -0.05, z + 0.08), (x, -0.05, z + 0.2), 0.02, "gold", segs=6)
            P.cyl((x, -0.05, z + 0.2), (x, -0.05, z + 0.32), 0.04, "gold", segs=10, r1=0.09)
    P.col((-W / 2, -0.25, 0), (W / 2, 0.25, 2.0))


def notice_board(P, W=1.6, H=1.0):
    P.bbox((-W / 2, -0.04, -H / 2), (W / 2, 0.0, H / 2), {"side": "wood_dark", "-y": "cork"}, 0.012)
    rng = random.Random(int(W * 100))
    for i in range(6):
        x = rng.uniform(-W / 2 + 0.15, W / 2 - 0.3)
        z = rng.uniform(-H / 2 + 0.12, H / 2 - 0.3)
        m = rng.choice(["paper", "paper", "paper_yellow", "paper_pink"])
        P.box((x, -0.046, z), (x + rng.uniform(0.15, 0.25), -0.041, z + rng.uniform(0.18, 0.26)), m)


def counter(P, L=8.0):
    P.bbox((-L / 2, -0.4, 0), (L / 2, 0.4, 0.92), {"top": "metal_galv", "side": "plastic_orange"}, 0.015)
    P.box((-L / 2, -0.62, 0.84), (L / 2, -0.4, 0.88), "metal_galv")
    for i in range(int(L / 1.2) + 1):
        x = -L / 2 + i * L / int(L / 1.2)
        P.box((x - 0.015, -0.05, 0.92), (x + 0.015, 0.05, 1.45), "metal_galv")
    P.poly2([(-L / 2, -0.25, 1.45), (L / 2, -0.25, 1.45), (L / 2, 0.05, 1.15), (-L / 2, 0.05, 1.15)], "glass")
    rng = random.Random(21)
    x = -L / 2 + 0.3
    while x < L / 2 - 0.5:
        P.box((x, 0.08, 0.92), (x + 0.5, 0.35, 0.98), "metal_galv")
        P.box((x + 0.04, 0.11, 0.95), (x + 0.46, 0.32, 0.985), rng.choice(["food_orange", "food_green", "food_cream", "food_red"]))
        x += 0.6
    P.col((-L / 2, -0.62, 0), (L / 2, 0.4, 1.0))


def kiosk(P, W=5.0, D=2.2, H=2.7, body="plaster_teal"):
    """Snack kiosk; local X from 0 (back wall) to D, Y in [-W/2, W/2]; the service window faces +X."""
    P.box((0, -W / 2, 0), (D, W / 2, H), {"side": body, "top": "roof_membrane"}, grime_base=0.0)
    P.box((D, -1.4, 0.95), (D + 0.02, 1.4, 2.0), "kiosk_dark")
    P.box((D, -1.5, 0.9), (D + 0.35, 1.5, 0.98), "stone_light")
    P.box((D - 0.02, -W / 2 - 0.03, H), (D + 0.03, W / 2 + 0.03, H + 0.55), "sign_white")
    n = 10
    for i in range(n):
        y0 = -W / 2 + i * W / n
        y1 = y0 + W / n
        m = "fabric_red" if i % 2 == 0 else "fabric_cream"
        P.poly2([(D + 0.02, y0, 2.35), (D + 0.02, y1, 2.35), (D + 1.1, y1, 1.95), (D + 1.1, y0, 1.95)], m)
        P.poly2([(D + 1.1, y0, 1.95), (D + 1.1, y1, 1.95), (D + 1.1, y1, 1.8), (D + 1.1, y0, 1.8)], m)
    P.col((0, -W / 2, 0), (D, W / 2, H))
    P.col((D, -1.5, 0), (D + 0.35, 1.5, 0.98))


def roof_vent(P):
    P.bbox((-0.35, -0.35, 0), (0.35, 0.35, 0.6), "metal_galv", 0.02)
    P.cyl((0, 0, 0.6), (0, 0, 0.9), 0.22, "metal_galv", segs=12)
    P.cyl((0, 0, 0.9), (0, 0, 1.0), 0.32, "metal_galv", segs=12, r1=0.05)


def water_tank(P):
    for sx in (-1, 1):
        for sy in (-1, 1):
            P.box((sx * 0.7 - 0.05, sy * 0.7 - 0.05, 0), (sx * 0.7 + 0.05, sy * 0.7 + 0.05, 1.2), "metal_dark")
    P.cyl((0, 0, 1.2), (0, 0, 2.6), 0.95, "metal_white", segs=18)
    P.cyl((0, 0, 2.6), (0, 0, 2.9), 0.95, "metal_white", segs=18, r1=0.2)


def dish(P):
    P.cyl((0, 0, 0), (0, 0, 0.9), 0.04, "metal_galv", segs=6)
    P.cyl((0.0, -0.05, 1.05), (0.0, -0.35, 1.25), 0.05, "plastic_white", segs=14, r1=0.45, caps=False)
    P.cyl((0.0, -0.35, 1.25), (0.0, -0.05, 1.05), 0.45, "plastic_white", segs=14, r1=0.05, caps=False)
