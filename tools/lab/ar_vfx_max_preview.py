#!/usr/bin/env python3
"""No.038 desktop preview: AR MAGIC!! all six spells — BEFORE (1.0.2) vs AFTER at MAX (200%).

NOT a device render. This runs the same numbers as the shipping code on the desktop:

* textures: the per-pixel maths of `ARMagicTextures` (ARMagicVfx.swift, incl. the No.038
  bubble / glint / iceShard / petal sprites);
* layers:   the spec table of `ARMagicVfxBuilder.spec` + the emission table of `MagicVfxCore`;
* scale:    the 迫力 slider factors (size ×scale, density 1+0.6·(scale−1), speed, spread,
  stretch, alpha guard) from `MagicVfxCore`;
* before:   the 1.0.2 look — No.037 layered fire/wind/water at 標準 (1.0×) and the old
  `SCNSphere` path of `WorldMagicCore` for bubble / ice / petals.

    python3 tools/lab/ar_vfx_max_preview.py --out downloads/ar-magic-vfx-max
"""
import argparse
import importlib.util
import math
import pathlib
import random
import sys

import numpy as np
from PIL import Image, ImageDraw

HERE = pathlib.Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location('ar_vfx_preview', HERE / 'ar_vfx_preview.py')
base = importlib.util.module_from_spec(spec)
spec.loader.exec_module(base)

SCALE_MIN, SCALE_MAX, SCALE_STANDARD, SCALE_DEFAULT = 0.5, 2.0, 1.0, 2.0


def size_scale(s):
    return min(SCALE_MAX, max(SCALE_MIN, s))


def density_scale(s):
    return 1 + 0.6 * (size_scale(s) - 1)


def alpha_scale(s):
    s = size_scale(s)
    return 1.0 if s <= 1 else 1 / (1 + 0.25 * (s - 1))


def speed_scale(s):
    return 1 + 0.15 * (size_scale(s) - 1)


def spread_scale(s):
    return 1 + 0.35 * (size_scale(s) - 1)


def stretch_scale(s):
    return 1 + 0.35 * (size_scale(s) - 1)


# --------------------------------------------------------------------------- No.038 textures

def tex_bubble(seed=1.9):
    def fn(px, py):
        r = np.sqrt(px * px + py * py)
        rim = np.exp(-((r - 0.40) / 0.055) ** 2)
        film = 0.06 + 0.10 * base._clamp01(1 - r / 0.42)
        n = base._fbm(px * 4.0 + seed, py * 4.0 + seed * 1.7)
        ang = np.arctan2(py, px)
        swirl = 0.55 + 0.45 * np.sin(ang * 2.0 + r * 14.0 + seed + n * 4.0)
        edge = base._clamp01((0.46 - r) / 0.05)
        alpha = base._clamp01(rim * 0.95 + film * (0.5 + 0.5 * swirl) + 0.05 * base._clamp01(1 - r / 0.42)) * edge
        irid = base._ramp(base._clamp01(r / 0.42 + 0.14 * np.sin(ang * 3.0 + seed)), [
            (0.0, (0.78, 0.95, 1.0)), (0.45, (0.72, 1.0, 0.92)),
            (0.72, (0.92, 0.78, 1.0)), (1.0, (1.0, 0.80, 0.92))])
        sp = np.exp(-((px + 0.15) ** 2 + (py - 0.17) ** 2) / 0.006)
        rim_hot = np.exp(-((r - 0.38) / 0.035) ** 2) * 0.45
        rgb = base._mix(irid, np.array([1.0, 1.0, 1.0]), base._clamp01(sp + rim_hot * base._clamp01(0.5 - px * 1.2)))
        return rgb[..., 0], rgb[..., 1], rgb[..., 2], base._clamp01(alpha) * 0.92
    return base.make_image(128, fn)


