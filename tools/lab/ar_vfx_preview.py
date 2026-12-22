#!/usr/bin/env python3
"""No.037 desktop preview: AR fire / wind / water — Before (sphere sprites) vs After (layers).

NOT a device render. This runs the same numbers as the shipping code on the desktop so the
layered SceneKit look (textures, layer sizes, speeds, opacity/size/colour curves, the sphere
baseline of `WorldMagicCore`) can be judged without a phone:

* textures: the per-pixel maths of `ARMagicTextures` (ios/BlowMagic/ARMagicVfx.swift);
* layers:    the spec table of `ARMagicVfxBuilder.spec` + the emission table of `MagicVfxCore`;
* before:    `WorldMagicCore.step` (spheres: radius/opacity/colour/position formulas);
* light:     `MagicVfxCore.mouthGlow` vs the old `650 * power^2` omni (the "zebra" culprit).

    python3 tools/lab/ar_vfx_preview.py --out downloads/ar-magic-vfx
"""
import argparse
import math
import pathlib
import random

import numpy as np
from PIL import Image, ImageDraw, ImageFont

TARGET_POWER = 0.78


# --------------------------------------------------------------------------- noise (mirror)

def _hash(x, y):
    v = np.sin(x * 127.1 + y * 311.7) * 43758.5453
    return v - np.floor(v)


def _noise(x, y):
    ix, iy = np.floor(x), np.floor(y)
    fx, fy = x - ix, y - iy
    ux, uy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
    a, b = _hash(ix, iy), _hash(ix + 1, iy)
    c, d = _hash(ix, iy + 1), _hash(ix + 1, iy + 1)
    return (a * (1 - ux) + b * ux) * (1 - uy) + (c * (1 - ux) + d * ux) * uy


def _fbm(x, y):
    return (0.56 * _noise(x, y) + 0.28 * _noise(x * 2.03 + 5.1, y * 2.03 + 1.7)
            + 0.16 * _noise(x * 4.11 + 2.3, y * 4.11 + 9.2))


def _clamp01(v):
    return np.clip(v, 0.0, 1.0)


def _smooth(a, b, x):
    t = _clamp01((x - a) / max(1e-9, b - a))
    return t * t * (3 - 2 * t)


def grid(n):
    ys, xs = np.mgrid[0:n, 0:n]
    px = (xs + 0.5 - n / 2) / n
    py = (n / 2 - ys - 0.5) / n
    return px, py


def _mix(a, b, t):
    t = t[..., None] if isinstance(t, np.ndarray) else t
    return a * (1 - t) + b * t


def _ramp(v, stops):
    out = np.zeros(v.shape + (3,), np.float64)
    out[:] = stops[-1][1]
    for i in range(len(stops) - 1):
        a0, c0 = stops[i]
        a1, c1 = stops[i + 1]
        t = _clamp01((v - a0) / max(1e-9, a1 - a0))[..., None]
        m = ((v >= a0) & (v <= a1))[..., None]
        out = np.where(m, np.array(c0) * (1 - t) + np.array(c1) * t, out)
    return out


# --------------------------------------------------------------------------- textures (mirror)

def make_image(n, fn):
    px, py = grid(n)
    r, g, b, a = fn(px, py)
    rgb = np.dstack([_clamp01(r), _clamp01(g), _clamp01(b)]).astype(np.float32)
    alpha = _clamp01(a).astype(np.float32)
    return rgb, alpha


def tex_flame(seed=2.7):
    def fn(px, py):
        v = _clamp01((py + 0.42) / 0.88)
        bulge = np.sin(np.pi * _clamp01(0.22 + 0.78 * v))
        taper = np.maximum(0, 1 - v) ** 0.55
        half_w = np.maximum(0.02, 0.30 * (np.maximum(0.05, bulge * taper) + 0.02))
        sway = 0.09 * np.sin(v * 5.0 + seed * 2.1) * v + 0.05 * (_fbm(v * 4.0 + seed, seed * 1.3) - 0.5) * v
        u = np.abs(px - sway) / half_w
        edge = _clamp01(1 - u) ** 1.35
        torn = 0.55 + 0.45 * _fbm(px * 6.0 + seed * 3.0, py * 5.0 + seed * 1.9)
        fade = _smooth(0.0, 0.08, v) * (1 - _smooth(0.82, 1.0, v) * 0.55)
        alpha = _clamp01(edge * torn * fade) * 0.95
        heat = _ramp(v, [(0.0, (1.0, 0.98, 0.90)), (0.25, (1.0, 0.86, 0.36)), (0.55, (1.0, 0.47, 0.09)),
                         (0.85, (0.72, 0.16, 0.04)), (1.0, (0.45, 0.08, 0.03))])
        core_r = np.sqrt((px * 1.5) ** 2 + (py + 0.26) ** 2)
        core = _clamp01(1 - core_r / 0.30) ** 2.0
        rgb = _mix(heat, np.array([1.0, 0.96, 0.84]), core)
        return rgb[..., 0], rgb[..., 1], rgb[..., 2], alpha
    return make_image(128, fn)


def tex_core_jet():
    def fn(px, py):
        v = _clamp01((py + 0.45) / 0.90)
        w = 0.085 * (0.5 + 0.5 * np.sin(np.pi * (0.15 + 0.85 * v)))
        u = np.abs(px) / np.maximum(0.01, w)
        core = _clamp01(1 - u)
        alpha = core ** 1.5 * _smooth(0.0, 0.06, v) * (1 - _smooth(0.8, 1.0, v)) * (0.85 + 0.15 * _fbm(px * 7 + 1.3, py * 6))
        rgb = _mix(np.array([1.0, 0.80, 0.32]), np.array([1.0, 0.99, 0.92]), core ** 1.2)
        return rgb[..., 0], rgb[..., 1], rgb[..., 2], _clamp01(alpha) * 0.95
    return make_image(128, fn)


