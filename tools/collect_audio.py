"""Collect licensed Kenney (CC0) sounds into the game and synthesize original SFX/ambience.

Usage:  python -I tools/collect_audio.py [--cine]   (--cine: only the Golden Finger cinematic sounds)
Output: game/assets/audio/{sfx,ui,voice,jingles,ambience,synth}/...
        game/assets/audio/AUDIO_SOURCES.json
"""
import json
import shutil
import wave
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
KENNEY = ROOT / "_downloads" / "kenney"
OUT = ROOT / "game" / "assets" / "audio"
SR = 44100

COPY = {
    # dest folder: [(pack, relative glob or name, new name)]
    "sfx/footsteps": [("impact-sounds", f"footstep_{s}_{i:03d}", f"step_{s}_{i}") for s in ("concrete", "grass", "wood", "carpet") for i in range(5)],
    "sfx/impacts": [
        *[("impact-sounds", f"impactMetal_medium_{i:03d}", f"metal_{i}") for i in range(5)],
        *[("impact-sounds", f"impactMetal_heavy_{i:03d}", f"metal_heavy_{i}") for i in range(3)],
        *[("impact-sounds", f"impactPunch_medium_{i:03d}", f"punch_{i}") for i in range(5)],
        *[("impact-sounds", f"impactPunch_heavy_{i:03d}", f"punch_heavy_{i}") for i in range(3)],
        *[("impact-sounds", f"impactSoft_medium_{i:03d}", f"soft_{i}") for i in range(5)],
        *[("impact-sounds", f"impactSoft_heavy_{i:03d}", f"soft_heavy_{i}") for i in range(3)],
        *[("impact-sounds", f"impactWood_medium_{i:03d}", f"wood_{i}") for i in range(3)],
        *[("impact-sounds", f"impactPlank_medium_{i:03d}", f"plank_{i}") for i in range(3)],
        *[("impact-sounds", f"impactTin_medium_{i:03d}", f"tin_{i}") for i in range(3)],
        *[("impact-sounds", f"impactGeneric_light_{i:03d}", f"light_{i}") for i in range(5)],
    ],
    "sfx/foley": [
        ("rpg-audio", "cloth1", "cloth_1"), ("rpg-audio", "cloth2", "cloth_2"), ("rpg-audio", "cloth3", "cloth_3"),
        ("rpg-audio", "cloth4", "cloth_4"), ("rpg-audio", "doorOpen_1", "door_open_1"), ("rpg-audio", "doorOpen_2", "door_open_2"),
        ("rpg-audio", "doorClose_1", "door_close_1"), ("rpg-audio", "doorClose_2", "door_close_2"),
        ("rpg-audio", "creak1", "creak_1"), ("rpg-audio", "metalLatch", "latch"),
    ],
    "sfx/pickups": [
        ("digital-audio", "powerUp2", "powerup_1"), ("digital-audio", "powerUp7", "powerup_2"),
        ("digital-audio", "phaseJump1", "spring"), ("digital-audio", "pepSound3", "pep"),
        ("digital-audio", "threeTone2", "multiplier"), ("digital-audio", "zapTwoTone", "zap"),
    ],
    "ui": [
        ("interface-sounds", "click_002", "click"), ("interface-sounds", "select_002", "hover"),
        ("interface-sounds", "confirmation_002", "confirm"), ("interface-sounds", "back_002", "back"),
        ("interface-sounds", "error_004", "error"), ("interface-sounds", "toggle_002", "toggle"),
        ("interface-sounds", "tick_002", "tick"), ("interface-sounds", "open_002", "open"),
        ("interface-sounds", "close_002", "close"), ("interface-sounds", "drop_002", "drop"),
        ("interface-sounds", "maximize_006", "swoosh_in"), ("interface-sounds", "minimize_006", "swoosh_out"),
        ("ui-audio", "rollover2", "rollover"), ("ui-audio", "switch7", "switch"),
    ],
    "voice": [
        ("voiceover-pack/Male", n, n) for n in ("1", "2", "3", "go", "ready", "round", "final_round", "game_over",
                                                  "time_over", "hurry_up", "you_win", "you_lose", "congratulations",
                                                  "its_a_tie", "power_up", "new_highscore")
    ] + [
        ("voiceover-pack-fighter", n, "f_" + n.replace("'", "")) for n in ("combo", "combo_breaker", "winner", "sudden_death", "flawless_victory", "prepare_yourself")
    ],
    "jingles": [
        ("music-jingles", "jingles_SAX03", "victory_sax"), ("music-jingles", "jingles_SAX07", "lose_sax"),
        ("music-jingles", "jingles_PIZZI01", "round_start"), ("music-jingles", "jingles_PIZZI05", "lobby_ready"),
        ("music-jingles", "jingles_STEEL02", "results"), ("music-jingles", "jingles_HIT05", "leader"),
        ("music-jingles", "jingles_SAX10", "golden_boot"),
    ],
}


