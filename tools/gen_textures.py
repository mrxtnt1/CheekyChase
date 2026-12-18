"""Generate original textures: court lines, chain-link, hoop net, graffiti decals, paint lines, macro noise.

python -E -P tools/gen_textures.py
Output: game/assets/textures/generated/*.png
"""
import math
import random
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "game" / "assets" / "textures" / "generated"
FONTS = ROOT / "game" / "assets" / "fonts"
OUT.mkdir(parents=True, exist_ok=True)
rng = np.random.default_rng(42)
random.seed(42)


def fbm(w, h, octaves=5, base=4, seed=0, tile=True):
    r = np.random.default_rng(seed)
    acc = np.zeros((h, w))
    amp, tot = 1.0, 0.0
    for o in range(octaves):
        f = base * 2 ** o
        g = r.random((f + 1, f + 1))
        if tile:
            g[-1, :] = g[0, :]
            g[:, -1] = g[:, 0]
        ys = np.linspace(0, f, h, endpoint=False)
        xs = np.linspace(0, f, w, endpoint=False)
        y0 = ys.astype(int); x0 = xs.astype(int)
        ty = (ys - y0)[:, None]; tx = (xs - x0)[None, :]
        ty = ty * ty * (3 - 2 * ty); tx = tx * tx * (3 - 2 * tx)
        a = g[y0][:, x0]; b = g[y0][:, x0 + 1]; c = g[y0 + 1][:, x0]; d = g[y0 + 1][:, x0 + 1]
        acc += amp * ((a * (1 - tx) + b * tx) * (1 - ty) + (c * (1 - tx) + d * tx) * ty)
        tot += amp
        amp *= 0.5
    return acc / tot


def court_lines():
    W, H = 4096, 2048           # 28 m x 15 m
    L, Wd = 28.0, 15.0
    s = W / L
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    def P(x, y):  # metres from court corner (x along length, y along width) -> px
        return (x * s, y * (H / Wd))
    lw = max(2, int(0.06 * s))
    paint = (236, 232, 222, 255)
    key_fill = (52, 86, 128, 150)
    circle_fill = (128, 52, 48, 140)
    # filled areas first (faded paint)
    for side in (0, 1):
        x0 = 0 if side == 0 else L - 5.8
        d.rectangle([P(x0, 5.05), P(x0 + 5.8, 9.95)], fill=key_fill)
    cx, cy = L / 2, Wd / 2
    r = 1.8
    d.ellipse([P(cx - r, cy - r), P(cx + r, cy + r)], fill=circle_fill)
    # lines
    d.rectangle([P(0, 0), P(L, Wd)], outline=paint, width=lw)
    d.line([P(cx, 0), P(cx, Wd)], fill=paint, width=lw)
    d.ellipse([P(cx - r, cy - r), P(cx + r, cy + r)], outline=paint, width=lw)
    for side in (0, 1):
        x0 = 0 if side == 0 else L - 5.8
        d.rectangle([P(x0, 5.05), P(x0 + 5.8, 9.95)], outline=paint, width=lw)
        ftx = 5.8 if side == 0 else L - 5.8
        d.ellipse([P(ftx - 1.8, cy - 1.8), P(ftx + 1.8, cy + 1.8)], outline=paint, width=lw)
        # three point line: straight parts 0.9 m from sidelines up to 2.99 m, then arc r=6.75 around hoop
        hx = 1.575 if side == 0 else L - 1.575
        sgn = 1 if side == 0 else -1
        bx = 0 if side == 0 else L
        d.line([P(bx, 0.9), P(bx + sgn * 2.99, 0.9)], fill=paint, width=lw)
        d.line([P(bx, Wd - 0.9), P(bx + sgn * 2.99, Wd - 0.9)], fill=paint, width=lw)
        a0 = math.degrees(math.asin((cy - 0.9) / 6.75))
        bbox = [P(hx - 6.75, cy - 6.75), P(hx + 6.75, cy + 6.75)]
        if side == 0:
            d.arc(bbox, -a0, a0, fill=paint, width=lw)
        else:
            d.arc(bbox, 180 - a0, 180 + a0, fill=paint, width=lw)
    # wear: multiply alpha by noise and cracks
    a = np.array(img).astype(np.float32)
    n = fbm(W, H, 6, 6, seed=3)
    n2 = fbm(W, H, 3, 40, seed=5)
    wear = np.clip((n * 0.7 + n2 * 0.5 - 0.32) * 2.2, 0, 1)
    speck = rng.random((H, W)) > 0.15
    a[..., 3] *= wear * speck
    img = Image.fromarray(a.astype(np.uint8))
    img.save(OUT / "court_lines.png")


