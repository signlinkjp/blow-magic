#!/usr/bin/env python3
"""Bake the fire dragon's COLOR_0 into its albedo maps, so every renderer shows the same dragon.

The bundled dragon stores its colour scheme in a per-vertex COLOR_0 attribute (deep red scales,
amber plates, red membrane, near-black spikes) over near-white albedo images. Android's Filament
loader applies COLOR_0, so it draws the red dragon. SceneKit does not expose it the same way: the
first attempt to feed it a `.color` geometry source made the four painted primitives disappear
from the iOS stage (the T-Rex, which has no COLOR_0, was unaffected).

So the colour is baked once, offline, into UV space:

  * each primitive's triangle is rasterised into UV space with the vertex colours interpolated
    barycentrically,
  * that colour map is multiplied into the material's albedo in linear light,
  * the COLOR_0 attribute is removed from the primitive,

which leaves one albedo image per material that any renderer composites identically. The normal
maps, UVs, skin, animation and material factors are untouched.

    python3 tools/lab/bake_vertex_colors.py assets/creaturelab/models/fire-dragon.glb
"""
import io
import json
import struct
import sys
from pathlib import Path

import numpy as np
from PIL import Image

CT = {5120: ('b', 1), 5121: ('B', 1), 5122: ('h', 2), 5123: ('H', 2), 5125: ('I', 4), 5126: ('f', 4)}
NC = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4, 'MAT4': 16}


def load_glb(path):
    data = Path(path).read_bytes()
    magic, version, length = struct.unpack_from('<III', data, 0)
    if magic != 0x46546C67:
        raise SystemExit('not a GLB: ' + str(path))
    off, js, binary = 12, None, b''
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
    count = a['count']
    if stride == size * comps:
        flat = np.frombuffer(b, dtype=np.dtype('<' + fmt), count=count * comps, offset=start)
        out = flat.reshape(count, comps).astype(np.float64)
    else:
        out = np.zeros((count, comps))
        for k in range(count):
            out[k] = struct.unpack_from('<' + fmt * comps, b, start + k * stride)
    if a.get('normalized'):
        # COLOR_0 in the bundled dragon is normalized UInt16 (65535 = 1.0).
        divisor = {5121: 255.0, 5123: 65535.0, 5120: 127.0, 5122: 32767.0}.get(a['componentType'])
        if divisor:
            out = out / divisor
    return out


def image_of(g, b, texture_index):
    src = g['textures'][texture_index]['source']
    image = g['images'][src]
    bv = g['bufferViews'][image['bufferView']]
    start = bv.get('byteOffset', 0)
    raw = b[start:start + bv['byteLength']]
    return np.asarray(Image.open(io.BytesIO(raw)).convert('RGB'), dtype=np.float64) / 255.0, raw, image.get('mimeType', 'image/jpeg')


def srgb_to_linear(x):
    return np.where(x <= 0.04045, x / 12.92, ((x + 0.055) / 1.055) ** 2.4)


def linear_to_srgb(x):
    x = np.clip(x, 0, 1)
    return np.where(x <= 0.0031308, x * 12.92, 1.055 * np.power(x, 1 / 2.4) - 0.055)


def raster_colour(pos_uv, colours, tri, size):
    """`colours` is the full per-vertex colour array; `tri` indexes into both arrays."""
    """Rasterise one UV triangle with barycentric colour interpolation into `buf`/`mask`."""
    w, h = size
    buf = np.zeros((h, w, 3))
    mask = np.zeros((h, w), dtype=bool)
    uv = pos_uv[tri]
    # pixel space (flip v so image rows go down)
    xs = uv[:, 0] * (w - 1)
    ys = (1 - uv[:, 1]) * (h - 1)
    minx, maxx = int(np.floor(xs.min())), int(np.ceil(xs.max()))
    miny, maxy = int(np.floor(ys.min())), int(np.ceil(ys.max()))
    minx, maxx = max(0, minx), min(w - 1, maxx)
    miny, maxy = max(0, miny), min(h - 1, maxy)
    if maxx < minx or maxy < miny:
        return buf, mask
    x0, x1, x2 = xs
    y0, y1, y2 = ys
    denom = (y1 - y2) * (x0 - x2) + (x2 - x1) * (y0 - y2)
    if abs(denom) < 1e-12:
        return buf, mask
    gy, gx = np.mgrid[miny:maxy + 1, minx:maxx + 1]
    px = gx + 0.5
    py = gy + 0.5
    l0 = ((y1 - y2) * (px - x2) + (x2 - x1) * (py - y2)) / denom
    l1 = ((y2 - y0) * (px - x2) + (x0 - x2) * (py - y2)) / denom
    l2 = 1.0 - l0 - l1
    inside = (l0 >= -1e-4) & (l1 >= -1e-4) & (l2 >= -1e-4)
    if not inside.any():
        return buf, mask
    c = (l0[..., None] * colours[tri[0]] + l1[..., None] * colours[tri[1]] + l2[..., None] * colours[tri[2]])
    buf[miny:maxy + 1, minx:maxx + 1] = np.where(inside[..., None], c, 0.0)
    mask[miny:maxy + 1, minx:maxx + 1] = inside
    return buf, mask