def tex_smoke(seed=1.3):
    def fn(px, py):
        r = np.sqrt(px * px + py * py)
        warp = _fbm(px * 2.2 + seed * 3.7, py * 2.2 + seed * 1.3) - 0.5
        dens = _fbm(px * 3.1 + warp * 1.8 + seed * 1.7, py * 3.1 - warp * 1.1 + seed * 2.9)
        body = _clamp01(1 - r / 0.47) ** 1.15
        billow = _smooth(0.30, 0.82, dens)
        alpha = _clamp01(body * (0.30 + 0.85 * billow)) * 0.86
        grey = 0.07 + 0.30 * dens * (0.35 + 0.65 * body)
        return grey, grey * 0.97, grey * 0.95, alpha
    return make_image(128, fn)


def tex_ember():
    def fn(px, py):
        r = np.sqrt(px * px + py * py)
        alpha = _clamp01(1 - r / 0.30) ** 2.2
        rgb = _mix(np.array([1.0, 0.52, 0.12]), np.array([1.0, 0.98, 0.86]), _clamp01(1 - r / 0.10))
        return rgb[..., 0], rgb[..., 1], rgb[..., 2], alpha
    return make_image(64, fn)


def tex_ribbon(seed=1.7):
    def fn(px, py):
        v = _clamp01(py + 0.5)
        bend = 0.035 * np.sin(v * 5.2 + seed) - 0.03 * np.sin(v * 3.0)
        x = np.abs(px - bend) / 0.095
        core = _clamp01(1 - x) ** 1.3
        ends = _smooth(0.0, 0.10, v) * (1 - _smooth(0.80, 1.0, v))
        ragged = 0.62 + 0.38 * _fbm(px * 8.0 + seed, py * 5.0 + seed * 2.0)
        alpha = _clamp01(core * ends * ragged) * 0.72
        rgb = _mix(np.array([0.55, 0.86, 1.0]), np.array([0.95, 0.99, 1.0]), core ** 1.5)
        return rgb[..., 0], rgb[..., 1], rgb[..., 2], alpha
    return make_image(128, fn)


def tex_ring(seed=2.3):
    def fn(px, py):
        r = np.sqrt(px * px + py * py)
        ang = np.arctan2(py, px)
        band = np.exp(-((r - 0.36) / 0.085) ** 2)
        band2 = np.exp(-((r - 0.24) / 0.045) ** 2) * 0.60
        spiral = 0.55 + 0.45 * np.sin(3.0 * ang + 15.0 * r + seed)
        grain = 0.68 + 0.32 * _fbm(px * 5.0 + seed, py * 5.0 + seed * 1.7)
        alpha = _clamp01((band + band2) * spiral * grain) * 0.90
        rgb = _mix(np.array([0.95, 0.99, 1.0]), np.array([0.55, 0.82, 1.0]), _clamp01(r / 0.5))
        return rgb[..., 0], rgb[..., 1], rgb[..., 2], alpha
    return make_image(256, fn)


def tex_mist(seed=0.9):
    def fn(px, py):
        r = np.sqrt(px * px + py * py)
        body = _clamp01(1 - r / 0.47) ** 1.45
        n = _fbm(px * 3.5 + seed, py * 3.5 + seed * 2.3)
        cloud = 0.45 + 0.55 * n
        wisp = 0.75 + 0.25 * np.sin((px + py) * 9.0 + seed)
        alpha = _clamp01(body * cloud * wisp) * 0.55
        rgb = _mix(np.array([0.72, 0.88, 1.0]), np.array([0.92, 0.97, 1.0]), _clamp01(n))
        return rgb[..., 0], rgb[..., 1], rgb[..., 2], alpha
    return make_image(128, fn)


def tex_foam(seed=1.1):
    def fn(px, py):
        r = np.sqrt(px * px + py * py)
        body = _clamp01(1 - r / 0.46) ** 0.9
        n = _fbm(px * 7.0 + seed, py * 7.0 + seed * 1.7)
        bubbles = _smooth(0.42, 0.72, n)
        holes = _smooth(0.62, 0.80, _fbm(px * 13.0 + 4.0, py * 13.0 + seed))
        alpha = _clamp01(body * (0.20 + 0.85 * bubbles) * (1 - 0.45 * holes)) * 0.92
        rgb = _mix(np.array([0.86, 0.95, 1.0]), np.array([1.0, 1.0, 1.0]), bubbles)
        return rgb[..., 0], rgb[..., 1], rgb[..., 2], alpha
    return make_image(128, fn)


def tex_water_jet():
    def fn(px, py):
        v = _clamp01((py + 0.47) / 0.94)
        w = 0.10 * (0.45 + 0.55 * np.sin(np.pi * (0.12 + 0.88 * v)))
        core = _clamp01(1 - np.abs(px) / np.maximum(0.01, w)) ** 1.25
        ends = _smooth(0.0, 0.05, v) * (1 - _smooth(0.86, 1.0, v))
        ragged = 0.72 + 0.28 * _fbm(px * 8.0, py * 6.0 + 2.0)
        alpha = _clamp01(core * ends * ragged) * 0.92
        rgb = _mix(np.array([0.30, 0.72, 1.0]), np.array([0.95, 0.99, 1.0]), core ** 1.3)
        return rgb[..., 0], rgb[..., 1], rgb[..., 2], alpha
    return make_image(128, fn)


