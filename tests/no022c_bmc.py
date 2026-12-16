#!/usr/bin/env python3
"""Validate rebuilt BMC skin data without an Apple toolchain."""
from pathlib import Path
import struct

ROOT = Path(__file__).resolve().parents[1]


class Reader:
    def __init__(self, path):
        self.data = path.read_bytes()
        self.at = 0

    def take(self, fmt):
        size = struct.calcsize('<' + fmt)
        result = struct.unpack_from('<' + fmt, self.data, self.at)
        self.at += size
        return result

    def skip(self, size):
        self.at += size
        assert self.at <= len(self.data)


def check(name, expected_joints, expected_rigid):
    r = Reader(ROOT / 'ios' / 'BlowMagic' / 'models' / (name + '.bmc'))
    magic, version = r.take('4sI')
    assert magic == b'BMC1'
    # No.028: v2 appends a per-vertex COLOR_0 block (4 floats) after the UVs.
    assert version in (1, 2), version
    names = r.take('I')[0]
    for _ in range(names):
        r.skip(r.take('H')[0])
    nodes = r.take('I')[0]
    r.skip(nodes * (4 + 4 + 3 * 4 + 4 * 4 + 3 * 4))
    joints = r.take('I')[0]
    assert joints == expected_joints
    r.skip(joints * 4)
    translations = 0
    for _ in range(joints):
        matrix = r.take('16f')
        assert all(abs(matrix[i]) < 1e-4 for i in (3, 7, 11))
        assert abs(matrix[15] - 1) < 1e-4
        translations += any(abs(matrix[i]) > 1e-5 for i in (12, 13, 14))
    meshes = r.take('I')[0]
    rigid_names = []
    skinned_vertices = 0
    for _ in range(meshes):
        mesh_name, mesh_node, count = r.take('III')
        mesh_rigid = True
        for _ in range(count):
            material, vertices, indices = r.take('III')
            index16 = r.take('B')[0]
            r.skip(vertices * (3 + 3 + 2) * 4)
            if version >= 2:
                r.skip(vertices * 4 * 4)
            joint_indices = r.take(str(vertices * 4) + 'H')
            weights = r.take(str(vertices * 4) + 'f')
            r.skip(indices * (2 if index16 else 4))
            if any(weights):
                mesh_rigid = False
                skinned_vertices += vertices
                for i in range(vertices):
                    values = weights[i * 4:i * 4 + 4]
                    assert .98 <= sum(values) <= 1.02, (name, mesh_name, i, values)
                    for j, weight in enumerate(values):
                        if weight > 0:
                            assert joint_indices[i * 4 + j] < joints
        if mesh_rigid:
            rigid_names.append(mesh_name)
    assert len(rigid_names) == expected_rigid, rigid_names
    assert translations > 0 and skinned_vertices > 0
    print(f'PASS {name}: {joints} affine inverse binds, {len(rigid_names)} rigid meshes, {skinned_vertices} skinned vertices')


if __name__ == '__main__':
    check('trex', 84, 4)
    check('fire-dragon', 55, 0)