def chainlink():
    S = 512                      # one tile = 1 m x 1 m, diamonds ~6.25 cm
    n = 16
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    step = S / n
    col = (178, 180, 176, 255)
    w = 4
    for i in range(-n, 2 * n):
        x = i * step
        d.line([(x, 0), (x + S, S)], fill=col, width=w)
        d.line([(x, S), (x + S, 0)], fill=col, width=w)
    a = np.array(img).astype(np.float32)
    # slight rust variation
    nz = fbm(S, S, 4, 4, seed=8)[..., None]
    rust = np.array([140, 92, 60], np.float32)
    a[..., :3] = a[..., :3] * (1 - nz * 0.45) + rust * nz * 0.45
    Image.fromarray(a.astype(np.uint8)).save(OUT / "chainlink.png")


def net():
    S = 256
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    n = 6
    step = S / n
    for i in range(-n, 2 * n):
        x = i * step
        d.line([(x, 0), (x + S, S)], fill=(240, 238, 230, 255), width=5)
        d.line([(x, S), (x + S, 0)], fill=(240, 238, 230, 255), width=5)
    img.save(OUT / "net.png")


def paint_line():
    W, H = 64, 1024
    a = np.zeros((H, W, 4), np.float32)
    a[..., :3] = 238
    a[:, 6:58, 3] = 255
    n = fbm(W, H, 5, 8, seed=11)
    a[..., 3] *= np.clip((n - 0.25) * 2.5, 0, 1)
    Image.fromarray(a.astype(np.uint8)).save(OUT / "paint_line.png")


def macro_noise():
    S = 512
    n = fbm(S, S, 6, 3, seed=21)
    m = fbm(S, S, 4, 12, seed=22)
    rgb = np.stack([n, m, fbm(S, S, 5, 24, seed=23)], -1)
    Image.fromarray((np.clip(rgb, 0, 1) * 255).astype(np.uint8)).save(OUT / "macro_noise.png")


# ---------------------------------------------------------------- graffiti
def font(name, size):
    return ImageFont.truetype(str(FONTS / name), size)