def tex_droplet():
    def fn(px, py):
        r = np.sqrt((px * 1.15) ** 2 + py ** 2)
        bead = _clamp01(1 - r / 0.34) ** 1.6
        rim = np.exp(-((r - 0.28) / 0.055) ** 2) * 0.45
        spec = np.exp(-((px + 0.075) ** 2 + (py - 0.10) ** 2) / 0.0032)
        alpha = _clamp01(bead + rim * 0.5 + spec * 0.9)
        rgb = _mix(np.array([0.25, 0.62, 1.0]), np.array([0.95, 0.99, 1.0]), _clamp01(1 - r / 0.34) ** 1.25)
        return rgb[..., 0], rgb[..., 1], rgb[..., 2], alpha
    return make_image(64, fn)


def tex_leaf():
    def fn(px, py):
        u = px * 0.70710678 + py * 0.70710678
        v = -px * 0.70710678 + py * 0.70710678
        q = (u / 0.32) ** 2 + (v / 0.15) ** 2
        blade = _clamp01((1 - q) * 2.4)
        vein = np.exp(-(v / 0.022) ** 2) * 0.35
        shade = 0.55 + 0.45 * _clamp01(0.5 - v * 2.2)
        base = np.dstack([0.46 * shade, 0.55 * shade, 0.22 * shade])
        rgb = _mix(base, np.array([0.20, 0.26, 0.10]), vein)
        return rgb[..., 0], rgb[..., 1], rgb[..., 2], _clamp01(blade * 0.95)
    return make_image(64, fn)


# --------------------------------------------------------------------------- layer specs (mirror)

