"""Render the JSONL dumped by the Swift core (the exact frames the app draws)."""
import json, math, pathlib, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = pathlib.Path(__file__).resolve().parents[2]
OUT = ROOT / 'downloads' / 'blow-magic-no007'
BG_TOP, BG_BOTTOM = (13, 25, 41), (5, 9, 16)
SS = 2


def lit(color, shade, fire=False, power=0.0):
    r, g, b = (color >> 16) & 255, (color >> 8) & 255, color & 255
    r = min(255, r * (1.0 + 0.10 * (shade - 0.58) / 0.42))
    g = min(255, g * (1.0 + 0.10 * (shade - 0.58) / 0.42))
    if fire:
        r = min(255, r * (1 + 0.26 * power)); g = min(255, g * (1 + 0.12 * power)); b *= (1 - 0.12 * power)
    return (int(min(255, r * shade * 1.45 + 6)), int(min(255, g * shade * 1.40 + 5)), int(min(255, b * shade * 1.34 + 5)))


def canvas(w, h):
    W, H = w * SS, h * SS
    img = Image.new('RGB', (W, H), BG_TOP)
    d = ImageDraw.Draw(img)
    for y in range(H):
        f = y / H
        d.line([(0, y), (W, y)], fill=(int(BG_TOP[0] * (1 - f) + BG_BOTTOM[0] * f),
                                      int(BG_TOP[1] * (1 - f) + BG_BOTTOM[1] * f),
                                      int(BG_TOP[2] * (1 - f) + BG_BOTTOM[2] * f)))
    return img, d, W, H


def render(entry, w=960, h=720, scale=2.35, ox=0.0, oy=0.0, fire=False, power=0.0, shadow=True):
    img, d, W, H = canvas(w, h)
    cx, cy = W / 2 + ox * W, H * 0.50 + oy * H
    s = min(W, H) * 0.155 * scale
    if shadow:
        d.ellipse([cx - s * 1.05, cy + s * 0.50, cx + s * 1.05, cy + s * 0.72], fill=(8, 12, 20))
        d.ellipse([cx - s * 0.78, cy + s * 0.545, cx + s * 0.78, cy + s * 0.685], fill=(12, 18, 29))
    for face in entry['faces']:
        color, shade = face[0], face[1]
        pts = [(cx + face[2] * s, cy + face[3] * s), (cx + face[4] * s, cy + face[5] * s), (cx + face[6] * s, cy + face[7] * s)]
        d.polygon(pts, fill=lit(color, shade, fire, power))
    return img.resize((w, h), Image.LANCZOS), (cx / SS, cy / SS, s / SS)


def add_fire(img, entry, power, label):
    w, h = img.size
    mx, my = entry['muzzle']
    s = min(w, h) * 0.155 * 1.55
    x, y = w / 2 + mx * s, h * 0.5 + my * s
    layer = Image.new('RGBA', (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    for i in range(30):
        u = i / 29
        rr = s * (0.05 + 0.42 * u) * (1 + 0.25 * math.sin(u * 9))
        xx = x + s * (0.10 + 1.35 * u)
        yy = y - s * 0.10 * u + math.sin(u * 7) * s * 0.02
        a = int(230 * (1 - u) ** 1.3)
        d.ellipse([xx - rr, yy - rr * 0.72, xx + rr, yy + rr * 0.72],
                  fill=(255, int(225 - 120 * u), int(140 - 140 * u), a))
    for i in range(10):
        u = i / 9
        rr = s * (0.035 + 0.10 * u)
        d.ellipse([x + s * 0.06 * u - rr, y - rr, x + s * 0.06 * u + rr, y + rr], fill=(255, 255, int(240 - 60 * u), 235))
    layer = layer.filter(ImageFilter.GaussianBlur(4))
    # additive glow so the flame reads as light, not as paint
    glow = Image.new('RGB', (w, h), (0, 0, 0))
    glow.paste(layer, (0, 0), layer)
    from PIL import ImageChops, ImageEnhance
    return ImageChops.add(img, ImageEnhance.Brightness(glow).enhance(1.5))


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    entries = [json.loads(l) for l in open(sys.argv[1] if len(sys.argv) > 1 else '/workspace/work/blow-magic/frames.jsonl')]
    states = [e for e in entries if not e['label'].startswith('seq-')]
    for e in states:
        fire = 'magic' in e['label']
        power = 0.88 if fire else 0.0
        img, _ = render(e, fire=fire, power=power)
        if fire:
            img = add_fire(img, e, power, e['label'])
        name = e['label'] + '.png'
        img.save(OUT / name)
        # head close-up for jaw / blink verification
        head = crop_head(e, 760, 560)
        if head:
            head.save(OUT / (e['label'] + '-head.png'))
    print('states rendered:', len(states))
    # animation sequence -> mp4
    import subprocess
    for kind in ('dragon', 'trex'):
        seq = sorted([e for e in entries if e['label'].startswith('seq-%s-' % kind)], key=lambda x: x['label'])
        tmp = OUT / ('frames-%s' % kind); tmp.mkdir(exist_ok=True)
        for i, e in enumerate(seq):
            img, _ = render(e, w=640, h=480, scale=1.45)
            if e['label'].endswith(('020', '021', '022', '023', '024', '025', '026')):
                img = add_fire(img, e, 0.8, e['label'])
            img.save(tmp / ('f%03d.png' % i))
        subprocess.run(['ffmpeg', '-y', '-loglevel', 'error', '-framerate', '30', '-i', str(tmp / 'f%03d.png'),
                        '-c:v', 'libx264', '-pix_fmt', 'yuv420p', '-crf', '20', str(OUT / ('%s-animation.mp4' % kind))])
        print('video:', OUT / ('%s-animation.mp4' % kind))


def crop_head(e, w, h):
    mx, my = e['muzzle']
    img, (cx, cy, s) = render(e, w=1400, h=900, scale=3.2)
    # centre the crop on the muzzle (screen coords flip y)
    left = int(cx + mx * s - w / 1.6)
    top = int(cy + my * s - h / 1.9)
    left = max(0, min(img.width - w, left)); top = max(0, min(img.height - h, top))
    return img.crop((left, top, left + w, top + h))


if __name__ == '__main__':
    main()
