#!/usr/bin/env python3
"""No.045 (Build 29) desktop preview: 自動モード exhale duration Before / After.

Charts the real `AutoShowCore` samples (`tools/lab/auto_show_build29_dump.swift`, 30 fps) for
3秒ごと and 5秒ごと: Build 28's 0.95 s burst (measured 0.90 s above the 0.025 power threshold) vs
Build 29's 1.75 s / 2.45 s bursts, with the windup shading, the head yaw / pitch and the exhale
length measured from the samples.

    python3 tools/lab/ar_build29_auto_preview.py --samples scratch/auto_show_b29.json \
        --out downloads/ar-magic-build29-preview
"""
import argparse
import json
import math
import pathlib

from PIL import Image, ImageDraw, ImageFont


def font(size, bold=False):
    for p in ('/workspace/.fonts/NotoSansJP-Bold.otf' if bold else None,
              '/workspace/.fonts/NotoSansJP-Regular.otf',
              '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf'):
        if p and pathlib.Path(p).exists():
            return ImageFont.truetype(p, size)
    return ImageFont.load_default()


def runs(samples):
    out, start = [], None
    for s in samples:
        on = s['power'] > 0.025
        if on and start is None:
            start = s['t']
        if not on and start is not None:
            out.append(s['t'] - start)
            start = None
    return out


def chart(d, after, before, x0, y0, w, h, title, timing, const, accent):
    d.text((x0, y0 - 28), title, fill=(240, 244, 250), font=font(19, True))
    left, right = x0 + 52, x0 + w - 12
    top, bottom = y0 + 12, y0 + h - 26
    d.rectangle([left, top, right, bottom], outline=(70, 78, 92))
    tmax = after[-1]['t']

    def px(t):
        return left + (t / tmax) * (right - left)

    def py(v):
        return bottom - v * (bottom - top)

    # windup (yellow) and exhale (orange) shading for every period
    k = 0
    while k * timing < tmax:
        ws = k * timing + timing - const['windupSeconds']
        if ws < tmax:
            d.rectangle([px(ws), top, px(min(tmax, k * timing + timing)), bottom], fill=(66, 60, 20))
        k += 1
    # before: Build 28 0.95 s burst
    pts_b = [(px(s['t']), py(s['power'])) for s in before]
    d.line(pts_b, fill=(150, 156, 168), width=2)
    # after: Build 29 burst
    pts_a = [(px(s['t']), py(s['power'])) for s in after]
    d.line(pts_a, fill=accent, width=3)
    # head yaw (cyan) / pitch (pink)
    yr = 24.0

    def pyaw(v):
        return bottom - (v + yr) / (2 * yr) * (bottom - top)

    d.line([(px(s['t']), pyaw(s['headYaw'])) for s in after], fill=(90, 200, 255), width=2)
    d.line([(px(s['t']), pyaw(s['headPitch'] * 3)) for s in after], fill=(255, 120, 180), width=2)
    for v in (0, 0.4, 0.8):
        y = py(v)
        d.line([(left - 4, y), (left, y)], fill=(150, 158, 172))
        d.text((left - 40, y - 7), f"{v:.1f}", fill=(160, 168, 182), font=font(11))
    for s in range(0, int(math.ceil(tmax)) + 1):
        x = px(s)
        d.line([(x, bottom), (x, bottom + 4)], fill=(150, 158, 172))
        d.text((x - 5, bottom + 6), f"{s}s", fill=(160, 168, 182), font=font(11))
    d.text((left + 6, top + 3), "Build 29 power (orange)", fill=accent, font=font(11))
    d.text((left + 170, top + 3), "Build 28 power 0.95s (grey)", fill=(170, 176, 188), font=font(11))
    d.text((left + 380, top + 3), "headYaw (cyan)", fill=(90, 200, 255), font=font(11))
    d.text((left + 490, top + 3), "headPitch×3 (pink)", fill=(255, 120, 180), font=font(11))
    d.text((left + 630, top + 3), "windup (yellow)", fill=(230, 210, 90), font=font(11))
    b = runs(before)[0]
    a = runs(after)[0]
    d.text((right - 250, bottom - 24), f"Before {b:.2f}s → After {a:.2f}s  (×{a / b:.1f})",
           fill=(255, 235, 180), font=font(14, True))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--samples', required=True)
    ap.add_argument('--out', required=True)
    args = ap.parse_args()
    data = json.loads(pathlib.Path(args.samples).read_text())
    out = pathlib.Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    const = data['constants']

    W, H = 1100, 780
    img = Image.new('RGB', (W, H), (14, 18, 26))
    d = ImageDraw.Draw(img)
    d.text((20, 14), 'AR MAGIC!! No.045 (Build 29) — 自動モード 吐息の長さ Before / After (AutoShowCore 30 fps)',
           fill=(245, 248, 252), font=font(18, True))
    d.text((20, 42), 'Build 28: burst 0.95 s (measured 0.90 s above 0.025)   →   Build 29: 3秒ごと 1.75 s / 5秒ごと 2.45 s (measured 1.70 s / 2.40 s).',
           fill=(190, 198, 212), font=font(12))
    d.text((20, 60), 'The head now keeps aiming through the whole exhale (settle over the last 0.55 s); the natural look-around gap before the next windup stays 0.70 s (3秒ごと) / 2.00 s (5秒ごと).',
           fill=(190, 198, 212), font=font(12))
    chart(d, data['timing3'], data['before3'], 20, 112, W - 40, 250,
          '3秒ごと  (period 3 s · exhale 0.90 s → 1.70 s · windup 0.55 s · idle gap 0.70 s)', 3, const, (255, 150, 40))
    chart(d, data['timing5'], data['before5'], 20, 452, W - 40, 250,
          '5秒ごと  (period 5 s · exhale 0.90 s → 2.40 s · windup 0.55 s · idle gap 2.00 s)', 5, const, (255, 150, 40))
    d.text((20, H - 26), 'Constants: fireLead 0.55 s · windup 0.55 s · castLevel 0.82 · settle 0.55 s — unchanged from Build 28 except the exhale length.',
           fill=(160, 168, 182), font=font(11))
    target = out / 'auto_mode_duration_before_after.png'
    img.save(target)
    print('wrote', target)


if __name__ == '__main__':
    main()
