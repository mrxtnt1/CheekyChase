"""Optimize Poly Haven props for the game.

blender -b --factory-startup --python optimize_props.py -- inspect
blender -b --factory-startup --python optimize_props.py -- build [ids...]

Reads  _downloads/polyhaven_models/<id>/<id>_1k.gltf
Writes game/assets/props/<name>.glb  (decimated, applied transforms, origin at base centre,
       plus a "<name>-convcolonly" box hull for static props) and blender/source/props/<name>.blend
"""
import bpy
import bmesh
import json
import math
import sys
from pathlib import Path
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[2]
SRC = ROOT / "_downloads" / "polyhaven_models"
OUT = ROOT / "game" / "assets" / "props"
BLEND = ROOT / "blender" / "source" / "props"

# name: (source id, object name filter or None, max tris, collision: "box" | "none" | "mesh", extra)
# name: (source id, object names (None = all; trailing * = prefix), max tris, collision "box"|"none", extra)
PROPS = {
    "chainlink_panel": ("modular_chainlink_fence", ["modular_chainlink_fence"], 3000, "none", {}),
    "chainlink_double": ("modular_chainlink_fence", ["modular_chainlink_fence_double"], 3000, "none", {}),
    "chainlink_post": ("modular_chainlink_fence", ["modular_chainlink_fence_post"], 600, "none", {}),
    "chainlink_gate": ("modular_chainlink_fence", ["modular_chainlink_fence_door_gate", "modular_chainlink_fence_door_latch"], 3000, "none", {}),
    "road_barrier": ("concrete_road_barrier", None, 1500, "box", {}),
    "bench_wood": ("painted_wooden_bench", None, 4000, "box", {}),
    "picnic_table": ("wooden_picnic_table", None, 4000, "box", {}),
    "monobloc_chair": ("plastic_monobloc_chair_01", None, 2000, "none", {}),
    "street_lamp_01": ("street_lamp_01", None, 3000, "none", {}),
    "street_lamp_02": ("street_lamp_02", None, 3000, "none", {}),
    "security_light": ("security_light", None, 1500, "none", {}),
    "flood_light": ("flood_lights", ["flood_lights_floor_single_a*"], 3000, "none", {}),
    "wall_lamp": ("industrial_wall_lamp", None, 1500, "none", {}),
    "fluorescent_light": ("mounted_fluorescent_lights", ["mounted_fluorescent_lights_a"], 1500, "none", {}),
    "fire_hydrant": ("fire_hydrant", ["fire_hydrant_aged", "fire_hydrant_cap_01_aged", "fire_hydrant_cap_02_aged", "fire_hydrant_cap_03_aged"], 2500, "box", {}),
    "manhole_cover": ("water_manhole_cover", None, 600, "none", {}),
    "trash_can": ("metal_trash_can", ["metal_trash_can_rust*"], 2500, "none", {}),
    "trashbag": ("trashbag", None, 1500, "none", {}),
    "cardboard_box": ("cardboard_box_01", None, 600, "none", {}),
    "wooden_crate": ("wooden_crate_01", None, 1500, "none", {}),
    "plastic_crate": ("plastic_crate_01", None, 2000, "none", {}),
    "barrel": ("Barrel_01", ["Barrel_01"], 2000, "none", {}),
    "old_tyre": ("old_tyre", None, 2500, "none", {}),
    "can_rusted": ("can_rusted", None, 400, "none", {}),
    "spray_cans": ("spray_paint_bottles", None, 1500, "none", {}),
    "propane_tank": ("propane_tank", None, 1500, "none", {}),
    "hand_truck": ("hand_truck", None, 2500, "none", {}),
    "broom_wood": ("wooden_broom", None, 1200, "none", {}),
    "football": ("dirty_football", None, 1200, "none", {}),
    "boombox": ("boombox", None, 2500, "none", {}),
    "covered_car": ("covered_car", None, 6000, "box", {}),
    "wet_floor_sign": ("WetFloorSign_01", None, 800, "none", {}),
    "aircon_unit": ("exterior_aircon_unit", None, 3000, "box", {}),
    "airduct_single": ("modular_airduct_rectangular_01", ["modular_airduct_rectangular_01_single_01"], 1200, "none", {}),
    "airduct_bend": ("modular_airduct_rectangular_01", ["modular_airduct_rectangular_01_bend_01"], 1200, "none", {}),
    "airduct_vent": ("modular_airduct_rectangular_01", ["modular_airduct_rectangular_01_vent_01"], 400, "none", {}),
    "utility_box": ("utility_box_01", None, 1500, "box", {}),
    "power_box": ("power_box_01", None, 1500, "none", {}),
    "security_camera": ("security_camera_01", None, 1500, "none", {}),
    "fire_alarm": ("fire_alarm", None, 600, "none", {}),
    "fire_extinguisher": ("korean_fire_extinguisher_01", None, 1500, "none", {}),
    "rollershutter": ("rollershutter_door", None, 3000, "none", {}),
    "fe_stairs": ("modular_fire_escape", ["modular_fire_escape_stairs"], 4000, "none", {}),
    "fe_platform": ("modular_fire_escape", ["modular_fire_escape_platform_middle"], 1500, "none", {}),
    "fe_railing": ("modular_fire_escape", ["modular_fire_escape_platform_railing"], 1000, "none", {}),
    "fe_ladder": ("modular_fire_escape", ["modular_fire_escape_ladder_bottom"], 800, "none", {}),
    "garden_hose": ("garden_hose_wall_mounted_01", None, 2500, "none", {}),
    "ladder_wood": ("wooden_ladder", None, 1500, "none", {}),
    "school_chair": ("SchoolChair_01", None, 2000, "none", {}),
    "school_desk": ("SchoolDesk_01", None, 2000, "box", {}),
    "chalkboard": ("standing_chalkboard_01", None, 2000, "box", {}),
    "wall_clock": ("wall_clock", None, 800, "none", {}),
    "steel_shelves": ("steel_frame_shelves_01", None, 3000, "box", {"scale": 0.1}),
    "office_desk": ("metal_office_desk", None, 2500, "box", {}),
    "drawer_cabinet": ("drawer_cabinet", None, 2000, "box", {}),
    "shrub_a": ("shrub_02", ["shrub_02_a"], 2500, "none", {}),
    "shrub_b": ("shrub_02", ["shrub_02_c"], 2500, "none", {}),
    "shrub_c": ("shrub_02", ["shrub_02_d"], 2000, "none", {}),
    "shrub_small_a": ("shrub_03", ["shrub_03_a"], 1500, "none", {}),
    "shrub_small_b": ("shrub_03", ["shrub_03_b"], 1500, "none", {}),
    "shrub_round": ("shrub_04", None, 3000, "none", {}),
    "fern_a": ("fern_02", ["fern_02_b"], 1500, "none", {}),
    "fern_b": ("fern_02", ["fern_02_c"], 1500, "none", {}),
    "nettle_a": ("nettle_plant", ["nettle_plant_medium_a_LOD0"], 2000, "none", {}),
    "nettle_b": ("nettle_plant", ["nettle_plant_tall_a_LOD0"], 2500, "none", {}),
    "weeds_a": ("weed_plant_02", ["weed_plant_02_a_LOD0"], 1200, "none", {}),
    "weeds_b": ("weed_plant_02", ["weed_plant_02_b_LOD0"], 1200, "none", {}),
    "weeds_c": ("weed_plant_02", ["weed_plant_02_c_LOD0"], 1200, "none", {}),
    "tree_stump": ("tree_stump_01", None, 2500, "box", {}),
    "planter_box": ("planter_box_01", None, 2500, "box", {}),
}