def tex_glint():
    def fn(px, py):
        r = np.sqrt(px * px + py * py)
        ray_x = np.exp(-(py / 0.045) ** 2) * base._clamp01(1 - np.abs(px) / 0.46) ** 1.6
        ray_y = np.exp(-(px / 0.045) ** 2) * base._clamp01(1 - np.abs(py) / 0.46) ** 1.6
        diag = (np.exp(-((px - py) / 0.05) ** 2) + np.exp(-((px + py) / 0.05) ** 2)) * base._clamp01(1 - r / 0.30) ** 2.0 * 0.35
        core = base._clamp01(1 - r / 0.11) ** 2.2
        alpha = base._clamp01(np.maximum(ray_x, ray_y) + diag + core)
        rgb = base._mix(np.array([1.0, 0.98, 0.9]), np.array([1.0, 1.0, 1.0]), base._clamp01(core + np.maximum(ray_x, ray_y)))
        return rgb[..., 0], rgb[..., 1], rgb[..., 2], alpha
    return base.make_image(64, fn)


def tex_ice_shard():
    def fn(px, py):
        v = base._clamp01((py + 0.46) / 0.92)
        w = 0.15 * np.sin(np.pi * base._clamp01(0.10 + 0.90 * v))
        sway = 0.04 * np.sin(v * 6.0 + 1.2)
        u = np.abs(px - sway) / np.maximum(0.012, w)
        body = base._clamp01(1 - u) ** 0.9 * base._smooth(0.0, 0.10, v) * (1 - base._smooth(0.86, 1.0, v))
        facet = 0.62 + 0.38 * np.where(u < 0.5, 1.0, 0.72) + 0.08 * np.sin(v * 18.0)
        ridge = np.exp(-(u / 0.12) ** 2) * 0.35
        alpha = base._clamp01(body * facet + body * ridge) * 0.95
        rgb = base._mix(np.array([0.40, 0.78, 1.0]), np.array([0.97, 0.995, 1.0]),
                        base._clamp01(body * ridge * 1.6 + base._clamp01(1 - u) ** 3 * 0.55))
        return rgb[..., 0], rgb[..., 1], rgb[..., 2], alpha
    return base.make_image(128, fn)


def tex_petal(seed=0.7):
    def fn(px, py):
        v = base._clamp01((py + 0.44) / 0.88)
        bulge = np.sin(np.pi * base._clamp01(0.18 + 0.82 * v))
        taper = np.maximum(0, 1 - v) ** 0.5
        half_w = np.maximum(0.02, 0.26 * (np.maximum(0.05, bulge * taper) + 0.02))
        sway = 0.04 * np.sin(v * 4.2 + seed)
        u = np.abs(px - sway) / half_w
        edge = base._clamp01(1 - u) ** 1.1
        torn = 0.80 + 0.20 * base._fbm(px * 5.0 + seed, py * 5.0 + seed * 1.3)
        notch = 1 - 0.45 * np.exp(-(px / 0.045) ** 2) * base._smooth(0.72, 1.0, v)
        alpha = base._clamp01(edge * torn * notch) * base._smooth(0.0, 0.08, v) * 0.95
        shade = 0.78 + 0.22 * np.sin(v * 6.5 + seed * 2.0)
        c = base._mix(np.array([0.86, 0.16, 0.42]), np.array([1.0, 0.86, 0.93]),
                      base._clamp01(edge ** 1.4 * 0.55 + (1 - v) * 0.35))
        return c[..., 0] * shade, c[..., 1] * shade, c[..., 2] * shade, base._clamp01(alpha)
    return base.make_image(128, fn)


# --------------------------------------------------------------------------- specs (mirror)