def specs():
    return {
        # FIRE
        (2, 'core'): dict(tex='core_jet', life=0.11, life_var=0.04, size=0.15, size_var=0.05,
                          size_curve=[0.13, 0.11, 0.05], opacity=[1, 0.95, 0], op_times=[0, 0.55, 1],
                          vel=2.2, vel_var=0.6, spread=7, acc=(0, 0.5, 0), damping=0.5, stretch=1,
                          blend='additive', angle_var=20, spin=0, spin_var=0,
                          color=(1.0, 0.97, 0.86), ramp=[(1.0, 0.98, 0.88), (1.0, 0.86, 0.45), (1.0, 0.55, 0.15)],
                          ramp_times=[0, 0.55, 1], rate=90, exp=1.0),
        (2, 'flame'): dict(tex='flame', life=0.62, life_var=0.24, size=0.30, size_var=0.11,
                           size_curve=[0.16, 0.34, 0.48, 0.28], opacity=[0.95, 0.85, 0.55, 0],
                           op_times=[0, 0.35, 0.72, 1], vel=3.0, vel_var=0.8, spread=20,
                           acc=(0.2, 1.5, 0), damping=0.35, stretch=1, blend='additive', angle_var=14,
                           spin=40, spin_var=50, color=(1.0, 1.0, 1.0),
                           ramp=[(1.0, 1.0, 1.0), (1.0, 0.93, 0.82), (0.86, 0.55, 0.42), (0.55, 0.35, 0.30)],
                           ramp_times=[0, 0.28, 0.68, 1], rate=95, exp=0.9),
        (2, 'smoke'): dict(tex='smoke', life=0.95, life_var=0.35, size=0.24, size_var=0.10,
                           size_curve=[0.16, 0.36, 0.56, 0.66], opacity=[0, 0.66, 0.50, 0],
                           op_times=[0, 0.18, 0.65, 1], vel=1.8, vel_var=0.5, spread=24,
                           acc=(0.25, 1.5, 0), damping=0.45, stretch=1, blend='alpha', angle_var=180,
                           spin=40, spin_var=50, color=(0.22, 0.21, 0.21), ramp=None, ramp_times=None,
                           rate=34, exp=1.2),
        (2, 'sparks'): dict(tex='ember', life=0.70, life_var=0.35, size=0.044, size_var=0.022,
                            size_curve=[0.05, 0.04, 0.014], opacity=[1, 0.95, 0], op_times=[0, 0.6, 1],
                            vel=3.0, vel_var=1.3, spread=30, acc=(0.6, 1.1, 0), damping=0.4, stretch=2.8,
                            blend='additive', angle_var=0, spin=0, spin_var=0,
                            color=(1.0, 0.9, 0.55),
                            ramp=[(1.0, 0.97, 0.80), (1.0, 0.65, 0.22), (0.85, 0.2, 0.05)],
                            ramp_times=[0, 0.5, 1], rate=50, exp=1.1),
        # WIND
        (0, 'ribbons'): dict(tex='ribbon', life=0.55, life_var=0.25, size=0.15, size_var=0.05,
                             size_curve=[0.10, 0.17, 0.22, 0.13], opacity=[0, 0.85, 0.5, 0],
                             op_times=[0, 0.18, 0.6, 1], vel=4.2, vel_var=1.3, spread=8,
                             acc=(0.5, 0.12, 0), damping=0.15, stretch=5.2, blend='alpha', angle_var=8,
                             spin=0, spin_var=0, color=(0.92, 0.98, 1.0),
                             ramp=[(0.98, 1.0, 1.0), (0.78, 0.94, 1.0), (0.55, 0.85, 1.0), (0.45, 0.75, 0.95)],
                             ramp_times=[0, 0.3, 0.7, 1], rate=52, exp=0.85),
        (0, 'rings'): dict(tex='ring', life=0.55, life_var=0.10, size=0.34, size_var=0.0,
                           size_curve=[0.10, 0.36, 0.62, 0.74], opacity=[0, 0.85, 0.55, 0],
                           op_times=[0, 0.14, 0.58, 1], vel=1.9, vel_var=0.25, spread=0,
                           acc=(0.3, 0, 0), damping=0.25, stretch=1, blend='additive', angle_var=180,
                           spin=240, spin_var=60, color=(0.82, 0.95, 1.0),
                           ramp=[(0.95, 1.0, 1.0), (0.72, 0.92, 1.0), (0.55, 0.82, 1.0)],
                           ramp_times=[0, 0.5, 1], rate=6.5, exp=0.8),
        (0, 'mist_w'): dict(tex='mist', life=0.90, life_var=0.30, size=0.28, size_var=0.08,
                            size_curve=[0.16, 0.34, 0.52, 0.58], opacity=[0, 0.40, 0.30, 0],
                            op_times=[0, 0.25, 0.65, 1], vel=2.0, vel_var=0.6, spread=18,
                            acc=(0.2, 0.15, 0), damping=0.9, stretch=1, blend='alpha', angle_var=180,
                            spin=15, spin_var=15, color=(0.80, 0.91, 1.0), ramp=None, ramp_times=None,
                            rate=26, exp=1.1),
        (0, 'debris'): dict(tex='leaf', life=0.75, life_var=0.30, size=0.055, size_var=0.030,
                            size_curve=None, opacity=[0, 1, 1, 0], op_times=[0, 0.08, 0.75, 1],
                            vel=2.6, vel_var=1.0, spread=28, acc=(0.1, -0.45, 0), damping=0.35,
                            stretch=1, blend='alpha', angle_var=360, spin=360, spin_var=300,
                            color=(1.0, 1.0, 1.0), ramp=None, ramp_times=None, rate=12, exp=1.0),
        # WATER
        (4, 'jet'): dict(tex='water_jet', life=0.34, life_var=0.08, size=0.13, size_var=0.03,
                         size_curve=[0.07, 0.15, 0.19, 0.13], opacity=[0.95, 0.85, 0.45, 0],
                         op_times=[0, 0.35, 0.75, 1], vel=3.0, vel_var=0.5, spread=4.5,
                         acc=(0.2, -1.0, 0), damping=0.12, stretch=4.8, blend='alpha', angle_var=5,
                         spin=0, spin_var=0, color=(0.85, 0.95, 1.0),
                         ramp=[(0.95, 0.99, 1.0), (0.55, 0.85, 1.0), (0.12, 0.50, 0.92), (0.05, 0.30, 0.72)],
                         ramp_times=[0, 0.35, 0.72, 1], rate=110, exp=0.8),
        (4, 'foam'): dict(tex='foam', life=0.50, life_var=0.20, size=0.14, size_var=0.06,
                          size_curve=[0.08, 0.18, 0.27, 0.30], opacity=[0, 0.85, 0.65, 0],
                          op_times=[0, 0.15, 0.6, 1], vel=2.4, vel_var=0.7, spread=15,
                          acc=(0.1, -1.2, 0), damping=0.45, stretch=1, blend='alpha', angle_var=360,
                          spin=90, spin_var=70, color=(1.0, 1.0, 1.0), ramp=None, ramp_times=None,
                          rate=54, exp=1.0),
        (4, 'droplets'): dict(tex='droplet', life=0.85, life_var=0.30, size=0.048, size_var=0.030,
                              size_curve=None, opacity=[1, 0.92, 0], op_times=[0, 0.62, 1],
                              vel=2.6, vel_var=1.3, spread=24, acc=(0.15, -3.2, 0), damping=0.1,
                              stretch=2.4, blend='additive', angle_var=0, spin=0, spin_var=0,
                              color=(0.80, 0.95, 1.0),
                              ramp=[(0.95, 1.0, 1.0), (0.55, 0.88, 1.0), (0.15, 0.55, 0.95)],
                              ramp_times=[0, 0.55, 1], rate=56, exp=1.0),
        (4, 'mist_w'): dict(tex='mist', life=1.00, life_var=0.30, size=0.26, size_var=0.08,
                            size_curve=[0.16, 0.38, 0.60, 0.68], opacity=[0, 0.34, 0.26, 0],
                            op_times=[0, 0.25, 0.65, 1], vel=1.5, vel_var=0.5, spread=22,
                            acc=(0.1, -0.5, 0), damping=1.1, stretch=1, blend='alpha', angle_var=180,
                            spin=12, spin_var=12, color=(0.78, 0.92, 1.0), ramp=None, ramp_times=None,
                            rate=24, exp=1.1),
    }


ORDER = {2: ['core', 'flame', 'smoke', 'sparks'],
         0: ['ribbons', 'rings', 'mist_w', 'debris'],
         4: ['jet', 'foam', 'droplets', 'mist_w']}


def birth_rate(spec, power):
    if not (power > 0.02):
        return 0.0
    return spec['rate'] * (min(1.0, power) ** spec['exp'])


# --------------------------------------------------------------------------- rendering helpers

def curve_value(values, times, t):
    if t <= 0:
        return values[0]
    if t >= 1:
        return values[-1]
    if times is None:
        n = len(values)
        times = [i / (n - 1) for i in range(n)]
    for i in range(len(values) - 1):
        if t <= times[i + 1]:
            span = max(1e-9, times[i + 1] - times[i])
            k = (t - times[i]) / span
            if isinstance(values[0], tuple):
                return tuple(values[i][c] + (values[i + 1][c] - values[i][c]) * k for c in range(3))
            return values[i] + (values[i + 1] - values[i]) * k
    return values[-1]


