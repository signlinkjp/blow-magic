#!/usr/bin/env python3
"""No.043 desktop preview (Build 26):
  A) LIVE mouth position — where the magic leaves the creature before (Build 25) and after
     (Build 26 mouth tip) with the jaw wide open, for T-Rex and the Fire Dragon.
     Offline point-splat render of the shipped GLBs with the same skinning / idle clip / jaw
     hinge the app uses (not an app render).  Markers: red = Build 25 socket, green = Build 26
     mouth tip; arrow = head aim direction.
  B) AR fire palette — Build 25 (No.042 white/pale ramp) vs Build 26 (white-hot → bright yellow
     → natural orange → soft warm), reusing the No.040 SceneKit projection
     (`tools/lab/ar_fire_guard_preview.py`) with the LIVE firePuff / fireGlow / smoke sprites the
     rig uses since No.042, at 迫力 MAX 200% and 炎の大きさ 大, for T-Rex and the dragon.

    python3 tools/lab/ar_build26_preview.py --out downloads/ar-magic-build26-preview
"""
import argparse
import importlib.util
import json
import math
import pathlib
import struct
import sys

import numpy as np
from PIL import Image, ImageDraw

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parents[1]

spec = importlib.util.spec_from_file_location('ar_vfx_preview', HERE / 'ar_vfx_preview.py')
base = importlib.util.module_from_spec(spec)
spec.loader.exec_module(base)
spec2 = importlib.util.spec_from_file_location('ar_fire_guard_preview', HERE / 'ar_fire_guard_preview.py')
guard = importlib.util.module_from_spec(spec2)
spec2.loader.exec_module(guard)

# --------------------------------------------------------------------------- Part A: LIVE mouth

CT = {5120: ('b', 1), 5121: ('B', 1), 5122: ('h', 2), 5123: ('H', 2), 5125: ('I', 4), 5126: ('f', 4)}
NC = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4, 'MAT4': 16}

SPECS = {
    'trex': dict(glb=ROOT / 'assets/creaturelab/models/trex.glb', jaw='DEF-jaw', head='DEF-head',
                 sign=-1.0, max_deg=40.0, anim='01_Idle',
                 fwd=(-0.05449, 0.99797, -0.03283),
                 old_upper=(-0.01512, 0.17682, -0.02466), old_lower=(-0.01472, 0.12439, -0.00160),
                 new_upper=(-0.01011, 0.18516, -0.02010), new_lower=(-0.00760, 0.13157, -0.00115)),
    'fire-dragon': dict(glb=ROOT / 'assets/creaturelab/models/fire-dragon.glb', jaw='Jaw', head='Head',
                        sign=1.0, max_deg=32.0, anim='Idle',
                        fwd=(-0.00238, -0.16217, 0.98676),
                        old_upper=(-0.00071, -0.16042, 0.59593), old_lower=(0.00011, -0.19851, 0.38961),
                        new_upper=(-0.00241, -0.16402, 0.60338), new_lower=(-0.00435, -0.23364, 0.42262)),
}
LOWER_SHARE = 0.25


def load_glb(path):
    data = pathlib.Path(path).read_bytes()
    off, js, binary = 12, None, None
    while off < len(data):
        clen, ctype = struct.unpack_from('<II', data, off)
        off += 8
        chunk = data[off:off + clen]
        off += clen
        if ctype == 0x4E4F534A:
            js = json.loads(chunk)
        elif ctype == 0x004E4942:
            binary = chunk
    return js, binary


def accessor(g, b, index):
    a = g['accessors'][index]
    bv = g['bufferViews'][a['bufferView']]
    fmt, size = CT[a['componentType']]
    comps = NC[a['type']]
    start = bv.get('byteOffset', 0) + a.get('byteOffset', 0)
    stride = bv.get('byteStride') or size * comps
    out = np.zeros((a['count'], comps))
    for k in range(a['count']):
        out[k] = struct.unpack_from('<' + fmt * comps, b, start + k * stride)
    return out