def find(pack, stem):
    base = KENNEY / pack
    for ext in (".ogg", ".wav", ".mp3"):
        hits = sorted(base.rglob(stem + ext))
        if hits:
            return hits[0]
    raise FileNotFoundError(f"{pack}/{stem}")


def write_wav(path, x, sr=SR):
    path.parent.mkdir(parents=True, exist_ok=True)
    x = np.asarray(x, dtype=np.float64)
    if x.ndim == 2:
        data = x.T.reshape(-1)
        ch = 2
    else:
        data = x
        ch = 1
    peak = np.max(np.abs(data)) or 1.0
    data = np.clip(data / peak * 0.89, -1, 1)
    pcm = (data * 32767).astype("<i2")
    with wave.open(str(path), "wb") as w:
        w.setnchannels(ch)
        w.setsampwidth(2)
        w.setframerate(sr)
        w.writeframes(pcm.tobytes())


rng = np.random.default_rng(20261218)


def t_axis(d):
    return np.arange(int(d * SR)) / SR


def env_adsr(n, a=0.01, d=0.05, s=0.7, r=0.1):
    a, d, r = int(a * SR), int(d * SR), int(r * SR)
    sus = max(n - a - d - r, 0)
    e = np.concatenate([np.linspace(0, 1, a, endpoint=False), np.linspace(1, s, d, endpoint=False),
                        np.full(sus, s), np.linspace(s, 0, r)])
    return np.pad(e, (0, max(0, n - len(e))))[:n]


def osc(freq_curve, kind="sine"):
    ph = 2 * np.pi * np.cumsum(freq_curve) / SR
    if kind == "sine":
        return np.sin(ph)
    if kind == "tri":
        return 2 / np.pi * np.arcsin(np.sin(ph))
    if kind == "saw":
        return 2 * ((ph / (2 * np.pi)) % 1.0) - 1
    if kind == "square":
        return np.sign(np.sin(ph))
    raise ValueError(kind)


def lowpass(x, cutoff):
    # one-pole, cutoff may be array
    c = np.broadcast_to(np.asarray(cutoff, dtype=float), x.shape)
    a = 1 - np.exp(-2 * np.pi * c / SR)
    y = np.zeros_like(x)
    acc = 0.0
    for i in range(len(x)):
        acc += a[i] * (x[i] - acc)
        y[i] = acc
    return y


def bandpass_noise(n, lo, hi):
    spec = np.fft.rfft(rng.standard_normal(n))
    f = np.fft.rfftfreq(n, 1 / SR)
    mask = np.exp(-0.5 * ((np.log(np.maximum(f, 1)) - np.log(np.sqrt(lo * hi))) / (np.log(hi / lo) / 2.5)) ** 2)
    return np.fft.irfft(spec * mask, n)


def slide_whistle(up=True, d=0.55):
    t = t_axis(d)
    u = t / d
    f = 600 + 1300 * (u ** 1.6 if up else (1 - u) ** 1.2)
    f = f * (1 + 0.012 * np.sin(2 * np.pi * 7 * t))
    x = osc(f) + 0.18 * osc(2 * f) + 0.04 * rng.standard_normal(len(t)) * env_adsr(len(t), 0.005, 0.05, 0.2, 0.05)
    return x * env_adsr(len(t), 0.02, 0.05, 0.85, 0.08)


def boing(d=0.6):
    t = t_axis(d)
    f = 140 + 220 * np.exp(-t * 9) + 30 * np.sin(2 * np.pi * 11 * t) * np.exp(-t * 3)
    x = osc(f, "tri") + 0.35 * osc(f * 2.01)
    return x * np.exp(-t * 4.5) * env_adsr(len(t), 0.003, 0.02, 1, 0.05)


def bonk(d=0.35):
    t = t_axis(d)
    f = 520 * np.exp(-t * 6) + 180
    x = osc(f) * np.exp(-t * 14) + 0.6 * osc(f * 2.76) * np.exp(-t * 22)
    click = bandpass_noise(len(t), 1500, 6000) * np.exp(-t * 120)
    return x + 0.5 * click / (np.max(np.abs(click)) + 1e-9)


def honk(d=0.42, f0=330):
    t = t_axis(d)
    f = f0 * (1 + 0.04 * np.exp(-t * 20)) * (1 + 0.006 * np.sin(2 * np.pi * 30 * t))
    x = osc(f, "saw") + 0.6 * osc(f * 1.5, "saw")
    x = lowpass(x, 1800 + 800 * np.exp(-t * 8))
    return np.tanh(2.5 * x) * env_adsr(len(t), 0.01, 0.05, 0.9, 0.08)


