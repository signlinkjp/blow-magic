#!/usr/bin/env python3
"""Convert a rigged GLB into the compact "BMC1" container the iOS creature lab reads.

Why a converter: the iOS side must render the *actual* model (materials, textures,
skeleton, authored clips) with SceneKit, and SceneKit cannot read glTF. Rather than
parse glTF JSON at runtime on the device, this script does it once, offline, and writes a
flat little-endian container that the Swift reader can load with plain `Data` reads.
That keeps the risky part (accessor offsets, strides, sparse data, image extraction)
testable on a desktop and the iOS code small.

Format (little endian):
    char[4] "BMC1"
    u32 version
    u32 nameCount, then per name: u16 len + utf8
    u32 nodeCount, per node: u32 name, i32 parent, f32[3] t, f32[4] r(xyzw), f32[3] s
    u32 jointCount, u32[jointCount] jointNode, f32[16*jointCount] inverseBind (column-major)
    u32 meshCount, per mesh: u32 name, u32 node, u32 primCount,
        per primitive: u32 material, u32 vertexCount, u32 indexCount, u8 index16,
                       f32[3*vc] pos, f32[3*vc] nrm, f32[2*vc] uv, f32[4*vc] color,
                       u16[4*vc] joints, f32[4*vc] weights, indices

Version 2 adds the per-vertex COLOR_0 block (RGBA, linear, default 1,1,1,1 when the source has
no COLOR_0). The bundled fire dragon carries its whole colour scheme in COLOR_0 over near-white
albedo maps; dropping it is why iOS drew a chalk-white dragon while Android (which reads the GLB
through Filament) showed a red one.
    u32 materialCount, per material: u32 name, f32[4] baseColor, f32 metallic, f32 roughness,
        f32[3] emissive, f32 alpha, i32 baseTex, i32 normalTex, i32 mrTex, i32 occlusionTex,
        f32 normalScale, f32 occlusionStrength, u8 doubleSided, u8 alphaMode(0 opaque,1 mask,2 blend)
    u32 textureCount, per texture: u8 mime(0 png,1 jpeg), u32 byteLen, bytes
    u32 animationCount, per animation: u32 name, f32 duration, u32 channelCount,
        per channel: u32 node, u8 path(0 t,1 r,2 s), u32 keyCount, f32[keyCount] times,
                     f32[keyCount*comps] values

Usage:
    python3 tools/lab/convert_model.py assets/creaturelab/models/trex.glb ios/BlowMagic/models/trex.bmc
"""
import json
import struct
import sys

CT = {5120: ('b', 1), 5121: ('B', 1), 5122: ('h', 2), 5123: ('H', 2), 5125: ('I', 4), 5126: ('f', 4)}
NC = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4, 'MAT4': 16}


def load_glb(path):
    data = open(path, 'rb').read()
    magic, version, length = struct.unpack_from('<III', data, 0)
    if magic != 0x46546C67:
        raise SystemExit('not a GLB: ' + path)
    off = 12
    js, binary = None, None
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
    """Returns (rows, components) as float lists, resolving strides and byte offsets."""
    a = g['accessors'][index]
    bv = g['bufferViews'][a['bufferView']]
    fmt, size = CT[a['componentType']]
    comps = NC[a['type']]
    start = bv.get('byteOffset', 0) + a.get('byteOffset', 0)
    stride = bv.get('byteStride') or size * comps
    count = a['count']
    out = []
    for k in range(count):
        out.append(list(struct.unpack_from('<' + fmt * comps, b, start + k * stride)))
    return out, comps


class NameTable:
    def __init__(self):
        self.names = []
        self.index = {}

    def add(self, name):
        if name is None:
            name = ''
        if name not in self.index:
            self.index[name] = len(self.names)
            self.names.append(name)
        return self.index[name]