def quat_matrix(q):
    x, y, z, w = q
    return np.array([
        [1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
        [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
        [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]], dtype=float)


def trs(node):
    m = np.eye(4)
    m[:3, :3] = quat_matrix(node.get('rotation', [0, 0, 0, 1])) * np.array(node.get('scale', [1, 1, 1]))[None, :]
    m[:3, 3] = node.get('translation', [0, 0, 0])
    return m


def axis_rotation(axis, degrees):
    a = np.array(axis, dtype=float)
    a /= np.linalg.norm(a)
    t = math.radians(degrees)
    c, s = math.cos(t), math.sin(t)
    x, y, z = a
    r = np.array([[c + x * x * (1 - c), x * y * (1 - c) - z * s, x * z * (1 - c) + y * s],
                  [y * x * (1 - c) + z * s, c + y * y * (1 - c), y * z * (1 - c) - x * s],
                  [z * x * (1 - c) - y * s, z * y * (1 - c) + x * s, c + z * z * (1 - c)]])
    m = np.eye(4)
    m[:3, :3] = r
    return m


def sample_channel(channels, node, path, t):
    times, values = channels[(node, path)]
    if t <= times[0]:
        return values[0]
    if t >= times[-1]:
        return values[-1]
    for i in range(len(times) - 1):
        if times[i] <= t <= times[i + 1]:
            k = (t - times[i]) / max(1e-9, times[i + 1] - times[i])
            return values[i] * (1 - k) + values[i + 1] * k
    return values[-1]


def glb_pose(glb_path, sp, time=0.35, jaw_degrees=0.0):
    g, b = load_glb(glb_path)
    nodes = g['nodes']
    names = [n.get('name', '') for n in nodes]
    parent = {}
    for i, n in enumerate(nodes):
        for c in n.get('children', []):
            parent[c] = i
    t = [list(n.get('translation', [0, 0, 0])) for n in nodes]
    r = [list(n.get('rotation', [0, 0, 0, 1])) for n in nodes]
    s = [list(n.get('scale', [1, 1, 1])) for n in nodes]
    anim = next((a for a in g['animations'] if a['name'].lower().startswith(sp['anim'].lower())), g['animations'][0])
    channels = {}
    for ch in anim['channels']:
        path = ch['target']['path']
        if path not in ('translation', 'rotation', 'scale'):
            continue
        sm = anim['samplers'][ch['sampler']]
        channels[(ch['target']['node'], path)] = (accessor(g, b, sm['input'])[:, 0], accessor(g, b, sm['output']))
    for (node, path), _ in channels.items():
        v = sample_channel(channels, node, path, time)
        if path == 'translation':
            t[node] = list(v)
        elif path == 'rotation':
            r[node] = list(v / (np.linalg.norm(v) or 1))
        else:
            s[node] = list(v)
    jaw_i = names.index(sp['jaw'])
    head_i = names.index(sp['head'])
    mats = [trs({'translation': t[i], 'rotation': r[i], 'scale': s[i]}) for i in range(len(nodes))]
    if jaw_degrees:
        mats[jaw_i] = mats[jaw_i] @ axis_rotation((1, 0, 0), sp['sign'] * jaw_degrees)
    world = [np.eye(4)] * len(nodes)

    def visit(i):
        w = (world[parent[i]] @ mats[i]) if i in parent else mats[i]
        world[i] = w
        for c in nodes[i].get('children', []):
            visit(c)
    for i in range(len(nodes)):
        if i not in parent:
            visit(i)
    return g, b, world, head_i, jaw_i


def skinned(g, b, world, glb_path):
    skin = g['skins'][0]
    joints = skin['joints']
    ibm_rows = accessor(g, b, skin['inverseBindMatrices'])
    ibm = [np.array(row).reshape(4, 4).T for row in ibm_rows]
    skin_mats = [world[j] @ ibm[k] for k, j in enumerate(joints)]
    pts_all, nrm_all, col_all = [], [], []
    for mesh in g['meshes']:
        for p in mesh['primitives']:
            attrs = p['attributes']
            pos = accessor(g, b, attrs['POSITION'])
            nrm = accessor(g, b, attrs['NORMAL'])
            if 'JOINTS_0' not in attrs:
                continue
            jnt = accessor(g, b, attrs['JOINTS_0']).astype(int)
            wgt = accessor(g, b, attrs['WEIGHTS_0'])
            wgt = wgt / np.maximum(wgt.sum(axis=1, keepdims=True), 1e-9)
            pts = np.zeros((len(pos), 3))
            nrs = np.zeros((len(pos), 3))
            p4 = np.concatenate([pos, np.ones((len(pos), 1))], axis=1)
            for c in range(4):
                w = wgt[:, c][:, None]
                if not np.any(w > 0):
                    continue
                m = np.stack([skin_mats[i] for i in jnt[:, c]])
                pts += np.einsum('nij,nj->ni', m, p4)[:, :3] * w
                nrs += np.einsum('nij,nj->ni', m[:, :3, :3], nrm) * w
            mat = p.get('material', 0)
            material = g['materials'][mat]
            pbr = material.get('pbrMetallicRoughness', {})
            factor = np.array(pbr.get('baseColorFactor', [0.75, 0.75, 0.75, 1.0]))
            col = np.tile(factor[:3], (len(pos), 1))
            pts_all.append(pts)
            nrm_all.append(nrs)
            col_all.append(col)
    P = np.concatenate(pts_all)
    N = np.concatenate(nrm_all)
    N /= (np.linalg.norm(N, axis=1, keepdims=True) + 1e-9)
    C = np.concatenate(col_all)
    return P, N, C


def render_mouth_sheet(key, out_path):
    sp = SPECS[key]
    out = {}
    panels = []
    for jaw in (0.0, sp['max_deg']):
        g, b, world, head_i, jaw_i = glb_pose(sp['glb'], sp, jaw_degrees=jaw)
        P, N, C = skinned(g, b, world, sp['glb'])
        head = world[head_i]
        jawm = world[jaw_i]
        old_up = head @ np.append(sp['old_upper'], 1.0)
        old_lo = jawm @ np.append(sp['old_lower'], 1.0)
        new_up = head @ np.append(sp['new_upper'], 1.0)
        new_lo = jawm @ np.append(sp['new_lower'], 1.0)
        k = LOWER_SHARE
        mouth_old = (old_up[:3] + old_lo[:3]) * 0.5
        mouth_new = new_up[:3] * (1 - k) + new_lo[:3] * k

        # head-local forward / up coordinates for the report
        fwd = head[:3, :3] @ np.array(sp['fwd'])
        fwd /= np.linalg.norm(fwd)
        upv = np.array([0.0, 1.0, 0.0])
        upv = upv - fwd * (upv @ fwd)
        upv /= np.linalg.norm(upv)

        def head_local(p):
            d = p - head[:3, 3]
            return float(d @ fwd), float(d @ upv)

        W, H = 720, 900
        center = (P.min(0) + P.max(0)) / 2
        size = float((P.max(0) - P.min(0)).max())
        target = center if key == 'trex' else (head[:3, 3] * 0.5 + center * 0.5)
        cam = target + (np.array([0.35, 0.10, 1.05]) if key == 'trex' else np.array([1.05, 0.10, 0.35])) * size
        f = target - cam
        f /= np.linalg.norm(f)
        up0 = np.array([0.0, 1.0, 0.0])
        right = np.cross(f, up0)
        right /= np.linalg.norm(right)
        up2 = np.cross(right, f)
        rel = P - cam
        depth = rel @ f
        fov = math.tan(math.radians(20))

        def project(p):
            r = p - cam
            d = r @ f
            return ((r @ right) / d / fov * 0.5 + 0.5) * W, (0.5 - (r @ up2) / d / fov * 0.5) * H

        light = np.array([-0.35, 0.75, 0.55])
        light /= np.linalg.norm(light)
        shade = 0.30 + 0.70 * np.clip(N @ light, 0, 1)
        rgb = np.clip(C * shade[:, None], 0, 1)
        sx = (rel @ right) / depth / fov * 0.5 * W + W / 2
        sy = H / 2 - (rel @ up2) / depth / fov * 0.5 * H
        img = Image.new('RGB', (W, H), (12, 15, 22))
        draw = ImageDraw.Draw(img)
        order = np.argsort(-depth)
        rad = max(0.7, size * 0.0065 * W / 2 / max(size, 1e-6) * size)
        for i in order:
            if depth[i] <= 0:
                continue
            r = int(np.clip(2.2 * size / max(depth[i], 0.05), 0.8, 2.6))
            c = tuple(int(v * 255) for v in rgb[i])
            draw.ellipse([sx[i] - r, sy[i] - r, sx[i] + r, sy[i] + r], fill=c)

        def marker(p, color, label, arrow=True, dy=0):
            x0, y0 = project(p)
            if arrow:
                x1, y1 = project(p + fwd * size * 0.22)
                draw.line([x0, y0, x1, y1], fill=color, width=4)
            rr = 9
            draw.ellipse([x0 - rr, y0 - rr, x0 + rr, y0 + rr], outline=color, width=4)
            draw.text((x0 + 12, y0 + dy), label, fill=color)

        marker(mouth_old, (255, 70, 70), 'Build25 socket', dy=-16)
        marker(mouth_new, (70, 255, 120), 'Build26 mouth tip', dy=2)
        title = '%s   jaw %s   (offline point-splat, same rig maths)' % (
            'T-Rex' if key == 'trex' else 'Fire Dragon', ('0 deg' if jaw == 0 else '%.0f deg (wide open)' % jaw))
        draw.text((10, 8), title, fill=(230, 235, 245))
        draw.text((10, 24), 'red: (upper+lower)/2 Build25   green: 0.75*upperTip + 0.25*lowerTip Build26',
                  fill=(150, 160, 175))
        # zoom inset around the head
        hx, hy = project(head[:3, 3])
        mxx, myy = project(mouth_new)
        cx, cy = int((hx + mxx) / 2), int((hy + myy) / 2)
        half = int(W * 0.28)
        box = (max(0, cx - half), max(0, cy - half), min(W, cx + half), min(H, cy + half))
        crop = img.crop(box).resize((box[2] - box[0], box[3] - box[1]), Image.LANCZOS)
        # redraw markers in the inset (scaled)
        inset = crop.copy()
        di = ImageDraw.Draw(inset)
        for p, color in ((mouth_old, (255, 70, 70)), (mouth_new, (70, 255, 120))):
            px, py = project(p)
            ix, iy = px - box[0], py - box[1]
            di.ellipse([ix - 10, iy - 10, ix + 10, iy + 10], outline=color, width=4)
            tx, ty = project(p + fwd * size * 0.22)
            di.line([ix, iy, tx - box[0], ty - box[1]], fill=color, width=4)
        img.paste(inset, (W - inset.width - 8, H - inset.height - 8))
        draw.rectangle([W - inset.width - 10, H - inset.height - 10, W - 8, H - 8], outline=(90, 100, 120))
        draw.text((W - inset.width - 6, H - inset.height - 24), 'zoom', fill=(200, 210, 220))
        panels.append(img)
        out['jaw_%d' % int(jaw)] = {
            'old_socket_headfwdup': [round(v, 4) for v in head_local(mouth_old)],
            'new_socket_headfwdup': [round(v, 4) for v in head_local(mouth_new)],
            'upper_tip_headfwdup': [round(v, 4) for v in head_local(new_up[:3])],
            'delta_3d': round(float(np.linalg.norm(mouth_new - mouth_old)), 4),
            'body_height': round(size, 4),
        }
    sheet = Image.new('RGB', (panels[0].width * 2, panels[0].height), (12, 15, 22))
    for i, p in enumerate(panels):
        sheet.paste(p, (i * p.width, 0))
    sheet.save(out_path)
    return out


# --------------------------------------------------------------------------- Part B: AR palette


def tex_fire_puff(seed=3.1, fixed=True):
    """Mirror of MagicSprites.renderFirePuff(seed) (LIVE sprite shared with AR since No.042).

    fixed=False reproduces the Build 25 (No.042) bug: the v<0.30 base band ran the red channel
    1.0 → 0.0 while green stayed 0.86-0.99, i.e. a fluorescent green base (0.0, 0.86, 0.46).
    """
    def fn(px, py):
        angle = np.arctan2(py, px)
        ca, sa = np.cos(angle), np.sin(angle)
        taper = 1.0 - 0.34 * np.maximum(0, sa)
        lump = 0.78 + 0.44 * base._fbm(ca * 2.3 + seed * 3.1, sa * 2.3 + seed * 1.7)
        tear = 1.0 + 0.34 * np.maximum(0, sa) * base._fbm(ca * 5.1 + seed * 7.3, sa * 5.1 + seed * 2.9)
        rx = 0.26 * taper * lump * tear
        ry = 0.41 * lump * (1.0 + 0.12 * np.maximum(0, sa))
        dx = px / np.maximum(rx, 1e-4)
        dy = py / np.maximum(ry, 1e-4)
        norm = np.sqrt(dx * dx + dy * dy)
        v = np.clip((py + 0.41) / 0.82, 0, 1)
        edge = np.maximum(0, np.minimum(1, (1.02 - norm) / 0.62)) ** 1.25
        mottle = 0.55 + 0.45 * base._fbm(px * 5.5 + seed * 2.3, py * 5.5 + seed * 1.9)
        fade = np.clip((1.02 - v) / 0.42, 0, 1)
        alpha = edge * mottle * fade * 0.92
        heat = np.zeros(v.shape + (3,))
        t = v / 0.30
        m0 = v < 0.30
        r_base = np.ones_like(t) if fixed else (1.0 + (0.0 - 1.0) * t)
        heat[m0] = np.stack([r_base, 0.99 + (0.86 - 0.99) * t, 0.94 + (0.46 - 0.94) * t], -1)[m0]
        t = np.clip((v - 0.30) / 0.32, 0, 1)
        m1 = (v >= 0.30) & (v < 0.62)
        heat[m1] = np.stack([np.ones_like(t), 0.86 + (0.48 - 0.86) * t, 0.46 + (0.09 - 0.46) * t], -1)[m1]
        t = np.clip((v - 0.62) / 0.38, 0, 1)
        m2 = v >= 0.62
        heat[m2] = np.stack([1.0 + (0.62 - 1.0) * t, 0.48 + (0.16 - 0.48) * t, 0.09 + (0.04 - 0.09) * t], -1)[m2]
        coreR = np.sqrt((px * 1.35) ** 2 + (py + 0.17) ** 2)
        core = np.clip(1.0 - coreR / 0.24, 0, 1) ** 2.2
        r = heat[..., 0] * (1 - core) + 1.00 * core
        g = heat[..., 1] * (1 - core) + 0.90 * core
        b = heat[..., 2] * (1 - core) + 0.58 * core
        return r, g, b, alpha
    return base.make_image(128, fn)


def tex_fire_glow():
    def fn(px, py):
        t = np.minimum(1.0, np.sqrt(px * px + py * py) / 0.5)
        return np.full_like(px, 1.00), np.full_like(px, 0.56), np.full_like(px, 0.16), 0.50 * (1 - t) ** 2.2
    return base.make_image(128, fn)


def tex_smoke_new():
    def fn(px, py):
        a = 0.0
        for k in range(7):
            angle = k * 0.9
            cx = np.cos(angle) * (0.10 + 0.06 * (k % 3))
            cy = np.sin(angle) * (0.10 + 0.05 * (k % 2))
            radius = 0.16 + 0.03 * (k % 3)
            d = np.sqrt((px - cx) ** 2 + (py - cy) ** 2) / radius
            a = a + 0.16 * np.maximum(0, np.minimum(1, 1 - d))
        return np.full_like(px, 0.40), np.full_like(px, 0.40), np.full_like(px, 0.40), np.minimum(1, a)
    return base.make_image(128, fn)


_ORIG_TEXTURES = guard.textures
_TEX_CACHE = {}
_ACTIVE = {'fixed': True}


def textures_no043():
    key = 'fixed' if _ACTIVE['fixed'] else 'buggy'
    if key not in _TEX_CACHE:
        t = dict(_ORIG_TEXTURES())
        t['flame'] = tex_fire_puff(3.1, fixed=_ACTIVE['fixed'])
        t['fire_glow'] = tex_fire_glow()
        t['smoke'] = tex_smoke_new()
        _TEX_CACHE[key] = t
    return _TEX_CACHE[key]


guard.textures = textures_no043

BUILD25 = dict(
    flame_ramp=[(1, 1, 1), (1, 0.98, 0.94), (1, 0.88, 0.78), (1, 0.72, 0.58)],
    flame_times=[0, 0.28, 0.68, 1],
    core_ramp=[(1.0, 0.98, 0.88), (1.0, 0.86, 0.45), (1.0, 0.55, 0.15)],
    spark_ramp=[(1.0, 0.97, 0.80), (1.0, 0.65, 0.22), (0.85, 0.2, 0.05)],
)
BUILD26 = dict(
    flame_ramp=[(1.0, 0.96, 0.84), (1.0, 0.80, 0.40), (1.0, 0.56, 0.20), (1.0, 0.72, 0.46)],
    flame_times=[0, 0.28, 0.68, 1],
    core_ramp=[(1.0, 0.96, 0.86), (1.0, 0.84, 0.48), (1.0, 0.62, 0.24)],
    spark_ramp=[(1.0, 0.96, 0.80), (1.0, 0.70, 0.28), (0.94, 0.48, 0.16)],
)


def fire_specs(pal):
    sp = guard.specs_after()
    sp[(2, 'flame')].update(vel=2.4, vel_var=0.8, spread=20, damping=0.62,
                            opacity=[0.92, 0.45, 0.17, 0.04, 0], op_times=[0, 0.25, 0.5, 0.75, 1],
                            ramp=list(pal['flame_ramp']), ramp_times=pal['flame_times'],
                            angle_var=180, spin=0, spin_var=120)
    sp[(2, 'halo')].update(color=(1, 1, 1), ramp=None, ramp_times=None)
    sp[(2, 'smoke')].update(vel=1.5, vel_var=0.5, spread=24, damping=0.9, acc=(0.25, 1.5, 0),
                            opacity=[0, 0, 0.072, 0], op_times=[0, 0.42, 0.71, 1], color=(1, 1, 1), rate=34, exp=1.2)
    sp[(2, 'core')].update(vel=2.0, vel_var=0.6, spread=7, damping=0.8, ramp=list(pal['core_ramp']),
                           ramp_times=[0, 0.55, 1])
    sp[(2, 'sparks')].update(color=(1.0, 0.9, 0.55), ramp=list(pal['spark_ramp']), ramp_times=[0, 0.5, 1],
                             rate=50, exp=1.1)
    return sp


def fire_stats(layer):
    r, g, b = layer[..., 0], layer[..., 1], layer[..., 2]
    lum = layer.mean(2)
    mx = layer.max(2)
    mn = layer.min(2)
    sat = np.where(mx > 0, (mx - mn) / np.maximum(mx, 1e-6), 0)
    d = (mx - mn) + 1e-9
    hue = np.where(mx == r, ((g - b) / d) % 6, np.where(mx == g, (b - r) / d + 2, (r - g) / d + 4)) * 60
    lit = (lum > 0.30) & (sat > 0.25)
    total = lum.size
    return dict(
        yellow_hot=round(float(((r >= 1.0) & (g >= 1.0)).sum() / total), 4),
        white_clip=round(float((r >= 1.0).mean()), 4),
        orange=round(float(((hue >= 10) & (hue < 50) & lit).sum() / total), 4),
        yellow=round(float(((hue >= 50) & (hue < 70) & lit).sum() / total), 4),
        green=round(float(((hue >= 70) & (hue < 170) & lit).sum() / total), 4),
        bright_50=round(float((lum >= 0.50).mean()), 4),
        mean_add=round(float(lum.mean()), 4),
        max_mean_saturation=round(float(sat[mx > 0.4].mean()), 3) if (mx > 0.4).any() else 0.0,
    )


def ar_palette_sheet(out_path, creature):
    frames = [0.20, 0.45, 0.70, 1.00]
    if creature == 'trex':
        guard.FLAME_TREX = 2.34            # 炎の大きさ 大 × T-Rex base 1.80
        guard.CONTENT_SCALE = 0.45 * 0.70 * 1.35   # AR 大きさ 0.70× in the recording
    else:
        guard.FLAME_TREX = 1.30            # 炎の大きさ 大 × dragon base 1.00
        guard.CONTENT_SCALE = 0.75 * 0.70 * 1.35   # AR 大きさ 0.70× in the recording
    _ACTIVE['fixed'] = False      # Build 25: buggy green base band of the firePuff sprite
    before = guard.simulate(frames, guard.fire_gain_after, fire_specs(BUILD25), seed=11)
    _ACTIVE['fixed'] = True       # Build 26: fixed sprite + natural palette
    after = guard.simulate(frames, guard.fire_gain_after, fire_specs(BUILD26), seed=11)
    bg, _ = guard.background()

    def comp(layer):
        return Image.fromarray((np.clip(bg + layer, 0, 1) * 255).astype(np.uint8))

    cell_w, cell_h = 294, 640
    sheet = Image.new('RGB', (cell_w * len(frames), cell_h * 2 + 30), (14, 16, 20))
    for i, t in enumerate(frames):
        sheet.paste(comp(before[t]).resize((cell_w, cell_h), Image.LANCZOS), (i * cell_w, 30))
        sheet.paste(comp(after[t]).resize((cell_w, cell_h), Image.LANCZOS), (i * cell_w, 30 + cell_h))
    d = ImageDraw.Draw(sheet)
    d.text((8, 6), 'BEFORE Build25 (No.042) %s  MAX 200%%  flame %.2f (green base band + white/pink ramp)' % (creature, guard.FLAME_TREX),
           fill=(255, 170, 90), font=base.load_font(11, True))
    d.text((8, 36 + cell_h), 'AFTER Build26 (No.043) green base band fixed; palette: white core -> bright yellow -> orange -> soft warm',
           fill=(120, 230, 255), font=base.load_font(11, True))
    for i, t in enumerate(frames):
        d.text((i * cell_w + 6, 14), 't=%.2fs' % t, fill=(230, 230, 230), font=base.load_font(12, False))
    sheet.save(out_path)
    return {
        'creature': creature,
        'flame': guard.FLAME_TREX,
        'frames': {'%.2f' % t: {'before': fire_stats(before[t]), 'after': fire_stats(after[t])} for t in frames},
    }


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--out', default=str(ROOT / 'downloads/ar-magic-build26-preview'))
    args = ap.parse_args()
    out = pathlib.Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    report = {'mouth': {}, 'ar_fire': {}}
    report['mouth']['trex'] = render_mouth_sheet('trex', out / 'live_mouth_trex_build25_vs_build26.png')
    report['mouth']['fire-dragon'] = render_mouth_sheet('fire-dragon', out / 'live_mouth_dragon_build25_vs_build26.png')
    report['ar_fire']['trex'] = ar_palette_sheet(out / 'ar_fire_color_trex_build25_vs_build26.png', 'trex')
    report['ar_fire']['fire-dragon'] = ar_palette_sheet(out / 'ar_fire_color_dragon_build25_vs_build26.png', 'fire-dragon')
    (out / 'build26_metrics.json').write_text(json.dumps(report, indent=2))
    print(json.dumps(report, indent=2))


if __name__ == '__main__':
    main()
