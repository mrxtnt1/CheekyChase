"""Fetch the remaining third-party assets (all CC0, OFL or CC-BY) and record their licences.

- Kenney audio packs (CC0)            -> _downloads/kenney/<pack>/  (selected files copied into game/assets/audio)
- ambientCG decals (CC0)              -> game/assets/third_party/ambientcg/<id>/
- Google Fonts (SIL OFL 1.1)          -> game/assets/fonts/
- Kevin MacLeod / incompetech (CC BY 4.0) -> game/assets/audio/music/

python -I tools/fetch_misc.py
"""
import io, json, os, sys, urllib.request, urllib.parse, zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GAME = os.path.join(ROOT, "game")
DL = os.path.join(ROOT, "_downloads")
UA = {"User-Agent": "Mozilla/5.0 (CheekyChase asset fetch)"}
ATTR = os.path.join(GAME, "assets", "third_party", "ATTRIBUTION_MISC.json")

KENNEY = ["impact-sounds", "interface-sounds", "ui-audio", "voiceover-pack", "music-jingles", "rpg-audio",
          "voiceover-pack-fighter", "digital-audio"]
AMBIENTCG = ["Leaking001", "Leaking003", "Leaking004", "Leaking006", "Leaking008", "Leaking010A", "Leaking011B",
             "AsphaltDamage001", "ChewingGum001", "TireTracks001", "ManholeCover008"]
FONTS = {
    "Barlow-Regular.ttf": "ofl/barlow/Barlow-Regular.ttf",
    "Barlow-SemiBold.ttf": "ofl/barlow/Barlow-SemiBold.ttf",
    "Barlow-Bold.ttf": "ofl/barlow/Barlow-Bold.ttf",
    "BarlowCondensed-Bold.ttf": "ofl/barlowcondensed/BarlowCondensed-Bold.ttf",
    "BarlowCondensed-ExtraBold.ttf": "ofl/barlowcondensed/BarlowCondensed-ExtraBold.ttf",
    "BarlowCondensed-Black.ttf": "ofl/barlowcondensed/BarlowCondensed-Black.ttf",
    "RubikSprayPaint-Regular.ttf": "ofl/rubikspraypaint/RubikSprayPaint-Regular.ttf",
    "PermanentMarker-Regular.ttf": "apache/permanentmarker/PermanentMarker-Regular.ttf",
    "Bungee-Regular.ttf": "ofl/bungee/Bungee-Regular.ttf",
}
MUSIC = {
    # incompetech.com, Kevin MacLeod, CC BY 4.0
    "sneaky_snitch.mp3": "Sneaky Snitch",
    "monkeys_spinning_monkeys.mp3": "Monkeys Spinning Monkeys",
    "fluffing_a_duck.mp3": "Fluffing a Duck",
    "local_forecast_elevator.mp3": "Local Forecast - Elevator",
}


def get(url, data=None):
    req = urllib.request.Request(url, headers=UA, data=data)
    with urllib.request.urlopen(req, timeout=300) as r:
        return r.read()


def safe_extract(zbytes, dest):
    with zipfile.ZipFile(io.BytesIO(zbytes)) as z:
        for m in z.infolist():
            name = m.filename.replace("\\", "/")
            if name.startswith("/") or ".." in name.split("/"):
                continue
            target = os.path.join(dest, *name.split("/"))
            if m.is_dir():
                os.makedirs(target, exist_ok=True)
                continue
            os.makedirs(os.path.dirname(target), exist_ok=True)
            with open(target, "wb") as f:
                f.write(z.read(m))


def main():
    attrib = json.load(open(ATTR, encoding="utf-8")) if os.path.exists(ATTR) else {}
    for pack in KENNEY:
        dest = os.path.join(DL, "kenney", pack)
        if os.path.isdir(dest) and os.listdir(dest):
            print("have", pack)
        else:
            try:
                hexid = ("assets/" + pack).encode().hex()
                meta = json.loads(get("https://kenney.nl/download-link/" + hexid))
                safe_extract(get(meta["url"]), dest)
                print("ok kenney", pack)
            except Exception as e:
                print("FAILED kenney", pack, e)
                continue
        attrib["kenney/" + pack] = {"author": "Kenney (kenney.nl)", "license": "CC0 1.0",
                                    "source": f"https://kenney.nl/assets/{pack}"}
    for aid in AMBIENTCG:
        dest = os.path.join(GAME, "assets", "third_party", "ambientcg", aid)
        if not (os.path.isdir(dest) and os.listdir(dest)):
            try:
                safe_extract(get(f"https://ambientcg.com/get?file={aid}_1K-PNG.zip"), dest)
                print("ok ambientcg", aid)
            except Exception as e:
                print("FAILED ambientcg", aid, e)
                continue
        attrib["ambientcg/" + aid] = {"author": "ambientCG (Lennart Demes)", "license": "CC0 1.0",
                                      "source": f"https://ambientcg.com/view?id={aid}"}
    fdir = os.path.join(GAME, "assets", "fonts")
    os.makedirs(fdir, exist_ok=True)
    for fname, path in FONTS.items():
        target = os.path.join(fdir, fname)
        if not os.path.exists(target):
            try:
                data = get("https://github.com/google/fonts/raw/main/" + urllib.parse.quote(path))
                open(target, "wb").write(data)
                print("ok font", fname)
            except Exception as e:
                print("FAILED font", fname, e)
                continue
        lic = "Apache 2.0" if path.startswith("apache/") else "SIL Open Font License 1.1"
        attrib["font/" + fname] = {"license": lic, "source": "https://github.com/google/fonts/tree/main/" + os.path.dirname(path)}
    mdir = os.path.join(GAME, "assets", "audio", "music")
    os.makedirs(mdir, exist_ok=True)
    for fname, title in MUSIC.items():
        target = os.path.join(mdir, fname)
        if not os.path.exists(target):
            try:
                url = "https://incompetech.com/music/royalty-free/mp3-royaltyfree/" + urllib.parse.quote(title) + ".mp3"
                open(target, "wb").write(get(url))
                print("ok music", fname)
            except Exception as e:
                print("FAILED music", fname, e)
                continue
        attrib["music/" + fname] = {"title": title, "author": "Kevin MacLeod (incompetech.com)",
                                    "license": "CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/)",
                                    "attribution": f'"{title}" Kevin MacLeod (incompetech.com) Licensed under Creative Commons: By Attribution 4.0 License'}
    os.makedirs(os.path.dirname(ATTR), exist_ok=True)
    json.dump(attrib, open(ATTR, "w", encoding="utf-8"), indent=1, sort_keys=True)


if __name__ == "__main__":
    main()