def mat_from_trs(t, r, s):
    x, y, z, w = r
    m = [
        (1 - 2 * (y * y + z * z)) * s[0], (2 * (x * y + z * w)) * s[0], (2 * (x * z - y * w)) * s[0], 0.0,
        (2 * (x * y - z * w)) * s[1], (1 - 2 * (x * x + z * z)) * s[1], (2 * (y * z + x * w)) * s[1], 0.0,
        (2 * (x * z + y * w)) * s[2], (2 * (y * z - x * w)) * s[2], (1 - 2 * (x * x + y * y)) * s[2], 0.0,
        t[0], t[1], t[2], 1.0,
    ]
    return m


def main(src, dst):
    g, b = load_glb(src)
    names = NameTable()
    out = bytearray()

    nodes = g.get('nodes', [])
    parent = [-1] * len(nodes)
    for i, n in enumerate(nodes):
        for c in n.get('children', []):
            parent[c] = i

    textures_bytes = []
    for image in g.get('images', []):
        if 'bufferView' not in image:
            textures_bytes.append((1, b''))
            continue
        bv = g['bufferViews'][image['bufferView']]
        start = bv.get('byteOffset', 0)
        payload = b[start:start + bv['byteLength']]
        mime = 0 if 'png' in (image.get('mimeType') or 'image/png') else 1
        textures_bytes.append((mime, payload))

    # ------------------------------------------------------------------ header
    out += b'BMC1' + struct.pack('<I', 2)

    # reserve name table: build first, write after we know all names
    node_names = [names.add(n.get('name')) for n in nodes]
    mesh_names = [names.add(m.get('name')) for m in g.get('meshes', [])]
    mat_names = [names.add(m.get('name')) for m in g.get('materials', [])]
    anim_names = [names.add(a.get('name')) for a in g.get('animations', [])]

    # ------------------------------------------------------------------ nodes
    out += struct.pack('<I', len(nodes))
    for i, n in enumerate(nodes):
        t = n.get('translation', [0.0, 0.0, 0.0])
        r = n.get('rotation', [0.0, 0.0, 0.0, 1.0])
        s = n.get('scale', [1.0, 1.0, 1.0])
        if 'matrix' in n:
            raise SystemExit('matrix nodes are not supported (node %d %r)' % (i, n.get('name')))
        out += struct.pack('<Ii', node_names[i], parent[i])
        out += struct.pack('<3f', *t)
        out += struct.pack('<4f', *r)
        out += struct.pack('<3f', *s)

    # ------------------------------------------------------------------ skin
    skin = (g.get('skins') or [None])[0]
    if skin:
        joints = skin['joints']
        ibm = []
        if 'inverseBindMatrices' in skin:
            rows, _ = accessor(g, b, skin['inverseBindMatrices'])
            for row in rows:
                # glTF stores column-major already
                ibm.extend(row)
        else:
            for _ in joints:
                ibm.extend([1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1])
        out += struct.pack('<I', len(joints))
        out += struct.pack('<%dI' % len(joints), *joints)
        out += struct.pack('<%df' % len(ibm), *ibm)
    else:
        out += struct.pack('<I', 0)

    # ------------------------------------------------------------------ meshes
    meshes = g.get('meshes', [])
    node_of_mesh = {}
    for i, n in enumerate(nodes):
        if 'mesh' in n:
            node_of_mesh.setdefault(n['mesh'], i)
    out += struct.pack('<I', len(meshes))
    for mi, mesh in enumerate(meshes):
        prims = mesh.get('primitives', [])
        out += struct.pack('<III', mesh_names[mi], node_of_mesh.get(mi, 0xFFFFFFFF), len(prims))
        for p in prims:
            attrs = p['attributes']
            pos, _ = accessor(g, b, attrs['POSITION'])
            vc = len(pos)
            nrm = accessor(g, b, attrs['NORMAL'])[0] if 'NORMAL' in attrs else [[0.0, 1.0, 0.0]] * vc
            uv = accessor(g, b, attrs['TEXCOORD_0'])[0] if 'TEXCOORD_0' in attrs else [[0.0, 0.0]] * vc
            if 'COLOR_0' in attrs:
                col = accessor(g, b, attrs['COLOR_0'])[0]
                color_accessor = g['accessors'][attrs['COLOR_0']]
                if color_accessor.get('normalized'):
                    # The bundled dragon stores COLOR_0 as normalized UInt16 (65535 = 1.0).
                    # Writing the raw integers gives SceneKit colours far outside 0...1, which is
                    # what made the dragon's painted primitives vanish from the iOS stage.
                    divisor = {5121: 255.0, 5123: 65535.0, 5120: 127.0, 5122: 32767.0}.get(
                        color_accessor['componentType'])
                    if divisor is None:
                        raise ValueError('unsupported normalized COLOR_0 component type')
                    col = [[value / divisor for value in row] for row in col]
                if len(col[0]) == 3:
                    col = [[r[0], r[1], r[2], 1.0] for r in col]
            else:
                col = [[1.0, 1.0, 1.0, 1.0]] * vc
            if 'JOINTS_0' in attrs:
                jnt = [[int(x) for x in row] for row in accessor(g, b, attrs['JOINTS_0'])[0]]
            else:
                jnt = [[0, 0, 0, 0]] * vc
            if 'WEIGHTS_0' in attrs:
                wgt = accessor(g, b, attrs['WEIGHTS_0'])[0]
                weight_accessor = g['accessors'][attrs['WEIGHTS_0']]
                if weight_accessor.get('normalized'):
                    # glTF normalized unsigned integer weights encode 1 as 255/65535.
                    # SceneKit expects floating weights in [0, 1], not raw integers.
                    divisor = {5121: 255.0, 5123: 65535.0}.get(weight_accessor['componentType'])
                    if divisor is None:
                        raise ValueError('unsupported normalized WEIGHTS_0 component type')
                    wgt = [[value / divisor for value in row] for row in wgt]
            else:
                # A rigid mesh follows its parent node (e.g. eye/cornea); do not attach joint 0.
                wgt = [[0.0, 0.0, 0.0, 0.0]] * vc
            if 'indices' in p:
                idx_rows, _ = accessor(g, b, p['indices'])
                idx = [int(r[0]) for r in idx_rows]
            else:
                idx = list(range(vc))
            use16 = max(idx) < 65535
            out += struct.pack('<III', p.get('material', 0), vc, len(idx))
            out += struct.pack('<B', 1 if use16 else 0)
            out += struct.pack('<%df' % (3 * vc), *[c for v in pos for c in v])
            out += struct.pack('<%df' % (3 * vc), *[c for v in nrm for c in v])
            out += struct.pack('<%df' % (2 * vc), *[c for v in uv for c in v])
            out += struct.pack('<%df' % (4 * vc), *[c for v in col for c in v])
            out += struct.pack('<%dH' % (4 * vc), *[c for v in jnt for c in v])
            out += struct.pack('<%df' % (4 * vc), *[c for v in wgt for c in v])
            if use16:
                out += struct.pack('<%dH' % len(idx), *idx)
            else:
                out += struct.pack('<%dI' % len(idx), *idx)

    # ------------------------------------------------------------------ materials
    materials = g.get('materials', [])
    out += struct.pack('<I', len(materials))
    for mi, m in enumerate(materials):
        pbr = m.get('pbrMetallicRoughness', {})
        base = pbr.get('baseColorFactor', [1.0, 1.0, 1.0, 1.0])
        metallic = float(pbr.get('metallicFactor', 1.0))
        rough = float(pbr.get('roughnessFactor', 1.0))
        emissive = m.get('emissiveFactor', [0.0, 0.0, 0.0])
        base_tex = pbr.get('baseColorTexture', {}).get('index', -1)
        mr_tex = pbr.get('metallicRoughnessTexture', {}).get('index', -1)
        nrm = m.get('normalTexture', {})
        occ = m.get('occlusionTexture', {})
        alpha_mode = {'OPAQUE': 0, 'MASK': 1, 'BLEND': 2}.get(m.get('alphaMode', 'OPAQUE'), 0)
        out += struct.pack('<I', mat_names[mi])
        out += struct.pack('<4f', *base)
        out += struct.pack('<ff', metallic, rough)
        out += struct.pack('<3f', *emissive)
        out += struct.pack('<f', float(m.get('alphaCutoff', 0.5)))
        out += struct.pack('<iiii', base_tex, nrm.get('index', -1), mr_tex, occ.get('index', -1))
        out += struct.pack('<ff', float(nrm.get('scale', 1.0)), float(occ.get('strength', 1.0)))
        out += struct.pack('<BB', 1 if m.get('doubleSided') else 0, alpha_mode)

    # ------------------------------------------------------------------ textures
    out += struct.pack('<I', len(textures_bytes))
    for mime, payload in textures_bytes:
        out += struct.pack('<BI', mime, len(payload))
        out += payload

    # ------------------------------------------------------------------ animations
    anims = g.get('animations', [])
    prepared = []
    for ai, anim in enumerate(anims):
        channels = []
        duration = 0.0
        for ch in anim['channels']:
            target = ch['target']
            path = {'translation': 0, 'rotation': 1, 'scale': 2}.get(target['path'])
            if path is None:
                continue
            sampler = anim['samplers'][ch['sampler']]
            times = [r[0] for r in accessor(g, b, sampler['input'])[0]]
            value_rows, comps = accessor(g, b, sampler['output'])
            if sampler.get('interpolation') == 'CUBICSPLINE':
                value_rows = value_rows[1::3]
            if not times:
                continue
            duration = max(duration, times[-1])
            channels.append((target['node'], path, times, value_rows, comps))
        prepared.append((ai, duration, channels))

    out += struct.pack('<I', len(prepared))
    for ai, duration, channels in prepared:
        out += struct.pack('<IfI', anim_names[ai], duration, len(channels))
        for node, path, times, values, comps in channels:
            out += struct.pack('<IBI', node, path, len(times))
            out += struct.pack('<%df' % len(times), *times)
            flat = [c for row in values for c in row]
            out += struct.pack('<%df' % len(flat), *flat)

    # ------------------------------------------------------------------ name table
    table = bytearray()
    table += struct.pack('<I', len(names.names))
    for n in names.names:
        raw = n.encode('utf-8')
        table += struct.pack('<H', len(raw)) + raw

    with open(dst, 'wb') as f:
        head = out[:8] + bytes(table) + out[8:]
        f.write(head)

    print('%s -> %s  %d bytes  nodes=%d meshes=%d materials=%d textures=%d anims=%d joints=%s' % (
        src, dst, len(head), len(nodes), len(meshes), len(materials), len(textures_bytes),
        len(prepared), len(skin['joints']) if skin else 0))


