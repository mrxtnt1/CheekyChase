"""Shared procedural mesh toolkit for the Blender build scripts (arena, props, power-ups).

Conventions
- Blender: X east, Y north, Z up (metres). Godot receives X east, Y up, Z south.
- MB accumulates polygons with per-face material, UVs and per-corner colours, then becomes a mesh.
- World "box" UVs in metres unless a uv override is given; Godot materials set texture scale.
- Corner colour channels: R = ambient occlusion (baked, 1 = open), G = grime, B = interior flag, A = 1.
- Large quads are subdivided into ~cell sized patches so the baked vertex AO stays soft and smooth.
- "<name>-colonly" objects become static collision in Godot; collision is built from plain boxes/ramps.
"""
import bpy
import bmesh
import math
from contextlib import contextmanager
from mathutils import Vector, Matrix

# material name -> preview colour (real look lives in game/level/material_library.gd)
PALETTE = {}


def get_mat(name):
    m = bpy.data.materials.get(name)
    if m is None:
        m = bpy.data.materials.new(name)
        c = PALETTE.get(name, (0.6, 0.6, 0.6))
        m.diffuse_color = (*c, 1)
    return m


def _rot_z(deg):
    return Matrix.Rotation(math.radians(deg), 4, "Z")


class MB:
    """Mesh builder with a transform stack (for props placed with location + rotation)."""

    def __init__(self, name, interior=False, cell=1.0):
        self.name = name
        self.verts = []
        self.faces = []
        self.fmat = []
        self.uvs = []
        self.cols = []
        self.mats = []
        self.interior = interior
        self.cell = cell
        self.stack = [Matrix.Identity(4)]
        self.smooth = []          # per face smooth flag

    # ---------------------------------------------------------------- transforms
    @property
    def M(self):
        return self.stack[-1]

    @contextmanager
    def at(self, loc=(0, 0, 0), rot_z=0.0, scale=1.0):
        m = self.M @ Matrix.Translation(Vector(loc)) @ _rot_z(rot_z) @ Matrix.Scale(scale, 4)
        self.stack.append(m)
        try:
            yield self
        finally:
            self.stack.pop()

    def tp(self, p):
        return (self.M @ Vector((p[0], p[1], p[2], 1.0))).xyz

    def tn(self, n):
        return (self.M.to_3x3() @ Vector(n)).normalized()

    def mat_index(self, m):
        if m not in self.mats:
            self.mats.append(m)
        return self.mats.index(m)

    # ---------------------------------------------------------------- polygons
    def _uv_for(self, p, n):
        ax = max(range(3), key=lambda i: abs(n[i]))
        if ax == 0:
            return ((p.y if n.x > 0 else -p.y), p.z)
        if ax == 1:
            return ((-p.x if n.y > 0 else p.x), p.z)
        return (p.x, (p.y if n.z > 0 else -p.y))

    def _emit(self, pts, mat, n, uvs, grime_base, grime_amt, smooth=False):
        base = len(self.verts)
        self.verts.extend(pts)
        self.faces.append(list(range(base, base + len(pts))))
        self.fmat.append(self.mat_index(mat))
        self.smooth.append(smooth)
        for i, p in enumerate(pts):
            self.uvs.append(uvs[i] if uvs else self._uv_for(p, n))
            g = 0.0
            if grime_base is not None and abs(n.z) < 0.7:
                h = p.z - grime_base
                g = max(0.0, 1.0 - h / 1.1) ** 1.8 * grime_amt
            self.cols.append((1.0, g, 1.0 if self.interior else 0.0, 1.0))

    def poly(self, pts, mat, normal=None, grime_base=None, grime_amt=0.8, uv=None, local=True, subdivide=True, smooth=False):
        """Polygon in local (transformed) coordinates. Quads larger than the cell size are gridded."""
        P = [self.tp(p) if local else Vector(p) for p in pts]
        if normal is None:
            n = (P[1] - P[0]).cross(P[2] - P[0])
            if n.length < 1e-9 and len(P) > 3:
                n = (P[2] - P[0]).cross(P[3] - P[0])
            n = n.normalized() if n.length > 1e-9 else Vector((0, 0, 1))
        else:
            n = self.tn(normal) if local else Vector(normal).normalized()
        if len(P) == 4 and subdivide and self.cell > 0:
            a = (P[1] - P[0]).length
            b = (P[3] - P[0]).length
            nu = max(1, int(math.ceil(a / self.cell - 0.05)))
            nv = max(1, int(math.ceil(b / self.cell - 0.05)))
            if nu > 1 or nv > 1:
                def lerp4(q, u, v):
                    return (q[0] * (1 - u) * (1 - v) + q[1] * u * (1 - v) + q[2] * u * v + q[3] * (1 - u) * v)

                def uvl(u, v):
                    if uv is None:
                        return None
                    U = [Vector(x) for x in uv]
                    w = lerp4(U, u, v)
                    return (w.x, w.y)
                for i in range(nu):
                    for j in range(nv):
                        u0, u1, v0, v1 = i / nu, (i + 1) / nu, j / nv, (j + 1) / nv
                        q = [lerp4(P, u0, v0), lerp4(P, u1, v0), lerp4(P, u1, v1), lerp4(P, u0, v1)]
                        quv = None if uv is None else [uvl(u0, v0), uvl(u1, v0), uvl(u1, v1), uvl(u0, v1)]
                        self._emit(q, mat, n, quv, grime_base, grime_amt, smooth)
                return
        self._emit(P, mat, n, uv, grime_base, grime_amt, smooth)

    def box(self, lo, hi, mats="concrete", grime_base=None, grime_amt=0.8, skip=(), bands=None):
        """Axis-aligned box in local coordinates. mats: str or dict (+x -x +y -y +z -z / side / top).
        bands: {face or 'side': [(z_top, mat), ...]} splits vertical faces into horizontal material bands."""
        lo, hi = Vector(lo), Vector(hi)
        if hi.x - lo.x < 1e-4 or hi.y - lo.y < 1e-4 or hi.z - lo.z < 1e-4:
            return

        def m(face):
            if isinstance(mats, str):
                return mats
            if face == "+z" and "top" in mats:
                return mats["top"]
            if face == "-z" and "bottom" in mats:
                return mats["bottom"]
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
            fb = None
            if bands and f not in ("+z", "-z"):
                fb = bands.get(f) or bands.get("side")
            if not fb:
                self.poly(pts, m(f), normals[f], grime_base, grime_amt)
                continue
            levels = [z0] + sorted({zt for zt, _ in fb if z0 + 1e-3 < zt < z1 - 1e-3}) + [z1]
            (ax, ay, _), (bx, by, _) = pts[0], pts[1]
            for i in range(len(levels) - 1):
                za, zb = levels[i], levels[i + 1]
                mat = m(f)
                mid = (za + zb) / 2
                for zt, bm_ in sorted(fb):
                    if mid <= zt:
                        mat = bm_
                        break
                self.poly([(ax, ay, za), (bx, by, za), (bx, by, zb), (ax, ay, zb)], mat, normals[f], grime_base, grime_amt)

    def cyl(self, p0, p1, r, mat, segs=12, caps=True, r1=None, smooth=True, cap_mat=None):
        """Cylinder / frustum between two local points."""
        p0, p1 = Vector(p0), Vector(p1)
        r1 = r if r1 is None else r1
        axis = p1 - p0
        L = axis.length
        axis.normalize()
        t = axis.orthogonal().normalized()
        b = axis.cross(t)
        ring0, ring1 = [], []
        for i in range(segs):
            a = 2 * math.pi * i / segs
            d = t * math.cos(a) + b * math.sin(a)
            ring0.append(p0 + d * r)
            ring1.append(p1 + d * r1)
        circ = 2 * math.pi * max(r, r1)
        for i in range(segs):
            j = (i + 1) % segs
            u0, u1 = circ * i / segs, circ * (i + 1) / segs
            self.poly([ring0[i], ring0[j], ring1[j], ring1[i]], mat, uv=[(u0, 0), (u1, 0), (u1, L), (u0, L)],
                      subdivide=False, smooth=smooth)
        if caps:
            if r > 1e-4:
                self.poly(list(reversed(ring0)), cap_mat or mat, subdivide=False)
            if r1 > 1e-4:
                self.poly(ring1, cap_mat or mat, subdivide=False)

    def disc_ring(self, center, r_in, r_out, z, mat, segs=24, up=True):
        c = Vector((center[0], center[1], center[2] if len(center) > 2 else 0.0))
        for i in range(segs):
            a0 = 2 * math.pi * i / segs
            a1 = 2 * math.pi * (i + 1) / segs
            p = [c + Vector((math.cos(a0) * r_in, math.sin(a0) * r_in, z)), c + Vector((math.cos(a0) * r_out, math.sin(a0) * r_out, z)),
                 c + Vector((math.cos(a1) * r_out, math.sin(a1) * r_out, z)), c + Vector((math.cos(a1) * r_in, math.sin(a1) * r_in, z))]
            if not up:
                p = list(reversed(p))
            self.poly(p, mat, subdivide=False)

    def tube_ring(self, center, r_in, r_out, z0, z1, mat, segs=24, top_mat=None):
        """Thick circular rim (fountain basins, planters)."""
        c = Vector((center[0], center[1], center[2] if len(center) > 2 else 0.0))
        for i in range(segs):
            a0 = 2 * math.pi * i / segs
            a1 = 2 * math.pi * (i + 1) / segs
            for r, sign in ((r_out, 1), (r_in, -1)):
                q = [c + Vector((math.cos(a0) * r, math.sin(a0) * r, z0)), c + Vector((math.cos(a1) * r, math.sin(a1) * r, z0)),
                     c + Vector((math.cos(a1) * r, math.sin(a1) * r, z1)), c + Vector((math.cos(a0) * r, math.sin(a0) * r, z1))]
                if sign < 0:
                    q = [q[1], q[0], q[3], q[2]]
                self.poly(q, mat, subdivide=False, smooth=True)
        self.disc_ring(center, r_in, r_out, z1, top_mat or mat, segs)

    def sphere(self, center, r, mat, segs=12, rings=7, squash=1.0, smooth=True):
        c = Vector((center[0], center[1], center[2] if len(center) > 2 else 0.0))
        pts = []
        for j in range(rings + 1):
            th = math.pi * j / rings
            row = []
            for i in range(segs):
                ph = 2 * math.pi * i / segs
                row.append(c + Vector((math.sin(th) * math.cos(ph) * r, math.sin(th) * math.sin(ph) * r, math.cos(th) * r * squash)))
            pts.append(row)
        for j in range(rings):
            for i in range(segs):
                k = (i + 1) % segs
                q = [pts[j + 1][i], pts[j + 1][k], pts[j][k], pts[j][i]]
                if j == 0:
                    self.poly([pts[1][i], pts[1][k], pts[0][i]], mat, subdivide=False, smooth=smooth)
                elif j == rings - 1:
                    self.poly([pts[j + 1][i], pts[j][k], pts[j][i]], mat, subdivide=False, smooth=smooth)
                else:
                    self.poly(q, mat, subdivide=False, smooth=smooth)

    def prism(self, outline, z0, z1, mat, top_mat=None, side_mat=None, bottom=True):
        """Extrude a convex-or-not 2D outline (CCW, local XY) between z0 and z1."""
        n = len(outline)
        top = [(x, y, z1) for x, y in outline]
        bot = [(x, y, z0) for x, y in reversed(outline)]
        self.poly(top, top_mat or mat, normal=(0, 0, 1), subdivide=False)
        if bottom:
            self.poly(bot, mat, normal=(0, 0, -1), subdivide=False)
        for i in range(n):
            j = (i + 1) % n
            (ax, ay), (bx, by) = outline[i], outline[j]
            self.poly([(ax, ay, z0), (bx, by, z0), (bx, by, z1), (ax, ay, z1)], side_mat or mat)

    def ramp(self, x0, x1, y0, y1, z_lo, z_hi, along="x", rising=+1, thick=0.25, mat="invisible"):
        if along == "x":
            za, zb = (z_lo, z_hi) if rising > 0 else (z_hi, z_lo)
            top = [(x0, y0, za), (x1, y0, zb), (x1, y1, zb), (x0, y1, za)]
        else:
            za, zb = (z_lo, z_hi) if rising > 0 else (z_hi, z_lo)
            top = [(x0, y0, za), (x1, y0, za), (x1, y1, zb), (x0, y1, zb)]
        bot = [(p[0], p[1], p[2] - thick) for p in top]
        self.poly(top, mat, subdivide=False)
        self.poly(list(reversed(bot)), mat, subdivide=False)
        for i in range(4):
            j = (i + 1) % 4
            self.poly([bot[i], bot[j], top[j], top[i]], mat, subdivide=False)

    # ---------------------------------------------------------------- output
    def to_object(self, collection, name=None):
        if not self.faces:
            return None
        me = bpy.data.meshes.new(name or self.name)
        me.from_pydata([tuple(v) for v in self.verts], [], self.faces)
        for mname in self.mats:
            me.materials.append(get_mat(mname))
        for i, p in enumerate(me.polygons):
            p.material_index = self.fmat[i]
            p.use_smooth = self.smooth[i]
        uvl = me.uv_layers.new(name="UVMap")
        for i, l in enumerate(me.loops):
            uvl.data[l.index].uv = self.uvs[i]
        ca = me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
        for i in range(len(me.loops)):
            ca.data[i].color = self.cols[i]
        bm = bmesh.new()
        bm.from_mesh(me)
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-4)
        bm.to_mesh(me)
        bm.free()
        me.validate()
        ob = bpy.data.objects.new(name or self.name, me)
        collection.objects.link(ob)
        return ob