def whoosh(d=0.35, lo=300, hi=3000):
    n = int(d * SR)
    t = t_axis(d)
    e = np.sin(np.pi * np.clip(t / d, 0, 1)) ** 2
    x = bandpass_noise(n, lo, hi)
    return x * e


def pop(d=0.18):
    t = t_axis(d)
    f = 400 + 1400 * (t / d)
    return osc(f) * np.exp(-t * 28)


def wah_wah():
    notes = [(311, 0.32), (293, 0.32), (277, 0.32), (262, 0.9)]
    out = []
    for i, (f0, d) in enumerate(notes):
        t = t_axis(d)
        vib = 1 + (0.02 * np.sin(2 * np.pi * 6 * t) * np.clip((t - 0.3) * 4, 0, 1) if i == 3 else 0)
        f = f0 * vib * (1 - 0.06 * (t / d) * (i == 3))
        x = osc(f, "saw")
        cutoff = 500 + 1500 * (0.5 - 0.5 * np.cos(2 * np.pi * np.clip(t / d, 0, 1)))
        out.append(lowpass(x, cutoff) * env_adsr(len(t), 0.02, 0.05, 0.9, 0.06))
    return np.concatenate(out)


def yoink(d=0.3):
    t = t_axis(d)
    f = 250 * np.exp(np.log(6) * (t / d) ** 0.5)
    return osc(f, "tri") * env_adsr(len(t), 0.005, 0.03, 0.8, 0.08)


def zip_slide(d=0.6):
    n = int(d * SR)
    t = t_axis(d)
    x = bandpass_noise(n, 900, 5000) * (0.6 + 0.4 * np.sin(2 * np.pi * 37 * t))
    return x * env_adsr(n, 0.02, 0.05, 0.7, 0.25)


def ding_combo(f0=880):
    t = t_axis(0.6)
    x = osc(np.full_like(t, f0)) + 0.4 * osc(np.full_like(t, f0 * 2.4)) + 0.2 * osc(np.full_like(t, f0 * 3.9))
    return x * np.exp(-t * 6)


def ambience_wind(d=24.0):
    n = int(d * SR)
    t = t_axis(d)
    base = bandpass_noise(n, 80, 900)
    gust = 0.55 + 0.45 * np.sin(2 * np.pi * t / d * 3 + 0.4 * np.sin(2 * np.pi * t / d * 7))
    hi = bandpass_noise(n, 1200, 4500) * 0.12 * (gust ** 3)
    traffic = bandpass_noise(n, 40, 220) * 0.35
    x = base * gust + hi + traffic
    # seamless loop: crossfade the end into the start
    fade = int(1.5 * SR)
    w = np.linspace(0, 1, fade)
    x[:fade] = x[:fade] * w + x[-fade:] * (1 - w)
    x = x[:-fade]
    st = np.stack([x, np.roll(x, int(0.013 * SR))])
    return st


def birds(d=24.0):
    n = int(d * SR)
    x = np.zeros(n)
    t0 = 0.6
    while t0 < d - 1.5:
        chirps = rng.integers(2, 6)
        for c in range(chirps):
            cd = rng.uniform(0.05, 0.12)
            t = t_axis(cd)
            f0 = rng.uniform(2800, 4600)
            f = f0 * (1 + rng.uniform(-0.25, 0.35) * (t / cd)) * (1 + 0.05 * np.sin(2 * np.pi * rng.uniform(30, 70) * t))
            s = osc(f) * np.sin(np.pi * t / cd) ** 2 * rng.uniform(0.3, 1.0)
            i = int((t0 + c * rng.uniform(0.09, 0.16)) * SR)
            x[i:i + len(s)] += s[: max(0, min(len(s), n - i))]
        t0 += rng.uniform(1.5, 4.5)
    pan = rng.uniform(0.3, 0.7)
    return np.stack([x * (1 - pan), x * pan]) * 0.6


# ---- Golden Finger cinematic sounds (added for the two finisher scenes)
def slurp(d=0.62):
    """Cartoon 'shlurp': a wet, bubbly noise band sweeping up, with a little pitched gurgle."""
    t = t_axis(d)
    u = t / d
    n = len(t)
    centre = 500 + 2600 * u ** 1.4
    wet = np.zeros(n)
    for c0 in (0.0, 0.33, 0.66):
        seg = (u >= c0) & (u < c0 + 0.34)
        wet += bandpass_noise(n, 300, 4200) * seg
    wet = lowpass(wet, centre)
    gurgle = osc(220 + 500 * u + 60 * np.sin(2 * np.pi * 23 * t), "tri") * 0.35
    bubbles = np.sin(2 * np.pi * 31 * t) ** 8
    x = (wet * 2.2 + gurgle) * (0.55 + 0.45 * bubbles)
    return x * env_adsr(n, 0.03, 0.1, 0.8, 0.12)


