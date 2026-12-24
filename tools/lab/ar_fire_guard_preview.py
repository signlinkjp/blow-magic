#!/usr/bin/env python3
"""No.040 desktop preview: AR MAGIC!! fire coverage guard — BEFORE (Build 23) vs AFTER (Build 24).

NOT a device render. This projects the same numbers the SceneKit rig runs (`MagicVfxCore` layer
table + `ARMagicVfx` specs/curves/textures + `ARPlacementPolicy` placement) through a perspective
camera at the AR mouth distance, so the Build 23 "screen full of fire" and the No.040 bound can
be compared with numbers and pictures:

* placement: anchor 1.05 m ahead, 1.10 m below the lens (frontDistance / frontDrop), content
  scale = scale(kind, 0.95) × frontPresence = 0.45 × 0.95 × 1.35; mouth at normalised model
  (0.32, 0.70, 0) — the model is normalised to ~1 unit tall; 上下の向き +20° like the recording;
* camera: portrait 588×1280 like the user's recording, vertical FOV 64°, tilted 42° down so the
  anchor lands where it did in the recording;
* layers: fire's five SceneKit systems (core / flame / halo / smoke / sparks) with the 迫力
  slider at MAX (2.0), 炎の大きさ T-Rex 標準 (1.80), power → 0.75 while the cast button is held;
* before = Build 23 (No.039): flame + halo take size 2.0 × flame 1.8, halo 60/s, velocity 3.0,
  damping 0.35;
* after = No.040: bounded fire gain (`MagicVfxCore.fireLayerGain`: flame (1+0.30·(s−1))·(1+0.30·(flame−1))
  capped 1.70, halo 0.60× of it), LIVE's a^2.6 tongue fade + warm ramp, lighter halo (36/s, 0.42 s,
  0.60× opacity) and a shorter reach (velocity 2.4 / damping 0.62).

    python3 tools/lab/ar_fire_guard_preview.py --out downloads/ar-magic-vfx-fire-guard
"""
import argparse
import importlib.util
import json
import math
import pathlib
import random

import numpy as np
from PIL import Image, ImageDraw

HERE = pathlib.Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location('ar_vfx_preview', HERE / 'ar_vfx_preview.py')
base = importlib.util.module_from_spec(spec)
spec.loader.exec_module(base)

W, H = 588, 1280
VFOV_DEG = 64.0
FOCAL = (H / 2.0) / math.tan(math.radians(VFOV_DEG / 2.0))
CAM_TILT_DEG = 42.0
FRONT_DISTANCE, FRONT_DROP = 1.05, 1.10
USER_SCALE, PRESENCE = 0.95, 1.35
KIND_SCALE = 0.45
CONTENT_SCALE = KIND_SCALE * USER_SCALE * PRESENCE
MOUTH_LOCAL = (0.32, 0.70, 0.0)   # normalised model: feet y=0, ~1 unit tall, forward +X
PITCH_DEG = 20.0
POWER_TARGET = 0.75

SCALE_MAX = 2.0
FLAME_TREX = 1.80


def size_scale(s):
    return min(2.0, max(0.5, s))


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


# --------------------------------------------------------------------------- No.040 gain (mirror)

FIRE_SIZE_SLOPE = 0.30
FIRE_FLAME_SLOPE = 0.30
FIRE_HALO_GAIN = 0.60
FIRE_MAX_SIZE_GAIN = 1.70


def fire_gain_before(name, s, flame):
    return flame if name in ('flame', 'halo') else 1.0


def fire_gain_after(name, s, flame):
    if name not in ('flame', 'halo'):
        return 1.0
    g = min(FIRE_MAX_SIZE_GAIN, (1 + FIRE_SIZE_SLOPE * (size_scale(s) - 1)) * (1 + FIRE_FLAME_SLOPE * (flame - 1)))
    return g * FIRE_HALO_GAIN if name == 'halo' else g


# --------------------------------------------------------------------------- textures (mirror)

def tex_fire_glow():
    tint = (1.00, 0.56, 0.16)
    core = 0.50

    def fn(px, py):
        t = np.minimum(1.0, np.sqrt(px * px + py * py) / 0.5)
        return np.full_like(px, tint[0]), np.full_like(px, tint[1]), np.full_like(px, tint[2]), core * (1 - t) ** 2.2
    return base.make_image(128, fn)


TEXTURES = None


def textures():
    global TEXTURES
    if TEXTURES is None:
        TEXTURES = {
            'core_jet': base.tex_core_jet(),
            'flame': base.tex_flame(2.7),
            'smoke': base.tex_smoke(1.3),
            'ember': base.tex_ember(),
            'fire_glow': tex_fire_glow(),
        }
    return TEXTURES


