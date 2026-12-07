#!/usr/bin/env python3
"""Build the small "lab set" GLB used by the No.022 creature lab.

Contents (all original geometry, no third-party assets):
  * Ground   - a matte plane at y = 0 that catches the key light's shadow
  * Spark00..Spark23 - unit spheres with an emissive material, moved from the mouth
    each frame to draw the magic breath

The lab normalises every creature to about 1.0 unit of height, so all sizes here are
in that same normalised space.

    python3 tools/lab/make_effects_glb.py assets/creaturelab/models/lab-set.glb
"""
import json
import math
import struct
import sys

SPARKS = 24


def sphere(rings=10, segments=14, radius=1.0):
    verts, norms, uvs, idx = [], [], [], []
    verts.append((0.0, radius, 0.0)); norms.append((0.0, 1.0, 0.0)); uvs.append((0.5, 0.0))
    for r in range(1, rings):
        phi = math.pi * r / rings
        y = radius * math.cos(phi)
        s = math.sin(phi)
        for seg in range(segments):
            th = 2.0 * math.pi * seg / segments
            x = radius * s * math.cos(th)
            z = radius * s * math.sin(th)
            verts.append((x, y, z))
            n = math.sqrt(x * x + y * y + z * z) or 1.0
            norms.append((x / n, y / n, z / n))
            uvs.append((seg / segments, r / rings))
    verts.append((0.0, -radius, 0.0)); norms.append((0.0, -1.0, 0.0)); uvs.append((0.5, 1.0))
    south = len(verts) - 1
    for seg in range(segments):
        idx += [0, 1 + seg, 1 + (seg + 1) % segments]
    for r in range(rings - 2):
        for seg in range(segments):
            a = 1 + r * segments + seg
            b = 1 + r * segments + (seg + 1) % segments
            c = a + segments
            d = b + segments
            idx += [a, c, b, b, c, d]
    base = 1 + (rings - 2) * segments
    for seg in range(segments):
        a = base + seg
        b = base + (seg + 1) % segments
        idx += [south, b, a]
    return verts, norms, uvs, idx


def plane(size=8.0):
    h = size / 2.0
    verts = [(-h, 0.0, -h), (h, 0.0, -h), (h, 0.0, h), (-h, 0.0, h)]
    norms = [(0.0, 1.0, 0.0)] * 4
    uvs = [(0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)]
    idx = [0, 2, 1, 0, 3, 2]
    return verts, norms, uvs, idx


class Builder:
    def __init__(self):
        self.bin = bytearray()
        self.accessors = []
        self.buffer_views = []

    def view(self, data, target=None):
        while len(self.bin) % 4:
            self.bin.append(0)
        offset = len(self.bin)
        self.bin.extend(data)
        bv = {"buffer": 0, "byteOffset": offset, "byteLength": len(data)}
        if target:
            bv["target"] = target
        self.buffer_views.append(bv)
        return len(self.buffer_views) - 1

    def accessor(self, data, component, count, typ, target, minmax=None):
        bv = self.view(data, target)
        acc = {"bufferView": bv, "componentType": component, "count": count, "type": typ}
        if minmax:
            acc["min"], acc["max"] = minmax
        self.accessors.append(acc)
        return len(self.accessors) - 1

    def floats(self, values, typ, ncomp, target=34962):
        flat = [c for v in values for c in v]
        data = struct.pack("<%df" % len(flat), *flat)
        mins = [min(v[i] for v in values) for i in range(ncomp)]
        maxs = [max(v[i] for v in values) for i in range(ncomp)]
        return self.accessor(data, 5126, len(values), typ, target, (mins, maxs))

    def indices(self, values):
        data = struct.pack("<%dH" % len(values), *values)
        return self.accessor(data, 5123, len(values), "SCALAR", 34963, ([min(values)], [max(values)]))


def main(out):
    b = Builder()
    sv, sn, su, si = sphere()
    sp_pos = b.floats(sv, "VEC3", 3)
    sp_nrm = b.floats(sn, "VEC3", 3)
    sp_uv = b.floats(su, "VEC2", 2)
    sp_idx = b.indices(si)
    gv, gn, gu, gi = plane()
    gr_pos = b.floats(gv, "VEC3", 3)
    gr_nrm = b.floats(gn, "VEC3", 3)
    gr_uv = b.floats(gu, "VEC2", 2)
    gr_idx = b.indices(gi)

    materials = [
        {
            "name": "LabGround",
            "doubleSided": True,
            "pbrMetallicRoughness": {
                "baseColorFactor": [0.055, 0.062, 0.075, 1.0],
                "metallicFactor": 0.0,
                "roughnessFactor": 0.82,
            },
        },
        {
            "name": "MagicBreath",
            "doubleSided": False,
            "emissiveFactor": [1.0, 0.42, 0.09],
            "pbrMetallicRoughness": {
                "baseColorFactor": [0.0, 0.0, 0.0, 1.0],
                "metallicFactor": 0.0,
                "roughnessFactor": 0.35,
            },
        },
    ]

    meshes = [
        {"name": "SparkMesh", "primitives": [{
            "attributes": {"POSITION": sp_pos, "NORMAL": sp_nrm, "TEXCOORD_0": sp_uv},
            "indices": sp_idx, "material": 1, "mode": 4}]},
        {"name": "GroundMesh", "primitives": [{
            "attributes": {"POSITION": gr_pos, "NORMAL": gr_nrm, "TEXCOORD_0": gr_uv},
            "indices": gr_idx, "material": 0, "mode": 4}]},
    ]

    nodes = [{"name": "Ground", "mesh": 1, "translation": [0.0, 0.001, 0.0]}]
    for i in range(SPARKS):
        nodes.append({
            "name": "Spark%02d" % i,
            "mesh": 0,
            "translation": [0.0, -50.0, 0.0],
            "scale": [0.001, 0.001, 0.001],
        })

    gltf = {
        "asset": {"version": "2.0", "generator": "BLOW MAGIC No.022 lab set (original geometry)"},
        "scene": 0,
        "scenes": [{"name": "LabSet", "nodes": list(range(len(nodes)))}],
        "nodes": nodes,
        "meshes": meshes,
        "materials": materials,
        "accessors": b.accessors,
        "bufferViews": b.buffer_views,
        "buffers": [{"byteLength": len(b.bin)}],
    }
    js = json.dumps(gltf, separators=(",", ":")).encode("utf-8")
    while len(js) % 4:
        js += b" "
    bin_data = bytes(b.bin)
    while len(bin_data) % 4:
        bin_data += b"\x00"
    total = 12 + 8 + len(js) + 8 + len(bin_data)
    with open(out, "wb") as f:
        f.write(struct.pack("<III", 0x46546C67, 2, total))
        f.write(struct.pack("<II", len(js), 0x4E4F534A)); f.write(js)
        f.write(struct.pack("<II", len(bin_data), 0x004E4942)); f.write(bin_data)
    print("wrote", out, total, "bytes,", SPARKS, "sparks,", len(si), "sphere indices")


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "assets/creaturelab/models/lab-set.glb")
