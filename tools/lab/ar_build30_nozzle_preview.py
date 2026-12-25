#!/usr/bin/env python3
"""No.046 (Build 30) LIVE 炎「口先ノズル」Before / After preview.

Uses the REAL numbers from MagicVfxCore.FireNozzle / FlameStyle (dumped by
tools/lab/fire_nozzle_build30_dump.swift → tools/lab/nozzle-numbers.json) and replays the LIVE
canvas maths of MagicScreen.step()/draw() for a cast at two moments:
  * 0.25 s after ignition — the moment the flame leaves the mouth,
  * 0.75 s after ignition — the steady plume.
Two creatures: LIVE 恐竜 T-Rex (炎の大きさ 大・迫力 200%, on the real IMG_5236 Build 29 frame) and
LIVE ドラゴン (標準・迫力 200%, on a dragon model image). 390×852 screen, 1 logical point = S px.

  Before = Build 29: ignition at the lip point; cone w=s·(1.0+0.5k) h=s·(1.55+0.75k);
           every particle is emitted at 100% radius (1+f)·flame, glow (2.15+2.3f)·flame.
  After  = Build 30: origin pushed +FireNozzle.forwardPush along the aim; cone s×0.42 with
           w=s·(0.42+0.34k), h=s·(1.30+0.62k); particle radius × emergence(f) (0.20 → 1.0 by
           f=0.34) and glow radius × emergence(f) × FireNozzle.glowScale (0.5); downstream keeps the
           Build 29 size.
It is a simulation for visual comparison, not a device screenshot.

Usage: python3 tools/lab/ar_build30_nozzle_preview.py [--numbers JSON] [--out PNG]
"""
import argparse
import json
import math
import os
import sys
from pathlib import Path

# Mirror FireNozzle's numbers (glowScale) — read from the dump when present.
GLOW_SCALE = 0.5

import numpy as np
from PIL import Image, ImageDraw, ImageFont

REPO = Path(__file__).resolve().parents[2]
FONTS = Path('/workspace/.fonts')
IMG_TREX = Path('/workspace/attachments/2026-12-25/IMG_5236-d1068db8caa4484694f38ca811938162.jpg')
DRAGON_RENDER = REPO / 'dragon-no005-render.png'

W, H = 420, 395
RATE = 144.0  # liveSpawn particles/s at 迫力 MAX (density 1.6): base 3 × 30/s × 1.6


def font(size, bold=False):
    return ImageFont.truetype(str(FONTS / ('NotoSansJP-Bold.otf' if bold else 'NotoSansJP-Regular.otf')), size)


def trex_base():
    # logical window x 120–370 pt, y 235–470 pt of the 2.4× IMG_5236 screenshot → 420×395 px
    im = Image.open(IMG_TREX).convert('RGB')
    return im.crop((288, 564, 888, 1128)).resize((W, H), Image.LANCZOS)


def dragon_base():
    im = Image.open(DRAGON_RENDER).convert('RGBA')
    bg = Image.new('RGBA', im.size, (44, 46, 54, 255))
    bg.alpha_composite(im)
    c = bg.convert('RGB').crop((430, 150, 700, 420)).resize((W, H), Image.LANCZOS)
    a = np.asarray(c).astype(np.float32) * 1.35 + 12
    return Image.fromarray(np.clip(a, 0, 255).astype(np.uint8))


YY, XX = np.mgrid[0:H, 0:W].astype(np.float32)


def add_blob(acc, cx, cy, rx, ry, angle, amp, inner=(1.0, 0.95, 0.72), outer=(1.0, 0.45, 0.08)):
    dx, dy = XX - cx, YY - cy
    ca, sa = math.cos(angle), math.sin(angle)
    u = (dx * ca + dy * sa) / max(rx, 0.5)
    v = (-dx * sa + dy * ca) / max(ry, 0.5)
    d = np.sqrt(u * u + v * v)
    a = np.clip(1 - d, 0, 1) ** 1.6 * amp
    core = np.clip(1 - d * 1.7, 0, 1) ** 2.0
    for c in range(3):
        acc[..., c] += a * (outer[c] * (1 - core) + inner[c] * core)


def add_glow(acc, cx, cy, r, amp):
    d = np.sqrt((XX - cx) ** 2 + (YY - cy) ** 2) / max(r, 0.5)
    a = np.clip(1 - d, 0, 1) ** 2.2 * amp
    acc[..., 0] += a * 1.00
    acc[..., 1] += a * 0.56
    acc[..., 2] += a * 0.16


def emergence(f, root):
    # MagicVfxCore.FireNozzle.emergence
    t = min(1.0, max(0.0, (f - 0.02) / (0.34 - 0.02)))
    s = t * t * (3 - 2 * t)
    return root + (1 - root) * s


