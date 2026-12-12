#!/usr/bin/env python3
"""Desktop sprite sheet and flame sketch for No.024 (NOT a device render).

The shipping flame is a per-pixel sprite generated in `MagicSprites` (Swift) and `MagicSprites.kt`.
This script runs the same maths in Python — same constants, same value noise — so the sprites and
the additive composition can be looked at without a Mac, a phone or a CI run. It is a tuned sketch
of the composition; the authoritative look is the `no022-lab` capture on the simulator/emulator.

    python3 tools/lab/no024_sprites.py --out downloads/blow-magic-quality-boost/local
"""
import argparse
import math
import pathlib
import random

import numpy as np
from PIL import Image

TILE = 128
GLOW_COLOURS = [(0.55, 0.88, 1.00, 0.42), (0.70, 0.92, 1.00, 0.40), (1.00, 0.56, 0.16, 0.50),
                (0.42, 0.84, 1.00, 0.46), (0.22, 0.62, 1.00, 0.46), (1.00, 0.46, 0.70, 0.42)]


def _hash(x, y):
    v = math.sin(x * 127.1 + y * 311.7) * 43758.5453
    return v - math.floor(v)


def _noise(x, y):
    ix, iy = math.floor(x), math.floor(y)
    fx, fy = x - ix, y - iy
    ux, uy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
    a, b = _hash(ix, iy), _hash(ix + 1, iy)
    c, d = _hash(ix, iy + 1), _hash(ix + 1, iy + 1)
    return (a * (1 - ux) + b * ux) * (1 - uy) + (c * (1 - ux) + d * ux) * uy


def _fbm(x, y):
    return (0.56 * _noise(x, y) + 0.28 * _noise(x * 2.03 + 5.1, y * 2.03 + 1.7)
            + 0.16 * _noise(x * 4.11 + 2.3, y * 4.11 + 9.2))


_FBM = np.vectorize(_fbm)


def fire_puff(seed):
    n = TILE
    ys, xs = np.mgrid[0:n, 0:n]
    px = (xs + 0.5 - n * 0.5) / n
    py = (n * 0.5 - ys - 0.5) / n
    angle = np.arctan2(py, px)
    ca, sa = np.cos(angle), np.sin(angle)
    taper = 1.0 - 0.34 * np.maximum(0, sa)
    lump = 0.78 + 0.44 * _FBM(ca * 2.3 + seed * 3.1, sa * 2.3 + seed * 1.7)
    tear = 1.0 + 0.34 * np.maximum(0, sa) * _FBM(ca * 5.1 + seed * 7.3, sa * 5.1 + seed * 2.9)
    rx = 0.26 * taper * lump * tear
    ry = 0.41 * lump * (1.0 + 0.12 * np.maximum(0, sa))
    dx, dy = px / np.maximum(rx, 1e-4), py / np.maximum(ry, 1e-4)
    norm = np.sqrt(dx * dx + dy * dy)
    v = np.clip((py + 0.41) / 0.82, 0, 1)
    edge = np.clip((1.02 - norm) / 0.62, 0, 1) ** 1.25
    mottle = 0.55 + 0.45 * _FBM(px * 5.5 + seed * 2.3, py * 5.5 + seed * 1.9)
    fade = np.clip((1.02 - v) / 0.42, 0, 1)
    alpha = edge * mottle * fade * 0.92
    heat = np.zeros((n, n, 3))
    stops = [(0.0, (1.0, 0.99, 0.94)), (0.30, (1.0, 0.86, 0.46)), (0.62, (1.0, 0.48, 0.09)), (1.0, (0.62, 0.16, 0.04))]
    for i in range(len(stops) - 1):
        a0, c0 = stops[i]
        a1, c1 = stops[i + 1]
        m = (v >= a0) & (v <= a1)
        t = np.clip((v - a0) / max(1e-6, a1 - a0), 0, 1)
        for k in range(3):
            heat[..., k] = np.where(m, c0[k] + (c1[k] - c0[k]) * t, heat[..., k])
    core_r = np.sqrt((px * 1.35) ** 2 + (py + 0.17) ** 2)
    core = np.clip(1.0 - core_r / 0.24, 0, 1) ** 2.2
    rgb = heat * (1 - core[..., None]) + np.array([1.0, 0.90, 0.58]) * core[..., None]
    return np.clip(rgb, 0, 1), np.clip(alpha, 0, 1)


def glow(colour):
    r, g, b, core = colour
    n = TILE
    ys, xs = np.mgrid[0:n, 0:n]
    px = (xs + 0.5 - n * 0.5) / n
    py = (n * 0.5 - ys - 0.5) / n
    t = np.minimum(1.0, np.sqrt(px * px + py * py) / 0.5)
    alpha = core * (1 - t) ** 2.2
    rgb = np.dstack([np.full((n, n), r), np.full((n, n), g), np.full((n, n), b)])
    return rgb, alpha