def spray(layer_rgba, blur=2.2):
    """Soften edges, add overspray and drips to a drawn RGBA layer."""
    a = np.array(layer_rgba).astype(np.float32)
    alpha = a[..., 3] / 255.0
    soft = np.array(Image.fromarray((alpha * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(blur))).astype(np.float32) / 255
    over = np.array(Image.fromarray((alpha * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(blur * 6))).astype(np.float32) / 255
    speck = rng.random(alpha.shape)
    alpha2 = np.maximum(soft, (over * 0.6) * (speck > 0.55))
    # colour bleed for the overspray
    rgb = a[..., :3]
    rgbb = np.array(Image.fromarray(a.astype(np.uint8)).filter(ImageFilter.GaussianBlur(blur * 4))).astype(np.float32)[..., :3]
    mask = (a[..., 3] < 10)[..., None]
    rgb = np.where(mask, rgbb / np.maximum(over[..., None], 0.05), rgb)
    rgb = np.clip(rgb, 0, 255)
    # drips: pick bottom edge pixels and run down
    h, w = alpha.shape
    drips = np.zeros_like(alpha)
    cols = rng.choice(w, size=max(6, w // 60), replace=False)
    for x in cols:
        ys = np.nonzero(alpha[:, x] > 0.5)[0]
        if len(ys) == 0:
            continue
        y = ys.max()
        L = int(rng.integers(h // 20, h // 5))
        for k in range(L):
            yy = y + k
            if yy >= h:
                break
            wdt = max(1, int(3 * (1 - k / L)))
            drips[yy, max(0, x - wdt):x + wdt] = max(0.0, 0.9 - k / L * 0.5)
            rgb[yy, max(0, x - wdt):x + wdt] = rgb[y, x]
    alpha2 = np.maximum(alpha2, drips)
    # fade / weather
    wear = np.clip(fbm(w, h, 5, 5, seed=int(rng.integers(1000)), tile=False) * 1.6 - 0.15, 0.35, 1.0)
    alpha2 *= wear
    out = np.dstack([rgb, np.clip(alpha2, 0, 1) * 255])
    return Image.fromarray(out.astype(np.uint8))


def text_graffiti(name, text, fname, size, fill, outline, shadow=None, W=1024, H=512, rot=-4, stroke=10):
    layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    f = font(fname, size)
    bb = d.textbbox((0, 0), text, font=f, stroke_width=stroke)
    tw, th = bb[2] - bb[0], bb[3] - bb[1]
    x, y = (W - tw) / 2 - bb[0], (H - th) / 2 - bb[1]
    if shadow:
        d.text((x + 14, y + 14), text, font=f, fill=shadow, stroke_width=stroke, stroke_fill=shadow)
    d.text((x, y), text, font=f, fill=fill, stroke_width=stroke, stroke_fill=outline)
    # highlight streak
    hl = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    hd = ImageDraw.Draw(hl)
    hd.text((x - 3, y - 4), text, font=f, fill=(255, 255, 255, 90))
    mask = Image.new("L", (W, H), 0)
    ImageDraw.Draw(mask).rectangle([0, 0, W, H * 0.45], fill=255)
    layer = Image.alpha_composite(layer, Image.composite(hl, Image.new("RGBA", (W, H)), mask))
    layer = layer.rotate(rot, resample=Image.BICUBIC, expand=False)
    spray(layer).save(OUT / f"{name}.png")


def tag(name, text, fname, size, color, W=1024, H=512, rot=-8):
    layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    f = font(fname, size)
    bb = d.textbbox((0, 0), text, font=f)
    x, y = (W - (bb[2] - bb[0])) / 2 - bb[0], (H - (bb[3] - bb[1])) / 2 - bb[1]
    d.text((x, y), text, font=f, fill=color)
    # underline swoosh
    pts = [(x + i * (bb[2] - bb[0]) / 20, y + (bb[3] - bb[1]) + 25 + math.sin(i / 3) * 10) for i in range(21)]
    d.line(pts, fill=color, width=8)
    layer = layer.rotate(rot, resample=Image.BICUBIC)
    spray(layer, 1.6).save(OUT / f"{name}.png")


def crown(name):
    W, H = 512, 384
    layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    pts = [(60, 300), (90, 90), (180, 210), (256, 60), (332, 210), (422, 90), (452, 300)]
    d.polygon(pts, fill=(235, 190, 40, 255), outline=(30, 20, 20, 255), width=12)
    for (x, y) in ((90, 80), (256, 50), (422, 80)):
        d.ellipse([x - 18, y - 18, x + 18, y + 18], fill=(220, 60, 50, 255), outline=(30, 20, 20, 255), width=6)
    spray(layer).save(OUT / f"{name}.png")


def arrow(name):
    W, H = 768, 512
    layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    d.polygon([(40, 200), (480, 200), (480, 110), (720, 256), (480, 400), (480, 310), (40, 310)], fill=(80, 200, 120, 255),
              outline=(20, 30, 25, 255), width=14)
    f = font("PermanentMarker-Regular.ttf", 64)
    d.text((70, 212), "SHORTCUT", font=f, fill=(20, 30, 25, 255))
    spray(layer.rotate(3, resample=Image.BICUBIC)).save(OUT / f"{name}.png")


def main():
    court_lines()
    chainlink()
    net()
    paint_line()
    macro_noise()
    text_graffiti("graffiti_cheeky", "CHEEKY", "RubikSprayPaint-Regular.ttf", 230, (232, 96, 60, 255), (25, 20, 30, 255), (40, 30, 60, 200))
    text_graffiti("graffiti_bubble", "TAG!", "Bungee-Regular.ttf", 300, (90, 170, 220, 255), (250, 250, 245, 255), (30, 30, 40, 220), stroke=16, rot=5)
    text_graffiti("graffiti_bubble2", "RUN", "Bungee-Regular.ttf", 320, (240, 200, 60, 255), (35, 25, 25, 255), (180, 60, 60, 220), stroke=14, rot=-6)
    text_graffiti("graffiti_chase", "CHASE ME", "RubikSprayPaint-Regular.ttf", 170, (170, 90, 200, 255), (20, 20, 20, 255), None, rot=2)
    tag("graffiti_tag1", "Kofi'98", "PermanentMarker-Regular.ttf", 170, (25, 25, 30, 255))
    tag("graffiti_tag2", "MRGO", "RubikSprayPaint-Regular.ttf", 200, (200, 40, 50, 255), rot=6)
    tag("graffiti_tag3", "zip zap", "PermanentMarker-Regular.ttf", 150, (40, 110, 200, 255), rot=-12)
    crown("graffiti_crown")
    arrow("graffiti_arrow")
    print("textures written to", OUT)


if __name__ == "__main__":
    main()


def ambientcg_decals():
    """Combine ambientCG Color + Opacity maps into RGBA decal textures."""
    src = ROOT / "game" / "assets" / "third_party" / "ambientcg"
    for d in sorted(src.iterdir()):
        col = d / f"{d.name}_1K-PNG_Color.png"
        op = d / f"{d.name}_1K-PNG_Opacity.png"
        if not col.exists():
            continue
        im = Image.open(col).convert("RGB")
        a = Image.open(op).convert("L") if op.exists() else Image.new("L", im.size, 255)
        im.putalpha(a.resize(im.size))
        im.save(OUT / f"decal_{d.name}.png")
    print("ambientcg decals combined")


ambientcg_decals()
