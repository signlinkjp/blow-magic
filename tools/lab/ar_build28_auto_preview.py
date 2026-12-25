#!/usr/bin/env python3
"""No.044 desktop preview (Build 28):
  A) 自動モード timeline — head yaw / pitch and the cast power over 6.5 s (3秒ごと) and 11 s (5秒ごと)
     and 手動 timing, charted from the real `AutoShowCore` samples (`tools/lab/auto_show_dump.swift`).
     Windup (yellow) → strike → exhale pulse (orange) → natural look-around.
  B) 魔法の大きさ（太さ） — the 小/標準/大 multiplier for all six spells (the other five take the step;
     fire keeps FlameStyle's measured T-Rex 1.80 base, dragon 1.00).

    python3 tools/lab/ar_build28_auto_preview.py --samples scratch/auto_show_samples.json \
        --out downloads/ar-magic-build28-preview
"""
import argparse
import json
import math
import pathlib

from PIL import Image, ImageDraw, ImageFont

ROOT = pathlib.Path(__file__).resolve().parents[2]


def font(size, bold=False):
    for p in ('/workspace/.fonts/NotoSansJP-Bold.otf' if bold else None,
              '/workspace/.fonts/NotoSansJP-Regular.otf',
              '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf'):
        if p and pathlib.Path(p).exists():
            return ImageFont.truetype(p, size)
    return ImageFont.load_default()