def stage_custom_fixture(dst: str) -> None:
    """Copy the import fixture next to the converted models.

    No.025-B needs the same small .glb on both sides of the `no022-lab` run: the iOS app finds
    `models/custom-lab.glb` and the Android app finds `assets/custom-lab.glb`, so the CI can ask
    the shipping importer to read a real file without the workflow file gaining a new step.
    No.026-E: the fixture is the skinned, animated, two-material character, so the import capture
    exercises the whole widened path and not just a static triangle.
    """
    import os
    import shutil
    source = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..',
                          'tests', 'fixtures', 'custom', 'skinned-character-lab.glb')
    source = os.path.normpath(source)
    if not os.path.isfile(source):
        return
    root = os.path.dirname(os.path.abspath(__file__))
    for part in (('..', '..', 'ios', 'BlowMagic', 'models', 'custom-lab.glb'),
                 ('..', '..', 'assets', 'creaturelab', 'custom-lab.glb')):
        target = os.path.normpath(os.path.join(root, *part))
        os.makedirs(os.path.dirname(target), exist_ok=True)
        if not os.path.isfile(target) or os.path.getmtime(target) < os.path.getmtime(source):
            shutil.copyfile(source, target)
            print('custom import fixture -> %s' % target)


if __name__ == '__main__':
    main(sys.argv[1], sys.argv[2])
    stage_custom_fixture(sys.argv[2])
