"""Build the 'Old Campus Rec Club' arena (Cheeky Chase V2) - fully procedural and original.

A former campus turned into an adults-only recreation club: a two-storey club house (cafeteria,
lobby, rec room, storage, upstairs lounge, full-length balcony over a palm-lined arcade), a central
courtyard with fountain plaza, lawns, giant chess, dining deck, kiosk and amphitheatre seating,
an orange-walled basketball court and a fenced five-a-side pitch. Three staircases and loop routes
everywhere: no dead ends.

Output: game/assets/level/arena.glb (visual meshes with baked vertex AO, "-colonly" collision per
footstep surface, marker empties) and blender/source/arena/arena.blend.

Run: blender -b --factory-startup --python blender/scripts/build_arena.py [-- --no-bake]
Blender coordinates: X east, Y north, Z up.  Godot: X east, Y up, Z south.
"""
import sys
import os
import math
import random
from pathlib import Path

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy  # noqa: E402
from mathutils import Vector  # noqa: E402
import meshkit as mk  # noqa: E402
from meshkit import MB  # noqa: E402
import arena_props as AP  # noqa: E402
from arena_props import Placer  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]
OUT_GLB = ROOT / "game" / "assets" / "level" / "arena.glb"
BLEND = ROOT / "blender" / "source" / "arena" / "arena.blend"
ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
BAKE = "--no-bake" not in ARGS

FL = 3.6        # upper floor level
CEIL0 = 3.3     # ground floor ceiling (slab underside)
CEIL1 = 6.9     # upper ceiling (roof slab underside)
ROOF = 7.2
NB_Y0, NB_Y1 = 18.0, 30.0     # club house footprint (y)
BAL_Y = 15.0                  # balcony / arcade front edge
X0, X1 = -34.0, 34.0          # play area x
Y0 = -28.0                    # play area south edge


# ------------------------------------------------------------------------------ world

class World:
    def __init__(self):
        self.vis = {}
        self.col = {}
        self.markers = []

    def v(self, group, interior=False):
        key = group + ("_int" if interior else "")
        if key not in self.vis:
            self.vis[key] = MB(key, interior=interior, cell=1.0)
        return self.vis[key]

    def c(self, surface):
        if surface not in self.col:
            self.col[surface] = MB("col_" + surface, cell=0)
        return self.col[surface]

    def marker(self, kind, args, loc, rot_z_deg=0.0, rot=None, scale=(1, 1, 1)):
        n = sum(1 for m in self.markers if m[0].startswith(kind + "__"))
        a = "__".join(str(x).replace(".", "_") for x in args) if args else ""
        name = f"{kind}__{a}__{n}" if a else f"{kind}__{n}"
        r = rot if rot is not None else (0, 0, math.radians(rot_z_deg))
        self.markers.append((name, Vector(loc), r, scale))


W = World()


def place(fn, group, surface, loc, rot=0.0, interior=False, **kw):
    with Placer(W, group, surface, loc, rot, interior=interior) as P:
        fn(P, **kw)


def col_box(lo, hi, surface="concrete"):
    W.c(surface).box(lo, hi, "col")


def floor_quad(group, x0, x1, y0, y1, z, mat, interior=False, surface=None, col_depth=0.3):
    W.v(group, interior).poly([(x0, y0, z), (x1, y0, z), (x1, y1, z), (x0, y1, z)], mat)
    if surface:
        col_box((x0, y0, z - col_depth), (x1, y1, z), surface)


def ceil_quad(group, x0, x1, y0, y1, z, mat, interior=False):
    W.v(group, interior).poly([(x0, y1, z), (x1, y1, z), (x1, y0, z), (x0, y0, z)], mat)


# ------------------------------------------------------------------------------ walls

ALL_FACES = ("+x", "-x", "+y", "-y", "+z", "-z")