def chart(d, samples, x0, y0, w, h, title, timing, const):
    d.text((x0, y0 - 28), title, fill=(240, 244, 250), font=font(20, True))
    left = x0 + 52
    right = x0 + w - 12
    top = y0 + 10
    bottom = y0 + h - 26
    d.rectangle([left, top, right, bottom], outline=(70, 78, 92))
    tmax = samples[-1]['t']
    yaw_range = 24.0
    pmin, pmax = -yaw_range, yaw_range

    def px(t):
        return left + (t / tmax) * (right - left)

    def py(v, lo, hi):
        return bottom - (v - lo) / (hi - lo) * (bottom - top)

    # zero line for yaw/pitch
    d.line([(left, py(0, pmin, pmax)), (right, py(0, pmin, pmax))], fill=(90, 98, 112))
    # period shading: windup / burst
    period = timing
    if period > 0:
        k = 0
        while k * period < tmax:
            ws = k * period + period - const['windupSeconds']
            bs = k * period
            be = k * period + const['burstSeconds']
            if ws < tmax:
                d.rectangle([px(ws), top, px(min(tmax, k * period + period)), bottom], fill=(70, 62, 18))
            if bs < tmax:
                d.rectangle([px(bs), top, px(min(tmax, be)), bottom], fill=(64, 36, 16))
            k += 1
    # power area (scaled to the full plot height)
    pts = [(px(s['t']), py(s['power'], 0, 1)) for s in samples]
    if len(pts) > 1:
        d.line(pts, fill=(255, 150, 40), width=3)
    # head yaw / pitch
    d.line([(px(s['t']), py(s['headYaw'], pmin, pmax)) for s in samples], fill=(90, 200, 255), width=2)
    d.line([(px(s['t']), py(s['headPitch'], pmin, pmax)) for s in samples], fill=(255, 120, 180), width=2)
    # axis labels
    for v in (-24, -12, 0, 12, 24):
        y = py(v, pmin, pmax)
        d.line([(left - 4, y), (left, y)], fill=(150, 158, 172))
        d.text((left - 42, y - 7), f"{v:+.0f}°", fill=(160, 168, 182), font=font(11))
    secs = int(math.ceil(tmax))
    for s in range(0, secs + 1):
        x = px(s)
        d.line([(x, bottom), (x, bottom + 4)], fill=(150, 158, 172))
        d.text((x - 4, bottom + 6), f"{s}s", fill=(160, 168, 182), font=font(11))
    d.text((left + 6, top + 2), "power 0-1 (orange)", fill=(255, 170, 70), font=font(11))
    d.text((left + 150, top + 2), "yaw (cyan)", fill=(90, 200, 255), font=font(11))
    d.text((left + 240, top + 2), "pitch×3 (pink)", fill=(255, 120, 180), font=font(11))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--samples', required=True)
    ap.add_argument('--out', required=True)
    args = ap.parse_args()
    data = json.loads(pathlib.Path(args.samples).read_text())
    out = pathlib.Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    const = data['constants']

    W, H = 1100, 860
    img = Image.new('RGB', (W, H), (14, 18, 26))
    d = ImageDraw.Draw(img)
    d.text((20, 14), 'AR MAGIC!! No.044 — 自動モード timeline (real AutoShowCore samples, 30 fps, HTML/desktop preview)',
           fill=(245, 248, 252), font=font(20, True))
    d.text((20, 42), 'yellow = windup (head aside + up, no power)   orange = exhale burst (power 0-1)   cyan = headYaw   pink = headPitch (×3 amplified)',
           fill=(190, 198, 212), font=font(12))
    chart(d, data['timing3'], 20, 104, W - 40, 200, '3秒ごと  (period 3 s · first windup starts at the record button · fireLead 0.55 s · castLevel 0.82)', 3, const)
    chart(d, data['timing5'], 20, 360, W - 40, 200, '5秒ごと  (period 5 s · one windup → strike → exhale burst per cycle)', 5, const)
    chart(d, data['manual'], 20, 616, W - 40, 200, '手動 timing  (natural look-around only — never auto-fires; button / mouth cast unchanged)', 0, const)
    img.save(out / 'auto_mode_timeline.png')
    print('wrote', out / 'auto_mode_timeline.png')

    # B) 魔法の大きさ（太さ） table
    W2, H2 = 1100, 960
    img2 = Image.new('RGB', (W2, H2), (14, 18, 26))
    d2 = ImageDraw.Draw(img2)
    d2.text((20, 14), 'AR MAGIC!! No.044 — 魔法の大きさ（太さ） for all six spells (小 / 標準 / 大 multipliers)',
            fill=(245, 248, 252), font=font(20, True))
    d2.text((20, 42), 'LIVE canvas radius + ignition orb and AR SceneKit particleSize / sizeCurve use the same table.',
            fill=(190, 198, 212), font=font(12))
    d2.text((20, 60), 'Fire keeps FlameStyle (T-Rex 1.80 base, dragon 1.00); the other five take the step alone (標準 = 1.00, unchanged).',
            fill=(190, 198, 212), font=font(12))
    rows = [
        ('風 Wind', data['spellScales']['wind']),
        ('泡 Bubble', data['spellScales']['bubble']),
        ('炎 Fire (dragon)', data['spellScales']['fire']),
        ('炎 Fire (T-Rex)', data['trexFire']),
        ('氷 Ice', data['spellScales']['ice']),
        ('水 Water', data['spellScales']['water']),
        ('花 Petals', data['spellScales']['petals']),
    ]
    x_label, x_bar = 24, 260
    bar_w, bar_h = 700, 30
    maxv = max(v for _, row in rows for v in row.values())
    colors = {'small': (90, 150, 255), 'standard': (120, 220, 160), 'large': (255, 150, 70)}
    y = 104
    for name, row in rows:
        d2.text((x_label, y + 6), name, fill=(235, 240, 248), font=font(16, True))
        for i, key in enumerate(('small', 'standard', 'large')):
            v = row[key]
            w = int(v / maxv * bar_w)
            yy = y + i * (bar_h + 4)
            d2.rectangle([x_bar, yy, x_bar + w, yy + bar_h], fill=colors[key])
            d2.text((x_bar + w + 8, yy + 7), f"{v:.2f}×  ({key})", fill=(230, 236, 244), font=font(13))
        y += 3 * (bar_h + 4) + 14
    img2.save(out / 'spell_size_table.png')
    print('wrote', out / 'spell_size_table.png')


if __name__ == '__main__':
    main()