def dilate(buf, mask, rounds=6):
    """Grow the covered area a few pixels so bilinear sampling never picks up an unpainted seam."""
    for _ in range(rounds):
        acc = np.zeros_like(buf)
        count = np.zeros(mask.shape)
        for dy in (-1, 0, 1):
            for dx in (-1, 0, 1):
                if dx == 0 and dy == 0:
                    continue
                shifted_mask = np.roll(np.roll(mask, dy, 0), dx, 1)
                shifted = np.roll(np.roll(buf, dy, 0), dx, 1)
                acc += shifted * shifted_mask[..., None]
                count += shifted_mask
        grow = (~mask) & (count > 0)
        buf = np.where(grow[..., None], acc / np.maximum(count, 1)[..., None], buf)
        mask = mask | grow
    return buf, mask


def main(path):
    path = Path(path)
    g, binary = load_glb(path)
    mats = g['materials']
    per_material = {}

    for mesh in g['meshes']:
        for primitive in mesh['primitives']:
            attrs = primitive['attributes']
            if 'COLOR_0' not in attrs or 'TEXCOORD_0' not in attrs:
                continue
            material = primitive.get('material', 0)
            pbr = mats[material].get('pbrMetallicRoughness', {})
            if 'baseColorTexture' not in pbr:
                continue
            uv = accessor(g, binary, attrs['TEXCOORD_0'])
            col = accessor(g, binary, attrs['COLOR_0'])
            if col.shape[1] == 3:
                col = np.c_[col, np.ones(len(col))]
            idx = accessor(g, binary, primitive['indices'])[:, 0].astype(np.int64) if 'indices' in primitive \
                else np.arange(len(uv))
            albedo, raw, mime = image_of(g, binary, pbr['baseColorTexture']['index'])
            h, w = albedo.shape[:2]
            entry = per_material.setdefault(material, {
                'size': (w, h), 'buf': np.zeros((h, w, 3)), 'mask': np.zeros((h, w), dtype=bool),
                'albedo': albedo, 'count': 0})
            entry['count'] += 1
            tris = idx.reshape(-1, 3)
            for tri in tris:
                b_, m_ = raster_colour(uv, col[:, :3], tri, (w, h))
                entry['buf'] = np.where(m_[..., None], b_, entry['buf'])
                entry['mask'] |= m_
            print('  primitive material %-10s %6d tris, %5d verts, %dx%d' % (
                mats[material].get('name'), len(tris), len(uv), w, h))

    if not per_material:
        print('nothing to bake (no COLOR_0 with UVs)')
        return

    # append one baked albedo per material and repoint it
    for material, entry in per_material.items():
        buf, mask = dilate(entry['buf'], entry['mask'], rounds=6)
        coverage = mask.mean()
        albedo_linear = srgb_to_linear(entry['albedo'])
        tinted = np.where(mask[..., None], albedo_linear * np.clip(buf, 0, 1), albedo_linear)
        srgb = linear_to_srgb(tinted)
        img = Image.fromarray((srgb * 255).round().astype(np.uint8), 'RGB')
        out = io.BytesIO()
        img.save(out, format='JPEG', quality=92, optimize=True, progressive=False)
        payload = out.getvalue()
        pad = (-len(binary)) % 4
        binary += b'\0' * pad
        offset = len(binary)
        binary += payload
        g['bufferViews'].append({'buffer': 0, 'byteOffset': offset, 'byteLength': len(payload)})
        g['images'].append({'bufferView': len(g['bufferViews']) - 1, 'mimeType': 'image/jpeg'})
        g.setdefault('samplers', [{'wrapS': 10497, 'wrapT': 10497}])
        g['textures'].append({'sampler': 0, 'source': len(g['images']) - 1})
        g['materials'][material]['pbrMetallicRoughness']['baseColorTexture'] = {
            'index': len(g['textures']) - 1}
        print('baked %-10s coverage %.1f%% -> %d bytes' % (mats[material].get('name'), coverage * 100, len(payload)))

    # remove COLOR_0 so no renderer applies it twice
    for mesh in g['meshes']:
        for primitive in mesh['primitives']:
            primitive['attributes'].pop('COLOR_0', None)

    js = json.dumps(g, separators=(',', ':')).encode('utf-8')
    js += b' ' * ((-len(js)) % 4)
    bin_chunk = binary + b'\0' * ((-len(binary)) % 4)
    g['buffers'] = [{'byteLength': len(bin_chunk)}]
    js = json.dumps(g, separators=(',', ':')).encode('utf-8')
    js += b' ' * ((-len(js)) % 4)
    total = 12 + 8 + len(js) + 8 + len(bin_chunk)
    out = bytearray()
    out += struct.pack('<III', 0x46546C67, 2, total)
    out += struct.pack('<II', len(js), 0x4E4F534A) + js
    out += struct.pack('<II', len(bin_chunk), 0x004E4942) + bin_chunk
    path.write_bytes(bytes(out))
    print('%s -> %d bytes' % (path, total))


if __name__ == '__main__':
    main(sys.argv[1] if len(sys.argv) > 1 else 'assets/creaturelab/models/fire-dragon.glb')