# --------------------------------------------------------------------------- fire specs (mirror)

def specs_before():
    sp = dict(base.specs())
    sp[(2, 'halo')] = dict(tex='fire_glow', life=0.58, life_var=0.22, size=0.30, size_var=0.09,
                           size_curve=[0.22, 0.48, 0.67, 0.39], opacity=[0.54, 0.23, 0.04, 0],
                           op_times=[0, 0.35, 0.72, 1], vel=3.0, vel_var=0.8, spread=20,
                           acc=(0.2, 1.5, 0), damping=0.35, stretch=1, blend='additive', angle_var=180,
                           spin=0, spin_var=0, color=(1.00, 0.56, 0.16), ramp=None, ramp_times=None,
                           rate=60, exp=0.95)
    return {k: v for k, v in sp.items() if k[0] == 2}


def specs_after():
    sp = specs_before()
    sp[(2, 'halo')].update(life=0.42, size=0.30, size_curve=[0.22, 0.48, 0.67, 0.39],
                           opacity=[0.32, 0.14, 0.024, 0], op_times=[0, 0.35, 0.72, 1],
                           vel=2.4, damping=0.62, rate=36)
    sp[(2, 'flame')].update(vel=2.4, damping=0.62,
                            opacity=[0.92, 0.45, 0.17, 0.04, 0],
                            op_times=[0, 0.25, 0.5, 0.75, 1],
                            ramp=[(1.0, 0.86, 0.52), (1.0, 0.70, 0.28), (0.88, 0.40, 0.14), (0.50, 0.20, 0.12)])
    sp[(2, 'smoke')].update(vel=1.5, damping=0.9)
    sp[(2, 'core')].update(vel=2.0, damping=0.8)
    return sp


NAMES = ['core', 'flame', 'halo', 'smoke', 'sparks']


# --------------------------------------------------------------------------- camera / projection

def make_basis():
    t = math.radians(CAM_TILT_DEG)
    up = np.array([0.0, math.cos(t), math.sin(t)])
    fwd = np.array([0.0, -math.sin(t), math.cos(t)])
    right = np.array([1.0, 0.0, 0.0])
    return right, up, fwd


def anchor_world():
    # camera sits at the origin of world coords here; anchor = horizontal forward 1.05 m, 1.10 m down
    return np.array([0.0, -FRONT_DROP, FRONT_DISTANCE])


def content_axes():
    """Content node orientation in world: local +X faces the camera (frontYaw), pitch about local Z."""
    p = math.radians(PITCH_DEG)
    # local X toward the camera (world -Z), local Y up, local Z = X × Y
    x0 = np.array([0.0, 0.0, -1.0])
    y0 = np.array([0.0, 1.0, 0.0])
    z0 = np.cross(x0, y0)
    # pitch: +X toward +Y around local Z
    ax = x0 * math.cos(p) + y0 * math.sin(p)
    ay = y0 * math.cos(p) - x0 * math.sin(p)
    return ax, ay, z0


def project(points, basis, anchor, axes):
    """local model-space points (N,3) → (screen_x, screen_y, depth)."""
    right, up, fwd = basis
    ax, ay, az = axes
    local = np.asarray(points, float)
    world = anchor[None, :] + CONTENT_SCALE * (local[:, 0:1] * ax[None, :] + local[:, 1:2] * ay[None, :] + local[:, 2:3] * az[None, :])
    cx = world @ right
    cy = world @ up
    cz = world @ fwd
    depth = np.maximum(cz, 0.05)
    sx = W / 2.0 + FOCAL * cx / depth
    sy = H / 2.0 - FOCAL * cy / depth
    return sx, sy, cz


# --------------------------------------------------------------------------- simulation

