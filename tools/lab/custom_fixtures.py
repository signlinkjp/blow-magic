#!/usr/bin/env python3
"""Build the fixture set for the bring-your-own-creature import (No.025-B).

Every fixture is a real .glb file, built here from explicit binary data so the
tests check the decoders against bytes rather than against a mock. The manifest
next to them says what each one must do:

  * ``issue`` is the reason code the preflight/diagnose step must report, or
    ``None`` when the file is inside the supported profile and must decode;
  * ``vertices`` / ``triangles`` / ``bounds`` describe the mesh a decoder has to
    produce, so the two platforms can be compared number for number.

Run: python3 tools/lab/custom_fixtures.py --out tests/fixtures/custom
"""
from __future__ import annotations

import argparse
import json
import struct
import zlib
from pathlib import Path

# --------------------------------------------------------------------------- PNG

def png(width: int, height: int, color_type: int = 2, bit_depth: int = 8) -> bytes:
    """A valid, tiny PNG header plus enough IDAT to be a real file."""
    def chunk(kind: bytes, data: bytes) -> bytes:
        return (struct.pack(">I", len(data)) + kind + data
                + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF))
    ihdr = struct.pack(">IIBBBBB", width, height, bit_depth, color_type, 0, 0, 0)
    raw = b"".join(b"\x00" + bytes([40, 90, 200] * width) for _ in range(height))
    if color_type == 6:
        raw = b"".join(b"\x00" + bytes([40, 90, 200, 255] * width) for _ in range(height))
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr)
            + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b""))


# --------------------------------------------------------------------------- GLB