def composite(canvas, sprite_rgba, cx, cy, w, h, angle_deg, opacity, additive):
    """canvas float HxWx3; sprite_rgba: straight rgb + alpha float HxWx4."""
    hh, ww = sprite_rgba.shape[:2]
    img = Image.fromarray((_clamp01(sprite_rgba) * 255).astype(np.uint8), 'RGBA')
    w = max(1, int(round(w)))
    h = max(1, int(round(h)))
    img = img.resize((w, h), Image.BILINEAR)
    if abs(angle_deg) > 0.3:
        img = img.rotate(angle_deg, resample=Image.BILINEAR, expand=True)
    a = np.asarray(img).astype(np.float32) / 255.0
    ih, iw = a.shape[:2]
    x0, y0 = int(round(cx - iw / 2)), int(round(cy - ih / 2))
    cx0, cy0 = max(0, x0), max(0, y0)
    cx1, cy1 = min(canvas.shape[1], x0 + iw), min(canvas.shape[0], y0 + ih)
    if cx1 <= cx0 or cy1 <= cy0:
        return
    part = a[cy0 - y0:cy1 - y0, cx0 - x0:cx1 - x0]
    rgb = part[..., :3]
    alpha = (part[..., 3:4] * opacity).astype(np.float32)
    dst = canvas[cy0:cy1, cx0:cx1]
    if additive:
        dst += rgb * alpha
    else:
        dst *= (1 - alpha)
        dst += rgb * alpha


# sprite cache in a tinted form --------------------------------------------------------------

def tinted(texture, color, ramp_color):
    rgb, alpha = texture
    c = np.array(color, np.float32)
    if ramp_color is not None:
        c = c * np.array(ramp_color, np.float32)
    return np.dstack([_clamp01(rgb * c), alpha]).astype(np.float32)


# --------------------------------------------------------------------------- AFTER simulation

def simulate_after(effect, frames, width, height, mouth, scale_px, target=TARGET_POWER, seed=11):
    """Returns a list of float canvases (one per requested time) with the layered look."""
    rng = random.Random(seed + effect)
    sp = specs()
    textures = {k: v for k, v in TEX.items()}
    order = ORDER[effect]
    names = [n for n in order]
    states = {n: [] for n in names}
    carry = {n: 0.0 for n in names}
    canvases = []
    dt = 1.0 / 120.0
    t = 0.0
    power = 0.0
    max_t = max(frames)
    next_out = sorted(frames)
    # precompute canvas size growth
    while next_out:
        while t < next_out[0] - 1e-9:
            power += (target - power) * min(1.0, dt * 18.0)
            for n in names:
                s = sp[(effect, n)]
                rate = birth_rate(s, power)
                carry[n] += rate * dt
                while carry[n] >= 1.0:
                    carry[n] -= 1.0
                    ang = math.radians(rng.uniform(-s['spread'], s['spread']))
                    speed = s['vel'] + rng.uniform(-0.5, 0.5) * s['vel_var']
                    life = max(0.02, s['life'] + rng.uniform(-0.5, 0.5) * s['life_var'])
                    size = s['size'] + rng.uniform(-0.5, 0.5) * s['size_var']
                    states[n].append(dict(x=0.0, y=0.0, vx=math.cos(ang) * speed,
                                          vy=math.sin(ang) * speed, age=0.0, life=life, size=size,
                                          ang=math.radians(rng.uniform(-s['angle_var'], s['angle_var'])),
                                          spin=math.radians(s['spin'] + rng.uniform(-0.5, 0.5) * s['spin_var']),
                                          zoff=rng.uniform(-0.12, 0.12)))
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
        # draw frame
        canvas = np.zeros((height, width, 3), np.float32)
        # additive layers first, then alpha layers on top? SceneKit sorts per system; draw
        # additive glow layers under alpha layers for a close match (rings/glow first).
        draw_order = names
        for n in draw_order:
            s = sp[(effect, n)]
            tex = textures[s['tex']]
            for p in states[n]:
                f = p['age'] / p['life']
                op = curve_value(s['opacity'], s['op_times'], f)
                if op <= 0.004:
                    continue
                size = curve_value(s['size_curve'], None, f) if s['size_curve'] else p['size']
                rc = curve_value(s['ramp'], s['ramp_times'], f) if s['ramp'] else None
                spr = tinted(tex, s['color'], rc)
                sx = mouth[0] + p['x'] * scale_px
                sy = mouth[1] - p['y'] * scale_px
                px_size = max(1.0, size * scale_px)
                stretch = s['stretch']
                if stretch > 1.01:
                    spd = math.hypot(p['vx'], p['vy'])
                    if spd > 1e-4:
                        # elongated along motion: the sprite's long axis is its height, so the
                        # drawn height grows by stretch and the sprite turns to face the motion
                        angle = math.degrees(math.atan2(p['vy'], p['vx']))
                        draw_w, draw_h = px_size, px_size * stretch
                        rot = angle - 90.0
                    else:
                        draw_w, draw_h, rot = px_size, px_size * stretch, 0.0
                else:
                    draw_w = draw_h = px_size
                    rot = -math.degrees(p['ang'])  # image y is up; PIL rotate is CCW in screen
                    if n in ('smoke', 'mist_w', 'debris', 'foam'):
                        rot = -math.degrees(p['ang'])
                composite(canvas, spr, sx, sy, draw_w, draw_h, rot, op, s['blend'] == 'additive')
        canvases.append(canvas)
        next_out.pop(0)
    return canvases


# --------------------------------------------------------------------------- BEFORE simulation

WORLD_COLOR = {0: (0.74, 0.94, 1), 1: (0.55, 0.92, 1), 2: (1, 0.43, 0.08), 3: (0.38, 0.85, 1), 4: (0.12, 0.59, 1), 5: (1, 0.45, 0.68)}