def specs():
    sp = dict(base.specs())
    sp.update({
        # BUBBLE (1)
        (1, 'film'): dict(tex='bubble', life=1.15, life_var=0.35, size=0.30, size_var=0.10,
                          size_curve=[0.10, 0.24, 0.38, 0.48], opacity=[0, 0.92, 0.72, 0],
                          op_times=[0, 0.15, 0.65, 1], vel=1.05, vel_var=0.5, spread=20,
                          acc=(0.15, 0.55, 0), damping=0.5, stretch=1, blend='alpha', angle_var=40,
                          spin=30, spin_var=40, color=(0.94, 0.99, 1.0),
                          ramp=None, ramp_times=None, rate=18, exp=0.85),
        (1, 'globules'): dict(tex='bubble', life=0.80, life_var=0.30, size=0.11, size_var=0.05,
                              size_curve=[0.06, 0.12, 0.18, 0.22], opacity=[0, 0.85, 0.6, 0],
                              op_times=[0, 0.18, 0.62, 1], vel=1.6, vel_var=0.7, spread=26,
                              acc=(0.15, 0.65, 0), damping=0.55, stretch=1, blend='alpha', angle_var=180,
                              spin=45, spin_var=60, color=(0.80, 0.96, 1.0),
                              ramp=None, ramp_times=None, rate=46, exp=0.90),
        (1, 'glints'): dict(tex='glint', life=0.60, life_var=0.25, size=0.06, size_var=0.028,
                            size_curve=[0.03, 0.075, 0.05, 0.02], opacity=[0, 1, 0.8, 0],
                            op_times=[0, 0.2, 0.6, 1], vel=1.8, vel_var=0.9, spread=30,
                            acc=(0.12, 0.5, 0), damping=0.6, stretch=1, blend='additive', angle_var=180,
                            spin=90, spin_var=120, color=(1.0, 1.0, 1.0),
                            ramp=[(1.0, 1.0, 1.0), (0.72, 0.98, 1.0), (1.0, 0.72, 0.92)],
                            ramp_times=[0, 0.55, 1], rate=46, exp=1.0),
        (1, 'mist_w'): dict(tex='mist', life=1.10, life_var=0.35, size=0.26, size_var=0.08,
                            size_curve=[0.16, 0.36, 0.58, 0.66], opacity=[0, 0.42, 0.30, 0],
                            op_times=[0, 0.25, 0.65, 1], vel=1.3, vel_var=0.5, spread=24,
                            acc=(0.12, 0.45, 0), damping=0.9, stretch=1, blend='alpha', angle_var=180,
                            spin=14, spin_var=14, color=(0.82, 0.95, 1.0), ramp=None, ramp_times=None,
                            rate=16, exp=1.1),
        # ICE (3)
        (3, 'shards'): dict(tex='ice_shard', life=0.55, life_var=0.22, size=0.17, size_var=0.06,
                            size_curve=[0.10, 0.22, 0.28, 0.12], opacity=[1, 0.95, 0.62, 0],
                            op_times=[0, 0.28, 0.68, 1], vel=3.1, vel_var=1.1, spread=15,
                            acc=(0.25, -0.5, 0), damping=0.3, stretch=1.5, blend='additive', angle_var=360,
                            spin=200, spin_var=220, color=(1.0, 1.0, 1.0),
                            ramp=[(1.0, 1.0, 1.0), (0.72, 0.94, 1.0), (0.28, 0.66, 1.0)],
                            ramp_times=[0, 0.5, 1], rate=60, exp=0.85),
        (3, 'core'): dict(tex='core_jet', life=0.14, life_var=0.05, size=0.19, size_var=0.05,
                          size_curve=[0.15, 0.13, 0.05], opacity=[1, 0.95, 0], op_times=[0, 0.55, 1],
                          vel=2.6, vel_var=0.6, spread=6, acc=(0.2, -0.2, 0), damping=0.45, stretch=1,
                          blend='additive', angle_var=18, spin=0, spin_var=0, color=(0.94, 0.99, 1.0),
                          ramp=[(1.0, 1.0, 1.0), (0.74, 0.93, 1.0), (0.42, 0.76, 1.0)],
                          ramp_times=[0, 0.55, 1], rate=70, exp=0.95),
        (3, 'snow'): dict(tex='glint', life=0.95, life_var=0.35, size=0.06, size_var=0.03,
                          size_curve=[0.04, 0.07, 0.05, 0.015], opacity=[0, 1, 0.85, 0],
                          op_times=[0, 0.12, 0.6, 1], vel=2.0, vel_var=0.9, spread=28,
                          acc=(0.2, -0.45, 0), damping=0.65, stretch=1, blend='additive', angle_var=180,
                          spin=110, spin_var=140, color=(1.0, 1.0, 1.0),
                          ramp=[(1.0, 1.0, 1.0), (0.72, 0.94, 1.0), (0.36, 0.72, 1.0)],
                          ramp_times=[0, 0.5, 1], rate=55, exp=1.0),
        (3, 'mist_w'): dict(tex='mist', life=1.10, life_var=0.35, size=0.27, size_var=0.08,
                            size_curve=[0.16, 0.38, 0.60, 0.68], opacity=[0, 0.40, 0.28, 0],
                            op_times=[0, 0.25, 0.65, 1], vel=1.4, vel_var=0.5, spread=22,
                            acc=(0.1, -0.45, 0), damping=1.0, stretch=1, blend='alpha', angle_var=180,
                            spin=12, spin_var=12, color=(0.76, 0.90, 1.0), ramp=None, ramp_times=None,
                            rate=24, exp=1.1),
        # PETALS (5)
        (5, 'petals'): dict(tex='petal', life=1.15, life_var=0.40, size=0.13, size_var=0.05,
                            size_curve=[0.10, 0.15, 0.18, 0.12], opacity=[0, 1, 1, 0],
                            op_times=[0, 0.08, 0.72, 1], vel=1.7, vel_var=0.9, spread=32,
                            acc=(0.15, -0.28, 0), damping=0.55, stretch=1, blend='alpha', angle_var=360,
                            spin=220, spin_var=240, color=(1.0, 1.0, 1.0), ramp=None, ramp_times=None,
                            rate=48, exp=0.85),
        (5, 'ribbons'): dict(tex='ribbon', life=0.70, life_var=0.28, size=0.14, size_var=0.05,
                             size_curve=[0.09, 0.16, 0.20, 0.11], opacity=[0, 0.85, 0.55, 0],
                             op_times=[0, 0.18, 0.6, 1], vel=2.2, vel_var=0.9, spread=16,
                             acc=(0.35, 0.05, 0), damping=0.2, stretch=3.6, blend='alpha', angle_var=10,
                             spin=0, spin_var=0, color=(1.0, 0.88, 0.94),
                             ramp=[(1.0, 0.96, 0.98), (1.0, 0.70, 0.84), (0.96, 0.42, 0.66), (0.86, 0.30, 0.56)],
                             ramp_times=[0, 0.3, 0.7, 1], rate=40, exp=0.90),
        (5, 'sparkles'): dict(tex='glint', life=0.65, life_var=0.28, size=0.055, size_var=0.028,
                              size_curve=[0.03, 0.075, 0.05, 0.015], opacity=[0, 1, 0.85, 0],
                              op_times=[0, 0.15, 0.6, 1], vel=1.9, vel_var=0.9, spread=30,
                              acc=(0.15, -0.1, 0), damping=0.55, stretch=1, blend='additive', angle_var=180,
                              spin=90, spin_var=120, color=(1.0, 1.0, 1.0),
                              ramp=[(1.0, 1.0, 0.92), (1.0, 0.78, 0.88), (1.0, 0.52, 0.74)],
                              ramp_times=[0, 0.5, 1], rate=46, exp=1.0),
        (5, 'mist_w'): dict(tex='mist', life=1.10, life_var=0.35, size=0.28, size_var=0.08,
                            size_curve=[0.16, 0.38, 0.60, 0.68], opacity=[0, 0.38, 0.26, 0],
                            op_times=[0, 0.25, 0.65, 1], vel=1.35, vel_var=0.5, spread=24,
                            acc=(0.12, 0.3, 0), damping=0.95, stretch=1, blend='alpha', angle_var=180,
                            spin=14, spin_var=14, color=(1.0, 0.82, 0.90), ramp=None, ramp_times=None,
                            rate=18, exp=1.1),
    })
    return sp