def simulate(base, mouth, aim, case, after, root_radius, SC, T, alpha=0.42, glow_scale=GLOW_SCALE):
    fire = np.asarray(base).astype(np.float32) / 255.0 * 0.66
    acc = np.zeros((H, W, 3), np.float32)
    d = np.array(aim, np.float32)
    d = d / np.linalg.norm(d)
    flame, vfx, power = case['flame'], case['vfx'], case['power']
    push = case['push'] * SC if after else 0.0
    ox, oy = mouth[0] + d[0] * push, mouth[1] + d[1] * push
    s = (case['sNew'] if after else case['sOld']) * SC
    cones = case['coneNew'] if after else case['coneOld']
    step = case['coneStepNew'] if after else case['coneStepOld']
    # ignition glow orb (MagicSprites.glow(.fire): core 0.50, layer opacity 0.55)
    add_glow(acc, ox, oy, 1.7 * s, 0.55 * 0.50)
    # ignition cone puffs (base at origin, growing along the aim)
    for k, (w0, h0) in enumerate(cones):
        w, h = w0 * SC, h0 * SC
        bx, by = ox + d[0] * k * step * SC, oy + d[1] * k * step * SC
        cx, cy = bx + d[0] * h * 0.5, by + d[1] * h * 0.5
        ang = math.atan2(d[1], d[0])
        add_blob(acc, cx, cy, h * 0.52, w * 0.50, ang - math.pi / 2, (0.92 - 0.24 * k) * 0.9)
    rng = np.random.default_rng(20261225)
    speed_mul = 1 + 0.15 * (vfx - 1)
    size_mul = vfx
    n = int(RATE * T)
    for i in range(n):
        ts = rng.uniform(0.0, T)
        age = T - ts
        ttl = rng.uniform(0.48, 0.78)
        if age <= 0 or age >= ttl:
            continue
        f = age / ttl
        mag = (260 + rng.uniform(0, 70)) * max(0.55, power) * speed_mul
        ang = rng.uniform(-0.15, 0.15)
        vx = (d[0] * math.cos(ang) - d[1] * math.sin(ang)) * mag
        vy = (d[0] * math.sin(ang) + d[1] * math.cos(ang)) * mag
        x = ox + vx * age * SC
        y = oy + vy * age * SC + 0.5 * (-95.0) * age * age * SC
        rr = rng.uniform(7, 15) * (0.6 + power) * size_mul * SC
        seed = rng.uniform(0, 100)
        em = emergence(f, root_radius) if after else 1.0
        gr = rr * em * (2.15 + f * 2.3) * flame * (glow_scale if after else 1.0)
        add_glow(acc, x, y, gr, 0.54 * (1 - f) ** 2 * 0.75 * alpha)
        r = rr * em * (1 + f) * flame
        rise = r * max(0.0, f - 0.30) * 0.85
        sway = math.sin(age * 9 + seed) * r * 0.30
        a = (1 - f) ** 2.6 * 0.86 + 0.06 * (1 - f)
        ang2 = rng.uniform(0, math.pi)
        add_blob(acc, x + sway * 0.7, y - rise, r * 2.45 * 0.5, r * 3.10 * 0.5, ang2, a * 0.42 * alpha)
        if seed % 1 > 0.55:
            add_glow(acc, x + math.sin(age * 11 + seed) * r * 0.8, y - r * (1.0 + 0.9 * f) - rise, 2.0 * SC, a)
    out = 1 - np.exp(-acc * 0.9)
    rgb = np.clip(fire + out * (1 - fire * 0.5), 0, 1)
    return Image.fromarray((rgb * 255).astype(np.uint8))