def fill_windows(a0, a1, doors, w=2.2, pier=0.9, margin=0.55, sill=0.9, head=2.6, kind="window", zbase=0.0):
    ops = list(doors)
    free = []
    start = a0 + margin
    for d in sorted(doors, key=lambda o: o["c"]):
        free.append((start, d["c"] - d["w"] / 2 - pier))
        start = d["c"] + d["w"] / 2 + pier
    free.append((start, a1 - margin))
    for f0, f1 in free:
        L = f1 - f0
        k = int((L + pier) // (w + pier))
        if k < 1:
            continue
        total = k * w + (k - 1) * pier
        off = (L - total) / 2
        for i in range(k):
            c = f0 + off + i * (w + pier) + w / 2
            ops.append({"c": c, "w": w, "z0": zbase + sill, "z1": zbase + head, "kind": kind})
    return ops


def wall(group, axis, a0, a1, b, t, z0, z1, mats, surface="concrete", openings=(), interior_face=None,
         int_mats=None, bands=None, int_bands=None, grime=True, col=True, frame="trim_white", door_z1_default=2.4):
    """Straight wall with door / window openings. Returns the full-height solid intervals.
    axis 'x': along X from a0..a1, y in [b, b+t]; axis 'y': along Y, x in [b, b+t].
    interior_face: one face key that goes to the interior builder, or 'all'."""
    ext = W.v(group)
    inn = W.v(group, interior=True)

    def B(la, ha, lz, hz):
        if axis == "x":
            return (la, b, lz), (ha, b + t, hz)
        return (b, la, lz), (b + t, ha, hz)

    def emit(la, ha, lz, hz):
        if ha - la < 1e-3 or hz - lz < 1e-3:
            return
        lo, hi = B(la, ha, lz, hz)
        gb = z0 if grime else None
        if interior_face == "all":
            inn.box(lo, hi, int_mats or mats, bands=int_bands or bands)
        elif interior_face:
            ext.box(lo, hi, mats, grime_base=gb, skip=(interior_face,), bands=bands)
            inn.box(lo, hi, int_mats or mats, skip=tuple(f for f in ALL_FACES if f != interior_face), bands=int_bands)
        else:
            ext.box(lo, hi, mats, grime_base=gb, bands=bands)

    ops = sorted(openings, key=lambda o: o["c"])
    solids = []
    cur = a0
    mid = b + t / 2
    rot = 0.0 if axis == "x" else 90.0
    for o in ops:
        oa, ob = o["c"] - o["w"] / 2, o["c"] + o["w"] / 2
        emit(cur, oa, z0, z1)
        solids.append((cur, oa))
        kind = o.get("kind", "door")
        oz0 = o.get("z0", z0)
        oz1 = o.get("z1", z0 + door_z1_default)
        if oz0 > z0:
            emit(oa, ob, z0, oz0)
        if oz1 < z1:
            emit(oa, ob, oz1, z1)
        g = W.v("glass")
        if kind in ("window", "blind"):
            pane_mat = "glass" if kind == "window" else "blinds"
            tgt = g  # panes (glass and blinds) live in the un-baked "glass" object: no self-occluded black AO
            # double-sided blinds: the two faces sit 2 cm apart so the AO bake doesn't see them as fully occluded
            sep = 0.01 if kind == "blind" else 0.0
            if axis == "x":
                tgt.poly([(oa, mid - sep, oz0), (ob, mid - sep, oz0), (ob, mid - sep, oz1), (oa, mid - sep, oz1)], pane_mat, subdivide=False)
                if kind == "blind":
                    tgt.poly([(ob, mid + sep, oz0), (oa, mid + sep, oz0), (oa, mid + sep, oz1), (ob, mid + sep, oz1)], pane_mat, subdivide=False)
            else:
                tgt.poly([(mid - sep, ob, oz0), (mid - sep, oa, oz0), (mid - sep, oa, oz1), (mid - sep, ob, oz1)], pane_mat, subdivide=False)
                if kind == "blind":
                    tgt.poly([(mid + sep, oa, oz0), (mid + sep, ob, oz0), (mid + sep, ob, oz1), (mid + sep, oa, oz1)], pane_mat, subdivide=False)
            # mullion
            if ob - oa > 1.4:
                ma, mb_ = (oa + ob) / 2 - 0.03, (oa + ob) / 2 + 0.03
                lo, hi = B(ma, mb_, oz0, oz1)
                lo = list(lo)
                hi = list(hi)
                if axis == "x":
                    lo[1], hi[1] = mid - 0.04, mid + 0.04
                else:
                    lo[0], hi[0] = mid - 0.04, mid + 0.04
                ext.box(tuple(lo), tuple(hi), frame)
        if kind in ("door", "window", "blind") and frame:
            # frames overlap the reveal by a centimetre so they hide it instead of z-fighting with it
            ft = 0.07
            e = 0.012
            for (la, ha, lz, hz) in ((oa - ft, oa + e, oz0, oz1 + ft), (ob - e, ob + ft, oz0, oz1 + ft), (oa - ft, ob + ft, oz1 - e, oz1 + ft)):
                lo, hi = B(la, ha, lz, hz)
                lo, hi = list(lo), list(hi)
                if axis == "x":
                    lo[1] -= 0.035
                    hi[1] += 0.035
                else:
                    lo[0] -= 0.035
                    hi[0] += 0.035
                ext.box(tuple(lo), tuple(hi), frame)
            if kind != "door":
                lo, hi = B(oa - 0.1, ob + 0.1, oz0 - 0.06, oz0 + 0.012)
                lo, hi = list(lo), list(hi)
                if axis == "x":
                    lo[1] -= 0.08
                    hi[1] += 0.08
                else:
                    lo[0] -= 0.08
                    hi[0] += 0.08
                ext.box(tuple(lo), tuple(hi), frame)
        if kind in ("door", "hole"):
            # threshold: floor + collision across the wall thickness so rooms connect (players + navmesh)
            if kind == "door":
                lo, hi = B(oa, ob, oz0, oz0 + 0.003)
                ext.box(lo, hi, "stone_light", skip=("-z",))
            if col:
                lo, hi = B(oa, ob, oz0 - 0.3, oz0)
                W.c(surface).box(lo, hi, "col")
        if kind == "door":
            p = (o["c"], mid, oz0) if axis == "x" else (mid, o["c"], oz0)
            W.marker("D", ["slide", round(o["w"], 2), round(oz1 - oz0, 2)], p, rot)
        cur = ob
    emit(cur, a1, z0, z1)
    solids.append((cur, a1))
    if col:
        cb = W.c(surface)
        cur = a0
        for o in ops:
            oa, ob = o["c"] - o["w"] / 2, o["c"] + o["w"] / 2
            if o.get("kind", "door") in ("door", "hole"):
                lo, hi = B(cur, oa, z0, z1)
                if oa - cur > 1e-3:
                    cb.box(lo, hi, "col")
                oz1 = o.get("z1", z0 + door_z1_default)
                if oz1 < z1:
                    lo, hi = B(oa, ob, oz1, z1)
                    cb.box(lo, hi, "col")
                cur = ob
        if a1 - cur > 1e-3:
            lo, hi = B(cur, a1, z0, z1)
            cb.box(lo, hi, "col")
    return solids


def stairs(group, x0, x1, y0, y1, z0, z1, rise, tread="stair_tread", side="plaster_white", surface="concrete",
           interior=False, nosing="paint_yellow", solid=True):
    """Solid stair block. rise: '+y' | '-y' | '+x' | '-x' (direction of going up)."""
    vb = W.v(group, interior)
    H = z1 - z0
    n = max(1, round(H / 0.18))
    h = H / n
    along_y = rise in ("+y", "-y")
    s0, s1 = (y0, y1) if along_y else (x0, x1)
    L = s1 - s0
    run = L / n
    for i in range(n):
        if rise[0] == "+":
            a, bb = s0 + i * run, s0 + (i + 1) * run
        else:
            a, bb = s1 - (i + 1) * run, s1 - i * run
        top = z0 + (i + 1) * h
        lo = (x0, a, z0) if along_y else (a, y0, z0)
        hi = (x1, bb, top) if along_y else (bb, y1, top)
        far = ("+y" if rise == "+y" else "-y") if along_y else ("+x" if rise == "+x" else "-x")
        vb.box(lo, hi, {"top": tread, "side": side, ("-" if rise[0] == "+" else "+") + rise[1]: "stair_riser"},
               skip=(far, "-z") if i < n - 1 else ("-z",))
        # nosing strip
        if nosing:
            e = a if rise[0] == "+" else bb
            if along_y:
                vb.box((x0 + 0.05, e, top), (x1 - 0.05, e + (0.05 if rise[0] == "+" else -0.05), top + 0.004) if rise[0] == "+" else
                       (x0 + 0.05, e - 0.05, top), nosing) if False else None
                ya, yb = (e, e + 0.05) if rise[0] == "+" else (e - 0.05, e)
                vb.box((x0 + 0.05, ya, top), (x1 - 0.05, yb, top + 0.004), nosing)
            else:
                xa, xb = (e, e + 0.05) if rise[0] == "+" else (e - 0.05, e)
                vb.box((xa, y0 + 0.05, top), (xb, y1 - 0.05, top + 0.004), nosing)
    # collision ramp
    cb = W.c(surface)
    if along_y:
        cb.ramp(x0, x1, y0, y1, z0, z1, along="y", rising=1 if rise == "+y" else -1, thick=max(0.3, z0 + 0.3), mat="col")
    else:
        cb.ramp(x0, x1, y0, y1, z0, z1, along="x", rising=1 if rise == "+x" else -1, thick=max(0.3, z0 + 0.3), mat="col")


def railing(group, a, b, z_a, z_b=None, h=1.05, post="metal_green", rail="wood_rail", bars=True, surface="metal",
            interior=False, spacing=1.5, col=True):
    """Railing from 2D point a to b (any direction); z_a/z_b floor heights at the ends (sloped for stairs)."""
    vb = W.v(group, interior)
    z_b = z_a if z_b is None else z_b
    A = Vector((a[0], a[1], z_a))
    Bv = Vector((b[0], b[1], z_b))
    d = Bv - A
    L2 = Vector((d.x, d.y)).length
    n = max(1, int(math.ceil(L2 / spacing)))
    for i in range(n + 1):
        p = A.lerp(Bv, i / n)
        vb.box((p.x - 0.03, p.y - 0.03, p.z), (p.x + 0.03, p.y + 0.03, p.z + h), post)
    top0 = A + Vector((0, 0, h))
    top1 = Bv + Vector((0, 0, h))
    vb.cyl(tuple(top0), tuple(top1), 0.035, rail, segs=8, caps=True)
    vb.cyl(tuple(A + Vector((0, 0, 0.12))), tuple(Bv + Vector((0, 0, 0.12))), 0.018, post, segs=6, caps=False)
    if bars:
        nb = max(1, int(L2 / 0.14))
        for i in range(1, nb):
            p = A.lerp(Bv, i / nb)
            vb.box((p.x - 0.01, p.y - 0.01, p.z + 0.12), (p.x + 0.01, p.y + 0.01, p.z + h - 0.03), post, skip=("+z", "-z"))
    if col:
        cb = W.c(surface)
        if abs(z_b - z_a) < 1e-3:
            lo = (min(a[0], b[0]) - 0.06, min(a[1], b[1]) - 0.06, z_a)
            hi = (max(a[0], b[0]) + 0.06, max(a[1], b[1]) + 0.06, z_a + h)
            cb.box(lo, hi, "col")
        else:
            steps = max(2, int(L2 / 0.6))
            for i in range(steps):
                p0 = A.lerp(Bv, i / steps)
                p1 = A.lerp(Bv, (i + 1) / steps)
                lo = (min(p0.x, p1.x) - 0.06, min(p0.y, p1.y) - 0.06, min(p0.z, p1.z))
                hi = (max(p0.x, p1.x) + 0.06, max(p0.y, p1.y) + 0.06, max(p0.z, p1.z) + h)
                cb.box(lo, hi, "col")


def light(kind, loc, fixture=True, group="nb", interior=True, energy=None):
    W.marker("L", [kind], loc)
    if fixture:
        vb = W.v(group, interior)
        x, y, z = loc
        vb.box((x - 0.6, y - 0.18, z + 0.22), (x + 0.6, y + 0.18, z + 0.3), "emit_panel")


def sign(key, loc, rot=0.0):
    W.marker("N", [key], loc, rot)


# ------------------------------------------------------------------------------ club house

FACADE_G = {"-y": "plaster_cream", "+y": "plaster_cream", "side": "plaster_cream", "top": "plaster_cream"}
FACADE_G_BANDS = {"-y": [(0.95, "brick_red"), (9, "plaster_cream")], "side": [(0.95, "brick_red"), (9, "plaster_cream")]}
FACADE_U = {"-y": "plaster_terracotta", "+y": "plaster_terracotta", "side": "plaster_cream", "top": "plaster_cream"}
CAFE_BANDS = [(1.25, "tile_wall"), (1.33, "trim_white"), (9, "interior_cream")]
LOBBY_BANDS = [(1.0, "wood_panel"), (1.06, "trim_white"), (9, "interior_white")]
REC_BANDS = [(1.1, "wainscot_teal"), (1.17, "trim_white"), (9, "interior_mint")]
STORE_BANDS = [(9, "block_wall")]
LOUNGE_BANDS = [(1.0, "wood_panel"), (1.06, "trim_white"), (9, "interior_mauve")]


def club_house():
    g = "nb"
    t = 0.3
    # ---------------- ground floor facade (y = 18 .. 18.3), split per room for the interior finishes
    segs = [
        (-34.0, -6.0, [{"c": -24.0, "w": 2.0, "z1": 2.5, "kind": "door"}, {"c": -12.0, "w": 2.0, "z1": 2.5, "kind": "door"}], CAFE_BANDS),
        (-6.0, 6.0, [{"c": 0.0, "w": 3.0, "z1": 2.6, "kind": "door"}], LOBBY_BANDS),
        (6.0, 28.0, [{"c": 12.0, "w": 2.0, "z1": 2.5, "kind": "door"}, {"c": 22.0, "w": 2.0, "z1": 2.5, "kind": "door"}], REC_BANDS),
        (28.0, 34.0, [{"c": 31.0, "w": 1.4, "z1": 2.4, "kind": "door"}], STORE_BANDS),
    ]
    for a0, a1, doors, ib in segs:
        lobby = a0 == -6.0
        ops = fill_windows(a0, a1, doors, w=1.5 if lobby else 2.2, pier=0.5 if lobby else 0.9, sill=0.35 if lobby else 0.9,
                           head=2.6, margin=0.4 if lobby else 0.6)
        wall(g, "x", a0, a1, NB_Y0, t, 0.0, CEIL0, FACADE_G, openings=ops, interior_face="+y",
             int_mats="interior_cream", bands=FACADE_G_BANDS, int_bands={"+y": ib})
    # ---------------- upper facade
    useg = [
        (-34.0, -14.0, [], "blind"),
        (-14.0, 14.0, [{"c": -8.0, "w": 1.6, "z1": FL + 2.4, "kind": "door"}, {"c": 0.0, "w": 1.6, "z1": FL + 2.4, "kind": "door"},
                       {"c": 8.0, "w": 1.6, "z1": FL + 2.4, "kind": "door"}], "window"),
        (14.0, 34.0, [], "blind"),
    ]
    for a0, a1, doors, kind in useg:
        ops = fill_windows(a0, a1, doors, w=2.0, pier=1.0, sill=0.9, head=2.55, kind=kind, zbase=FL, margin=0.7)
        wall(g, "x", a0, a1, NB_Y0, t, FL, CEIL1, FACADE_U, openings=ops,
             interior_face="+y" if kind == "window" else None, int_mats="interior_cream",
             int_bands={"+y": LOUNGE_BANDS} if kind == "window" else None)
    # ---------------- back wall (y = 29.7 .. 30) and gable walls
    for a0, a1, ib in ((-33.7, -6.15, CAFE_BANDS), (-6.15, 5.85, LOBBY_BANDS), (5.85, 33.7, REC_BANDS)):
        wall(g, "x", a0, a1, NB_Y1 - t, t, 0.0, CEIL0, {"+y": "plaster_cream", "-y": "interior_cream", "side": "plaster_cream", "top": "plaster_cream"},
             interior_face="-y", int_bands={"-y": [(b[0], b[1]) for b in ib]}, grime=False)
    wall(g, "x", -33.7, 33.7, NB_Y1 - t, t, FL, CEIL1, {"+y": "plaster_cream", "-y": "interior_mauve", "side": "plaster_cream", "top": "plaster_cream"},
         interior_face="-y", int_bands={"-y": LOUNGE_BANDS}, grime=False)
    for xb, face, ib in ((X0, "+x", CAFE_BANDS), (X1 - t, "-x", REC_BANDS)):
        wall(g, "y", NB_Y0, NB_Y1, xb, t, 0.0, CEIL0, {"-x": "plaster_cream", "+x": "plaster_cream", "side": "plaster_cream", "top": "plaster_cream"},
             interior_face=face, int_bands={face: ib})
        wall(g, "y", NB_Y0, NB_Y1, xb, t, FL, CEIL1, {"side": "plaster_terracotta", "top": "plaster_cream"}, grime=False)
    # slab edge bands between the floors on the gables / back
    for (lo, hi) in (((X0, NB_Y0, CEIL0), (X0 + t, NB_Y1, FL)), ((X1 - t, NB_Y0, CEIL0), (X1, NB_Y1, FL)), ((X0, NB_Y1 - t, CEIL0), (X1, NB_Y1, FL))):
        W.v(g).box(lo, hi, "plaster_white", skip=("+z", "-z"))
    # ---------------- ground partitions
    wall(g, "y", NB_Y0 + t, NB_Y1 - t, -6.15, 0.3, 0.0, CEIL0, "interior_cream", interior_face="all",
         openings=[{"c": 22.5, "w": 2.0, "z1": 2.4, "kind": "door"}], int_bands={"-x": CAFE_BANDS, "+x": LOBBY_BANDS, "side": LOBBY_BANDS})
    wall(g, "y", NB_Y0 + t, NB_Y1 - t, 5.85, 0.3, 0.0, CEIL0, "interior_cream", interior_face="all",
         openings=[{"c": 22.5, "w": 2.0, "z1": 2.4, "kind": "door"}], int_bands={"-x": LOBBY_BANDS, "+x": REC_BANDS, "side": REC_BANDS})
    wall(g, "y", NB_Y0 + t, 23.85, 27.85, 0.3, 0.0, CEIL0, "interior_cream", interior_face="all",
         openings=[{"c": 21.4, "w": 1.4, "z1": 2.3, "kind": "door"}], int_bands={"-x": REC_BANDS, "+x": STORE_BANDS, "side": STORE_BANDS})
    wall(g, "x", 28.15, X1 - t, 23.85, 0.3, 0.0, CEIL0, "interior_cream", interior_face="all",
         int_bands={"+y": REC_BANDS, "-y": STORE_BANDS, "side": REC_BANDS})
    # ---------------- upper partitions (lounge ends)
    wall(g, "y", NB_Y0 + t, NB_Y1 - t, -14.15, 0.3, FL, CEIL1, "interior_mauve", interior_face="all", int_bands={"+x": LOUNGE_BANDS, "-x": LOUNGE_BANDS})
    wall(g, "y", NB_Y0 + t, NB_Y1 - t, 13.85, 0.3, FL, CEIL1, "interior_mauve", interior_face="all", int_bands={"-x": LOUNGE_BANDS, "+x": LOUNGE_BANDS})

    # ---------------- floors
    floor_quad(g, X0 + t, -6.15, NB_Y0 + t, NB_Y1 - t, 0.0, "floor_checker", interior=True, surface="tile")
    floor_quad(g, -5.85, 5.85, NB_Y0 + t, NB_Y1 - t, 0.0, "floor_terrazzo", interior=True, surface="tile")
    floor_quad(g, 6.15, 27.85, NB_Y0 + t, NB_Y1 - t, 0.0, "floor_wood", interior=True, surface="wood")
    floor_quad(g, 27.85, X1 - t, 24.15, NB_Y1 - t, 0.0, "floor_wood", interior=True, surface="wood")
    floor_quad(g, 28.15, X1 - t, NB_Y0 + t, 23.85, 0.0, "floor_concrete", interior=True, surface="concrete")
    # door thresholds (floor + collision inside each opening) are added by wall()

    # ---------------- upper slab (balcony + lounge floor) with the stair hole x[-3,3] y[27.3,29.7]
    zb, zt = CEIL0, FL
    hole = (-3.0, 3.0, 27.3, NB_Y1 - t)
    pieces = [(X0, X1, BAL_Y, hole[2]), (X0, hole[0], hole[2], NB_Y1), (hole[1], X1, hole[2], NB_Y1)]
    for (x0, x1, y0, y1) in pieces:
        W.v(g).box((x0, y0, zb), (x1, y1, zt), "plaster_white", skip=("+z", "-z"))
    # hole liner faces
    W.v(g, True).box((hole[0], hole[2], zb), (hole[1], hole[3], zt), "interior_white", skip=("+z", "-z", "+y"))
    # balcony floor + arcade ceiling
    floor_quad(g, X0, X1, BAL_Y, NB_Y0, zt, "floor_terracotta", surface=None)
    ceil_quad(g, X0, X1, BAL_Y, NB_Y0, zb, "ceiling_ext")
    col_box((X0, BAL_Y, zb), (X1, NB_Y0, zt), "tile")
    # lounge floor
    floor_quad(g, -13.85, 13.85, NB_Y0 + t, hole[2], zt, "floor_wood_dark", interior=True)
    floor_quad(g, -13.85, hole[0], hole[2], NB_Y1 - t, zt, "floor_wood_dark", interior=True)
    floor_quad(g, hole[1], 13.85, hole[2], NB_Y1 - t, zt, "floor_wood_dark", interior=True)
    col_box((X0, NB_Y0, zb), (X1, hole[2], zt), "wood")
    col_box((X0, hole[2], zb), (hole[0], NB_Y1, zt), "wood")
    col_box((hole[1], hole[2], zb), (X1, NB_Y1, zt), "wood")
    # ground floor ceilings
    for (x0, x1, y0, y1) in ((X0 + t, -6.15, NB_Y0 + t, NB_Y1 - t), (-5.85, 5.85, NB_Y0 + t, hole[2]), (-5.85, hole[0], hole[2], NB_Y1 - t),
                             (hole[1], 5.85, hole[2], NB_Y1 - t), (6.15, X1 - t, NB_Y0 + t, NB_Y1 - t)):
        ceil_quad(g, x0, x1, y0, y1, zb, "ceiling_tile", interior=True)

    # ---------------- roof slab + canopy over the balcony + parapet
    W.v(g).box((X0, BAL_Y, CEIL1), (X1, NB_Y1, ROOF), "plaster_white", skip=("+z", "-z"))
    floor_quad("roof", X0, X1, BAL_Y, NB_Y1, ROOF, "roof_membrane")
    ceil_quad(g, X0, X1, BAL_Y, NB_Y0, CEIL1, "ceiling_ext")
    ceil_quad(g, -13.85, 13.85, NB_Y0 + t, NB_Y1 - t, CEIL1, "ceiling_tile", interior=True)
    col_box((X0, BAL_Y, CEIL1), (X1, NB_Y1, ROOF), "concrete")
    pt = 0.25
    for lo, hi in (((X0, BAL_Y, ROOF), (X1, BAL_Y + pt, ROOF + 0.75)), ((X0, NB_Y1 - pt, ROOF), (X1, NB_Y1, ROOF + 0.75)),
                   ((X0, BAL_Y + pt, ROOF), (X0 + pt, NB_Y1 - pt, ROOF + 0.75)), ((X1 - pt, BAL_Y + pt, ROOF), (X1, NB_Y1 - pt, ROOF + 0.75))):
        W.v("roof").box(lo, hi, {"side": "plaster_white", "top": "trim_white"})
    W.v("roof").box((X0 - 0.05, BAL_Y - 0.06, ROOF + 0.75), (X1 + 0.05, BAL_Y + pt + 0.05, ROOF + 0.82), "trim_white")
    # fascia band at the balcony slab edge
    W.v(g).box((X0, BAL_Y - 0.04, CEIL0 + 0.02), (X1, BAL_Y, FL - 0.02), "trim_white", skip=("+z", "-z"))
    sign("club", (0.0, BAL_Y - 0.02, ROOF + 0.32), 0)

    # ---------------- columns (arcade + balcony)
    for cx in (-31.2, -24.0, -16.8, -9.6, -2.4, 2.4, 9.6, 16.8, 24.0, 31.2):
        for z0, z1 in ((0.0, CEIL0), (FL, CEIL1)):
            AP.bevel_box(W.v(g), (cx - 0.22, BAL_Y + 0.04, z0), (cx + 0.22, BAL_Y + 0.48, z1), {"side": "plaster_white", "top": "plaster_white"}, 0.04)
            col_box((cx - 0.22, BAL_Y + 0.04, z0), (cx + 0.22, BAL_Y + 0.48, z1), "concrete")
        W.v(g).box((cx - 0.28, BAL_Y - 0.02, 0.0), (cx + 0.28, BAL_Y + 0.54, 0.35), "concrete")
    # balcony railing
    railing(g, (-31.6, BAL_Y + 0.12), (31.6, BAL_Y + 0.12), FL)
    # wall-mounted AC condensers above the closed rooms' windows (overhead, no collision)
    for ax in (-29.0, -19.5, 19.5, 29.0):
        with Placer(W, g, "nocol", (ax, NB_Y0 - 0.42, FL + 2.75), 0.0) as P:
            AP.ac_condenser(P, mount="wall")
    # indoor split units
    for (x, y, rot) in ((-20.0, NB_Y1 - t - 0.01, 0.0), (17.0, NB_Y1 - t - 0.01, 0.0), (0.0, NB_Y1 - t - 0.01 - 2.6, 0.0)):
        pass

    # ---------------- stairs: west + east external flights up to the balcony, lobby flight to the lounge
    for side in (-1, 1):
        x0, x1 = (X0, X0 + 2.4) if side < 0 else (X1 - 2.4, X1)
        stairs("stairs", x0, x1, 9.0, BAL_Y, 0.0, FL, "+y", tread="stair_tread", side="plaster_orange")
        inner = x1 if side < 0 else x0
        railing("stairs", (inner, 9.05), (inner, BAL_Y), 0.0 + 0.18, FL, h=1.0)
        # small landing wall cap where the stair meets the arcade
        W.v("stairs").box((x0, 8.75, 0.0), (x1, 9.0, 0.12), "concrete")
    stairs(g, hole[0], hole[1], hole[2], hole[3], 0.0, FL, "+x", tread="floor_wood_dark", side="interior_white", surface="wood", interior=True)
    railing(g, (hole[0], hole[2] - 0.05), (hole[1], hole[2] - 0.05), 0.18, FL, h=1.0, interior=True, post="metal_dark", rail="wood_rail")
    railing(g, (hole[0], hole[2] - 0.05), (hole[1], hole[2] - 0.05), FL, FL, h=1.0, interior=True, post="metal_dark", rail="wood_rail")
    railing(g, (hole[0] - 0.05, hole[2]), (hole[0] - 0.05, hole[3]), FL, FL, h=1.0, interior=True, post="metal_dark", rail="wood_rail")

    # ---------------- signs over the doors
    sign("cafeteria", (-18.0, NB_Y0 - 0.02, 2.95), 0)
    sign("lobby", (0.0, NB_Y0 - 0.02, 2.95), 0)
    sign("recroom", (17.0, NB_Y0 - 0.02, 2.95), 0)
    sign("storage", (31.0, NB_Y0 - 0.02, 2.75), 0)
    sign("lounge", (0.0, NB_Y0 - 0.02, FL + 2.75), 0)

    # ---------------- lights (interior)
    for x in (-28.0, -19.5, -11.0):
        light("warm", (x, 23.5, CEIL0 - 0.3))
    light("warm", (0.0, 22.0, CEIL0 - 0.3))
    for x in (11.5, 20.0):
        light("warm", (x, 22.5, CEIL0 - 0.3))
    light("warm", (31.0, 27.0, CEIL0 - 0.3))
    light("cool", (31.0, 21.0, CEIL0 - 0.3))
    for x in (-8.5, 0.0, 8.5):
        light("lounge", (x, 23.0, CEIL1 - 0.3))
    W.marker("R", ["interior"], (-19.9, 24.0, 1.65), 0, scale=(27.5, 11.4, 3.3))
    W.marker("R", ["interior"], (0.0, 24.0, 1.65), 0, scale=(11.7, 11.4, 3.3))
    W.marker("R", ["interior"], (17.0, 24.0, 1.65), 0, scale=(21.7, 11.4, 3.3))
    W.marker("R", ["interior"], (0.0, 24.0, FL + 1.65), 0, scale=(27.7, 11.4, 3.3))


def club_interiors():
    gi = "furn"
    # ---- cafeteria
    with Placer(W, gi, "metal", (-26.0, NB_Y1 - 0.3 - 0.45, 0), 0.0, interior=True) as P:
        AP.counter(P, L=9.0)
    W.v(gi, True).box((-31.0, NB_Y1 - 0.31, 1.55), (-21.0, NB_Y1 - 0.3, 2.45), "emit_menu")
    sign("menu", (-26.0, NB_Y1 - 0.33, 2.0), 0)
    for x in (-28.5, -21.0, -13.5):
        for y in (21.0, 24.3):
            place(AP.long_table, gi, "plastic", (x, y, 0), 0.0, interior=True, L=4.4)
    for i, (x, body, glow) in enumerate(((-8.0, "plastic_red", "emit_vend_warm"), (-9.2, "plastic_blue", "emit_vend_cool"))):
        place(AP.vending, gi, "metal", (x, NB_Y1 - 0.3 - 0.42, 0), 0.0, interior=True, body=body, glow=glow, seed=i + 3)
    place(AP.water_cooler, gi, "plastic", (-7.0, 19.0, 0), 0.0, interior=True)
    place(AP.trash_bin, gi, "metal", (-32.9, 19.0, 0), 0.0, interior=True, body="plastic_green")
    place(AP.trash_bin, gi, "metal", (-32.9, 19.7, 0), 0.0, interior=True, body="plastic_blue")
    place(AP.plant_pot, gi, "plastic", (-33.1, 28.9, 0), 0.0, interior=True, seed=4)
    # ---- lobby
    place(AP.reception_desk, gi, "wood", (2.8, 24.2, 0), 0.0, interior=True, W=3.4)
    place(AP.trophy_case, gi, "wood", (-5.55, 25.2, 0), -90.0, interior=True)
    place(AP.sofa, gi, "fabric", (-3.3, 19.2, 0), 180.0, interior=True, W=2.0, fabric="fabric_teal")
    place(AP.plant_pot, gi, "plastic", (5.2, 18.95, 0), 0.0, interior=True, seed=5)
    place(AP.plant_pot, gi, "plastic", (-5.3, 18.95, 0), 0.0, interior=True, seed=6)
    place(AP.vending, gi, "metal", (4.4, NB_Y1 - 0.3 - 0.42, 0), 0.0, interior=True, body="plastic_yellow", glow="emit_vend_cool", seed=8)
    with Placer(W, gi, "nocol", (-5.84, 21.0, 1.55), -90.0, interior=True) as P:
        AP.notice_board(P, W=1.4, H=0.9)
    sign("rules", (-5.8, 21.0, 1.55), 90.0)
    # ---- rec room
    place(AP.ping_pong, gi, "wood", (11.0, 25.6, 0), 0.0, interior=True)
    place(AP.ping_pong, gi, "wood", (18.5, 25.6, 0), 0.0, interior=True, top="table_green")
    place(AP.pool_table, gi, "wood", (31.0, 27.0, 0), 90.0, interior=True)
    place(AP.sofa, gi, "fabric", (22.6, 21.2, 0), -90.0, interior=True, W=2.2, fabric="fabric_mustard")
    place(AP.sofa, gi, "fabric", (25.2, 19.2, 0), 180.0, interior=True, W=1.6, fabric="fabric_red")
    place(AP.coffee_table, gi, "wood", (24.8, 21.0, 0), 0.0, interior=True)
    with Placer(W, gi, "nocol", (27.84, 20.0, 1.7), 90.0, interior=True) as P:
        AP.tv(P, W=1.5, H=0.85)
    for i, x in enumerate((8.0, 9.0, 10.0)):
        place(AP.arcade_cabinet, gi, "plastic", (x, NB_Y1 - 0.3 - 0.4, 0), 0.0, interior=True,
              body=["plastic_blue", "plastic_red", "plastic_black"][i], marquee=["emit_marquee_pink", "emit_marquee_cyan", "emit_marquee_yellow"][i])
    place(AP.vending, gi, "metal", (14.0, NB_Y1 - 0.3 - 0.42, 0), 0.0, interior=True, body="plastic_green", glow="emit_vend_warm", seed=12)
    place(AP.bean_bag, gi, "fabric", (15.6, 20.0, 0), 20.0, interior=True, fabric="fabric_teal")
    place(AP.bean_bag, gi, "fabric", (17.2, 19.6, 0), -15.0, interior=True, fabric="fabric_red")
    place(AP.plant_pot, gi, "plastic", (6.6, 18.95, 0), 0.0, interior=True, seed=7)
    with Placer(W, gi, "nocol", (16.0, NB_Y1 - 0.31, 1.6), 0.0, interior=True) as P:
        AP.notice_board(P, W=1.8, H=1.0)
    sign("pingpong", (16.0, NB_Y1 - 0.36, 1.6), 0)
    # ---- storage
    place(AP.shelf_unit, gi, "metal", (33.4, 20.6, 0), 90.0, interior=True, W=3.4, D=0.5, seed=31)
    place(AP.shelf_unit, gi, "metal", (30.6, 23.55, 0), 0.0, interior=True, W=2.4, D=0.5, seed=32)
    place(AP.ball_cage, gi, "metal", (29.0, 19.0, 0), 0.0, interior=True)
    place(AP.mats_stack, gi, "fabric", (31.3, 19.0, 0), 0.0, interior=True)
    place(AP.mop_bucket, gi, "plastic", (28.7, 23.2, 0), 0.0, interior=True)
    # ---- lounge (upstairs)
    place(AP.stage, gi, "wood", (-11.6, 26.4, FL), 0.0, interior=True, W=4.0, D=5.6)
    sign("karaoke", (-11.6, NB_Y1 - 0.36, FL + 2.5), 0)
    W.v(gi, True).box((-13.4, NB_Y1 - 0.31, FL + 2.05), (-9.8, NB_Y1 - 0.3, FL + 2.95), "emit_neon_pink")
    place(AP.sofa, gi, "fabric", (-6.0, 22.4, FL), 90.0, interior=True, W=2.2, fabric="fabric_blue")
    place(AP.sofa, gi, "fabric", (-6.0, 26.0, FL), 90.0, interior=True, W=2.2, fabric="fabric_blue")
    place(AP.coffee_table, gi, "wood", (-8.0, 24.2, FL), 90.0, interior=True)
    place(AP.bar_counter, gi, "wood", (9.5, 26.9, FL), 0.0, interior=True, L=6.2)
    place(AP.back_shelf, gi, "wood", (9.5, NB_Y1 - 0.31, FL), 0.0, interior=True, L=6.4)
    place(AP.foosball, gi, "wood", (2.0, 22.0, FL), 0.0, interior=True)
    for i, (x, y) in enumerate(((5.0, 20.0), (6.6, 19.6), (11.5, 20.4))):
        place(AP.bean_bag, gi, "fabric", (x, y, FL), i * 40.0, interior=True, fabric=["fabric_mustard", "fabric_red", "fabric_teal"][i])
    for i, x in enumerate((-13.0, -12.0)):
        place(AP.arcade_cabinet, gi, "plastic", (x, 19.0, FL), 180.0, interior=True,
              body=["plastic_red", "plastic_blue"][i], marquee=["emit_marquee_cyan", "emit_marquee_yellow"][i])
    with Placer(W, gi, "nocol", (13.84, 23.0, FL + 1.75), 90.0, interior=True) as P:
        AP.tv(P, W=1.8, H=1.0)
    with Placer(W, gi, "nocol", (-14.0 + 0.16, 23.5, FL + 2.85), -90.0, interior=True) as P:
        AP.ac_split_indoor(P)
    with Placer(W, gi, "nocol", (-20.0, NB_Y1 - 0.31, 2.95), 0.0, interior=True) as P:
        AP.ac_split_indoor(P)
    with Placer(W, gi, "nocol", (20.0, NB_Y1 - 0.31, 2.95), 0.0, interior=True) as P:
        AP.ac_split_indoor(P)
    W.v(gi, True).box((-3.0, 19.0, FL), (3.0, 21.2, FL + 0.012), "carpet_rug")
    # more lounge life: pool table, café tables by the bar, plants and framed posters
    place(AP.pool_table, gi, "wood", (-1.5, 24.3, FL), 0.0, interior=True)
    for i, (x, y) in enumerate(((5.2, 24.0), (8.0, 23.0), (11.0, 23.8))):
        place(AP.round_table_set, gi, "plastic", (x, y, FL), i * 25.0, interior=True, umbrella=False, chairs=3,
              top="wood_light", seat=["plastic_red", "plastic_teal", "plastic_yellow"][i])
    for (x, y) in ((13.3, 18.9), (13.3, 29.2), (-4.0, 29.2), (-10.3, 18.9)):
        place(AP.plant_pot, gi, "plastic", (x, y, FL), 0.0, interior=True, r=0.32, h=0.5, seed=int(x * 7 + y))
    posters = [(-8.2, "fabric_teal", "paper_yellow"), (-5.4, "fabric_orange", "paper_pink"), (4.4, "fabric_blue", "paper"),
               (13.0 - 0.0, None, None)]
    for x, frame_m, paper_m in posters:
        if frame_m is None:
            continue
        y = NB_Y1 - 0.31
        W.v(gi, True).box((x - 0.55, y - 0.03, FL + 1.35), (x + 0.55, y, FL + 2.45), "wood_dark")
        W.v(gi, True).box((x - 0.47, y - 0.035, FL + 1.43), (x + 0.47, y - 0.03, FL + 2.37), paper_m)
        W.v(gi, True).box((x - 0.36, y - 0.04, FL + 1.62), (x + 0.36, y - 0.035, FL + 2.18), frame_m)


def arcade_and_balcony():
    g = "arcade"
    # benches against the facade, facing the courtyard
    for x in (-30.4, -17.8, -7.0, 7.0, 17.2, 27.0):
        place(AP.bench, g, "wood", (x, NB_Y0 - 0.36, 0), 0.0)
    for x in (-29.0, -16.4, 18.6):
        place(AP.trash_bin, g, "metal", (x, NB_Y0 - 0.45, 0), 0.0)
    for x in (-26.0, -14.0, 9.6 + 4.8, 26.0):
        W.v(g).box((x - 0.6, BAL_Y + 1.3, CEIL0 - 0.06), (x + 0.6, BAL_Y + 1.7, CEIL0 - 0.01), "emit_panel")
    # free-standing house rules board by the lobby
    with Placer(W, g, "wood", (-4.6, 16.0, 0), 0.0) as P:
        for sx in (-1, 1):
            P.box((sx * 0.75 - 0.04, -0.04, 0), (sx * 0.75 + 0.04, 0.04, 2.0), "wood_dark")
        P.bbox((-0.8, -0.05, 0.9), (0.8, 0.02, 1.95), {"side": "wood_dark", "-y": "board_green"}, 0.02)
        P.col((-0.85, -0.08, 0), (0.85, 0.08, 2.0))
    sign("house_rules", (-4.6, 15.94, 1.42), 0)
    # balcony: planters, benches, a vending machine and a couple of AC pads
    for x in (-27.6, -20.4, -13.2, 13.2, 20.4, 27.6):
        place(AP.planter_box, g, "wood", (x, BAL_Y + 0.75, FL), 0.0, W=1.6, D=0.5, H=0.45, seed=int(x * 3), flowers="flower_pink")
    for x in (-24.0, -4.0, 4.0, 24.0):
        place(AP.bench, g, "wood", (x, NB_Y0 - 0.36, FL), 0.0)
    place(AP.vending, g, "metal", (-17.0, NB_Y0 - 0.45, FL), 0.0, body="plastic_orange", glow="emit_vend_warm", seed=40)


def roof_dressing():
    g = "roof"
    for i, (x, y) in enumerate(((-26, 25), (-24.6, 25), (-23.2, 25), (21, 25.5), (22.4, 25.5), (8, 27.6))):
        with Placer(W, g, "nocol", (x, y, ROOF), 0.0) as P:
            P.box((-0.55, -0.3, 0), (0.55, 0.3, 0.1), "concrete")
            with P.vb.at((0, 0, 0.1)):
                with P.cb.at((0, 0, 0.1)):
                    AP.ac_condenser(P)
    for (x, y) in ((-10, 26), (12, 22), (-30, 21), (30, 27)):
        place(AP.roof_vent, g, "nocol", (x, y, ROOF), 0.0)
    place(AP.water_tank, g, "nocol", (-17.0, 26.5, ROOF), 0.0)
    place(AP.dish, g, "nocol", (16.0, 28.6, ROOF), 200.0)
    # condensate / copper line set running down from the roof units
    W.v(g).box((-24.7, NB_Y1 - 0.02, 1.0), (-24.62, NB_Y1 + 0.06, ROOF + 0.4), "metal_galv")


# ------------------------------------------------------------------------------ grounds

def ground():
    g = "ground"
    regions = [
        (X0, X1, BAL_Y, NB_Y0, "paving_slab", "concrete"),
        (X0, X1, 11.0, BAL_Y, "paving_red", "concrete"),
        (X0, X1, -6.0, 11.0, "paving", "concrete"),
        (-32.0, -4.0, -24.0, -6.0, "court_green", "court"),
        (4.0, 32.0, -24.0, -6.0, "turf", "turf"),
        (-4.0, 4.0, -24.0, -6.0, "paving_red", "concrete"),
        (X0, -32.0, -24.0, -6.0, "paving_slab", "concrete"),
        (32.0, X1, -24.0, -6.0, "paving_slab", "concrete"),
        (X0, X1, Y0, -24.0, "paving_slab", "concrete"),
    ]
    for x0, x1, y0, y1, mat, surf in regions:
        floor_quad(g, x0, x1, y0, y1, 0.0, mat, surface=surf, col_depth=0.5)
    # edging strips between ground regions (visual only)
    for y in (11.0, BAL_Y):
        W.v(g).box((X0, y - 0.08, 0.0), (X1, y + 0.08, 0.006), "stone_light")


def plaza():
    g = "yard"
    cx, cy = 0.0, 2.5
    n = 40
    vb = W.v(g)
    # radial paving rings
    rings = [(0.0, 3.4, "paving_plaza"), (3.4, 7.6, "paving_plaza"), (7.6, 8.0, "stone_light"), (8.0, 8.35, "stone")]
    for r0, r1, mat in rings:
        z = 0.012 if mat != "stone" else 0.02
        if r0 <= 0.0:
            pts = [(cx + math.cos(2 * math.pi * i / n) * r1, cy + math.sin(2 * math.pi * i / n) * r1, z) for i in range(n)]
            vb.poly(pts, mat, subdivide=False)
        else:
            vb.disc_ring((cx, cy), r0, r1, z, mat, segs=n)
        if mat == "stone":
            vb.tube_ring((cx, cy), r0, r1, 0.0, z, mat, segs=n)
    pts = [(cx + math.cos(2 * math.pi * (i + 0.5) / 16) * 8.35, cy + math.sin(2 * math.pi * (i + 0.5) / 16) * 8.35) for i in range(16)]
    W.c("concrete").prism(pts, 0.0, 0.02, "col")
    fountain(cx, cy)
    # benches, lamps, bins around the plaza
    for a in (45, 135, 225, 315):
        r = math.radians(a)
        place(AP.bench, g, "wood", (cx + math.cos(r) * 6.6, cy + math.sin(r) * 6.6, 0.012), a - 90)
        place(AP.lamp_post, g, "metal", (cx + math.cos(r) * 8.9, cy + math.sin(r) * 8.9, 0.0), a)
        rb = math.radians(a + 13)
        place(AP.trash_bin, g, "metal", (cx + math.cos(rb) * 6.9, cy + math.sin(rb) * 6.9, 0.012), 0.0)


def fountain(cx, cy):
    g = "yard"
    vb = W.v(g)
    vb.tube_ring((cx, cy), 2.62, 3.05, 0.0, 0.55, "stone", segs=36, top_mat="stone_light")
    vb.tube_ring((cx, cy), 3.05, 3.25, 0.0, 0.16, "stone", segs=36, top_mat="stone")
    pts = [(cx + math.cos(2 * math.pi * i / 36) * 2.62, cy + math.sin(2 * math.pi * i / 36) * 2.62, 0.02) for i in range(36)]
    vb.poly(pts, "pool_tile", subdivide=False)
    wv = W.v("glass")
    wv.poly([(p[0], p[1], 0.4) for p in pts], "water", subdivide=False)
    vb.cyl((cx, cy, 0.0), (cx, cy, 0.95), 0.55, "stone", segs=18)
    vb.cyl((cx, cy, 0.9), (cx, cy, 1.22), 0.42, "stone_light", segs=24, r1=1.5)
    vb.tube_ring((cx, cy), 1.38, 1.52, 1.18, 1.3, "stone_light", segs=28)
    wv.poly([(cx + math.cos(2 * math.pi * i / 28) * 1.38, cy + math.sin(2 * math.pi * i / 28) * 1.38, 1.25) for i in range(28)], "water", subdivide=False)
    vb.cyl((cx, cy, 1.22), (cx, cy, 2.0), 0.2, "stone", segs=14)
    vb.cyl((cx, cy, 1.95), (cx, cy, 2.15), 0.14, "stone_light", segs=18, r1=0.66)
    vb.sphere((cx, cy, 2.27), 0.13, "stone_light", segs=12, rings=6)
    # falling water curtains (animated shader)
    wv.cyl((cx, cy, 0.4), (cx, cy, 1.24), 1.49, "water_fall", segs=28, caps=False)
    wv.cyl((cx, cy, 1.26), (cx, cy, 2.12), 0.63, "water_fall", segs=20, caps=False)
    # collision: rim ring + centre column; the basin floor is walkable (wading) with a 'water' footstep surface
    cb = W.c("concrete")
    n = 16
    for i in range(n):
        a0 = 2 * math.pi * i / n
        a1 = 2 * math.pi * (i + 1) / n
        quad = [(cx + math.cos(a0) * 2.6, cy + math.sin(a0) * 2.6), (cx + math.cos(a0) * 3.1, cy + math.sin(a0) * 3.1),
                (cx + math.cos(a1) * 3.1, cy + math.sin(a1) * 3.1), (cx + math.cos(a1) * 2.6, cy + math.sin(a1) * 2.6)]
        cb.prism(quad, 0.0, 0.55, "col")
    cb.prism([(cx + math.cos(2 * math.pi * (i + 0.5) / 10) * 0.6, cy + math.sin(2 * math.pi * (i + 0.5) / 10) * 0.6) for i in range(10)], 0.0, 2.3, "col")
    W.c("water").prism([(cx + math.cos(2 * math.pi * (i + 0.5) / 16) * 2.6, cy + math.sin(2 * math.pi * (i + 0.5) / 16) * 2.6) for i in range(16)], 0.0, 0.03, "col")


def lawn(x0, x1, y0, y1):
    g = "yard"
    vb = W.v(g)
    vb.poly([(x0, y0, 0.015), (x1, y0, 0.015), (x1, y1, 0.015), (x0, y1, 0.015)], "grass")
    e = 0.14
    for lo, hi in (((x0 - e, y0 - e, 0), (x1 + e, y0, 0.05)), ((x0 - e, y1, 0), (x1 + e, y1 + e, 0.05)),
                   ((x0 - e, y0, 0), (x0, y1, 0.05)), ((x1, y0, 0), (x1 + e, y1, 0.05))):
        vb.box(lo, hi, "stone_light", skip=("-z",))
    col_box((x0, y0, 0.0), (x1, y1, 0.015), "grass")


def courtyard():
    g = "yard"
    lawn(-22.0, -9.6, 4.5, 9.0)
    lawn(9.6, 22.0, 4.5, 9.0)
    lawn(-22.0, -16.2, -4.0, 0.5)
    lawn(9.6, 22.0, -4.0, 0.5)
    # trees + lawn furniture
    place(AP.tree, "foliage", "wood", (-15.8, 6.75, 0.015), 0.0, h=4.8, r=2.5, seed=1, leaves="leaves_a")
    place(AP.tree, "foliage", "wood", (15.8, 6.75, 0.015), 0.0, h=4.6, r=2.4, seed=2, leaves="leaves_b")
    place(AP.tree, "foliage", "wood", (15.8, -1.75, 0.015), 0.0, h=5.0, r=2.6, seed=3, leaves="leaves_a")
    place(AP.tree, "foliage", "wood", (-19.1, -1.75, 0.015), 0.0, h=4.4, r=2.2, seed=4, leaves="leaves_c")
    place(AP.picnic_table, g, "wood", (-20.2, 6.8, 0.015), 90.0)
    place(AP.picnic_table, g, "wood", (20.2, 6.8, 0.015), 90.0)
    place(AP.picnic_table, g, "wood", (11.6, -1.75, 0.015), 90.0)
    for i, (x, y, r) in enumerate(((-10.6, 8.1, 0.55), (-21.2, 5.3, 0.6), (10.6, 8.1, 0.55), (21.2, 5.3, 0.6), (21.2, -3.2, 0.65),
                                   (-21.3, -3.3, 0.55), (-16.9, 0.0, 0.45), (20.9, 0.0, 0.5))):
        place(AP.bush, "foliage", "grass", (x, y, 0.015), 0.0, r=r, seed=10 + i, leaves="leaves_b" if i % 2 else "leaves_c")
    # giant chess
    vb = W.v(g)
    bx0, by0, sq = -15.0, -3.6, 0.75
    vb.box((bx0 - 0.2, by0 - 0.2, 0.0), (bx0 + 6 * sq + 0.2, by0 + 6 * sq + 0.2, 0.012), "stone_light", skip=("-z",))
    for i in range(6):
        for j in range(6):
            m = "chess_dark" if (i + j) % 2 else "chess_light"
            x, y = bx0 + i * sq, by0 + j * sq
            vb.poly([(x, y, 0.016), (x + sq, y, 0.016), (x + sq, y + sq, 0.016), (x, y + sq, 0.016)], m, subdivide=False)
    pieces = [("rook", 0, 0, "plastic_white"), ("knight", 1, 1, "plastic_white"), ("queen", 3, 1, "plastic_white"),
              ("pawn", 2, 2, "plastic_white"), ("king", 4, 5, "plastic_black"), ("bishop", 2, 4, "plastic_black"),
              ("pawn", 4, 3, "plastic_black"), ("rook", 5, 5, "plastic_black")]
    for kind, i, j, m in pieces:
        place(AP.chess_piece, g, "plastic", (bx0 + (i + 0.5) * sq, by0 + (j + 0.5) * sq, 0.016), 0.0 if m == "plastic_white" else 180.0, kind=kind, mat=m)
    # promenade palms + lamps
    for i, x in enumerate((-28.8, -18.0, -7.2, 7.2, 18.0, 28.8)):
        place(AP.planter_round, g, "concrete", (x, 12.9, 0.0), 0.0, r=0.95, H=0.5)
        place(AP.palm, "foliage", "nocol", (x, 12.9, 0.45), 0.0, h=5.4 + (i % 3) * 0.45, lean=((-1) ** i * 0.45, 0.25), seed=20 + i)
    for x in (-24.0, -12.6, 12.6, 24.0):
        place(AP.lamp_post, g, "metal", (x, 11.5, 0.0), 0.0)
        place(AP.bench, g, "wood", (x + (1.6 if x < 0 else -1.6), 11.55, 0.0), 180.0)
    # dining deck + kiosk
    deck(-31.4, -23.4, -4.5, 7.0, 0.2)
    for i, (x, y) in enumerate(((-29.3, 3.9), (-25.5, 3.9), (-29.3, -1.3), (-25.5, -1.3))):
        fab = [("fabric_red", "fabric_cream"), ("fabric_teal", "fabric_cream"), ("fabric_mustard", "fabric_cream"), ("fabric_blue", "fabric_cream")][i]
        place(AP.round_table_set, g, "plastic", (x, y, 0.2), i * 20.0, fabric=fab, seat=["plastic_white", "plastic_orange", "plastic_teal", "plastic_white"][i])
    posts = [(-31.2, 6.8), (-23.6, 6.8), (-23.6, -4.3), (-31.2, -4.3)]
    for (x, y) in posts:
        place(AP.wood_post, g, "wood", (x, y, 0.2), 0.0, h=3.0)
    with Placer(W, g, "nocol", (0, 0, 0), 0.0) as P:
        for i in range(4):
            a, b = posts[i], posts[(i + 1) % 4]
            AP.string_lights(P, (a[0], a[1], 3.15), (b[0], b[1], 3.15), sag=0.55, n=int(Vector((b[0] - a[0], b[1] - a[1])).length / 0.7))
        AP.string_lights(P, (posts[0][0], posts[0][1], 3.15), (posts[2][0], posts[2][1], 3.15), sag=0.8, n=18)
    place(AP.kiosk, g, "concrete", (X0, -0.5, 0.0), 0.0, W=5.0, D=2.2)
    sign("snacks", (X0 + 2.24, -0.5, 2.98), -90.0)
    for i, y in enumerate((-2.2, 1.2)):
        place(AP.trash_bin, g, "metal", (X0 + 2.6, y + (3.3 if i else -2.8), 0.0), 0.0, body="plastic_red" if i else "metal_green")
    # amphitheatre seating (east)
    amphitheatre(28.0, X1, -4.0, 6.0)
    place(AP.pullup_bar, g, "metal", (24.6, 4.6, 0.0), 90.0)
    place(AP.concrete_pingpong, g, "concrete", (24.4, -0.8, 0.0), 90.0)
    # path south of the lawns: lamps
    for x in (-14.0, 14.0):
        place(AP.lamp_post, g, "metal", (x, -5.3, 0.0), 0.0)


def deck(x0, x1, y0, y1, h):
    g = "yard"
    vb = W.v(g)
    vb.box((x0, y0, 0.0), (x1, y1, h), {"top": "wood_deck", "side": "wood_dark"}, skip=("-z",))
    s = 0.32
    for lo, hi in (((x0 - s, y0 - s, 0), (x1 + s, y0, h / 2)), ((x0 - s, y1, 0), (x1 + s, y1 + s, h / 2)),
                   ((x0 - s, y0, 0), (x0, y1, h / 2)), ((x1, y0, 0), (x1 + s, y1, h / 2))):
        vb.box(lo, hi, {"top": "wood_deck", "side": "wood_dark"}, skip=("-z",))
    col_box((x0, y0, 0.0), (x1, y1, h), "wood")
    cb = W.c("wood")
    cb.ramp(x0 - s - 0.1, x0, y0, y1, 0.0, h, along="x", rising=1, thick=0.3, mat="col")
    cb.ramp(x1, x1 + s + 0.1, y0, y1, 0.0, h, along="x", rising=-1, thick=0.3, mat="col")
    cb.ramp(x0, x1, y0 - s - 0.1, y0, 0.0, h, along="y", rising=1, thick=0.3, mat="col")
    cb.ramp(x0, x1, y1, y1 + s + 0.1, 0.0, h, along="y", rising=-1, thick=0.3, mat="col")


def amphitheatre(x0, x1, y0, y1):
    g = "yard"
    vb = W.v(g)
    tiers = [(x0, 0.42), (x0 + 1.4, 0.84), (x0 + 2.8, 1.26)]
    # two seating banks either side of a central aisle stair, so every tier is walkable (bots included)
    ay0, ay1 = (y0 + y1) / 2 - 0.8, (y0 + y1) / 2 + 0.8
    for (ya, yb) in ((y0, ay0), (ay1, y1)):
        for xa, z in tiers:
            vb.box((xa, ya, 0.0), (x1, yb, z), {"top": "concrete_light", "side": "concrete_light"}, skip=("-z",), grime_base=0.0)
            vb.box((xa, ya + (0.2 if ya == y0 else 0.08), z), (xa + 0.55, yb - (0.08 if ya == y0 else 0.2), z + 0.05), "wood_bench")
            col_box((xa, ya, 0.0), (x1, yb, z), "concrete")
    top = tiers[-1][1]
    ax1 = x0 + 3.4
    stairs(g, x0, ax1, ay0, ay1, 0.0, top, "+x", tread="concrete_light", side="concrete_light", nosing="paint_yellow")
    vb.box((ax1, ay0, 0.0), (x1, ay1, top), {"top": "concrete_light", "side": "concrete_light"}, skip=("-z",))
    col_box((ax1, ay0, 0.0), (x1, ay1, top), "concrete")
    sign("amphi", (x1 - 0.02, (y0 + y1) / 2, 2.3), -90.0)
    W.v(g).box((x1 - 0.06, y0 + 1.5, 1.6), (x1 - 0.01, y1 - 1.5, 2.9), "board_green")


def basketball_court():
    g = "court_b"
    bx0, bx1, by0, by1 = -32.0, -4.0, -24.0, -6.0
    mats = {"side": "plaster_orange", "top": "trim_white"}
    bands = {"side": [(0.32, "plaster_teal"), (3, "plaster_orange")]}
    walls = [
        ("x", bx0, bx1, by1 - 0.3, [{"c": -24.8, "w": 2.4, "z1": 1.6, "kind": "hole"}, {"c": -11.2, "w": 2.4, "z1": 1.6, "kind": "hole"}]),
        ("x", bx0, bx1, by0, [{"c": -18.0, "w": 2.4, "z1": 1.6, "kind": "hole"}]),
        ("y", by0 + 0.3, by1 - 0.3, bx0, [{"c": -15.0, "w": 2.4, "z1": 1.6, "kind": "hole"}]),
        ("y", by0 + 0.3, by1 - 0.3, bx1 - 0.3, [{"c": -15.0, "w": 2.4, "z1": 1.6, "kind": "hole"}]),
    ]
    for axis, a0, a1, b, ops in walls:
        solids = wall(g, axis, a0, a1, b, 0.3, 0.0, 1.6, mats, openings=ops, bands=bands, frame=None)
        for s0, s1 in solids:
            if s1 - s0 < 0.05:
                continue
            if axis == "x":
                W.v(g).box((s0 - 0.03, b - 0.04, 1.6), (s1 + 0.03, b + 0.34, 1.68), "trim_white")
            else:
                W.v(g).box((b - 0.04, s0 - 0.03, 1.6), (b + 0.34, s1 + 0.03, 1.68), "trim_white")
    vb = W.v(g)
    # court surface + paint
    cx0, cx1, cy0, cy1 = -30.0, -6.0, -21.5, -8.5
    vb.poly([(cx0, cy0, 0.006), (cx1, cy0, 0.006), (cx1, cy1, 0.006), (cx0, cy1, 0.006)], "court_blue")
    for kx0, kx1 in ((cx0, cx0 + 5.8), (cx1 - 5.8, cx1)):
        vb.poly([(kx0, -17.45, 0.012), (kx1, -17.45, 0.012), (kx1, -12.55, 0.012), (kx0, -12.55, 0.012)], "court_orange", subdivide=False)
    vb.poly([(-18 + math.cos(2 * math.pi * i / 32) * 1.8, -15 + math.sin(2 * math.pi * i / 32) * 1.8, 0.012) for i in range(32)], "court_orange", subdivide=False)
    lw = 0.06

    def line(a, b, z=0.018):
        a, b = Vector((a[0], a[1], 0)), Vector((b[0], b[1], 0))
        d = (b - a).normalized()
        n = Vector((-d.y, d.x, 0)) * lw / 2
        vb.poly([tuple(a - n + Vector((0, 0, z))), tuple(b - n + Vector((0, 0, z))), tuple(b + n + Vector((0, 0, z))), tuple(a + n + Vector((0, 0, z)))], "paint_white", subdivide=False)

    def arc(c, r, a0, a1, segs=24):
        pts = [(c[0] + math.cos(a0 + (a1 - a0) * i / segs) * r, c[1] + math.sin(a0 + (a1 - a0) * i / segs) * r) for i in range(segs + 1)]
        for i in range(segs):
            line(pts[i], pts[i + 1])
        return pts

    for a, b in (((cx0, cy0), (cx1, cy0)), ((cx1, cy0), (cx1, cy1)), ((cx1, cy1), (cx0, cy1)), ((cx0, cy1), (cx0, cy0)), ((-18, cy0), (-18, cy1))):
        line(a, b)
    arc((-18, -15), 1.8, 0, math.tau, 32)
    for sgn, base in ((1, cx0), (-1, cx1)):
        kx = base + sgn * 5.8
        line((base, -17.45), (kx, -17.45))
        line((base, -12.55), (kx, -12.55))
        line((kx, -17.45), (kx, -12.55))
        arc((kx, -15), 1.8, -math.pi / 2, math.pi / 2, 16) if sgn > 0 else arc((kx, -15), 1.8, math.pi / 2, 3 * math.pi / 2, 16)
        rim = base + sgn * 1.575
        ang = math.asin(6.0 / 6.75)
        if sgn > 0:
            arc((rim, -15), 6.75, -ang, ang, 28)
        else:
            arc((rim, -15), 6.75, math.pi - ang, math.pi + ang, 28)
        ex = rim + sgn * 6.75 * math.cos(ang)
        line((base, -21.0), (ex, -21.0))
        line((base, -9.0), (ex, -9.0))
    place(AP.hoop, g, "metal", (-30.4, -15.0, 0.0), 0.0)
    place(AP.hoop, g, "metal", (-5.6, -15.0, 0.0), 180.0)
    place(AP.bleachers, g, "metal", (-18.0, -8.28, 0.0), 0.0, L=9.0)
    place(AP.bench, g, "wood", (-23.0, -23.15, 0.0), 180.0, back=True)
    place(AP.bench, g, "wood", (-13.0, -23.15, 0.0), 180.0, back=True)
    place(AP.ball_cage, g, "metal", (-30.95, -22.55, 0.0), 0.0)
    place(AP.water_cooler, g, "plastic", (-5.0, -23.0, 0.0), 0.0)
    sign("court", (-18.0, by1 + 0.01, 0.95), 180.0)
    # murals: big painted dots on the inner end walls
    for x, f in ((bx0 + 0.301, 1), (bx1 - 0.301, -1)):
        for (y, z, r, m) in ((-20.2, 0.95, 0.5, "paint_yellow"), (-9.8, 0.95, 0.5, "paint_white")):
            pts = [(x, y + math.cos(2 * math.pi * i / 20) * r * f, z + math.sin(2 * math.pi * i / 20) * r) for i in range(20)]
            vb.poly(pts if f > 0 else pts, m, subdivide=False)
    # floodlight poles at two corners (outside the enclosure, in the side alleys)
    for (x, y, rot) in ((-33.1, -7.0, -45.0), (-2.9, -23.0, 135.0)):
        with Placer(W, g, "metal", (x, y, 0.0), rot) as P:
            P.cyl((0, 0, 0), (0, 0, 7.5), 0.09, "metal_galv", segs=8, r1=0.06)
            P.box((-0.7, -0.15, 7.3), (0.7, 0.05, 7.95), "metal_dark")
            P.box((-0.62, -0.16, 7.38), (0.62, -0.15, 7.87), "emit_panel")
            P.col((-0.15, -0.15, 0), (0.15, 0.15, 3.0))


def football_pitch():
    g = "court_f"
    fx0, fx1, fy0, fy1 = 4.0, 32.0, -24.0, -6.0
    gates_n = [(9.6, 12.0), (24.0, 26.4)]
    gates_s = [(16.8, 19.2)]
    gates_w = [(-16.2, -13.8)]

    def runs(a0, a1, gates):
        out, cur = [], a0
        for g0, g1 in gates:
            out.append((cur, g0))
            cur = g1
        out.append((cur, a1))
        return out

    for a, b in runs(fx0, fx1, gates_n):
        place(AP.fence, g, "metal", (a, fy1, 0.0), 0.0, L=b - a)
    for a, b in runs(fx0, fx1, gates_s):
        place(AP.fence, g, "metal", (a, fy0, 0.0), 0.0, L=b - a)
    for xw in (fx0, fx1):
        for a, b in runs(fy0, fy1, gates_w):
            place(AP.fence, g, "metal", (xw, a, 0.0), 90.0, L=b - a)
    # gate arches
    vb = W.v(g)
    for (g0, g1) in gates_n:
        vb.cyl((g0, fy1, 3.0), (g1, fy1, 3.0), 0.04, "metal_galv", segs=8)
    for (g0, g1) in gates_s:
        vb.cyl((g0, fy0, 3.0), (g1, fy0, 3.0), 0.04, "metal_galv", segs=8)
    for xw in (fx0, fx1):
        vb.cyl((xw, -16.2, 3.0), (xw, -13.8, 3.0), 0.04, "metal_galv", segs=8)
    # lines
    lw = 0.09

    def line(a, b, z=0.012):
        a, b = Vector((a[0], a[1], 0)), Vector((b[0], b[1], 0))
        d = (b - a).normalized()
        n = Vector((-d.y, d.x, 0)) * lw / 2
        vb.poly([tuple(a - n + Vector((0, 0, z))), tuple(b - n + Vector((0, 0, z))), tuple(b + n + Vector((0, 0, z))), tuple(a + n + Vector((0, 0, z)))], "paint_white", subdivide=False)

    px0, px1, py0, py1 = 5.5, 30.5, -22.5, -7.5
    for a, b in (((px0, py0), (px1, py0)), ((px1, py0), (px1, py1)), ((px1, py1), (px0, py1)), ((px0, py1), (px0, py0)), ((18, py0), (18, py1))):
        line(a, b)
    segs = 36
    for i in range(segs):
        a0, a1 = 2 * math.pi * i / segs, 2 * math.pi * (i + 1) / segs
        line((18 + math.cos(a0) * 3, -15 + math.sin(a0) * 3), (18 + math.cos(a1) * 3, -15 + math.sin(a1) * 3))
    for base, sgn in ((px0, 1), (px1, -1)):
        line((base, -19.0), (base + sgn * 4, -19.0))
        line((base, -11.0), (base + sgn * 4, -11.0))
        line((base + sgn * 4, -19.0), (base + sgn * 4, -11.0))
        vb.poly([(base + sgn * 3 + math.cos(2 * math.pi * i / 10) * 0.12, -15 + math.sin(2 * math.pi * i / 10) * 0.12, 0.012) for i in range(10)], "paint_white", subdivide=False)
    vb.poly([(18 + math.cos(2 * math.pi * i / 10) * 0.15, -15 + math.sin(2 * math.pi * i / 10) * 0.15, 0.012) for i in range(10)], "paint_white", subdivide=False)
    place(AP.goal, g, "metal", (px0, -15.0, 0.0), 0.0)
    place(AP.goal, g, "metal", (px1, -15.0, 0.0), 180.0)
    place(AP.dugout, g, "metal", (12.5, -23.2, 0.0), 180.0, L=4.4)
    place(AP.dugout, g, "metal", (23.5, -23.2, 0.0), 180.0, L=4.4)
    for (x, y) in ((px0, py0), (px0, py1), (px1, py0), (px1, py1)):
        place(AP.corner_flag, g, "nocol", (x, y, 0.0), 0.0)
    sign("pitch", (18.0, fy1 + 0.08, 2.2), 180.0)
    W.v(g).box((16.6, fy1 + 0.05, 1.85), (19.4, fy1 + 0.09, 2.55), "board_green")


def central_path_and_edges():
    g = "yard"
    place(AP.planter_box, g, "wood", (0.0, -11.5, 0.0), 0.0, W=1.2, D=3.2, H=0.55, seed=51, flowers="flower_yellow")
    place(AP.planter_box, g, "wood", (0.0, -19.0, 0.0), 0.0, W=1.2, D=3.2, H=0.55, seed=52, flowers="flower_pink")
    place(AP.lamp_post, g, "metal", (-3.3, -9.4, 0.0), 0.0)
    place(AP.lamp_post, g, "metal", (3.3, -21.0, 0.0), 0.0)
    place(AP.drinking_fountain, g, "concrete", (3.4, -14.6, 0.0), -90.0)
    place(AP.bench, g, "wood", (-3.38, -15.6, 0.0), 90.0)
    place(AP.bike_rack, g, "metal", (-3.1, -21.0, 0.0), 90.0)
    # south walkway
    for x in (-25.0, -9.0, 9.0, 25.0):
        place(AP.bench, g, "wood", (x, Y0 + 0.36, 0.0), 180.0)
        place(AP.trash_bin, g, "metal", (x + 1.3, Y0 + 0.4, 0.0), 0.0)
    for x in (-17.0, 0.0, 17.0):
        place(AP.lamp_post, g, "metal", (x, Y0 + 0.35, 0.0), 0.0)
    place(AP.trash_bin, g, "metal", (-33.2, -11.0, 0.0), 0.0)
    place(AP.trash_bin, g, "metal", (33.2, -19.0, 0.0), 0.0, body="plastic_blue")


# ------------------------------------------------------------------------------ perimeter + bounds

def perimeter():
    g = "perimeter"
    h = 2.4
    wm = {"side": "brick_tan", "top": "stone_light"}
    segs = [("y", Y0 - 0.3, NB_Y0, X0 - 0.3), ("y", Y0 - 0.3, NB_Y0, X1), ("x", X0 - 0.3, X1 + 0.3, Y0 - 0.3)]
    for axis, a0, a1, b in segs:
        wall(g, axis, a0, a1, b, 0.3, 0.0, h, wm, frame=None)
        # pilasters + caps
        n = int((a1 - a0) / 4.0)
        for i in range(n + 1):
            a = a0 + (a1 - a0) * i / n
            if axis == "x":
                lo, hi = (a - 0.25, b - 0.1, 0.0), (a + 0.25, b + 0.4, h + 0.25)
            else:
                lo, hi = (b - 0.1, a - 0.25, 0.0), (b + 0.4, a + 0.25, h + 0.25)
            W.v(g).box(lo, hi, {"side": "brick_tan", "top": "stone_light"})
            W.v(g).box((lo[0] - 0.04, lo[1] - 0.04, h + 0.25), (hi[0] + 0.04, hi[1] + 0.04, h + 0.32), "stone_light")
        if axis == "x":
            W.v(g).box((a0, b - 0.03, h), (a1, b + 0.33, h + 0.06), "stone_light")
            place(AP.fence, g, "nocol", (a0, b + 0.15, h + 0.06), 0.0, L=a1 - a0, H=1.0, kick=0.0, posts=4.0)
        else:
            W.v(g).box((b - 0.03, a0, h), (b + 0.33, a1, h + 0.06), "stone_light")
            place(AP.fence, g, "nocol", (b + 0.15, a0, h + 0.06), 90.0, L=a1 - a0, H=1.0, kick=0.0, posts=4.0)
    # invisible bounds (players + ragdolls only; not camera, not navmesh)
    bb = W.c("bounds")
    top = 14.0
    bb.box((X0 - 1.3, Y0 - 1.3, 0.0), (X0, NB_Y1 + 1.0, top), "col")
    bb.box((X1, Y0 - 1.3, 0.0), (X1 + 1.3, NB_Y1 + 1.0, top), "col")
    bb.box((X0, Y0 - 1.3, 0.0), (X1, Y0, top), "col")
    bb.box((X0, NB_Y1, 0.0), (X1, NB_Y1 + 1.0, top), "col")
    bb.box((X0, BAL_Y - 0.3, ROOF + 0.82), (X1, NB_Y1, top), "col")


# ------------------------------------------------------------------------------ backdrop (outside the walls)

def backdrop():
    g = "backdrop"
    vb = W.v(g)
    rng = random.Random(99)
    vb.cell = 0
    # ground
    vb.poly([(-260, -260, -0.03), (260, -260, -0.03), (260, 260, -0.03), (-260, 260, -0.03)], "bd_grass", subdivide=False)
    # sidewalks + streets around the block
    sx0, sx1, sy0, sy1 = X0 - 0.3, X1 + 0.3, Y0 - 0.3, NB_Y1
    for (a, b, mat, z) in ((4.5, 0.0, "paving_slab", 0.0), (12.5, 4.5, "asphalt", -0.01), (16.5, 12.5, "paving_slab", 0.0)):
        for lo, hi in (((sx0 - a, sy0 - a), (sx1 + a, sy0 - b)), ((sx0 - a, sy1 + b), (sx1 + a, sy1 + a)),
                       ((sx0 - a, sy0 - b), (sx0 - b, sy1 + b)), ((sx1 + b, sy0 - b), (sx1 + a, sy1 + b))):
            vb.poly([(lo[0], lo[1], z), (hi[0], lo[1], z), (hi[0], hi[1], z), (lo[0], hi[1], z)], mat, subdivide=False)
    # lane dashes
    for side in range(4):
        L = (sx1 - sx0 + 17) if side < 2 else (sy1 - sy0 + 17)
        n = int(L / 4.0)
        for i in range(n):
            t0 = -L / 2 + i * 4.0
            if side == 0:
                cxm, cym = (sx0 + sx1) / 2 + t0, sy0 - 8.5
                vb.poly([(cxm, cym - 0.06, -0.005), (cxm + 2, cym - 0.06, -0.005), (cxm + 2, cym + 0.06, -0.005), (cxm, cym + 0.06, -0.005)], "paint_white", subdivide=False)
            elif side == 1:
                cxm, cym = (sx0 + sx1) / 2 + t0, sy1 + 8.5
                vb.poly([(cxm, cym - 0.06, -0.005), (cxm + 2, cym - 0.06, -0.005), (cxm + 2, cym + 0.06, -0.005), (cxm, cym + 0.06, -0.005)], "paint_white", subdivide=False)
            elif side == 2:
                cxm, cym = sx0 - 8.5, (sy0 + sy1) / 2 + t0
                vb.poly([(cxm - 0.06, cym, -0.005), (cxm + 0.06, cym, -0.005), (cxm + 0.06, cym + 2, -0.005), (cxm - 0.06, cym + 2, -0.005)], "paint_white", subdivide=False)
            else:
                cxm, cym = sx1 + 8.5, (sy0 + sy1) / 2 + t0
                vb.poly([(cxm - 0.06, cym, -0.005), (cxm + 0.06, cym, -0.005), (cxm + 0.06, cym + 2, -0.005), (cxm - 0.06, cym + 2, -0.05)], "paint_white", subdivide=False)
    # street trees just outside the walls (peek over)
    for i in range(26):
        side = i % 4
        # canopies may overhang the perimeter wall but must never reach into the club house (x/y beyond its walls)
        if side == 0:
            x, y = rng.uniform(sx0, sx1), sy0 - 2.3
        elif side == 1:
            x, y = rng.uniform(sx0, sx1), sy1 + 4.0
        elif side == 2:
            y = rng.uniform(sy0, sy1)
            x = sx0 - (2.3 if y < 5.0 else 4.0)
        else:
            y = rng.uniform(sy0, sy1)
            x = sx1 + (2.3 if y < 5.0 else 4.0)
        place(AP.tree, "backdrop_trees", "nocol", (x, y, 0.0), rng.uniform(0, 360), h=rng.uniform(5.5, 7.5), r=rng.uniform(2.2, 3.0),
              seed=100 + i, leaves=rng.choice(["leaves_a", "leaves_b", "leaves_c"]))
    # houses / blocks
    walls_m = ["bd_wall_a", "bd_wall_b", "bd_wall_c", "bd_wall_d", "bd_wall_e"]

    def face_quad(face, x, y, w, d, u0, u1, z0, z1, off, mat):
        """Quad on a building face: u along the face (left->right seen from outside), off = outward offset."""
        if face == "-y":
            yy = y - d / 2 - off
            pts = [(x + u0, yy, z0), (x + u1, yy, z0), (x + u1, yy, z1), (x + u0, yy, z1)]
        elif face == "+y":
            yy = y + d / 2 + off
            pts = [(x - u0, yy, z0), (x - u1, yy, z0), (x - u1, yy, z1), (x - u0, yy, z1)]
        elif face == "+x":
            xx = x + w / 2 + off
            pts = [(xx, y + u0, z0), (xx, y + u1, z0), (xx, y + u1, z1), (xx, y + u0, z1)]
        else:
            xx = x - w / 2 - off
            pts = [(xx, y - u0, z0), (xx, y - u1, z0), (xx, y - u1, z1), (xx, y - u0, z1)]
        vb.poly(pts, mat, subdivide=False)

    def building(x, y, w, d, hgt, face):
        m = rng.choice(walls_m)
        pitched = hgt < 10.0 and rng.random() < 0.6
        vb.box((x - w / 2, y - d / 2, 0.0), (x + w / 2, y + d / 2, hgt), {"side": m, "top": "roof_membrane"}, skip=("-z",))
        # darker plinth band and a cornice
        vb.box((x - w / 2 - 0.04, y - d / 2 - 0.04, 0.0), (x + w / 2 + 0.04, y + d / 2 + 0.04, 0.7), {"side": "concrete", "top": "concrete"}, skip=("-z",))
        span = w if face in ("-y", "+y") else d
        if pitched:
            # gabled terracotta roof, ridge along the long side
            rz = hgt + min(w, d) * 0.32
            ov = 0.35
            x0, x1, y0, y1 = x - w / 2 - ov, x + w / 2 + ov, y - d / 2 - ov, y + d / 2 + ov
            if w >= d:
                vb.poly([(x0, y0, hgt - 0.1), (x1, y0, hgt - 0.1), (x1, y, rz), (x0, y, rz)], "terracotta", subdivide=False)
                vb.poly([(x1, y1, hgt - 0.1), (x0, y1, hgt - 0.1), (x0, y, rz), (x1, y, rz)], "terracotta", subdivide=False)
                vb.poly([(x - w / 2, y + d / 2, hgt), (x - w / 2, y - d / 2, hgt), (x - w / 2, y, rz - 0.2)], m, subdivide=False)
                vb.poly([(x + w / 2, y - d / 2, hgt), (x + w / 2, y + d / 2, hgt), (x + w / 2, y, rz - 0.2)], m, subdivide=False)
            else:
                vb.poly([(x1, y0, hgt - 0.1), (x1, y1, hgt - 0.1), (x, y1, rz), (x, y0, rz)], "terracotta", subdivide=False)
                vb.poly([(x0, y1, hgt - 0.1), (x0, y0, hgt - 0.1), (x, y0, rz), (x, y1, rz)], "terracotta", subdivide=False)
                vb.poly([(x - w / 2, y - d / 2, hgt), (x + w / 2, y - d / 2, hgt), (x, y - d / 2, rz - 0.2)], m, subdivide=False)
                vb.poly([(x + w / 2, y + d / 2, hgt), (x - w / 2, y + d / 2, hgt), (x, y + d / 2, rz - 0.2)], m, subdivide=False)
        else:
            vb.box((x - w / 2 - 0.12, y - d / 2 - 0.12, hgt), (x + w / 2 + 0.12, y + d / 2 + 0.12, hgt + 0.35), {"side": "trim_white", "top": "roof_membrane"})
            if rng.random() < 0.5:
                vb.box((x - 0.8, y - 0.5, hgt + 0.35), (x + 0.8, y + 0.5, hgt + 1.1), "metal_white")
        floors = max(1, int(hgt / 3.0))
        nw = max(1, int(span / 2.6))
        shop = rng.random() < 0.45
        # windows (with light surrounds) on the face towards the club; maybe a shop front with an awning
        for f in range(floors):
            z = 0.9 + f * 3.0
            if z + 1.5 > hgt:
                break
            if f == 0 and shop:
                face_quad(face, x, y, w, d, -span / 2 + 0.8, span / 2 - 0.8, 0.7, 2.9, 0.02, "bd_window")
                face_quad(face, x, y, w, d, -span / 2 + 0.6, span / 2 - 0.6, 3.0, 3.5, 0.03, rng.choice(["fabric_red", "fabric_teal", "fabric_mustard", "fabric_blue"]))
                continue
            for k in range(nw):
                u = -span / 2 + (k + 0.5) * span / nw
                face_quad(face, x, y, w, d, u - 0.75, u + 0.75, z - 0.12, z + 1.55, 0.015, "trim_white")
                face_quad(face, x, y, w, d, u - 0.6, u + 0.6, z, z + 1.4, 0.025, "bd_window")

    off = 16.5 + 7.0
    for side in range(4):
        L = (sx1 - sx0 + 60) if side < 2 else (sy1 - sy0 + 60)
        t = -L / 2
        while t < L / 2:
            w = rng.uniform(9, 16)
            d = rng.uniform(9, 14)
            hgt = rng.choice([6.5, 9.5, 12.5, 15.5, 9.5])
            if side == 0:
                building((sx0 + sx1) / 2 + t + w / 2, sy0 - off - d / 2, w, d, hgt, "+y")
            elif side == 1:
                building((sx0 + sx1) / 2 + t + w / 2, sy1 + off + d / 2, w, d, hgt, "-y")
            elif side == 2:
                building(sx0 - off - d / 2, (sy0 + sy1) / 2 + t + w / 2, d, w, hgt, "+x")
            else:
                building(sx1 + off + d / 2, (sy0 + sy1) / 2 + t + w / 2, d, w, hgt, "-x")
            t += w + rng.uniform(1.5, 4.0)
    # distant rolling hills: a smooth-shaded ring band with gentle, layered undulation
    n = 120
    rings = [(180.0, 0.0), (198.0, 0.42), (216.0, 0.8), (236.0, 0.97), (256.0, 1.0)]

    def hh(a):
        return 15.0 + 7.0 * math.sin(3 * a + 0.4) + 4.5 * math.sin(7 * a + 1.3) + 2.0 * math.sin(13 * a + 2.1)

    def hp(a, k):
        r, f = rings[k]
        return (math.cos(a) * r, math.sin(a) * r, hh(a) * f - 0.05)

    for i in range(n):
        a0 = 2 * math.pi * i / n
        a1 = 2 * math.pi * (i + 1) / n
        for k in range(len(rings) - 1):
            vb.poly([hp(a1, k), hp(a0, k), hp(a0, k + 1), hp(a1, k + 1)], "bd_hill", subdivide=False, smooth=True)


# ------------------------------------------------------------------------------ gameplay markers

def gameplay_markers():
    spawns = [(-12, 12.6, 0), (12, 12.6, 0), (-21.0, 2.5, 0), (21.0, 2.5, 0), (-6.5, -4.8, 0), (6.5, -4.8, 0),
              (-18, -11.5, 0), (-18, -19.0, 0), (18, -11.0, 0), (18, -19.5, 0), (0, -26.0, 0), (0, 16.6, 0)]
    for (x, y, z) in spawns:
        a = math.degrees(math.atan2(2.5 - y, 0 - x))
        W.marker("S", [], (x, y, z + 0.05), a - 90.0)
    pickups = [(0, -4.8, 0.012), (-27.4, 1.3, 0.2), (31.4, 1.0, 1.26), (-18, -15, 0.006), (18, -15, 0.0), (0, -15, 0.0),
               (-20, -26.2, 0.0), (20, -26.2, 0.0), (-20.4, 16.6, 0.0), (20.4, 16.6, 0.0), (-20.0, 22.6, 0.0), (15.0, 22.4, 0.0),
               (31.0, 21.2, 0.0), (-4.5, 24.2, FL), (-24.0, 16.6, FL), (24.0, 16.6, FL)]
    for (x, y, z) in pickups:
        W.marker("K", [], (x, y, z))
    cams = [
        ("menu", (11.0, -5.6, 3.1), (-8.0, 14.0, 3.0)),
        ("court", (-2.5, -5.2, 5.2), (-21.0, -17.0, 1.0)),
        ("pitch", (2.6, -6.6, 4.6), (21.0, -18.0, 0.6)),
        ("arcade", (-32.6, 16.6, 1.9), (2.0, 16.4, 1.5)),
        ("fountain", (7.6, -3.2, 1.7), (0.0, 2.5, 1.3)),
        ("lounge", (12.6, 19.2, FL + 2.0), (-9.0, 27.0, FL + 0.6)),
        ("balcony", (-31.5, 16.2, FL + 1.9), (12.0, 15.6, FL + 0.8)),
        ("aerial", (44.0, -46.0, 30.0), (0.0, 2.0, 0.0)),
        ("rec", (7.2, 19.0, 2.3), (25.0, 27.0, 0.6)),
    ]
    for n, loc, tgt in cams:
        d = Vector(tgt) - Vector(loc)
        rot = d.to_track_quat("-Z", "Y").to_euler()
        W.marker("C", [n], loc, rot=rot)
    for (kind, x, y, z) in (("basketball", -20.0, -13.0, 0.3), ("basketball", -15.0, -17.5, 0.3), ("basketball", -26.5, -14.0, 0.3),
                            ("football", 18.0, -15.0, 0.3), ("football", 11.5, -10.5, 0.3), ("cone", 14.0, -19.0, 0.0),
                            ("cone", 15.2, -19.0, 0.0), ("cone", 16.4, -19.0, 0.0), ("cone", 22.0, -10.0, 0.0),
                            ("beachball", -27.4, 6.2, 0.6), ("cone", 32.8, 22.6, 0.0)):
        W.marker("X", [kind], (x, y, z))


# ------------------------------------------------------------------------------ main

def build_objects():
    col = bpy.data.collections.new("Arena")
    bpy.context.scene.collection.children.link(col)
    objs = {}
    for key, mb in W.vis.items():
        ob = mb.to_object(col, key)
        if ob:
            objs[key] = ob
    for surf, mb in W.col.items():
        if surf == "nocol":
            continue
        ob = mb.to_object(col, f"col_{surf}-colonly")
        if ob:
            objs["col_" + surf] = ob
    mcol = bpy.data.collections.new("Markers")
    bpy.context.scene.collection.children.link(mcol)
    for name, loc, rot, scale in W.markers:
        e = bpy.data.objects.new(name, None)
        e.location = loc
        e.rotation_euler = rot
        e.scale = scale
        e.empty_display_type = "ARROWS"
        mcol.objects.link(e)
    return objs


def main():
    mk.reset_scene()
    W.v("glass")
    club_house()
    club_interiors()
    arcade_and_balcony()
    roof_dressing()
    ground()
    plaza()
    courtyard()
    basketball_court()
    football_pitch()
    central_path_and_edges()
    perimeter()
    backdrop()
    gameplay_markers()
    objs = build_objects()
    stats = {k: len(o.data.vertices) for k, o in objs.items()}
    print("[arena] vertices per object:", stats, "total", sum(stats.values()))
    if BAKE:
        bake_targets = [o for k, o in objs.items() if not k.startswith("col_") and k not in ("glass", "backdrop", "backdrop_trees")]
        hidden = [o for k, o in objs.items() if k.startswith("col_") or k in ("backdrop", "backdrop_trees")]
        import time
        t0 = time.time()
        mk.bake_vertex_ao(bake_targets, samples=160, distance=1.6, occluders_hidden=hidden + [objs["glass"]])
        print("[arena] AO bake %.1fs" % (time.time() - t0))
        for o in hidden + [objs["glass"]]:
            o.hide_render = False
    OUT_GLB.parent.mkdir(parents=True, exist_ok=True)
    BLEND.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=str(BLEND))
    mk.export_glb(OUT_GLB)
    print("[arena] exported", OUT_GLB, "markers", len(W.markers))


main()
