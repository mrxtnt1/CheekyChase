"""Copy the used Quaternius (CC0) kit models + their textures into the Godot project.

python -E -P tools/copy_kits.py
"""
import json
import shutil
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DL = ROOT / "_downloads"
KITS = {
    "backdrop": (DL / "downtown-city-megakit" / "x" / "Exports" / "glTF (Godot)",
                 ["Building_Large_2", "Building_Medium_2_001", "Building_Small_1", "Prop_ACUnit", "Prop_Bollard"],
                 "Quaternius - Downtown City MegaKit", "https://quaternius.com"),
    "nature": (DL / "stylized-nature-megakit" / "x" / "glTF",
               ["CommonTree_1", "CommonTree_2", "CommonTree_3", "CommonTree_4", "CommonTree_5", "DeadTree_1", "DeadTree_2",
                "DeadTree_3", "Grass_Common_Short", "Grass_Common_Tall", "Grass_Wispy_Short", "Clover_1", "Bush_Common",
                "Pebble_Round_1", "Pebble_Round_3", "Rock_Medium_1"],
               "Quaternius - Stylized Nature MegaKit", "https://quaternius.com"),
}


def main():
    attrib = []
    for dest, (src, names, credit, url) in KITS.items():
        out = ROOT / "game" / "assets" / dest
        out.mkdir(parents=True, exist_ok=True)
        for n in names:
            g = src / f"{n}.gltf"
            data = json.loads(g.read_text())
            shutil.copyfile(g, out / g.name)
            for b in data.get("buffers", []):
                shutil.copyfile(src / b["uri"], out / b["uri"])
            for im in data.get("images", []):
                if "uri" in im and not (out / im["uri"]).exists():
                    shutil.copyfile(src / im["uri"], out / im["uri"])
            attrib.append({"file": f"assets/{dest}/{n}.gltf", "source": credit, "license": "CC0 1.0", "url": url})
    (ROOT / "game" / "assets" / "KITS_ATTRIBUTION.json").write_text(json.dumps(attrib, indent=1))
    print("copied", len(attrib))


if __name__ == "__main__":
    main()