def annotate(img, mouth, aim, case, after, t, label):
    d = ImageDraw.Draw(img)
    mx, my = mouth
    d.line([mx, my, mx + aim[0] * 52, my + aim[1] * 52], fill=(110, 235, 255), width=2)
    d.ellipse([mx - 4, my - 4, mx + 4, my + 4], outline=(110, 235, 255), width=2)
    head = f"{'Build 29（Before）' if not after else 'Build 30（After・口先ノズル）'}  t={t:.2f}s"
    d.rectangle([0, 0, W, 42], fill=(10, 12, 16))
    d.text((8, 3), head, font=font(15, True), fill=(255, 225, 160) if not after else (150, 255, 190))
    d.text((8, 23), label, font=font(11), fill=(215, 220, 230))
    cone = case['coneOld' if not after else 'coneNew']
    lines = []
    if not after:
        lines.append(f"点火コーン {cone[0][0]:.0f}×{cone[0][1]:.0f}pt・初速から全サイズ（直径{case['rrMin']*2*case['flame']*2.45:.0f}–{case['rrMax']*case['flame']*2.45:.0f}pt）")
        lines.append(f"根元グロー半径 最大{case['glowRootOld']:.0f}pt → 口先＝顔面を覆う")
    else:
        lines.append(f"口先の外 +{case['push']:.0f}pt から点火・コーン {cone[0][0]:.0f}×{cone[0][1]:.0f}pt → {cone[2][0]:.0f}×{cone[2][1]:.0f}pt")
        lines.append(f"粒子は根元20%・グロー{case.get('glowRootNew', case['glowRootOld']*0.2):.0f}pt → f=0.34 で全サイズ＝従来の迫力")
    y0 = H - 16 * len(lines) - 8
    d.rectangle([0, y0 - 5, W, H], fill=(10, 12, 16))
    for i, t2 in enumerate(lines):
        d.text((6, y0 + i * 16), t2, font=font(11), fill=(230, 235, 245))
    return img


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--numbers', default=str(REPO / 'tools/lab/nozzle-numbers.json'))
    ap.add_argument('--out', default='/workspace/downloads/ar-magic-build30-preview/live_flame_nozzle_before_after.png')
    args = ap.parse_args()
    cases = {c['key']: c for c in json.loads(Path(args.numbers).read_text())}
    root_radius = 0.20
    S_TREX = 420 / 250.0
    S_DRAGON = 420 / 380.0
    rows = [
        ('trex-big', trex_base(), (196, 144), (0.80, -0.60), S_TREX, '恐竜 T-Rex・炎の大きさ 大・迫力 200%（IMG_5236 の実機フレームに重ね描き）'),
        ('dragon-std', dragon_base(), (280, 141), (0.95, -0.30), S_DRAGON, 'ドラゴン・標準・迫力 200%（模型イメージに重ね描き）'),
    ]
    times = [0.25, 0.75]
    pad, gap, title_h = 18, 10, 70
    sheet_w = pad * 2 + 4 * W + 3 * gap
    sheet_h = title_h + len(rows) * (H + 24 + gap) + 118
    sheet = Image.new('RGB', (sheet_w, sheet_h), (14, 16, 22))
    sd = ImageDraw.Draw(sheet)
    sd.text((pad, 10), 'LIVE 炎「口先ノズル」Before → After（Build 29 → Build 30・No.046）', font=font(22, True), fill=(255, 220, 160))
    sd.text((pad, 42), '数値は MagicVfxCore.FireNozzle / FlameStyle（Swift コア）の実測ダンプ。LIVE キャンバスの式で点火 0.25 秒後・0.75 秒後を再現したシミュレーション（実機スクショではありません）。',
            font=font(12), fill=(190, 200, 215))
    y = title_h
    for key, base, mouth, aim, sc, label in rows:
        c = cases[key]
        x = pad
        for after in (False, True):
            for T in times:
                img = simulate(base, mouth, aim, c, after, root_radius, sc, T)
                annotate(img, mouth, aim, c, after, T, label)
                sheet.paste(img, (x, y))
                x += W + gap
        y += H + 24
    by = y + 4
    sd.text((pad, by), '根元の広がり（FireNozzle.emergence：根元20% → f=0.34 で100%）と点火コーンの幅（T-Rex 大・迫力200%）', font=font(14, True), fill=(255, 255, 255))
    gx, gy, gw, gh = pad, by + 30, 240, 56
    sd.rectangle([gx, gy, gx + gw, gy + gh], outline=(90, 95, 110))
    pts = [(gx + (i / 100.0) * gw, gy + gh - emergence(i / 100.0, root_radius) * gh) for i in range(101)]
    sd.line(pts, fill=(120, 255, 170), width=2)
    sd.text((gx + gw + 12, gy), 'Before（灰）: 点火コーンの幅 = s×(1.0+0.5k)', font=font(12), fill=(200, 205, 215))
    sd.text((gx + gw + 12, gy + 18), 'After（緑）: s×0.42、幅 = s×(0.42+0.34k)', font=font(12), fill=(160, 255, 190))
    sd.text((gx + gw + 12, gy + 36), 'After は口先 +push から点火。粒子は根元20% → 下流で従来サイズ', font=font(12), fill=(160, 255, 190))
    c = cases['trex-big']
    bx = 640
    maxv = c['coneOld'][2][0]
    for i, (w, h, col) in enumerate([(c['coneOld'][0][0], c['coneOld'][2][0], (150, 150, 160)), (c['coneNew'][0][0], c['coneNew'][2][0], (120, 255, 170))]):
        yy2 = gy + i * 24
        sd.text((bx, yy2), 'Before' if i == 0 else 'After', font=font(12), fill=col)
        sd.rectangle([bx + 52, yy2 + 3, bx + 52 + w / maxv * 180, yy2 + 15], fill=col)
        sd.rectangle([bx + 52 + w / maxv * 180 + 3, yy2 + 8, bx + 52 + h / maxv * 180, yy2 + 20], fill=(255, 170, 80))
    sd.text((bx, gy + 52), 'T-Rex 大 MAX 点火コーン: 根元幅（棒）/ 先端幅（橙）／灰=Before 緑=After', font=font(11), fill=(190, 200, 215))
    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(out)
    print('wrote', out, sheet.size)


if __name__ == '__main__':
    main()