def clear():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def import_model(src_id):
    d = SRC / src_id
    files = sorted(d.glob("*.gltf")) + sorted(d.glob("*.glb"))
    if not files:
        raise FileNotFoundError(src_id)
    bpy.ops.import_scene.gltf(filepath=str(files[0]))
    return [o for o in bpy.context.scene.objects if o.type == "MESH"]


def tri_count(objs):
    n = 0
    for o in objs:
        for p in o.data.polygons:
            n += len(p.vertices) - 2
    return n


def world_bounds(objs):
    lo = Vector((1e9, 1e9, 1e9))
    hi = -lo
    for o in objs:
        for c in o.bound_box:
            w = o.matrix_world @ Vector(c)
            lo = Vector(map(min, lo, w))
            hi = Vector(map(max, hi, w))
    return lo, hi


def inspect():
    report = {}
    for name, (sid, filt, *_r) in PROPS.items():
        clear()
        try:
            objs = import_model(sid)
        except Exception as e:  # noqa
            report[name] = {"error": str(e)}
            continue
        lo, hi = world_bounds(objs)
        report[name] = {"objects": [(o.name, tri_count([o])) for o in objs], "tris": tri_count(objs),
                        "size": [round(v, 2) for v in (hi - lo)], "min": [round(v, 2) for v in lo]}
        print(name, report[name]["tris"], report[name]["size"], len(objs))
    (ROOT / "_work" / "props_inspect.json").write_text(json.dumps(report, indent=1))