ORDER = {
    0: ['ribbons', 'rings', 'mist_w', 'debris'],
    1: ['film', 'globules', 'glints', 'mist_w'],
    2: ['core', 'flame', 'smoke', 'sparks'],
    3: ['shards', 'core', 'snow', 'mist_w'],
    4: ['jet', 'foam', 'droplets', 'mist_w'],
    5: ['petals', 'ribbons', 'sparkles', 'mist_w'],
}

EFFECT_NAMES = {0: 'WIND', 1: 'BUBBLE', 2: 'FIRE', 3: 'ICE', 4: 'WATER', 5: 'PETALS'}
EFFECT_FILES = {0: 'wind', 1: 'bubble', 2: 'fire', 3: 'ice', 4: 'water', 5: 'petals'}

TEX = {}


def simulate_after(effect, frames, width, height, mouth, scale_px, scale=SCALE_STANDARD, target=base.TARGET_POWER, seed=11):
    """Layered look at the given 迫力 slider scale (same maths as MagicVfxCore factors)."""
    rng = random.Random(seed + effect)
    sp = specs()
    size_f = size_scale(scale)
    dens = density_scale(scale)
    alpha_f = alpha_scale(scale)
    speed_f = speed_scale(scale)
    spread_f = spread_scale(scale)
    stretch_f = stretch_scale(scale)
    names = ORDER[effect]
    states = {n: [] for n in names}
    carry = {n: 0.0 for n in names}
    canvases = []
    dt = 1.0 / 120.0
    t = 0.0
    power = 0.0
    next_out = sorted(frames)
    while next_out:
        while t < next_out[0] - 1e-9:
            power += (target - power) * min(1.0, dt * 18.0)
            for n in names:
                s = sp[(effect, n)]
                rate = base.birth_rate(s, power) * dens
                carry[n] += rate * dt
                while carry[n] >= 1.0:
                    carry[n] -= 1.0
                    ang = math.radians(rng.uniform(-s['spread'] * spread_f, s['spread'] * spread_f))
                    speed = (s['vel'] + rng.uniform(-0.5, 0.5) * s['vel_var']) * speed_f
                    life = max(0.02, s['life'] + rng.uniform(-0.5, 0.5) * s['life_var'])
                    size = s['size'] + rng.uniform(-0.5, 0.5) * s['size_var']
                    states[n].append(dict(x=0.0, y=0.0, vx=math.cos(ang) * speed,
                                          vy=math.sin(ang) * speed, age=0.0, life=life, size=size,
                                          ang=math.radians(rng.uniform(-s['angle_var'], s['angle_var'])),
                                          spin=math.radians(s['spin'] + rng.uniform(-0.5, 0.5) * s['spin_var'])))
                for p in states[n]:
                    p['age'] += dt
                    p['vy'] += s['acc'][1] * dt
                    p['vx'] += s['acc'][0] * dt
                    k = math.exp(-s['damping'] * dt * 2.2)
                    p['vx'] *= k
                    p['vy'] *= k
                    p['x'] += p['vx'] * dt
                    p['y'] += p['vy'] * dt
                    p['ang'] += p['spin'] * dt
                states[n] = [p for p in states[n] if p['age'] < p['life']]
            t += dt
        canvas = np.zeros((height, width, 3), np.float32)
        for n in names:
            s = sp[(effect, n)]
            tex = TEX[s['tex']]
            for p in states[n]:
                f = p['age'] / p['life']
                op = base.curve_value(s['opacity'], s['op_times'], f) * alpha_f
                if op <= 0.004:
                    continue
                size = (base.curve_value(s['size_curve'], None, f) if s['size_curve'] else p['size']) * size_f
                rc = base.curve_value(s['ramp'], s['ramp_times'], f) if s['ramp'] else None
                spr = base.tinted(tex, s['color'], rc)
                sx = mouth[0] + p['x'] * scale_px
                sy = mouth[1] - p['y'] * scale_px
                px_size = max(1.0, size * scale_px)
                stretch = s['stretch'] * (stretch_f if s['stretch'] > 1.01 else 1.0)
                if stretch > 1.01:
                    spd = math.hypot(p['vx'], p['vy'])
                    if spd > 1e-4:
                        angle = math.degrees(math.atan2(p['vy'], p['vx']))
                        draw_w, draw_h = px_size, px_size * stretch
                        rot = angle - 90.0
                    else:
                        draw_w, draw_h, rot = px_size, px_size * stretch, 0.0
                else:
                    draw_w = draw_h = px_size
                    rot = -math.degrees(p['ang'])
                base.composite(canvas, spr, sx, sy, draw_w, draw_h, rot, op, s['blend'] == 'additive')
        canvases.append(canvas)
        next_out.pop(0)
    return canvases