def smoke():
    n = TILE
    ys, xs = np.mgrid[0:n, 0:n]
    px = (xs + 0.5 - n * 0.5) / n
    py = (n * 0.5 - ys - 0.5) / n
    a = np.zeros((n, n))
    for k in range(7):
        angle = k * 0.9
        cx = math.cos(angle) * (0.10 + 0.06 * (k % 3))
        cy = math.sin(angle) * (0.10 + 0.05 * (k % 2))
        radius = 0.16 + 0.03 * (k % 3)
        d = np.sqrt((px - cx) ** 2 + (py - cy) ** 2) / radius
        a += 0.16 * np.clip(1 - d, 0, 1)
    rgb = np.dstack([np.full((n, n), 0.40)] * 3)
    return rgb, np.clip(a, 0, 1)


def add(canvas, sprite, cx, cy, w, h, opacity, angle=0.0):
    rgb, alpha = sprite
    img = Image.fromarray((np.dstack([rgb * 255, alpha * 255])).astype(np.uint8), 'RGBA')
    if angle:
        img = img.rotate(angle, resample=Image.BILINEAR, expand=True)
    img = img.resize((max(1, int(w)), max(1, int(h))), Image.BILINEAR)
    a = np.asarray(img).astype(np.float32) / 255.0
    src = a[..., :3] * (a[..., 3:4] * opacity)
    ih, iw = src.shape[:2]
    x0, y0 = int(cx - iw / 2), int(cy - ih * 0.60)
    cx0, cy0 = max(0, x0), max(0, y0)
    cx1, cy1 = min(canvas.shape[1], x0 + iw), min(canvas.shape[0], y0 + ih)
    if cx1 <= cx0 or cy1 <= cy0:
        return
    canvas[cy0:cy1, cx0:cx1] += src[cy0 - y0:cy1 - y0, cx0 - x0:cx1 - x0]


def plume(width=520, height=900, power=0.75, frames=90, seed=7):
    rng = random.Random(seed)
    puffs = [fire_puff(0.4 + i * 3.7) for i in range(3)]
    canvas = np.zeros((height, width, 3), np.float32)
    ox, oy = width * 0.5, height * 0.78
    items, carry, dt = [], 0.0, 1 / 60
    for _ in range(frames):
        keep = []
        for p in items:
            p['vy'] += -95 * dt
            p['age'] += dt
            p['x'] += p['vx'] * dt
            p['y'] += p['vy'] * dt
            if p['age'] < p['ttl']:
                keep.append(p)
        items = keep
        base = max(1, int(power * 4))
        total = carry + base * 30 * dt
        whole = int(total)
        carry = total - whole
        for _ in range(min(6, whole, 160 - len(items))):
            items.append(dict(x=ox, y=oy, vx=rng.uniform(-75, 75) * power,
                              vy=-(260 + rng.uniform(0, 100)) * max(0.35, power),
                              r=rng.uniform(7, 15) * (0.6 + power), age=0.0,
                              ttl=rng.uniform(0.48, 0.78), spin=rng.uniform(0, 6.28),
                              seed=rng.uniform(0, 100)))
        canvas[:] = 0
        for p in items:
            f = p['age'] / p['ttl']
            a = max(0.0, 1 - f)
            r = p['r'] * (1 + f * 1.0)
            rise = r * max(0.0, f - 0.30) * 0.85
            sway = math.sin(p['age'] * 9 + p['seed']) * r * 0.30
            op = a ** 2.6 * 0.86 + 0.06 * a
            add(canvas, puffs[int(abs(p['seed'] * 97)) % 3], p['x'] + sway * 0.7, p['y'] - rise,
                r * 2.45, r * 3.10, op, math.degrees(p['spin'] + p['age'] * 2.1))
    return canvas


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--out', default='downloads/blow-magic-quality-boost/local')
    args = parser.parse_args()
    out = pathlib.Path(args.out)
    out.mkdir(parents=True, exist_ok=True)

    # sprite sheet: three puffs, six glows, one smoke, on a checker so alpha reads
    tiles = [fire_puff(0.4), fire_puff(4.1), fire_puff(7.8)] + [glow(c) for c in GLOW_COLOURS] + [smoke()]
    cols, rows = 5, 2
    sheet = np.zeros((rows * TILE, cols * TILE, 3), np.float32)
    for i, (rgb, alpha) in enumerate(tiles):
        r, c = divmod(i, cols)
        y0, x0 = r * TILE, c * TILE
        over = rgb * alpha[..., None] + 0.12 * (1 - alpha[..., None])
        sheet[y0:y0 + TILE, x0:x0 + TILE] = over
    Image.fromarray((np.clip(sheet, 0, 1) * 255).astype(np.uint8), 'RGB').save(out / 'no024-sprite-sheet.png')

    # flame sketch on a dark and a bright background
    dark = plume()
    light = plume()
    h, w = dark.shape[:2]
    pair = np.zeros((h, w * 2, 3), np.float32)
    pair[:, :w] = 0.04 + dark
    pair[:, w:] = 0.55 + light
    Image.fromarray((np.clip(pair, 0, 1) * 255).astype(np.uint8), 'RGB').resize((w, h // 1)).save(
        out / 'no024-flame-sketch.png')
    print('wrote', out / 'no024-sprite-sheet.png', 'and', out / 'no024-flame-sketch.png')


if __name__ == '__main__':
    main()