def simulate_before(effect, frames, width, height, mouth, scale_px, target=TARGET_POWER):
    """WorldMagicCore.step + the old SCNSphere nodes (position/scale/opacity/colour)."""
    life = [0.55, 1.65, 0.7, 0.8, 0.65, 1.2][effect]
    speed_base = [2.7, 0.95, 3.5, 2.1, 2.8, 1.1][effect]
    rise_base = [0.08, 0.38, 0.24, 0.02, -0.48, 0.28][effect]
    serial = 0
    particles = []
    carry = 0.0
    t = 0.0
    power = 0.0
    dt = 1.0 / 120.0
    canvases = []
    next_out = sorted(frames)
    # pre-render one soft sphere sprite (radial shading like an emissive sphere)
    ss = 96
    yy, xx = np.mgrid[0:ss, 0:ss]
    nx = (xx + 0.5 - ss / 2) / (ss / 2)
    ny = (yy + 0.5 - ss / 2) / (ss / 2)
    rr = np.sqrt(nx * nx + ny * ny)
    disc = _clamp01(1 - rr) ** 0.35
    shade = 0.72 + 0.28 * _clamp01(1 - np.sqrt((nx + 0.3) ** 2 + (ny + 0.35) ** 2) / 0.9)
    while next_out:
        while t < next_out[0] - 1e-9:
            power += (target - power) * min(1.0, dt * (18.0 if target > power else 12.0))
            if power < 0.025:
                power = 0.0
            particles = [dict(p, age=p['age'] + dt) for p in particles]
            particles = [p for p in particles if p['age'] < p['ttl']]
            if power > 0.025:
                carry += dt * (12 + power * 44)
                count = min(96 - len(particles), int(carry))
                carry -= int(carry)
                for _ in range(max(0, count)):
                    serial = (serial + 1) % 1000000
                    n = ((serial * 73) % 101) / 100 - 0.5
                    v = ((serial * 37) % 97) / 96
                    particles.append(dict(
                        age=0.0, ttl=life,
                        speed=speed_base * (0.65 + power * 0.7),
                        rise=rise_base + n * 0.18, drift=n * (0.55 + power * 0.55),
                        radius=(0.035 + v * 0.045) * (0.8 + power * 0.5),
                        serial=serial, power_at_birth=power))
                for p in particles:
                    p['speed'] = speed_base * (0.65 + power * 0.7)
            t += dt
        canvas = np.zeros((height, width, 3), np.float32)
        rgb0 = np.array(WORLD_COLOR[effect], np.float32)
        for p in particles:
            age = p['age']
            travel = p['speed'] * age
            if effect == 0:
                swirl = 0.06 + 0.19 * age
                x = travel
                y = p['rise'] * age + math.sin(p['serial'] * 2.39996 + age * 18) * swirl
            elif effect == 2:
                x = travel
                y = p['rise'] * age + 0.38 * age * age
            elif effect == 4:
                x = travel
                y = p['rise'] * age - 0.55 * age * age
            else:
                x = travel
                y = p['rise'] * age
            rad = p['radius'] * (1 + age if effect == 2 else 1)
            sx = mouth[0] + x * scale_px
            sy = mouth[1] - y * scale_px
            rx = rad * scale_px * (2.4 if effect == 0 else 1.0)
            ry = rad * scale_px
            op = (1 - age / p['ttl']) * (0.58 if effect == 1 else 0.9)
            sprite = np.dstack([np.broadcast_to(rgb0, (ss, ss, 3)) * shade[..., None] / 0.85, disc * 0.95])
            composite(canvas, sprite.astype(np.float32), sx, sy, rx * 2, ry * 2, 0.0, op, additive=False)
        canvases.append(canvas)
        next_out.pop(0)
    return canvases


# --------------------------------------------------------------------------- sheet composition

BACKGROUNDS = {
    'dark': ((0.055, 0.085, 0.125), (0.085, 0.115, 0.155)),
    'bright': ((0.70, 0.65, 0.57), (0.80, 0.75, 0.66)),
}


def background(width, height, kind):
    top, bottom = BACKGROUNDS[kind]
    g = np.linspace(0, 1, height, dtype=np.float32)[:, None, None]
    a = np.array(top, np.float32)
    b = np.array(bottom, np.float32)
    img = np.broadcast_to(a * (1 - g) + b * g, (height, width, 3)).copy()
    # a few soft "room" blobs so the bright panel is not flat
    if kind == 'bright':
        rng = random.Random(5)
        for _ in range(14):
            cx, cy = rng.uniform(0, width), rng.uniform(0, height)
            r = rng.uniform(30, 110)
            yy, xx = np.mgrid[0:height, 0:width]
            mask = np.exp(-(((xx - cx) ** 2 + (yy - cy) ** 2) / (r * r))).astype(np.float32)
            tone = rng.uniform(-0.12, 0.10)
            img += mask[..., None] * np.array([tone, tone * 0.9, tone * 0.8], np.float32)
    return np.clip(img, 0, 1)


