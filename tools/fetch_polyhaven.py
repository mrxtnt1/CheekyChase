"""Fetch CC0 assets from Poly Haven (https://polyhaven.com) via its public API.

Usage:
    python -I tools/fetch_polyhaven.py --info       # print polycounts only
    python -I tools/fetch_polyhaven.py              # download everything in MANIFEST

Every downloaded asset is appended to game/assets/third_party/polyhaven/ATTRIBUTION.json
(asset id, type, authors, license) which docs/ASSET_LICENSES.md is generated from.
"""
import json, os, sys, urllib.request, concurrent.futures as cf

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "game", "assets", "third_party", "polyhaven")
UA = {"User-Agent": "CheekyChase-AssetFetch/1.0"}

MODELS_1K = [
    # fences / barriers / street furniture
    "modular_chainlink_fence", "concrete_road_barrier", "painted_wooden_bench", "modular_street_seating",
    "wooden_picnic_table", "plastic_monobloc_chair_01", "street_lamp_01", "street_lamp_02",
    "security_light", "flood_lights", "industrial_wall_lamp", "mounted_fluorescent_lights",
    "fire_hydrant", "water_manhole_cover", 
    # trash & clutter
    "metal_trash_can", "trashbag", "cardboard_box_01", "wooden_crate_01", "plastic_crate_01",
    "Barrel_01", "old_tyre", "can_rusted", "spray_paint_bottles", "propane_tank", "hand_truck",
    "wooden_broom", "plastic_broom", "dirty_football", "boombox", "covered_car", "WetFloorSign_01",
    # building details
    "exterior_aircon_unit", "modular_metal_gutter", "modular_pipes", "modular_industrial_pipes_01",
    "modular_airduct_rectangular_01", "utility_box_01", "power_box_01", "security_camera_01",
    "fire_alarm", "korean_fire_extinguisher_01", "rollershutter_door", "modular_fire_escape",
    "modular_electric_cables", "garden_hose_wall_mounted_01", "wooden_ladder",
    # school interior
    "SchoolChair_01", "SchoolDesk_01", "standing_chalkboard_01", "wall_clock", "steel_frame_shelves_01",
    "metal_office_desk", "drawer_cabinet",
    # vegetation & nature
    "shrub_02", "shrub_03", "shrub_04", "fern_02", "nettle_plant", "weed_plant_02",
    "tree_stump_01", "planter_box_01",
]

TEXTURES = {
    # id: resolution
    "worn_asphalt": "2k", "clean_asphalt": "2k", "concrete_pavement": "2k", "cracked_concrete": "2k",
    "worn_concrete_floor": "2k", "withered_grass": "2k", "leafy_grass": "2k", "park_dirt": "2k",
    "red_brick": "2k", "worn_brick_wall": "2k", "factory_brick": "2k", "worn_plaster_wall": "2k",
    "peeling_painted_wall": "2k", "painted_plaster_wall": "2k", "tarred_gravel": "2k",
    "rusty_corrugated_iron": "2k", "corrugated_iron_02": "2k", "painted_metal_shutter": "1k",
    "old_linoleum_flooring_01": "2k", "worn_tile_floor": "2k", "dirty_tiles": "1k",
    "white_rough_plaster": "1k", "rusty_painted_metal": "1k", "green_metal_rust": "1k", "metal_plate": "1k",
    "wood_peeling_paint_weathered": "1k", "distressed_painted_planks": "1k", "concrete_wall_008": "2k",
    "precast_concrete_wall": "2k", "concrete_block_wall": "2k", "rubber_tiles": "1k", "playground_sand": "1k",
    "brushed_concrete": "1k", "rusty_metal_grid": "1k", "dirty_concrete": "2k",
    # clothing fabrics (tinted per character in-engine)
    "cotton_jersey": "1k", "denim_fabric": "1k", "knitted_fleece": "1k", "polar_fleece": "1k",
    "jersey_melange": "1k", "leather_white": "1k", "fabric_leather_02": "1k", "waffle_pique_cotton": "1k",
    "rubberized_track": "2k",
}
HDRIS = {"qwantani_late_afternoon_puresky": "2k", "kloofendal_48d_partly_cloudy_puresky": "2k"}