def simulate_before(effect, frames, width, height, mouth, scale_px, target=base.TARGET_POWER):
    """The 1.0.2 look: fire/wind/water layered at 標準 (No.037), bubble/ice/petals as spheres."""
    if effect in (0, 2, 4):
        return simulate_after(effect, frames, width, height, mouth, scale_px, scale=SCALE_STANDARD, target=target)
    return base.simulate_before(effect, frames, width, height, mouth, scale_px, target=target)


def row_sheet(out_path, effect, frames, cell_w, cell_h, mouth, scale_px, scale, bg_kind, title, f_title, f_small):
    before = simulate_before(effect, frames, cell_w, cell_h, mouth, scale_px)
    after = simulate_after(effect, frames, cell_w, cell_h, mouth, scale_px, scale=scale)
    cells = before + after
    labels = ['BEFORE 1.0.2  t=%.2fs' % t for t in frames] + ['AFTER MAX (200%%)  t=%.2fs' % t for t in frames]
    sheet = base.compose_panel(cells, len(frames), cell_w, cell_h, labels, bg_kind, f_title, f_small, title=title)
    d = ImageDraw.Draw(sheet)
    d.text((8, 22), 'BEFORE', fill=(255, 170, 90), font=base.load_font(15, True))
    d.text((8, 22 + cell_h), 'AFTER MAX', fill=(120, 230, 255), font=base.load_font(15, True))
    sheet.save(out_path)
    return sheet


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--out', default='downloads/ar-magic-vfx-max')
    args = ap.parse_args()
    out = pathlib.Path(args.out)
    out.mkdir(parents=True, exist_ok=True)

    TEX.update({
        'flame': base.tex_flame(), 'core_jet': base.tex_core_jet(), 'smoke': base.tex_smoke(),
        'ember': base.tex_ember(), 'ribbon': base.tex_ribbon(), 'ring': base.tex_ring(),
        'mist': base.tex_mist(), 'foam': base.tex_foam(), 'water_jet': base.tex_water_jet(),
        'droplet': base.tex_droplet(), 'leaf': base.tex_leaf(),
        'bubble': tex_bubble(), 'glint': tex_glint(), 'ice_shard': tex_ice_shard(), 'petal': tex_petal(),
    })

    cell_w, cell_h = 420, 380
    scale_px = 210.0
    mouth = (74.0, 286.0)
    frames = [0.30, 0.55, 0.90]
    f_title = base.load_font(20, True)
    f_small = base.load_font(13)
    overview_rows = []
    for effect in (0, 1, 2, 3, 4, 5):
        name = EFFECT_NAMES[effect]
        title = 'No.038 %s - BEFORE: 1.0.2 look  |  AFTER: MAX (200%%) - power slider: x2 size, x1.6 density - desktop simulation' % name
        p = out / ('%s_before_after_max.png' % EFFECT_FILES[effect])
        sheet = row_sheet(p, effect, frames, cell_w, cell_h, mouth, scale_px, SCALE_DEFAULT, 'dark', title, f_title, f_small)
        overview_rows.append(sheet)
        print('wrote', p)

    # combined all-six contact sheet (downscaled)
    w = max(s.width for s in overview_rows)
    h = sum(s.height for s in overview_rows)
    overview = Image.new('RGB', (w, h), (8, 10, 14))
    y = 0
    for s in overview_rows:
        overview.paste(s, (0, y))
        y += s.height
    overview = overview.resize((w * 2 // 3, h * 2 // 3), Image.LANCZOS)
    overview.save(out / 'all6_before_after_max.png')
    overview.save(out / 'all6_before_after_max.jpg', quality=90)
    print('wrote', out / 'all6_before_after_max.png')

    # 迫力 slider states on fire: 50% / 100% / 200%
    slider_cells = []
    for s in (0.5, 1.0, 2.0):
        slider_cells.append(simulate_after(2, [0.55], cell_w, cell_h, mouth, scale_px, scale=s)[0])
    labels = ['50% (Light)', '100% (Standard)', '200% (MAX)']
    sheet = base.compose_panel(slider_cells, 3, cell_w, cell_h, labels, 'dark', f_title, f_small,
                               title='No.038 power slider on FIRE - 50% / 100% / 200% (desktop simulation)')
    sheet.save(out / 'slider_fire_50_100_200.png')
    print('wrote', out / 'slider_fire_50_100_200.png')


if __name__ == '__main__':
    main()