# ------------------------------------------------------------------------------ scene helpers

def reset_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    world = bpy.data.worlds.new("World")
    bpy.context.scene.world = world
    world.color = (1.0, 1.0, 1.0)
    return world


def bake_vertex_ao(objects, samples=48, distance=4.0, occluders_hidden=()):
    """Bake ambient occlusion into the R channel of each object's "Col" corner colours (Cycles)."""
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    try:
        scene.cycles.device = "CPU"
    except Exception:
        pass
    scene.cycles.samples = samples
    scene.world.light_settings.distance = distance
    scene.render.bake.target = "VERTEX_COLORS"
    scene.render.bake.margin = 0
    for o in occluders_hidden:
        o.hide_render = True
    targets = [o for o in objects if o.type == "MESH"]
    for o in targets:
        me = o.data
        if "AO" not in me.color_attributes:
            me.color_attributes.new("AO", "FLOAT_COLOR", "CORNER")
        me.color_attributes.active_color = me.color_attributes["AO"]
    bpy.ops.object.select_all(action="DESELECT")
    for o in targets:
        o.select_set(True)
    if targets:
        bpy.context.view_layer.objects.active = targets[0]
        bpy.ops.object.bake(type="AO")
    for o in targets:
        me = o.data
        ao = me.color_attributes["AO"]
        col = me.color_attributes["Col"]
        for i in range(len(me.loops)):
            a = ao.data[i].color
            c = col.data[i].color
            col.data[i].color = (max(0.0, min(1.0, a[0])), c[1], c[2], 1.0)
        me.color_attributes.remove(ao)
        me.color_attributes.active_color = me.color_attributes["Col"]
        me.color_attributes.render_color_index = me.color_attributes.find("Col")


def export_glb(path, use_selection=False):
    bpy.ops.export_scene.gltf(filepath=str(path), export_format="GLB", export_yup=True, export_apply=True,
                              export_animations=False, export_vertex_color="ACTIVE", export_all_vertex_colors=True,
                              export_materials="EXPORT", use_selection=use_selection)