def compose_panel(cells, cols, cell_w, cell_h, labels, bg_kind, font, small_font, title=None):
    rows = (len(cells) + cols - 1) // cols
    top = 44 if title else 0
    label_w = 86
    sheet = Image.new('RGB', (label_w + cols * cell_w, top + rows * cell_h), (12, 15, 20))
    draw = ImageDraw.Draw(sheet)
    if title:
        draw.text((10, 10), title, fill=(235, 240, 250), font=font)
    for i, (canvas, label) in enumerate(zip(cells, labels)):
        r, c = divmod(i, cols)
        bg = background(cell_w, cell_h, bg_kind)
        img = np.clip(bg + canvas, 0, 1)
        tile = Image.fromarray((img * 255).astype(np.uint8), 'RGB')
        x0, y0 = label_w + c * cell_w, top + r * cell_h
        sheet.paste(tile, (x0, y0))
        draw.rectangle([x0, y0, x0 + cell_w - 1, y0 + cell_h - 1], outline=(40, 46, 56))
        # per-cell tag
        draw.rectangle([x0 + 6, y0 + 6, x0 + 6 + 8 * len(label) + 16, y0 + 26], fill=(10, 12, 16))
        draw.text((x0 + 12, y0 + 9), label, fill=(225, 232, 240), font=small_font)
    for r in range(rows):
        y = top + r * cell_h + cell_h // 2 - 8
        # row label lives in the left margin (first cell of the row carries it)
        pass
    return sheet


def load_font(size, bold=False):
    for path in ('/usr/share/fonts/truetype/dejavu/DejaVuSans%s.ttf' % ('-Bold' if bold else ''),
                 '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf'):
        if pathlib.Path(path).exists():
            return ImageFont.truetype(path, size)
    return ImageFont.load_default()


# --------------------------------------------------------------------------- light chart

def mouth_glow(effect, power, time):
    p = min(1.0, max(0.0, power)) if math.isfinite(power) else 0.0
    if p <= 0.001:
        return (1.0, 1.0, 1.0, 0.0)
    t = time
    fire_pulse = 0.86 + 0.10 * math.sin(t * 19.0) + 0.04 * math.sin(t * 43.0 + 1.1)
    wind_pulse = 0.92 + 0.08 * math.sin(t * 11.0)
    water_pulse = 0.88 + 0.10 * math.sin(t * 15.0 + 0.5) + 0.04 * math.sin(t * 31.0)
    base = p ** 1.5
    if effect == 2:
        return (1.00, 0.55, 0.20, min(96.0, 88 * base * fire_pulse))
    if effect == 0:
        return (0.78, 0.92, 1.00, min(96.0, 42 * base * wind_pulse))
    if effect == 4:
        return (0.62, 0.86, 1.00, min(96.0, 72 * base * water_pulse))
    if effect == 1:
        return (0.65, 0.90, 1.00, min(96.0, 44 * base))
    if effect == 3:
        return (0.48, 0.78, 1.00, min(96.0, 66 * base))
    return (1.00, 0.55, 0.75, min(96.0, 50 * base))