def decimate(o, ratio):
    if ratio >= 0.999:
        return
    m = o.modifiers.new("dec", "DECIMATE")
    m.ratio = max(ratio, 0.02)
    m.use_collapse_triangulate = True
    bpy.context.view_layer.objects.active = o
    bpy.ops.object.modifier_apply(modifier=m.name)


def build_one(name):
    sid, filt, max_tris, coll, extra = PROPS[name]
    clear()
    objs = import_model(sid)
    if filt:
        def match(n):
            return any((n.startswith(f[:-1]) if f.endswith("*") else n == f) for f in filt)
        keep = [o for o in objs if match(o.name)]
        if not keep:
            raise RuntimeError(f"no objects match {filt} in {[o.name for o in objs]}")
        for o in objs:
            if o not in keep:
                bpy.data.objects.remove(o)
        objs = keep
    # apply transforms, unparent
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
        bpy.context.view_layer.objects.active = o
    bpy.ops.object.parent_clear(type="CLEAR_KEEP_TRANSFORM")
    if extra.get("scale"):
        for o in objs:
            o.scale = o.scale * extra["scale"]
            o.location = o.location * extra["scale"]
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    # remove empties
    for o in list(bpy.context.scene.objects):
        if o.type != "MESH":
            bpy.data.objects.remove(o)
    tris = tri_count(objs)
    if tris > max_tris:
        ratio = max_tris / tris
        for o in objs:
            decimate(o, ratio)
    # recentre: origin at bottom centre of bounds
    lo, hi = world_bounds(objs)
    offset = Vector(((lo.x + hi.x) / 2, (lo.y + hi.y) / 2, lo.z))
    for o in objs:
        o.location -= offset
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    lo, hi = world_bounds(objs)
    # join everything into one mesh object (fewer draw calls), keep materials
    if len(objs) > 1:
        bpy.ops.object.select_all(action="DESELECT")
        for o in objs:
            o.select_set(True)
        bpy.context.view_layer.objects.active = objs[0]
        bpy.ops.object.join()
        objs = [bpy.context.view_layer.objects.active]
    main = objs[0]
    main.name = name
    main.data.name = name
    for p in main.data.polygons:
        p.use_smooth = p.use_smooth
    if coll == "box":
        bm = bmesh.new()
        bmesh.ops.create_cube(bm, size=1.0)
        me = bpy.data.meshes.new(name + "_col")
        bm.to_mesh(me)
        bm.free()
        c = bpy.data.objects.new(name + "-convcolonly", me)
        bpy.context.scene.collection.objects.link(c)
        size = hi - lo
        c.scale = (max(size.x, 0.05), max(size.y, 0.05), max(size.z, 0.05))
        c.location = ((lo.x + hi.x) / 2, (lo.y + hi.y) / 2, (lo.z + hi.z) / 2)
        bpy.context.view_layer.objects.active = c
        bpy.ops.object.select_all(action="DESELECT")
        c.select_set(True)
        bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    OUT.mkdir(parents=True, exist_ok=True)
    BLEND.mkdir(parents=True, exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=str(OUT / f"{name}.glb"), export_format="GLB", export_yup=True,
                              export_apply=True, export_image_format="JPEG", export_jpeg_quality=88,
                              export_animations=False, export_extras=False)
    bpy.ops.wm.save_as_mainfile(filepath=str(BLEND / f"{name}.blend"))
    size = hi - lo
    print(f"BUILT {name}: {tris} -> {tri_count([main])} tris, size {size.x:.2f} {size.y:.2f} {size.z:.2f}")
    return {"tris": tri_count([main]), "size": [round(size.x, 3), round(size.y, 3), round(size.z, 3)], "source": sid}


def build(ids):
    meta_path = OUT / "props_meta.json"
    meta = json.loads(meta_path.read_text()) if meta_path.exists() else {}
    for name in ids or PROPS.keys():
        try:
            meta[name] = build_one(name)
        except Exception as e:  # noqa
            print("FAILED", name, e)
    meta_path.write_text(json.dumps(meta, indent=1))


if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if argv and argv[0] == "inspect":
        inspect()
    else:
        build(argv[1:] if argv else [])
