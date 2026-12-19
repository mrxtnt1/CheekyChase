"""Generate face-expression decal textures (original art) for the character heads.
python -E -P tools/gen_faces.py  ->  game/assets/textures/generated/face_surprised.png, face_lick.png
Layout matches CharacterVisual._place_face_decal: 512 px over a 0.21 m x 0.23 m decal, texture
centre = 8.5 cm above the head bone, image up = up the face, image x = character's right->left mirrored.
"""
from PIL import Image, ImageDraw, ImageFilter
import os

OUT = os.path.join(os.path.dirname(__file__), "..", "game", "assets", "textures", "generated")
S = 512
PX_X = S / 0.21          # pixels per metre (horizontal)
PX_Y = S / 0.23
# The v3 cast has real 3D eyes and textured brows, so the expressions paint only the mouth (set
# False to get the full cartoon faces of the v2 cast back).
MOUTH_ONLY = True


def m2p(x, y):
    """metres relative to decal centre (x right, y up) -> pixel coords"""
    return S / 2 + x * PX_X, S / 2 - y * PX_Y


def ellipse(d, cx, cy, rx, ry, **kw):
    x, y = m2p(cx, cy)
    d.ellipse([x - rx * PX_X, y - ry * PX_Y, x + rx * PX_X, y + ry * PX_Y], **kw)


def surprised():
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    eye_y, eye_x = 0.012, 0.032
    for sx in (() if MOUTH_ONLY else (-1, 1)):
        # wide-open eyes: white sclera with a thin dark rim, small pupils with a highlight
        ellipse(d, sx * eye_x, eye_y, 0.0138, 0.0158, fill=(245, 243, 238, 255), outline=(40, 30, 28, 255), width=5)
        ellipse(d, sx * eye_x, eye_y - 0.001, 0.0052, 0.0058, fill=(22, 18, 16, 255))
        ellipse(d, sx * eye_x + 0.0022, eye_y + 0.0025, 0.0017, 0.0017, fill=(255, 255, 255, 255))
        # eyebrows shot up (arched)
        x0, y0 = m2p(sx * (eye_x - 0.018), eye_y + 0.030)
        x1, y1 = m2p(sx * (eye_x + 0.019), eye_y + 0.032)
        xm, ym = m2p(sx * eye_x, eye_y + 0.041)
        d.line([(x0, y0), (xm, ym), (x1, y1)], fill=(38, 28, 24, 255), width=11, joint="curve")
    # round "O!" mouth
    ellipse(d, 0.0, -0.056, 0.0150, 0.0185, fill=(122, 52, 50, 255))           # lips ring
    ellipse(d, 0.0, -0.056, 0.0110, 0.0145, fill=(28, 10, 12, 255))            # open mouth
    ellipse(d, 0.0, -0.0635, 0.0068, 0.0045, fill=(160, 62, 66, 255))          # tongue
    x0, y0 = m2p(-0.0065, -0.0430)
    x1, y1 = m2p(0.0065, -0.0458)
    d.rectangle([x0, y0, x1, y1], fill=(236, 232, 222, 255))                    # top teeth
    img = img.filter(ImageFilter.GaussianBlur(0.8))
    img.save(os.path.join(OUT, "face_surprised.png"))


def lick():
    """Golden Finger 'lick' scene: eyes squeezed shut with relish, eyebrows raised, big tongue out."""
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    eye_y, eye_x = 0.012, 0.032
    for sx in (() if MOUTH_ONLY else (-1, 1)):
        # squeezed-shut eyes: a thick upward arc (^ ^) with two little lash ticks
        pts = []
        for i in range(13):
            u = i / 12.0
            pts.append(m2p(sx * (eye_x - 0.014 + 0.028 * u), eye_y - 0.002 + 0.010 * (1 - (2 * u - 1) ** 2)))
        d.line(pts, fill=(38, 28, 24, 255), width=9, joint="curve")
        for u, ln in ((0.15, 0.007), (0.85, 0.007)):
            x0, y0 = m2p(sx * (eye_x - 0.014 + 0.028 * u), eye_y + 0.002)
            x1, y1 = m2p(sx * (eye_x - 0.014 + 0.028 * u + (-0.004 if u < 0.5 else 0.004)), eye_y + 0.002 + ln)
            d.line([(x0, y0), (x1, y1)], fill=(38, 28, 24, 255), width=5)
        # eyebrows lifted high
        x0, y0 = m2p(sx * (eye_x - 0.018), eye_y + 0.028)
        x1, y1 = m2p(sx * (eye_x + 0.019), eye_y + 0.033)
        xm, ym = m2p(sx * eye_x, eye_y + 0.040)
        d.line([(x0, y0), (xm, ym), (x1, y1)], fill=(38, 28, 24, 255), width=11, joint="curve")
    # wide open mouth with the tongue stuck out and down, a bit to one side
    ellipse(d, 0.0, -0.050, 0.0175, 0.0120, fill=(122, 52, 50, 255))
    ellipse(d, 0.0, -0.050, 0.0140, 0.0088, fill=(28, 10, 12, 255))
    x0, y0 = m2p(-0.0085, -0.0405)
    x1, y1 = m2p(0.0085, -0.0435)
    d.rectangle([x0, y0, x1, y1], fill=(236, 232, 222, 255))
    ellipse(d, 0.004, -0.0655, 0.0098, 0.0145, fill=(196, 74, 82, 255), outline=(120, 40, 46, 255), width=4)
    x0, y0 = m2p(0.004, -0.056)
    x1, y1 = m2p(0.004, -0.074)
    d.line([(x0, y0), (x1, y1)], fill=(150, 50, 58, 255), width=4)                # tongue crease
    ellipse(d, 0.008, -0.0700, 0.0022, 0.0016, fill=(255, 225, 230, 220))         # wet shine
    img = img.filter(ImageFilter.GaussianBlur(0.8))
    img.save(os.path.join(OUT, "face_lick.png"))


os.makedirs(OUT, exist_ok=True)
surprised()
lick()
print("faces written")