def light_chart(path):
    W, H = 980, 640
    img = Image.new('RGB', (W, H), (14, 18, 24))
    d = ImageDraw.Draw(img)
    f_title = load_font(22, True)
    f = load_font(15)
    f_small = load_font(13)
    d.text((20, 14), 'Mouth light (omni) - the T-Rex "zebra" fix (MagicVfxCore.mouthGlow)', fill=(235, 240, 250), font=f_title)
    ox, gw = 70, 520

    def panel(oy, gh, vmax, caption):
        d.rectangle([ox, oy, ox + gw, oy + gh], outline=(70, 80, 95))
        d.text((ox, oy - 18), caption, fill=(210, 220, 235), font=f)
        d.text((ox - 30, oy - 4), str(int(vmax)), fill=(170, 180, 190), font=f_small)
        d.text((ox - 16, oy + gh - 14), '0', fill=(170, 180, 190), font=f_small)
        d.text((ox - 4, oy + gh + 6), '0', fill=(170, 180, 190), font=f_small)
        d.text((ox + gw - 12, oy + gh + 6), '1.0', fill=(170, 180, 190), font=f_small)
        d.text((ox + gw // 2 - 40, oy + gh + 6), 'breath power 0 -> 1', fill=(170, 180, 190), font=f_small)

        def y_of(v):
            return oy + gh - int(gh * min(1.0, max(0.0, v) / vmax))

        def x_of(p):
            return ox + int(gw * p)
        return y_of, x_of

    # top panel: old vs new on the old scale
    y_of, x_of = panel(84, 250, 650.0, 'same scale as the old light (lumens)')
    old_pts = [(x_of(p / 200.0), y_of(650.0 * (p / 200.0) ** 2)) for p in range(201)]
    d.line(old_pts, fill=(230, 80, 80), width=3)
    d.text((ox + 150, 100), 'OLD: 650 x power^2  (clips PBR facets -> white/yellow zebra)', fill=(255, 120, 110), font=f)
    for eff, col in ((2, (255, 170, 60)), (4, (120, 200, 255)), (0, (190, 235, 255))):
        pts = [(x_of(p / 100.0), y_of(mouth_glow(eff, p / 100.0, 0.0)[3])) for p in range(101)]
        d.line(pts, fill=col, width=2)
    d.text((ox + 150, 150), 'NEW: all six effects stay near the floor of this scale (<= 96 lm cap)', fill=(255, 190, 90), font=f)

    # bottom panel: zoom on the new bounded glow
    y_of, x_of = panel(390, 190, 100.0, 'zoomed: the new bounded glow (lumens, with pulse band)')
    for eff, col, name in ((2, (255, 170, 60), 'fire <= 88'), (4, (120, 200, 255), 'water <= 72'),
                           (3, (150, 190, 255), 'ice <= 66'), (5, (255, 150, 190), 'petals <= 50'),
                           (1, (150, 220, 255), 'bubble <= 44'), (0, (190, 235, 255), 'wind <= 42')):
        hi, lo = [], []
        for i in range(101):
            p = i / 100.0
            vals = [mouth_glow(eff, p, t * 0.01)[3] for t in range(200)]
            hi.append((x_of(p), y_of(max(vals))))
            lo.append((x_of(p), y_of(min(vals))))
        d.line(hi, fill=col, width=2)
        d.line(lo, fill=col, width=1)
    d.line([(ox + 4, y_of(96)), (ox + gw, y_of(96))], fill=(120, 130, 150), width=1)
    d.text((ox + gw - 120, y_of(96) - 16), 'cap 96', fill=(160, 170, 190), font=f_small)

    # right legend
    lx = 640
    d.text((lx, 84), 'At full power (p = 1):', fill=(220, 230, 240), font=f)
    rows = [
        ('fire', (1.00, 0.55, 0.20), '<= 88 lm, warm orange, pulse +/-14%'),
        ('water', (0.62, 0.86, 1.00), '<= 72 lm, cool blue-white, pulse +/-14%'),
        ('wind', (0.78, 0.92, 1.00), '<= 42 lm, pale cyan, pulse +/-8%'),
        ('old', (1.00, 0.43, 0.09), '650 lm, no pulse, 7.4x the new cap'),
    ]
    y = 116
    for name, col, note in rows:
        d.rectangle([lx, y + 2, lx + 26, y + 24], fill=tuple(int(c * 255) for c in col), outline=(200, 200, 200))
        d.text((lx + 36, y + 3), name, fill=(235, 240, 250), font=f)
        d.text((lx + 36, y + 22), note, fill=(170, 180, 190), font=f_small)
        y += 58
    d.text((lx, 380), 'Attenuation: start 0.08 / end 1.4 (local) / falloff 2', fill=(170, 180, 190), font=f_small)
    d.text((lx, 400), 'Light sits 0.12 in front of the lips (+0.03 up).', fill=(170, 180, 190), font=f_small)
    d.text((lx, 420), 'Intensity only - colour + pulse live in MagicVfxCore.', fill=(170, 180, 190), font=f_small)
    d.text((lx, 452), 'Old: 650 * power^2 at the mouth, no cap.', fill=(255, 130, 120), font=f_small)
    d.text((lx, 472), 'New: cap 96 * power^1.5 * pulse, same lights briefly', fill=(255, 190, 90), font=f_small)
    d.text((lx, 492), 'the jaw and chest without clipping the scales.', fill=(255, 190, 90), font=f_small)
    img.save(path)


# --------------------------------------------------------------------------- main

TEX = {}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--out', default='downloads/ar-magic-vfx')
    args = ap.parse_args()
    out = pathlib.Path(args.out)
    out.mkdir(parents=True, exist_ok=True)

    TEX.update({
        'flame': tex_flame(), 'core_jet': tex_core_jet(), 'smoke': tex_smoke(), 'ember': tex_ember(),
        'ribbon': tex_ribbon(), 'ring': tex_ring(), 'mist': tex_mist(), 'foam': tex_foam(),
        'water_jet': tex_water_jet(), 'droplet': tex_droplet(), 'leaf': tex_leaf(),
    })

    cell_w, cell_h = 480, 420
    scale_px = 235.0
    mouth = (86.0, 318.0)
    frames = [0.30, 0.55, 0.90]
    f_title = load_font(22, True)
    f_small = load_font(14)

    names = {2: 'FIRE', 0: 'WIND', 4: 'WATER'}
    titles = {
        2: 'No.037 FIRE - BEFORE: orange SCNSphere trail (WorldMagicCore)  |  AFTER: 5-layer SceneKit (core / flame / smoke / sparks / mouth light) - desktop simulation',
        0: 'No.037 WIND - BEFORE: faint SCNSphere dots  |  AFTER: 4-layer SceneKit (ribbons / vortex rings / mist / debris) - desktop simulation',
        4: 'No.037 WATER - BEFORE: blue SCNSphere column  |  AFTER: 4-layer SceneKit (jet / foam / gravity droplets / mist) - desktop simulation',
    }
    for effect in (2, 0, 4):
        before = simulate_before(effect, frames, cell_w, cell_h, mouth, scale_px)
        after = simulate_after(effect, frames, cell_w, cell_h, mouth, scale_px)
        for bg_name in ('dark', 'bright'):
            cells = before + after
            labels = ['BEFORE  t=%.2fs' % t for t in frames] + ['AFTER  t=%.2fs' % t for t in frames]
            sheet = compose_panel(cells, 3, cell_w, cell_h, labels, bg_name, f_title, f_small, title=titles[effect])
            d = ImageDraw.Draw(sheet)
            d.text((8, 22), 'BEFORE', fill=(255, 170, 90), font=load_font(15, True))
            d.text((8, 22 + cell_h), 'AFTER', fill=(120, 230, 255), font=load_font(15, True))
            name = '%s_before_after_%s.png' % (names[effect].lower(), bg_name)
            sheet.save(out / name)
            print('wrote', out / name)

    light_chart(out / 'mouth_light_fix.png')
    print('wrote', out / 'mouth_light_fix.png')

    # combined overview (downscaled)
    panels = []
    for nm in ('fire', 'wind', 'water'):
        panels.append(Image.open(out / ('%s_before_after_dark.png' % nm)))
    w = max(p.width for p in panels)
    h = sum(p.height for p in panels)
    overview = Image.new('RGB', (w, h), (8, 10, 14))
    y = 0
    for p in panels:
        overview.paste(p, (0, y))
        y += p.height
    overview = overview.resize((w * 2 // 3, h * 2 // 3), Image.LANCZOS)
    overview.convert('RGB').save(out / 'overview_dark.jpg', quality=90)
    print('wrote', out / 'overview_dark.jpg')

    big = Image.open(out / 'fire_before_after_dark.png')
    big.save(out / 'fire_before_after_dark.jpg', quality=92)


if __name__ == '__main__':
    main()