class Builder:
    """One buffer; accessors/bufferViews are appended in the order asked for."""

    def __init__(self) -> None:
        self.bin = bytearray()
        self.views: list[dict] = []
        self.accessors: list[dict] = []

    def _align(self, size: int) -> None:
        while len(self.bin) % size:
            self.bin.append(0)

    def view(self, data: bytes, target: int | None = None, stride: int | None = None) -> int:
        while len(self.bin) % 4:
            self.bin.append(0)
        offset = len(self.bin)
        self.bin.extend(data)
        item = {"buffer": 0, "byteOffset": offset, "byteLength": len(data)}
        if target is not None:
            item["target"] = target
        if stride is not None:
            item["byteStride"] = stride
        self.views.append(item)
        return len(self.views) - 1

    def positions(self, values: list[float], byte_offset: int = 0, minmax: bool = True) -> int:
        data = b"".join(struct.pack("<f", v) for v in values)
        view = self.view(data, 34962)
        count = len(values) // 3
        acc = {"bufferView": view, "componentType": 5126, "count": count, "type": "VEC3"}
        if byte_offset:
            acc["byteOffset"] = byte_offset
        if minmax:
            acc["min"] = [min(values[i::3]) for i in range(3)]
            acc["max"] = [max(values[i::3]) for i in range(3)]
        self.accessors.append(acc)
        return len(self.accessors) - 1

    def uv(self, values: list[float]) -> int:
        data = b"".join(struct.pack("<f", v) for v in values)
        view = self.view(data, 34962)
        self.accessors.append({"bufferView": view, "componentType": 5126,
                               "count": len(values) // 2, "type": "VEC2"})
        return len(self.accessors) - 1

    def normals(self, values: list[float]) -> int:
        data = b"".join(struct.pack("<f", v) for v in values)
        view = self.view(data, 34962)
        self.accessors.append({"bufferView": view, "componentType": 5126,
                               "count": len(values) // 3, "type": "VEC3"})
        return len(self.accessors) - 1

    def indices(self, values: list[int], component: int = 5125) -> int:
        fmt = {5121: "<B", 5123: "<H", 5125: "<I"}[component]
        data = b"".join(struct.pack(fmt, v) for v in values)
        view = self.view(data, 34963)
        self.accessors.append({"bufferView": view, "componentType": component,
                               "count": len(values), "type": "SCALAR"})
        return len(self.accessors) - 1

    def joints(self, values: list[int]) -> int:
        data = b"".join(struct.pack("<4H", *values[i:i + 4]) for i in range(0, len(values), 4))
        view = self.view(data, 34962)
        self.accessors.append({"bufferView": view, "componentType": 5123,
                               "count": len(values) // 4, "type": "VEC4"})
        return len(self.accessors) - 1

    def weights(self, values: list[float]) -> int:
        data = b"".join(struct.pack("<4f", *values[i:i + 4]) for i in range(0, len(values), 4))
        view = self.view(data, 34962)
        self.accessors.append({"bufferView": view, "componentType": 5126,
                               "count": len(values) // 4, "type": "VEC4"})
        return len(self.accessors) - 1

    def mat4(self, values: list[float]) -> int:
        data = b"".join(struct.pack("<f", v) for v in values)
        view = self.view(data)
        self.accessors.append({"bufferView": view, "componentType": 5126,
                               "count": len(values) // 16, "type": "MAT4"})
        return len(self.accessors) - 1

    def image(self, data: bytes, mime: str = "image/png") -> int:
        view = self.view(data)
        self.images.append({"bufferView": view, "mimeType": mime})
        return len(self.images) - 1

    images: list[dict]  # set by glb()

    def glb(self, root: dict) -> bytes:
        root["buffers"] = [{"byteLength": len(self.bin)}]
        root["bufferViews"] = self.views
        root["accessors"] = self.accessors
        json_bytes = json.dumps(root, separators=(",", ":")).encode()
        while len(json_bytes) % 4:
            json_bytes += b" "
        binary = bytes(self.bin)
        while len(binary) % 4:
            binary += b"\x00"
        total = 12 + 8 + len(json_bytes) + (8 + len(binary) if binary else 0)
        out = bytearray()
        out += struct.pack("<III", 0x46546C67, 2, total)
        out += struct.pack("<II", len(json_bytes), 0x4E4F534A) + json_bytes
        if binary:
            out += struct.pack("<II", len(binary), 0x004E4942) + binary
        return bytes(out)


TRI_POS = [0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0]
QUAD_POS = TRI_POS + [1.0, 1.0, 0.0]
TRI_UV = [0.0, 0.0, 1.0, 0.0, 0.0, 1.0]
TRI_NRM = [0.0, 0.0, 1.0, 0.0, 0.0, 1.0, 0.0, 0.0, 1.0]


def base_root(nodes: list[dict] | None = None, meshes: list[dict] | None = None, **extra) -> dict:
    root = {
        "asset": {"version": "2.0", "generator": "blow-magic-custom-fixtures"},
        "scene": 0,
        "scenes": [{"nodes": [0]}],
        "nodes": nodes if nodes is not None else [{"mesh": 0}],
        "meshes": meshes,
    }
    root.update(extra)
    return root


def mesh(attributes: dict, indices: int, material: int | None = None, mode: int = 4) -> dict:
    prim = {"attributes": attributes, "indices": indices, "mode": mode}
    if material is not None:
        prim["material"] = material
    return {"name": "fixture", "primitives": [prim]}


def build_all() -> dict[str, tuple[bytes, dict]]:
    """name -> (bytes, manifest entry)."""
    out: dict[str, tuple[bytes, dict]] = {}

    def add(name: str, data: bytes, **entry) -> None:
        out[name] = (data, entry)

    # 1. the original narrow profile: three vertices, UVs and one PNG
    b = Builder(); b.images = []
    pos = b.positions(TRI_POS); uv = b.uv(TRI_UV); idx = b.indices([0, 1, 2])
    img = b.image(png(8, 8))
    root = base_root(images=b.images, meshes=[mesh({"POSITION": pos, "TEXCOORD_0": uv}, idx, 0)],
                     materials=[{"pbrMetallicRoughness": {
                         "baseColorFactor": [1, 1, 1, 1], "metallicFactor": 0.1,
                         "roughnessFactor": 0.7, "baseColorTexture": {"index": 0}}}],
                     textures=[{"source": img, "sampler": 0}],
                     samplers=[{"wrapS": 33071, "wrapT": 33071}])
    add("static-uv-texture.glb", b.glb(root), issue=None, vertices=3, triangles=1,
        bounds=[0.0, 0.0, 0.0, 1.0, 1.0, 0.0], textured=True)

    # 2. what Blender/Tripo emit for one static mesh: NORMAL, its own accessor order,
    #    16-bit indices and a sampler — nothing of it is a rig.
    b = Builder(); b.images = []
    pos = b.positions([v * 2.0 for v in TRI_POS]); nrm = b.normals(TRI_NRM)
    uv = b.uv(TRI_UV); idx = b.indices([0, 1, 2], 5123)
    img = b.image(png(16, 16))
    root = base_root(images=b.images, meshes=[mesh({"POSITION": pos, "NORMAL": nrm, "TEXCOORD_0": uv}, idx, 0)],
                     materials=[{"name": "skin", "pbrMetallicRoughness": {
                         "baseColorFactor": [1, 1, 1, 1], "metallicFactor": 0.0,
                         "roughnessFactor": 0.9, "baseColorTexture": {"index": 0}}}],
                     textures=[{"source": img, "sampler": 0}],
                     samplers=[{"wrapS": 10497, "wrapT": 10497}])
    add("static-normals-typical.glb", b.glb(root), issue=None, vertices=3, triangles=1,
        bounds=[0.0, 0.0, 0.0, 2.0, 2.0, 0.0], textured=True)

    # 3. a node transform: the mesh is a unit triangle, the node makes it 0.5 tall
    #    and moves it up, so a decoder that ignores the node reports the wrong box.
    b = Builder(); b.images = []
    pos = b.positions(TRI_POS); idx = b.indices([0, 1, 2])
    root = base_root(nodes=[{"mesh": 0, "name": "root",
                             "translation": [0.0, 1.0, 0.0],
                             "scale": [1.0, 0.5, 1.0]},
                            ],
                     meshes=[{"primitives": [{"attributes": {"POSITION": pos}, "indices": idx}]}])
    add("static-node-transform.glb", b.glb(root), issue=None, vertices=3, triangles=1,
        bounds=[0.0, 1.0, 0.0, 1.0, 1.5, 0.0], textured=False)

    # 4. a quad, no texture, base colour only
    b = Builder(); b.images = []
    pos = b.positions(QUAD_POS); idx = b.indices([0, 1, 2, 1, 3, 2])
    root = base_root(meshes=[mesh({"POSITION": pos}, idx, 0)],
                     materials=[{"pbrMetallicRoughness": {
                         "baseColorFactor": [0.2, 0.4, 0.6, 1], "metallicFactor": 0.35,
                         "roughnessFactor": 0.72}}])
    add("static-quad-colour.glb", b.glb(root), issue=None, vertices=4, triangles=2,
        bounds=[0.0, 0.0, 0.0, 1.0, 1.0, 0.0], textured=False)

    # 5. No.026-E: a rig. One joint above the mesh, an identity bind matrix, every vertex fully
    #    weighted to it — the smallest file that still needs a real skin solve.
    b = Builder(); b.images = []
    pos = b.positions(TRI_POS); nrm = b.normals(TRI_NRM)
    joint = b.joints([0, 0, 0, 0] * 3); weight = b.weights([1, 0, 0, 0] * 3)
    bind = b.mat4([1,0,0,0, 0,1,0,0, 0,0,1,0, 0,0,0,1])
    idx = b.indices([0, 1, 2])
    root = base_root(nodes=[{"name": "root", "children": [1, 2]},
                            {"name": "joint", "translation": [0.0, 1.0, 0.0]},
                            {"name": "body", "mesh": 0, "skin": 0}],
                     meshes=[mesh({"POSITION": pos, "NORMAL": nrm,
                                   "JOINTS_0": joint, "WEIGHTS_0": weight}, idx)],
                     skins=[{"joints": [1], "inverseBindMatrices": bind}],
                     animations=[])
    add("rigged-simple.glb", b.glb(root), issue=None, vertices=3, triangles=1,
        bounds=[0.0, 1.0, 0.0, 1.0, 2.0, 0.0], textured=False, skinned=True)

    # 6. No.026-E: an animation on a static mesh. Its first keyframe is a quarter turn about Z, so a
    #    decoder that ignores the clip draws the rest pose and reports the wrong box.
    b = Builder(); b.images = []
    pos = b.positions(TRI_POS); idx = b.indices([0, 1, 2])
    times = b.view(b"".join(struct.pack("<f", t) for t in (0.0, 1.0)))
    b.accessors.append({"bufferView": times, "componentType": 5126, "count": 2, "type": "SCALAR"})
    s2 = 0.70710678
    values = b.view(b"".join(struct.pack("<4f", *q) for q in
                             ((0.0, 0.0, s2, s2), (0.0, 0.0, 1.0, 0.0))))
    b.accessors.append({"bufferView": values, "componentType": 5126, "count": 2, "type": "VEC4"})
    time_acc, value_acc = len(b.accessors) - 2, len(b.accessors) - 1
    root = base_root(meshes=[mesh({"POSITION": pos}, idx)],
                     animations=[{"channels": [{"sampler": 0, "target": {"node": 0, "path": "rotation"}}],
                                  "samplers": [{"input": time_acc, "output": value_acc}]}])
    add("animated-simple.glb", b.glb(root), issue=None, vertices=3, triangles=1,
        bounds=[-1.0, 0.0, 0.0, 0.0, 1.0, 0.0], textured=False, animated=True)

    # 6b. No.026-E: a cloth sheet — authored NORMAL and `doubleSided: true`. Dropping either
    #     culls the sheet and leaves the body's flat colour showing, which is exactly how the
    #     first Tengu import looked wrong.
    b = Builder(); b.images = []
    pos = b.positions(QUAD_POS); nrm = b.normals([0.0, 0.0, 1.0] * 4)
    idx = b.indices([0, 1, 2, 1, 3, 2])
    root = base_root(meshes=[mesh({"POSITION": pos, "NORMAL": nrm}, idx, 0)],
                     materials=[{"doubleSided": True, "pbrMetallicRoughness": {
                         "baseColorFactor": [0.1, 0.45, 0.2, 1], "metallicFactor": 0.0,
                         "roughnessFactor": 0.8}}])
    add("double-sided-normals.glb", b.glb(root), issue=None, vertices=4, triangles=2,
        bounds=[0.0, 0.0, 0.0, 1.0, 1.0, 0.0], textured=False, normals=4, doubleSided=1)

    # 7. two primitives in one mesh: both are kept, side by side in the merged mesh
    b = Builder(); b.images = []
    pos = b.positions(TRI_POS); idx = b.indices([0, 1, 2])
    root = base_root(meshes=[{"primitives": [
        {"attributes": {"POSITION": pos}, "indices": idx},
        {"attributes": {"POSITION": pos}, "indices": idx}]}])
    add("multi-primitive.glb", b.glb(root), issue=None, vertices=6, triangles=2,
        bounds=[0.0, 0.0, 0.0, 1.0, 1.0, 0.0], textured=False)

    # 7b. two meshes in one file, drawn by two nodes at different heights
    b = Builder(); b.images = []
    pos = b.positions(TRI_POS); idx = b.indices([0, 1, 2])
    root = base_root(nodes=[{"children": [1, 2]},
                            {"mesh": 0, "translation": [0.0, 0.0, 0.0]},
                            {"mesh": 1, "translation": [0.0, 2.0, 0.0]}],
                     meshes=[mesh({"POSITION": pos}, idx), mesh({"POSITION": pos}, idx)])
    add("multi-mesh-nodes.glb", b.glb(root), issue=None, vertices=6, triangles=2,
        bounds=[0.0, 0.0, 0.0, 1.0, 3.0, 0.0], textured=False)

    # 7d. No.026-E: the CI's own imported character — a skinned, animated, two-material model
    #     with one embedded PNG, small enough to stay a fixture and rich enough that the capture
    #     fails if any part of the new import path (skin, clip, material split, texture) breaks.
    b = Builder(); b.images = []
    octa = [0.0,0.0,0.0, 0.5,0.0,0.5, 0.0,0.0,1.0, -0.5,0.0,0.5,
            0.0,1.0,0.5, 0.0,-1.0,0.5]
    octa_idx = [0,1,4, 1,2,4, 2,3,4, 3,0,4, 1,0,5, 2,1,5, 3,2,5, 0,3,5]
    body_pos = b.positions(octa)
    body_uv = b.uv([0.5,0.5]*len(octa)//2*2 if False else [0.25,0.25, 0.75,0.25, 0.75,0.75, 0.25,0.75, 0.5,0.0, 0.5,1.0])
    body_joint = b.joints([0,0,0,0]*len(octa)//3*3 if False else [0,0,0,0]*6)
    body_weight = b.weights([1,0,0,0]*6)
    body_idx = b.indices(octa_idx)
    eye = b.positions([0.0,0.15,1.02, 0.3,0.15,0.86, 0.0,0.55,0.86])
    eye_joint = b.joints([0,0,0,0]*3); eye_weight = b.weights([1,0,0,0]*3)
    eye_idx = b.indices([0,2,1])  # wound away from the camera: only a double-sided material shows it
    img = b.image(png(8, 8, color_type=6))
    bind = b.mat4([1,0,0,0, 0,1,0,0, 0,0,1,0, 0,0,0,1])
    times = b.view(b"".join(struct.pack("<f", t) for t in (0.0, 1.0)))
    b.accessors.append({"bufferView": times, "componentType": 5126, "count": 2, "type": "SCALAR"})
    s2 = 0.92387953
    rot = b.view(b"".join(struct.pack("<4f", *q) for q in ((0.0,0.38268343,0.0,s2), (0.0,0.0,0.0,1.0))))
    b.accessors.append({"bufferView": rot, "componentType": 5126, "count": 2, "type": "VEC4"})
    rot_time, rot_value = len(b.accessors)-2, len(b.accessors)-1
    root = base_root(nodes=[{"name": "root", "children": [1, 2]},
                            {"name": "Hips", "translation": [0.0, 0.9, 0.0]},
                            {"name": "Body", "mesh": 0, "skin": 0}],
                     meshes=[{"primitives": [
                         {"attributes": {"POSITION": body_pos, "TEXCOORD_0": body_uv,
                                         "JOINTS_0": body_joint, "WEIGHTS_0": body_weight},
                          "indices": body_idx, "material": 0},
                         {"attributes": {"POSITION": eye, "JOINTS_0": eye_joint, "WEIGHTS_0": eye_weight},
                          "indices": eye_idx, "material": 1},
                     ]}],
                     materials=[{"pbrMetallicRoughness": {"baseColorFactor": [1,1,1,1],
                                                          "baseColorTexture": {"index": 0}}},
                                {"doubleSided": True, "pbrMetallicRoughness": {"baseColorFactor": [1.0,0.35,0.08,1],
                                                                                "metallicFactor": 0.1, "roughnessFactor": 0.5}}],
                     images=b.images, textures=[{"source": img}],
                     skins=[{"joints": [1], "inverseBindMatrices": bind}],
                     animations=[{"channels": [{"sampler": 0, "target": {"node": 1, "path": "rotation"}}],
                                  "samplers": [{"input": rot_time, "output": rot_value}]}])
    add("skinned-character-lab.glb", b.glb(root), issue=None, vertices=9, triangles=9,
        bounds=[0.0, -0.1, 0.0, 0.82, 1.9, 0.721], textured=True, skinned=True, animated=True)

    # 7c. a mesh that claims more vertices than the profile allows (the decoder answers from the
    #     accessor count alone, so the file itself stays tiny)
    b = Builder(); b.images = []
    pos = b.positions(TRI_POS); idx = b.indices([0, 1, 2])
    b.accessors[pos]["count"] = 300_001
    root = base_root(meshes=[mesh({"POSITION": pos}, idx)])
    add("reject-too-many-vertices.glb", b.glb(root), issue="modelTooComplex")

    # No.027-A: a valid strided accessor ending exactly at its bufferView boundary.
    # A four-byte prefix and four-byte padding between vertices must not be rejected.
    b = Builder(); b.images = []
    payload = bytes(4) + b"".join(
        struct.pack("<3f", *TRI_POS[i:i+3]) + (bytes(4) if i < 6 else b"")
        for i in range(0, 9, 3))
    view = b.view(payload, 34962, stride=16)
    b.accessors.append({"bufferView": view, "byteOffset": 4, "componentType": 5126,
                        "count": 3, "type": "VEC3",
                        "min": [0, 0, 0], "max": [1, 1, 0]})
    idx = b.indices([0, 1, 2])
    root = base_root(meshes=[mesh({"POSITION": 0}, idx)])
    add("static-strided-view-boundary.glb", b.glb(root), issue=None, vertices=3, triangles=1,
        bounds=[0.0, 0.0, 0.0, 1.0, 1.0, 0.0], textured=False)

    # No.027: invalid accessor references must return a reason, never trap the app.
    for field in ("POSITION", "NORMAL", "indices"):
        b = Builder(); b.images = []
        pos = b.positions(TRI_POS); idx = b.indices([0, 1, 2])
        attrs = {"POSITION": pos}
        if field == "indices":
            idx = 999
        else:
            attrs[field] = 999
        root = base_root(meshes=[mesh(attrs, idx)])
        add(f"reject-invalid-{field.lower()}-accessor.glb", b.glb(root), issue="malformed")

    b = Builder(); b.images = []
    pos = b.positions(TRI_POS); idx = b.indices([0, 1, 2])
    joints = b.joints([0, 0, 0, 0] * 3)
    root = base_root(nodes=[{"mesh": 0, "skin": 0}, {}],
                     meshes=[mesh({"POSITION": pos, "JOINTS_0": joints, "WEIGHTS_0": 999}, idx)],
                     skins=[{"joints": [1]}])
    add("reject-invalid-weights-accessor.glb", b.glb(root), issue="malformed")

    # The next view contains enough bytes to mask an accessor overrun if only BIN is checked.
    b = Builder(); b.images = []
    pos = b.positions(TRI_POS); idx = b.indices([0, 1, 2])
    b.view(bytes(64))
    b.views[b.accessors[pos]["bufferView"]]["byteLength"] = 12
    root = base_root(meshes=[mesh({"POSITION": pos}, idx)])
    add("reject-accessor-cross-view.glb", b.glb(root), issue="malformed")

    # A large declared stride/count must be rejected without a 32-bit multiplication overflow.
    b = Builder(); b.images = []
    pos = b.positions(TRI_POS); idx = b.indices([0, 1, 2])
    b.views[b.accessors[pos]["bufferView"]]["byteStride"] = 16777216
    b.accessors[pos]["count"] = 257
    root = base_root(meshes=[mesh({"POSITION": pos}, idx)])
    add("reject-accessor-stride-overflow.glb", b.glb(root), issue="malformed")

    # 9. Draco compression: the bytes are not readable by a plain glTF reader
    b = Builder(); b.images = []
    pos = b.positions(TRI_POS); idx = b.indices([0, 1, 2])
    root = base_root(meshes=[mesh({"POSITION": pos}, idx)],
                     extensionsUsed=["KHR_draco_mesh_compression"],
                     extensionsRequired=["KHR_draco_mesh_compression"])
    add("reject-draco.glb", b.glb(root), issue="compressed")

    # 10. a 4096 px texture
    b = Builder(); b.images = []
    pos = b.positions(TRI_POS); uv = b.uv(TRI_UV); idx = b.indices([0, 1, 2])
    img = b.image(png(4096, 4096))
    root = base_root(images=b.images, meshes=[mesh({"POSITION": pos, "TEXCOORD_0": uv}, idx, 0)],
                     materials=[{"pbrMetallicRoughness": {
                         "baseColorFactor": [1, 1, 1, 1], "baseColorTexture": {"index": 0}}}],
                     textures=[{"source": img}])
    add("reject-texture-large.glb", b.glb(root), issue="textureTooLarge")

    # 11. a JPEG texture (the brief's profile is one PNG)
    b = Builder(); b.images = []
    pos = b.positions(TRI_POS); uv = b.uv(TRI_UV); idx = b.indices([0, 1, 2])
    img = b.image(b"\xff\xd8\xff\xe0" + b"\x00" * 64, "image/jpeg")
    root = base_root(images=b.images, meshes=[mesh({"POSITION": pos, "TEXCOORD_0": uv}, idx, 0)],
                     materials=[{"pbrMetallicRoughness": {
                         "baseColorFactor": [1, 1, 1, 1], "baseColorTexture": {"index": 0}}}],
                     textures=[{"source": img}])
    add("reject-texture-jpeg.glb", b.glb(root), issue="textureUnsupported")

    # 12. an external buffer (would need a network fetch — never allowed)
    b = Builder(); b.images = []
    pos = b.positions(TRI_POS); idx = b.indices([0, 1, 2])
    root = base_root(meshes=[mesh({"POSITION": pos}, idx)])
    data = bytearray(b.glb(root))
    # rewrite the JSON chunk with a buffer URI instead of the one builder wrote
    json_bytes = json.dumps({**root, "buffers": [{"uri": "https://example.com/a.bin",
                                                  "byteLength": len(b.bin)}]},
                            separators=(",", ":")).encode()
    while len(json_bytes) % 4:
        json_bytes += b" "
    binary = bytes(b.bin) + b"\x00" * (4 - len(b.bin) % 4 if len(b.bin) % 4 else 0)
    blob = bytearray()
    blob += struct.pack("<III", 0x46546C67, 2, 12 + 8 + len(json_bytes) + 8 + len(binary))
    blob += struct.pack("<II", len(json_bytes), 0x4E4F534A) + json_bytes
    blob += struct.pack("<II", len(binary), 0x004E4942) + binary
    data = blob
    add("reject-external-uri.glb", bytes(data), issue="externalResource")

    # 13. container-level failures
    b = Builder(); b.images = []
    pos = b.positions(TRI_POS); idx = b.indices([0, 1, 2])
    root = base_root(meshes=[mesh({"POSITION": pos}, idx)])
    good = b.glb(root)
    add("reject-truncated.glb", good[:-5], issue="corruptContainer")
    add("reject-not-glb.glb", b"{\"asset\":{\"version\":\"2.0\"}}", issue="notGLB")
    add("reject-bad-json.glb", _glb_with_json_bytes(b'{oops'), issue="badJSON")
    add("reject-no-mesh.glb", _glb_with_json({"asset": {"version": "2.0"}}), issue="malformed")
    add("reject-version.glb", _glb_with_json({"asset": {"version": "1.0"}}), issue="versionUnsupported")
    add("reject-empty.glb", b"", issue="emptyFile")
    # The 30 MB + 1 byte file is made by the tests instead of being stored here.
    return out


def _glb_with_json(root: dict) -> bytes:
    return _glb_with_json_bytes(json.dumps(root, separators=(",", ":")).encode())


def _glb_with_json_bytes(payload: bytes) -> bytes:
    json_bytes = payload
    while len(json_bytes) % 4:
        json_bytes += b" "
    return (struct.pack("<III", 0x46546C67, 2, 12 + 8 + len(json_bytes))
            + struct.pack("<II", len(json_bytes), 0x4E4F534A) + json_bytes)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", default="tests/fixtures/custom")
    args = parser.parse_args()
    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    manifest = {}
    for name, (data, entry) in build_all().items():
        (out / name).write_bytes(data)
        manifest[name] = {"bytes": len(data), **entry}
    manifest["generated-oversize-30mb.glb"] = {"bytes": 30 * 1024 * 1024 + 1, "issue": "tooLarge",
                                               "generated": True}
    (out / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
    for name, entry in manifest.items():
        print(f"{name:32s} {entry['bytes']:>9,d} B  issue={entry['issue']}")


if __name__ == "__main__":
    main()
