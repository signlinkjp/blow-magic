#!/usr/bin/env python3
"""Offline shape check for the No.022 lab rig (NOT app rendering).

This is a point-splat preview that runs the *same* numbers the app runs: it poses the
skeleton with the authored idle clip, applies the measured jaw hinge, skins every vertex
with its joint weights, and projects the mouth socket and aim direction.

It exists so the jaw hinge and the mouth point can be looked at without a device.
It is not a Filament or SceneKit render and must not be reported as one.

    python3 tools/lab/preview_render.py assets/creaturelab/models/trex.glb out.png
"""
import json
import math
import struct
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

CT = {5120: ('b', 1), 5121: ('B', 1), 5122: ('h', 2), 5123: ('H', 2), 5125: ('I', 4), 5126: ('f', 4)}
NC = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4, 'MAT4': 16}

SPECS = {
    # No.043: front-lip (mouth tip) anchors, identical to CreatureLabSpec / CreatureLabRig.
    'trex': dict(jaw='DEF-jaw', head='DEF-head', sign=-1.0, max_deg=40.0,
                 upper=(-0.01011, 0.18516, -0.02010), lower=(-0.00760, 0.13157, -0.00115),
                 forward=(-0.05449, 0.99797, -0.03283), anim='01_Idle'),
    'fire-dragon': dict(jaw='Jaw', head='Head', sign=1.0, max_deg=32.0,
                        upper=(-0.00241, -0.16402, 0.60338), lower=(-0.00435, -0.23364, 0.42262),
                        forward=(-0.00238, -0.16217, 0.98676), anim='Idle'),
}


def load_glb(path):
    data = Path(path).read_bytes()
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
        [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)],
    ])


def trs(node):
    m = np.eye(4)
    m[:3, :3] = quat_matrix(node.get('rotation', [0, 0, 0, 1])) @ np.diag(node.get('scale', [1, 1, 1]))
    m[:3, 3] = node.get('translation', [0, 0, 0])
    return m


def axis_rotation(axis, degrees):
    a = np.array(axis, dtype=float)
    a /= np.linalg.norm(a)
    th = math.radians(degrees)
    c, s = math.cos(th), math.sin(th)
    t = 1 - c
    x, y, z = a
    m = np.eye(4)
    m[:3, :3] = np.array([
        [t * x * x + c, t * x * y - s * z, t * x * z + s * y],
        [t * x * y + s * z, t * y * y + c, t * y * z - s * x],
        [t * x * z - s * y, t * y * z + s * x, t * z * z + c],
    ])
    return m


def sample_channel(channels_by_node, node, path, t):
    key = (node, path)
    if key not in channels_by_node:
        return None
    times, values = channels_by_node[key]
    if len(times) == 0:
        return None
    if t <= times[0]:
        return values[0]
    if t >= times[-1]:
        return values[-1]
    i = int(np.searchsorted(times, t) - 1)
    span = times[i + 1] - times[i]
    a = 0.0 if span <= 0 else (t - times[i]) / span
    return values[i] * (1 - a) + values[i + 1] * a