TEX_MAPS = {"Diffuse": "diff", "nor_gl": "nor_gl", "arm": "arm"}


def get_json(url):
    with urllib.request.urlopen(urllib.request.Request(url, headers=UA), timeout=60) as r:
        return json.loads(r.read().decode("utf-8"))


def download(url, dest):
    if os.path.exists(dest) and os.path.getsize(dest) > 0:
        return
    os.makedirs(os.path.dirname(dest), exist_ok=True)
    with urllib.request.urlopen(urllib.request.Request(url, headers=UA), timeout=300) as r, open(dest + ".part", "wb") as f:
        while True:
            chunk = r.read(1 << 16)
            if not chunk:
                break
            f.write(chunk)
    os.replace(dest + ".part", dest)


def fetch_model(aid, res="1k"):
    files = get_json(f"https://api.polyhaven.com/files/{aid}")
    g = files["gltf"].get(res) or files["gltf"][sorted(files["gltf"].keys())[0]]
    g = g["gltf"]
    # raw source models stay outside the Godot project; blender/scripts/optimize_props.py
    # decimates them into game/assets/props/*.glb
    d = os.path.join(ROOT, "_downloads", "polyhaven_models", aid)
    download(g["url"], os.path.join(d, os.path.basename(g["url"].split("?")[0])))
    for rel, inc in g.get("include", {}).items():
        download(inc["url"], os.path.join(d, rel))
    return d


def fetch_texture(aid, res):
    files = get_json(f"https://api.polyhaven.com/files/{aid}")
    d = os.path.join(OUT, "textures", aid)
    for key, short in TEX_MAPS.items():
        m = files.get(key, {}).get(res, {})
        f = m.get("jpg") or m.get("png")
        if f:
            download(f["url"], os.path.join(d, f"{aid}_{short}_{res}.{ 'jpg' if 'jpg' in m else 'png'}"))
    return d


def fetch_hdri(aid, res):
    files = get_json(f"https://api.polyhaven.com/files/{aid}")
    f = files["hdri"][res]["exr"]
    d = os.path.join(OUT, "hdri")
    download(f["url"], os.path.join(d, f"{aid}_{res}.exr"))
    return d


def main():
    info_only = "--info" in sys.argv
    attrib_path = os.path.join(OUT, "ATTRIBUTION.json")
    attrib = {}
    if os.path.exists(attrib_path):
        attrib = json.load(open(attrib_path, encoding="utf-8"))

    jobs = [("model", a, "1k") for a in MODELS_1K] + [("texture", a, r) for a, r in TEXTURES.items()] + \
           [("hdri", a, r) for a, r in HDRIS.items()]

    def run(job):
        kind, aid, res = job
        try:
            info = get_json(f"https://api.polyhaven.com/info/{aid}")
        except Exception as e:  # asset id not found
            return f"MISSING {kind} {aid}: {e}"
        rec = {"type": kind, "name": info.get("name"), "authors": list((info.get("authors") or {}).keys()),
               "license": "CC0 1.0", "source": f"https://polyhaven.com/a/{aid}", "resolution": res}
        if kind == "model":
            rec["polycount"] = info.get("polycount")
        if info_only:
            return f"{kind:8} {aid:40} poly={info.get('polycount')} authors={rec['authors']}"
        try:
            if kind == "model":
                fetch_model(aid, res)
            elif kind == "texture":
                fetch_texture(aid, res)
            else:
                fetch_hdri(aid, res)
        except Exception as e:
            return f"FAILED {kind} {aid}: {e}"
        attrib[aid] = rec
        return f"ok {kind} {aid}"

    with cf.ThreadPoolExecutor(8) as ex:
        for line in ex.map(run, jobs):
            print(line, flush=True)
    if not info_only:
        os.makedirs(OUT, exist_ok=True)
        json.dump(attrib, open(attrib_path, "w", encoding="utf-8"), indent=1, sort_keys=True)


if __name__ == "__main__":
    main()
