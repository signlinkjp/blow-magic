"""Render No.007 creature states to PNG (reference renderer; the app uses the same math)."""
import sys, math, pathlib, json
sys.path.insert(0, str(pathlib.Path(__file__).parent))
import numpy as np
from PIL import Image, ImageDraw
import runtime as R

OUT = pathlib.Path(__file__).resolve().parents[2] / 'downloads' / 'blow-magic-no007'
BG_TOP = (14, 26, 42)
BG_BOTTOM = (6, 10, 18)


def lit(color, shade, fire=False, power=0.0):
    r, g, b = (color >> 16) & 255, (color >> 8) & 255, color & 255
    if fire:
        r = min(255, r * (1 + 0.55 * power)); g = min(255, g * (1 + 0.25 * power))
        b *= (1 - 0.35 * power)
    return (int(r * shade), int(g * shade), int(b * shade))


def draw(faces, w=960, h=720, scale=1.0, ox=0.0, oy=0.0, fire=False, power=0.0, ss=2, shadow=True):
    W, H = w * ss, h * ss
    img = Image.new('RGB', (W, H), BG_TOP)
    d = ImageDraw.Draw(img)
    for y in range(H):                                  # vertical gradient
        f = y / H
        d.line([(0, y), (W, y)], fill=(int(BG_TOP[0] * (1 - f) + BG_BOTTOM[0] * f),
                                      int(BG_TOP[1] * (1 - f) + BG_BOTTOM[1] * f),
                                      int(BG_TOP[2] * (1 - f) + BG_BOTTOM[2] * f)))
    cx, cy = W / 2 + ox * W, H * 0.50 + oy * H
    s = min(W, H) * 0.155 * scale * ss
    if shadow:
        for i in range(14, 0, -1):
            a = 0.030 * i / 14
            rect = [cx - s * 0.95 * (0.6 + 0.04 * i), cy + s * 0.92 - s * 0.05 * i,
                    cx + s * 0.95 * (0.6 + 0.04 * i), cy + s * 0.98 + s * 0.05 * i]
        d.ellipse([cx - s * 1.05, cy + s * 0.86, cx + s * 1.05, cy + s * 1.16], fill=(9, 14, 22))
    for color, shade, pr, depth in faces:
        pts = [(cx + p[0] * s, cy + p[1] * s) for p in pr]
        d.polygon(pts, fill=lit(color, shade, fire, power))
    return img.resize((w, h), Image.LANCZOS)


STATE_NAMES = ['01-idle', '02-mouth-closed', '03-weak-breath', '04-strong-breath',
               '05-max-open', '06-magic-shot', '07-blink', '08-after-shot']


def state_image(name, state, fire=False):
    if state == '01-idle':
        faces, t, p, ag = R.frame(name, False, 0.4, 0.0), 0.4, 0.0, 0.0
    elif state == '02-mouth-closed':
        faces, t, p, ag = R.frame(name, False, 1.75, 0.0), 1.75, 0.0, 0.0
    elif state == '03-weak-breath':
        faces, t, p, ag = R.frame(name, False, 0.4, 0.28), 0.4, 0.28, 0.0
    elif state == '04-strong-breath':
        faces, t, p, ag = R.frame(name, False, 0.4, 0.68), 0.4, 0.68, 0.0
    elif state == '05-max-open':
        faces, t, p, ag = R.frame(name, False, 0.4, 1.0), 0.4, 1.0, 0.0
    elif state == '06-magic-shot':
        faces, t, p, ag = R.frame(name, False, 0.4, 0.88), 0.4, 0.88, 0.0
        fire = True
    elif state == '07-blink':
        faces, t, p, ag = R.frame(name, False, 3.05, 0.0), 3.05, 0.0, 0.0
    else:
        faces, t, p, ag = R.frame(name, False, 0.4, 0.0, 0.55), 0.4, 0.0, 0.55
    img = draw(faces, fire=fire, power=p)
    if state == '06-magic-shot':
        img = add_magic(img, name, t, p)
    return img


def add_magic(img, name, t, power):
    """Draw the fire burst leaving the mouth, at the geometry's own mouth coordinates."""
    import runtime as R
    w, h = img.size
    ss = 1
    m = R.muzzle_local(name, t, power)
    pr = R.project(m, False, t)
    s = min(w, h) * 0.155
    x, y = w / 2 + pr[0] * s, h * 0.5 + pr[1] * s
    layer = Image.new('RGBA', (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    for i in range(26):
        u = i / 25
        rr = s * (0.10 + 0.55 * u)
        xx = x + s * (0.15 + 1.25 * u)
        yy = y - s * 0.12 * u + math.sin(u * 6 + t) * s * 0.03
        a = int(210 * (1 - u) ** 1.4)
        d.ellipse([xx - rr, yy - rr * 0.75, xx + rr, yy + rr * 0.75],
                  fill=(255, int(240 - 120 * u), int(200 - 190 * u), a))
    layer = layer.filter(__import__('PIL.ImageFilter', fromlist=['GaussianBlur']).GaussianBlur(6))
    base = img.convert('RGBA')
    base.alpha_composite(layer)
    return base.convert('RGB')


if __name__ == '__main__':
    OUT.mkdir(parents=True, exist_ok=True)
    for name in ('Dragon', 'Trex'):
        for st in STATE_NAMES:
            im = state_image(name, st)
            im.save(OUT / ('%s-%s.png' % (name.lower(), st)))
            print('wrote', OUT / ('%s-%s.png' % (name.lower(), st)))
