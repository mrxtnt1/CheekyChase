"""Generate face-expression decal textures (original art) for the character heads.
python -E -P tools/gen_faces.py  ->  game/assets/textures/generated/face_surprised.png
Layout matches CharacterVisual._place_face_decal: 512 px over a 0.21 m x 0.23 m decal, texture
centre = 8.5 cm above the head bone, image up = up the face, image x = character's right->left mirrored.
"""
from PIL import Image, ImageDraw, ImageFilter
import os

OUT = os.path.join(os.path.dirname(__file__), "..", "game", "assets", "textures", "generated")
S = 512
PX_X = S / 0.21          # pixels per metre (horizontal)
PX_Y = S / 0.23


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
    for sx in (-1, 1):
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


os.makedirs(OUT, exist_ok=True)
surprised()
print("faces written")