def simulate(frames, gain_fn, sp, rate_mul=None, seed=7):
    rng = random.Random(seed)
    tex = textures()
    basis, = (make_basis(),)
    anchor = anchor_world()
    axes = content_axes()

    s = SCALE_MAX
    flame = FLAME_TREX
    size_f = size_scale(s)
    dens = density_scale(s)
    alpha_f = alpha_scale(s)
    speed_f = speed_scale(s)
    spread_f = spread_scale(s)

    states = {n: [] for n in NAMES}
    carry = {n: 0.0 for n in NAMES}
    dt = 1.0 / 240.0
    t = 0.0
    power = 0.0
    out = {}
    targets = sorted(frames)
    idx = 0

    while idx < len(targets):
        while t < targets[idx] - 1e-9:
            power += (POWER_TARGET - power) * min(1.0, dt * 18.0)
            for n in NAMES:
                sd = sp[(2, n)]
                rate = sd['rate'] * dens * (min(1.0, power) ** sd['exp']) if power > 0.02 else 0.0
                if rate_mul and n in rate_mul:
                    rate *= rate_mul[n]
                carry[n] += rate * dt
                while carry[n] >= 1.0:
                    carry[n] -= 1.0
                    ang = math.radians(rng.uniform(-sd['spread'] * spread_f, sd['spread'] * spread_f))
                    speed = (sd['vel'] + rng.uniform(-0.5, 0.5) * sd['vel_var']) * speed_f
                    life = max(0.02, sd['life'] + rng.uniform(-0.5, 0.5) * sd['life_var'])
                    size = sd['size'] + rng.uniform(-0.5, 0.5) * sd['size_var']
                    states[n].append(dict(x=0.0, y=0.0, vx=math.cos(ang) * speed, vy=math.sin(ang) * speed,
                                          age=0.0, life=life, size=size,
                                          ang=math.radians(rng.uniform(-sd['angle_var'], sd['angle_var'])),
                                          spin=math.radians(sd['spin'] + rng.uniform(-0.5, 0.5) * sd['spin_var'])))
                for p in states[n]:
                    p['age'] += dt
                    p['vy'] += sd['acc'][1] * dt
                    p['vx'] += sd['acc'][0] * dt
                    k = math.exp(-sd['damping'] * dt * 2.2)
                    p['vx'] *= k
                    p['vy'] *= k
                    p['x'] += p['vx'] * dt
                    p['y'] += p['vy'] * dt
                    p['ang'] += p['spin'] * dt
                states[n] = [p for p in states[n] if p['age'] < p['life']]
            t += dt

        canvas = np.zeros((H, W, 3), np.float32)
        # draw order: alpha-blended smoke first, then additive layers by depth
        scores = []
        for n in NAMES:
            sd = sp[(2, n)]
            g = gain_fn(n, s, flame)
            if not states[n]:
                continue
            pts = np.array([[p['x'], p['y'], 0.0] for p in states[n]])
            sx, sy, cz = project(pts, basis, anchor, axes)
            for i, p in enumerate(states[n]):
                f = p['age'] / p['life']
                op = base.curve_value(sd['opacity'], sd['op_times'], f) * alpha_f
                if op <= 0.004:
                    continue
                size_local = (base.curve_value(sd['size_curve'], None, f) if sd['size_curve'] else p['size']) * size_f * g
                size_world = size_local * CONTENT_SCALE
                depth = max(0.05, cz[i])
                px = size_world * FOCAL / depth
                rc = base.curve_value(sd['ramp'], sd['ramp_times'], f) if sd['ramp'] else None
                spr = base.tinted(tex[sd['tex']], sd['color'], rc)
                add = sd['blend'] == 'additive'
                scores.append((depth, n, i, px, float(sx[i]), float(sy[i]), op, spr, add, float(p['ang'])))
        # alpha layers (smoke) first, then additive far→near
        alpha_layers = sorted([z for z in scores if not z[8]], key=lambda z: -z[0])
        add_layers = sorted([z for z in scores if z[8]], key=lambda z: -z[0])
        for (_d, _n, _i, px, cx, cy, op, spr, add, ang) in alpha_layers + add_layers:
            base.composite(canvas, spr, cx, cy, max(1.0, px), max(1.0, px), -math.degrees(ang), op, add)
        out[targets[idx]] = canvas
        idx += 1
    return out


# --------------------------------------------------------------------------- scene / metrics / sheet

def background():
    yy = np.linspace(0, 1, H)[:, None]
    xx = np.linspace(0, 1, W)[None, :]
    bg = np.zeros((H, W, 3), np.float32)
    bg[..., 0] = 0.62 - 0.14 * yy + 0.03 * xx
    bg[..., 1] = 0.58 - 0.14 * yy + 0.03 * xx
    bg[..., 2] = 0.52 - 0.12 * yy + 0.02 * xx
    # a dark "creature" block near the mouth position so "is the creature visible" can be judged
    basis = make_basis()
    anchor = anchor_world()
    axes = content_axes()
    head = np.array([[0.32, 0.70, 0.0], [0.05, 0.40, 0.15], [0.05, 0.40, -0.15], [0.10, 0.98, 0.0]])
    sx, sy, cz = project(head, basis, anchor, axes)
    img = Image.fromarray((np.clip(bg, 0, 1) * 255).astype(np.uint8))
    d = ImageDraw.Draw(img)
    xs, ys = sx, sy
    # body/head silhouette polygon in screen space
    poly = [(xs[0], ys[0]), (xs[1], ys[1]), (xs[2], ys[2]), (xs[3], ys[3])]
    d.polygon([(float(x), float(y)) for x, y in poly], fill=(52, 50, 46))
    return np.asarray(img).astype(np.float32) / 255.0, (float(xs[0]), float(ys[0]))


