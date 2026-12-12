#!/usr/bin/env python3
"""Desktop sketch of the No.025 flame sizes (NOT a device render).

The shipping flame is composed from the cached puffs in `MagicSprites` (Swift) and
`MagicSprites.kt`; the size multiplier is the shared `FlameStyle` table. This script runs the same
composition in Python for the six combinations the HUD can ask for (dragon / T-Rex × 小 / 標準 / 大)
so the range can be judged before spending a CI run. The authoritative look is the `no022-lab`
capture on the simulator/emulator.

    python3 tools/lab/no025_flame.py --out downloads/blow-magic-quality-boost-v2/local
"""
import argparse
import math
import pathlib
import random

import numpy as np
from PIL import Image, ImageDraw, ImageFont

from no024_sprites import add, fire_puff

# Same table as FlameStyle in MagicScreen.swift / MagicSprites.kt.
STEPS = [0.80, 1.00, 1.30]
BASES = [1.00, 1.00, 1.80]


def scale(level, creature):
    picked = 1 if level == -1 else level
    return STEPS[picked] * BASES[creature]


def plume(width, height, power, frames, seed, flame):
    rng = random.Random(seed)
    puffs = [fire_puff(0.4 + i * 3.7) for i in range(3)]
    canvas = np.zeros((height, width, 3), np.float32)
    ox, oy = width * 0.5, height * 0.80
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
            r = p['r'] * (1 + f * 1.0) * flame
            rise = r * max(0.0, f - 0.30) * 0.85
            sway = math.sin(p['age'] * 9 + p['seed']) * r * 0.30
            op = a ** 2.6 * 0.86 + 0.06 * a
            add(canvas, puffs[int(abs(p['seed'] * 97)) % 3], p['x'] + sway * 0.7, p['y'] - rise,
                r * 2.45, r * 3.10, op, math.degrees(p['spin'] + p['age'] * 2.1))
    return canvas


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--out', default='downloads/blow-magic-quality-boost-v2/local')
    args = parser.parse_args()
    out = pathlib.Path(args.out)
    out.mkdir(parents=True, exist_ok=True)

    cell_w, cell_h, frames = 300, 620, 70
    labels = [('dragon', 1), ('T-Rex', 2)]
    canvas = np.full((cell_h * 2 + 60, cell_w * 3, 3), 0.05, np.float32)
    for row, (name, creature) in enumerate(labels):
        for col, level in enumerate((0, 1, 2)):
            shot = plume(cell_w, cell_h, 0.75, frames, 7 + level, scale(level, creature))
            y0 = 40 + row * cell_h
            x0 = col * cell_w
            canvas[y0:y0 + cell_h, x0:x0 + cell_w] += shot
    image = Image.fromarray((np.clip(canvas, 0, 1) * 255).astype(np.uint8), 'RGB')
    draw = ImageDraw.Draw(image)
    # A Japanese face when the machine has one, so the sketch reads like the HUD.
    font = None
    for path in ('/usr/share/fonts/opentype/ipafont-gothic/ipag.ttf',
                 '/usr/share/fonts/truetype/wqy/wqy-zenhei.ttc'):
        if pathlib.Path(path).exists():
            font = ImageFont.truetype(path, 22)
            break
    def label(x, y, text, colour):
        draw.text((x, y), text, fill=colour, font=font)
    for col, level in enumerate(('小', '標準', '大')):
        label(col * cell_w + 12, 12, f'{level}  ×{STEPS[col]:.2f}', (235, 235, 235))
    for row, (name, creature) in enumerate(labels):
        label(12, 40 + row * cell_h + 6, f'{name}  既定 ×{scale(-1, creature):.2f}',
              (160, 230, 255))
    target = out / 'no025-flame-sizes.png'
    image.save(target)
    print('wrote', target)
    for name, creature in labels:
        print(name, ' '.join(f'{lbl}={scale(level, creature):.2f}'
                             for level, lbl in ((0, '小'), (1, '標準'), (2, '大'))))


if __name__ == '__main__':
    main()