def main(glb_path, out_path):
    key = 'fire-dragon' if 'fire' in glb_path else 'trex'
    spec = SPECS[key]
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

    anim = next((a for a in g['animations'] if a['name'].lower().startswith(spec['anim'].lower())),
                g['animations'][0])
    channels = {}
    for ch in anim['channels']:
        path = ch['target']['path']
        if path not in ('translation', 'rotation', 'scale'):
            continue
        sm = anim['samplers'][ch['sampler']]
        channels[(ch['target']['node'], path)] = (accessor(g, b, sm['input'])[:, 0],
                                                  accessor(g, b, sm['output']))
    time = 0.35
    for (node, path), (times, values) in channels.items():
        v = sample_channel(channels, node, path, time)
        if path == 'translation':
            t[node] = list(v)
        elif path == 'rotation':
            r[node] = list(v / (np.linalg.norm(v) or 1))
        else:
            s[node] = list(v)

    jaw_index = names.index(spec['jaw'])
    head_index = names.index(spec['head'])

    def local_matrices(jaw_degrees):
        mats = []
        for i in range(len(nodes)):
            mats.append(trs({'translation': t[i], 'rotation': r[i], 'scale': s[i]}))
        if jaw_degrees:
            mats[jaw_index] = mats[jaw_index] @ axis_rotation((1, 0, 0), spec['sign'] * jaw_degrees)
        return mats

    def world_matrices(mats):
        world = [np.eye(4)] * len(nodes)
        order = []

        def visit(i):
            if i in order:
                return
            if i in parent:
                visit(parent[i])
            order.append(i)

        for i in range(len(nodes)):
            visit(i)
        for i in order:
            world[i] = (world[parent[i]] @ mats[i]) if i in parent else mats[i]
        return world

    skin = g['skins'][0]
    joints = skin['joints']
    ibm_rows = accessor(g, b, skin['inverseBindMatrices'])
    ibm = [np.array(row).reshape(4, 4).T for row in ibm_rows]

    prims = []
    for mesh in g['meshes']:
        for p in mesh['primitives']:
            attrs = p['attributes']
            pos = accessor(g, b, attrs['POSITION'])
            nrm = accessor(g, b, attrs['NORMAL'])
            uv = accessor(g, b, attrs['TEXCOORD_0']) if 'TEXCOORD_0' in attrs else np.zeros((len(pos), 2))
            if 'JOINTS_0' in attrs:
                jnt = accessor(g, b, attrs['JOINTS_0']).astype(int)
                wgt = accessor(g, b, attrs['WEIGHTS_0'])
            else:
                # static child mesh (eyes, cornea): attach rigidly to the first joint
                jnt = np.zeros((len(pos), 4), dtype=int)
                wgt = np.zeros((len(pos), 4))
                wgt[:, 0] = 1.0
            mat = p.get('material', 0)
            # glTF allows normalised integer weights (the dragon stores 65535 = 1.0)
            sums = wgt.sum(axis=1, keepdims=True)
            wgt = wgt / np.maximum(sums, 1e-9)
            prims.append((pos, nrm, uv, jnt, wgt, mat))

    def base_colors(material_index, uv):
        material = g['materials'][material_index]
        pbr = material.get('pbrMetallicRoughness', {})
        factor = np.array(pbr.get('baseColorFactor', [0.75, 0.75, 0.75, 1.0]))
        tex = pbr.get('baseColorTexture', {}).get('index')
        if tex is None:
            return np.tile(factor[:3], (len(uv), 1))
        image = g['images'][g['textures'][tex]['source']]
        bv = g['bufferViews'][image['bufferView']]
        raw = b[bv.get('byteOffset', 0): bv.get('byteOffset', 0) + bv['byteLength']]
        import io
        img = np.asarray(Image.open(io.BytesIO(raw)).convert('RGB'), dtype=float) / 255.0
        h, w, _ = img.shape
        u = np.clip((uv[:, 0] % 1.0) * (w - 1), 0, w - 1).astype(int)
        v = np.clip((uv[:, 1] % 1.0) * (h - 1), 0, h - 1).astype(int)
        return img[v, u]

    light = np.array([-0.35, 0.75, 0.55])
    light /= np.linalg.norm(light)

    def render(jaw_degrees, width=560, height=560):
        world = world_matrices(local_matrices(jaw_degrees))
        skin_mats = [world[j] @ ibm[k] for k, j in enumerate(joints)]
        points, colors = [], []
        for pos, nrm, uv, jnt, wgt, mat in prims:
            skin_idx = jnt[:, :]  # (n,4)
            weights = wgt
            pts = np.zeros((len(pos), 3))
            nrs = np.zeros((len(pos), 3))
            for c in range(4):
                w = weights[:, c][:, None]
                if not np.any(w > 0):
                    continue
                m = np.stack([skin_mats[i] for i in skin_idx[:, c]])  # (n,4,4)
                p4 = np.concatenate([pos, np.ones((len(pos), 1))], axis=1)
                pts += (np.einsum('nij,nj->ni', m, p4)[:, :3]) * w
                nrs += (np.einsum('nij,nj->ni', m[:, :3, :3], nrm)) * w
            colors.append(base_colors(mat, uv))
            points.append(pts)
        P = np.concatenate(points)
        C = np.concatenate(colors)
        N = np.concatenate([np.zeros_like(P)])  # placeholder (normals recomputed below)
        # recompute normals per vertex for shading
        norms = []
        for pos, nrm, uv, jnt, wgt, mat in prims:
            msum = np.zeros((len(pos), 3))
            for c in range(4):
                w = wgt[:, c][:, None]
                if not np.any(w > 0):
                    continue
                m = np.stack([skin_mats[i] for i in jnt[:, c]])
                msum += np.einsum('nij,nj->ni', m[:, :3, :3], nrm) * w
            norms.append(msum)
        N = np.concatenate(norms)
        N /= (np.linalg.norm(N, axis=1, keepdims=True) + 1e-9)

        center = (P.min(0) + P.max(0)) / 2
        size = float((P.max(0) - P.min(0)).max())
        cam = center + np.array([0.55, 0.30, 1.55]) * size
        target = center

        f = target - cam
        f /= np.linalg.norm(f)
        up = np.array([0.0, 1.0, 0.0])
        right = np.cross(f, up)
        right /= np.linalg.norm(right)
        up2 = np.cross(right, f)
        rel = P - cam
        depth = rel @ f
        x = (rel @ right) / depth
        y = (rel @ up2) / depth
        fov = math.tan(math.radians(22))
        sx = (x / fov * 0.5 + 0.5) * width
        sy = (0.5 - y / fov * 0.5) * height

        shade = 0.32 + 0.68 * np.clip(N @ light, 0, 1)
        rgb = np.clip(C * shade[:, None], 0, 1)

        order = np.argsort(-depth)
        image = Image.new('RGB', (width, height), (10, 14, 20))
        draw = ImageDraw.Draw(image)
        radius = max(1.0, size * 1.1 / width * 0.02 * width / 2)
        for i in order:
            if depth[i] <= 0:
                continue
            r = int(np.clip(radius * (2.2 / max(depth[i], 0.1)) * size, 0.6, 2.4))
            c = tuple(int(v * 255) for v in rgb[i])
            draw.ellipse([sx[i] - r, sy[i] - r, sx[i] + r, sy[i] + r], fill=c)

        # mouth socket + aim
        upper = world[head_index] @ np.append(spec['upper'], 1.0)
        lower = world[jaw_index] @ np.append(spec['lower'], 1.0)
        # No.043: mouth tip — upper lip tip 0.75, moving lower lip 0.25
        mouth = upper[:3] * 0.75 + lower[:3] * 0.25
        fwd = world[head_index][:3, :3] @ np.array(spec['forward'])
        fwd /= np.linalg.norm(fwd)
        tip = mouth + fwd * size * 0.18

        def project(p):
            rel = p - cam
            d = rel @ f
            return ((rel @ right) / d / fov * 0.5 + 0.5) * width, (0.5 - (rel @ up2) / d / fov * 0.5) * height

        mx, my = project(mouth)
        tx, ty = project(tip)
        draw.line([mx, my, tx, ty], fill=(255, 210, 90), width=3)
        draw.ellipse([mx - 6, my - 6, mx + 6, my + 6], outline=(255, 70, 70), width=3)
        draw.text((12, 12), '%s  jaw %.0f deg   mouth %.3f,%.3f,%.3f' % (
            key, jaw_degrees, mouth[0], mouth[1], mouth[2]), fill=(230, 235, 245))
        draw.text((12, 28), 'offline point-splat check (same rig maths, not app rendering)',
                  fill=(150, 160, 175))
        return image

    closed = render(0.0)
    opened = render(spec['max_deg'])
    sheet = Image.new('RGB', (closed.width + opened.width, closed.height), (10, 14, 20))
    sheet.paste(closed, (0, 0))
    sheet.paste(opened, (closed.width, 0))
    sheet.save(out_path)
    print('wrote', out_path, 'jaw closed vs', spec['max_deg'], 'deg')


if __name__ == '__main__':
    main(sys.argv[1], sys.argv[2])