def yelp(d=0.75):
    """Kazoo-ish rising 'YEE-OOOW!' squeal for the launched victim."""
    t = t_axis(d)
    u = t / d
    f = 380 + 900 * np.sin(np.pi * np.clip(u * 1.25, 0, 1)) ** 0.7 + 25 * np.sin(2 * np.pi * 9 * t)
    buzz = osc(f, "saw") * 0.5 + osc(f * 2, "square") * 0.15 + osc(f * 0.5, "tri") * 0.3
    x = lowpass(buzz, 1800 + 2400 * np.sin(np.pi * u))
    return x * env_adsr(len(t), 0.02, 0.08, 0.85, 0.2)


def rocket(d=1.1):
    """Firework fizz with a rising whistle: the finger-gun launch."""
    t = t_axis(d)
    u = t / d
    n = len(t)
    fizz = bandpass_noise(n, 1500, 9000) * (0.6 + 0.4 * rng.standard_normal(n).clip(-1, 1) ** 2)
    whistle = osc(700 + 2200 * u ** 0.8) * 0.35
    rumble = lowpass(rng.standard_normal(n), 120) * 3.0 * np.exp(-t * 4)
    return (fizz * 0.8 + whistle + rumble) * env_adsr(n, 0.005, 0.1, 0.8, 0.35)


CINE_SYNTH = {"slurp": slurp, "yelp": yelp, "rocket": rocket}


def main():
    sources = []
    for dest, items in COPY.items():
        for pack, stem, new in items:
            src = find(pack, stem)
            dst = OUT / dest / (new + src.suffix)
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(src, dst)
            sources.append({"file": str(dst.relative_to(ROOT / "game")).replace("\\", "/"), "source": f"Kenney - {pack.split('/')[0]}",
                            "original": src.name, "license": "CC0 1.0", "url": f"https://kenney.nl/assets/{pack.split('/')[0]}"})
    synth = {
        "slide_whistle_up": slide_whistle(True), "slide_whistle_down": slide_whistle(False, 0.7),
        "boing": boing(), "bonk": bonk(), "honk": honk(), "honk_low": honk(0.5, 220),
        "whoosh": whoosh(), "whoosh_big": whoosh(0.5, 150, 2000), "pop": pop(), "wah_wah": wah_wah(),
        "yoink": yoink(), "slide_scrape": zip_slide(), "ding_1": ding_combo(880), "ding_2": ding_combo(1046),
        "ding_3": ding_combo(1318),
    }
    synth.update({k: fn() for k, fn in CINE_SYNTH.items()})
    for name, x in synth.items():
        p = OUT / "synth" / f"{name}.wav"
        write_wav(p, x)
        sources.append({"file": str(p.relative_to(ROOT / "game")).replace("\\", "/"), "source": "Original (procedurally synthesized for Cheeky Chase, tools/collect_audio.py)", "license": "CC0 1.0 (project original)"})
    # the wind/traffic noise bed (ambience_wind) was removed from the game: it read as sea surf.
    # 22.5 s = the loop length it used to set, so the birds loop stays the same length.
    b = birds(22.5)
    write_wav(OUT / "ambience" / "birds_loop.wav", b)
    for f in ("birds_loop",):
        sources.append({"file": f"assets/audio/ambience/{f}.wav", "source": "Original (procedurally synthesized, tools/collect_audio.py)", "license": "CC0 1.0 (project original)"})
    (OUT / "AUDIO_SOURCES.json").write_text(json.dumps(sources, indent=1))
    print("copied/synth", len(sources))


def cine_only():
    """Write just the cinematic sounds (no Kenney downloads needed) and list them in AUDIO_SOURCES.json."""
    src_path = OUT / "AUDIO_SOURCES.json"
    sources = json.loads(src_path.read_text())
    have = {e["file"] for e in sources}
    for name, fn in CINE_SYNTH.items():
        p = OUT / "synth" / f"{name}.wav"
        write_wav(p, fn())
        rel = str(p.relative_to(ROOT / "game")).replace("\\", "/")
        if rel not in have:
            sources.append({"file": rel, "source": "Original (procedurally synthesized for Cheeky Chase, tools/collect_audio.py)", "license": "CC0 1.0 (project original)"})
    if len(sources) > len(have):   # leave the file untouched when the entries are already listed
        src_path.write_text(json.dumps(sources, indent=2))
    print("cinematic sounds", list(CINE_SYNTH), "sources", len(sources))


if __name__ == "__main__":
    import sys
    cine_only() if "--cine" in sys.argv else main()