def metrics(layer):
    lum = layer.mean(axis=2)
    total = lum.size
    return dict(
        bright_50=round(float((lum >= 0.50).mean()), 4),
        saturated_97=round(float((lum >= 0.97).mean()), 4),
        mean_add=round(float(lum.mean()), 4),
        p95_add=round(float(np.percentile(lum, 95)), 4),
    )


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--out', default=str(HERE.parent.parent / 'downloads/ar-magic-vfx-fire-guard'))
    args = ap.parse_args()
    out = pathlib.Path(args.out)
    out.mkdir(parents=True, exist_ok=True)

    frames = [0.10, 0.20, 0.30, 0.45, 0.60, 0.85]
    before = simulate(frames, fire_gain_before, specs_before())
    after = simulate(frames, fire_gain_after, specs_after())

    bg, mouth_px = background()

    def comp(layer):
        img = np.clip(bg + layer, 0, 1)
        return Image.fromarray((img * 255).astype(np.uint8))

    cell_w, cell_h = 294, 640
    cols = len(frames)
    sheet = Image.new('RGB', (cell_w * cols, cell_h * 2 + 26), (14, 16, 20))
    for i, t in enumerate(frames):
        sheet.paste(comp(before[t]).resize((cell_w, cell_h), Image.LANCZOS), (i * cell_w, 26))
        sheet.paste(comp(after[t]).resize((cell_w, cell_h), Image.LANCZOS), (i * cell_w, 26 + cell_h))
    d = ImageDraw.Draw(sheet)
    d.text((8, 6), 'BEFORE  Build 23 (No.039): MAX 200% x T-Rex flame 1.80 x presence 1.35 + halo 60/s  —  AR fire at the mouth (~1 m)',
           fill=(255, 170, 90), font=base.load_font(13, True))
    d.text((8, 26 + cell_h + 6), 'AFTER  Build 24 (No.040): bounded fire gain / lighter halo / shorter reach',
           fill=(120, 230, 255), font=base.load_font(13, True))
    for i, t in enumerate(frames):
        d.text((i * cell_w + 6, 12), 't=%.2fs' % t, fill=(230, 230, 230), font=base.load_font(12, False))
    sheet.save(out / 'fire_guard_before_after.png')

    report = {
        'gains': {
            'build23_flame_MAX_trex': round(FLAME_TREX * SCALE_MAX, 4),
            'build24_flame_MAX_trex': round(fire_gain_after('flame', SCALE_MAX, FLAME_TREX), 4),
            'build24_flame_MAX_trex_large': round(fire_gain_after('flame', SCALE_MAX, 2.34), 4),
            'build24_flame_MAX_dragon': round(fire_gain_after('flame', SCALE_MAX, 1.0), 4),
            'build24_halo_MAX_trex': round(fire_gain_after('halo', SCALE_MAX, FLAME_TREX), 4),
            'build23_halo_MAX_trex': round(fire_gain_before('halo', SCALE_MAX, FLAME_TREX), 4),
        },
        'assumptions': {
            'screen': [W, H], 'vfov_deg': VFOV_DEG, 'camera_tilt_deg': CAM_TILT_DEG,
            'anchor': ['frontDistance 1.05 m ahead', 'frontDrop 1.10 m below', 'content scale 0.45 x 0.95 x 1.35 = %.4f' % CONTENT_SCALE],
            'mouth_local': list(MOUTH_LOCAL), 'pitch_deg': PITCH_DEG,
            'power_target': POWER_TARGET, 'scale': SCALE_MAX, 'flame': FLAME_TREX,
            'note': 'desktop projection, not a device render; damping = exp(-damping*dt*2.2) as in ar_vfx_preview.py',
        },
        'before_peak': None, 'after_peak': None, 'frames': {},
    }
    for label, data in (('before', before), ('after', after)):
        report['frames'][label] = {('%.2f' % t): metrics(data[t]) for t in frames}
        report[label + '_peak'] = max((metrics(data[t]) for t in frames), key=lambda m: m['bright_50'])
    (out / 'fire_guard_metrics.json').write_text(json.dumps(report, indent=2))
    print(json.dumps(report, indent=2))

    # simple side-by-side of the peak frames
    bt = max(frames, key=lambda t: metrics(before[t])['bright_50'])
    at = max(frames, key=lambda t: metrics(after[t])['bright_50'])
    pair = Image.new('RGB', (W * 2 + 8, H), (14, 16, 20))
    pair.paste(comp(before[bt]), (0, 0))
    pair.paste(comp(after[at]), (W + 8, 0))
    pair.save(out / 'fire_guard_peak_pair.png')


if __name__ == '__main__':
    main()
