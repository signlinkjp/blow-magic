"""No.007 rig pipeline.

1. Adds a real Jaw bone (+ inverse bind matrix + skin weights) to the CC0 Quaternius GLB.
2. Re-bakes the Idle animation into native triangle frames carrying (bone group, jaw weight).
3. Emits the shared rig constants and frames into the Swift and Kotlin cores.

Original GLBs stay untouched; output: assets/<Name>-rigged.glb, assets/<Name>-rig.json.
"""
import json, struct, pathlib, sys
import numpy as np

ROOT = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'tools' / 'rig'))
from skin import Rig  # noqa: E402

# ---------------------------------------------------------------- rig parameters
# Native coordinates are the ones the app draws: mesh centre at origin, y up,
# x forward, size normalised to 2.3 units of body length.
SPEC = {
    'Dragon': dict(
        src='assets/Dragon.glb', out='assets/Dragon-rigged.glb',
        # hinge at the back of the mouth, lip at the front tip
        hinge=(0.80, 0.452, 0.0), lip=(1.15, 0.452, 0.0),
        mouth_margin=0.055,    # lip band where the jaw weight fades into the head
        jaw_max=0.46,
        lip_z=0.135, cavity_depth=0.34,
        eyes=[(0.829, 0.606, 0.194), (0.829, 0.606, -0.194)], eye_r=0.062,
        eyelid_color=None,
        groups={
            'Wing': ('wing', 'wingtip'), 'Shoulder': ('wing', 'wing'), 'Tail': 'tail',
            'Neck': 'neck', 'Head': 'head', 'Face': 'head', 'Nose': 'head',
            'UpperLeg': 'legs', 'LowerLeg': 'legs', 'Feet': 'legs',
            'Body': 'body', 'BodyRoot': 'body', 'Root': 'body',
        },
    ),
    'Trex': dict(
        src='assets/Trex.glb', out='assets/Trex-rigged.glb',
        hinge=(0.815, 0.362, 0.0), lip=(1.14, 0.362, 0.0),
        mouth_margin=0.050,
        jaw_max=0.52,
        lip_z=0.105, cavity_depth=0.30,
        # no eye geometry in this pack: the app draws the eye (and its lid) from these
        eyes=[(0.965, 0.505, 0.088), (0.965, 0.505, -0.088)], eye_r=0.042,
        eyelid_color=0x6f7452,
        groups={
            'FrontLeg': 'legs', 'FrontUpLeg': 'legs', 'FrontLowLeg': 'legs', 'FrontFoot': 'legs',
            'BackLeg': 'legs', 'BackUpLeg': 'legs', 'BackLowLeg': 'legs',
            'BackFoot': 'legs',
            'Tail1': ('tail', 0), 'Tail2': ('tail', 0), 'Tail3': ('tail', 1),
            'Tail4': ('tail', 1), 'Tail5': ('tail', 2),
            'Back': 'tail0', 'Hips': 'body', 'Body': 'body', 'Torso': 'body',
            'Shoulders': 'neck', 'Neck': 'neck', 'Head': 'head', 'root': 'body',
        },
    ),
}

GROUP_ID = {'body': 0, 'head': 1, 'wingL': 2, 'wingTipL': 3, 'tail0': 4, 'tail1': 5,
            'tail2': 6, 'neck': 7, 'legs': 8, 'eye': 9, 'wingR': 10, 'wingTipR': 11}

# joint name -> bone group (None = not a deform bone, ignored)
JOINTS = {
    'Dragon': {'Root': 'body', 'BodyRoot': 'body', 'Body': 'body', 'Neck': 'neck',
               'Head': 'head', 'Face': 'head', 'Nose': 'head', 'Nose_end': 'head',
               'Shoulder.L': 'wingL', 'Wing1.L': 'wingL', 'Wing2.L': 'wingTipL', 'Wing3.L': 'wingTipL',
               'Wing4.L': 'wingTipL', 'Wing4.L_end': 'wingTipL',
               'Shoulder.R': 'wingR', 'Wing1.R': 'wingR', 'Wing2.R': 'wingTipR', 'Wing3.R': 'wingTipR',
               'Wing4.R': 'wingTipR', 'Wing4.R_end': 'wingTipR',
               'Tail1': 'tail0', 'Tail2': 'tail1', 'Tail3': 'tail2', 'Tail4': 'tail2', 'Tail4_end': 'tail2',
               'UpperLeg.L': 'legs', 'LowerLeg.L': 'legs', 'Feet.L': 'legs', 'Feet.L_end': 'legs',
               'UpperLeg.R': 'legs', 'LowerLeg.R': 'legs', 'Feet.R': 'legs', 'Feet.R_end': 'legs'},
    'Trex': {'root': 'body', 'Body': 'body', 'Hips': 'body', 'Torso': 'body',
             'Back': 'tail0', 'Tail1': 'tail1', 'Tail2': 'tail1', 'Tail3': 'tail2', 'Tail4': 'tail2',
             'Tail5': 'tail2', 'Tail5_end': 'tail2',
             'Shoulders': 'neck', 'Neck': 'neck', 'Head': 'head', 'Head_end': 'head',
             'FrontLeg.R': 'legs', 'FrontUpLeg.R': 'legs', 'FrontLowLeg.R': 'legs', 'FrontFoot.R': 'legs',
             'FrontFoot.R_end': 'legs', 'FrontLeg.L': 'legs', 'FrontUpLeg.L': 'legs',
             'FrontLowLeg.L': 'legs', 'FrontFoot.L': 'legs', 'FrontFoot.L_end': 'legs',
             'BackLeg.R': 'legs', 'BackUpLeg.R': 'legs', 'BackLowLeg.R': 'legs',
             'BackLowLeg.R_end': 'legs', 'BackLeg.L': 'legs', 'BackUpLeg.L': 'legs',
             'BackLowLeg.L': 'legs', 'BackLowLeg.L_end': 'legs',
             'BackFoot.R': 'legs', 'BackFoot.R_end': 'legs', 'BackFoot.L': 'legs', 'BackFoot.L_end': 'legs'},
}

CURRENT = {'name': 'Dragon'}


def group_of(name, spec):
    table = JOINTS[CURRENT['name']]
    g = table.get(name, 'body')
    return GROUP_ID[g]


def pad4(b):
    return b + b'\0' * ((4 - len(b) % 4) % 4)


def add_jaw(path, spec, name):
    """Insert a Jaw joint under Head, bind weights for the lower-jaw vertices, write new GLB."""
    data = open(path, 'rb').read()
    ln = struct.unpack_from('<I', data, 12)[0]
    j = json.loads(data[20:20 + ln])
    bin_off = 20 + ln + 8
    bin_len = struct.unpack_from('<I', data, 20 + ln)[0]
    orig = bytes(data[bin_off:bin_off + bin_len])   # immutable snapshot for reads
    extra = bytearray()                             # appended accessors only

    def acc(i):
        a = j['accessors'][i]; v = j['bufferViews'][a['bufferView']]
        n = {'SCALAR': 1, 'VEC3': 3, 'VEC4': 4, 'MAT4': 16}[a['type']]
        d = np.dtype({5126: '<f4', 5123: '<u2', 5121: 'u1', 5125: '<u4'}[a['componentType']])
        return np.ndarray((a['count'], n), dtype=d, buffer=orig, offset=v.get('byteOffset', 0) + a.get('byteOffset', 0),
                          strides=(v.get('byteStride', d.itemsize * n), d.itemsize)).copy()

    def add_accessor(arr, typ, comp, target=None):
        while len(extra) % 4: extra.append(0)
        off = len(orig) + len(extra)
        extra.extend(pad4(np.ascontiguousarray(arr).tobytes()))
        j['bufferViews'].append({'buffer': 0, 'byteOffset': off, 'byteLength': arr.nbytes,
                                 **({'target': target} if target else {})})
        j['accessors'].append({'bufferView': len(j['bufferViews']) - 1, 'componentType': comp,
                               'count': int(arr.shape[0]), 'type': typ,
                               **({'min': arr.min(0).tolist(), 'max': arr.max(0).tolist()} if typ == 'VEC3' else {})})
        return len(j['accessors']) - 1

    # geometry in native coordinates (same normalisation as the app)
    rig = Rig(path, 'Idle')
    parts = rig.skinned(t=0.0)
    allv = np.concatenate([p[0] for p in parts])
    lo, hi = allv.min(0), allv.max(0)
    scale = 2.3 / (hi[2] - lo[2]); center = (lo + hi) / 2
    to_native = lambda p: ((p - center) * scale)[:, [2, 1, 0]]

    head_idx = [i for i, n in enumerate(j['nodes']) if n.get('name') == 'Head']
    if not head_idx:
        raise SystemExit('no Head joint in ' + path)
    head = head_idx[0]
    hinge_y, lip_x = spec['hinge'][1], spec['lip'][0]
    margin = spec['mouth_margin']

    jaw_verts = 0
    for node in j['nodes']:
        if 'mesh' not in node:
            continue
        skin = j['skins'][node['skin']]
        joints = skin['joints']
        if head not in joints:
            continue                      # separate eye skin has no head bone
        ib = acc(skin['inverseBindMatrices']).reshape(-1, 4, 4).transpose(0, 2, 1)
        w = rig.rest
        mat = np.stack([w[n] @ ib[k] for k, n in enumerate(joints)])
        new_joint_index = len(joints)
        # world position of the hinge / inverse bind matrix of the jaw at rest
        # jaw bind matrix: the hinge expressed in the Head joint's local space
        world_hinge = np.array([spec['hinge'][2] / scale + center[0],
                                spec['hinge'][1] / scale + center[1],
                                spec['hinge'][0] / scale + center[2]])
        local = np.linalg.inv(w[head]) @ np.r_[world_hinge, 1.0]
        jaw_local = local[:3]
        bind = np.eye(4); bind[:3, 3] = jaw_local          # jaw local transform inside Head
        ibm_head = ib[joints.index(head)].copy()            # Head inverse bind matrix
        ibm_jaw = np.linalg.inv(bind) @ ibm_head            # rest jaw == rest head, hinge at bind
        for p in j['meshes'][node['mesh']]['primitives']:
            a = p['attributes']
            pos = acc(a['POSITION']); v4 = np.c_[pos, np.ones(len(pos))]
            wt = acc(a['WEIGHTS_0']); jt = acc(a['JOINTS_0'])
            out = np.zeros_like(v4)
            for k in range(4):
                out += np.einsum('nij,nj->ni', mat[jt[:, k]], v4) * wt[:, k, None]
            nv = to_native(out[:, :3])
            # jaw weight: how far a vertex is below the mouth line and forward of the hinge
            below = (hinge_y - nv[:, 1]) / max(1e-6, margin)
            fwd = np.clip((nv[:, 0] - spec['hinge'][0]) / 0.06, 0, 1)
            jw = np.clip(below, 0, 1) * fwd
            jw[nv[:, 0] < spec['hinge'][0] - 0.02] = 0
            if jw.max() <= 0:
                continue
            jt2 = jt.astype(np.int32).copy(); wt2 = wt.astype(np.float32).copy()
            # blend the jaw in as an extra influence; zero jaw weight leaves the vertex untouched
            for i in np.where(jw > 0.001)[0]:
                row = wt2[i]; w_j = float(min(1.0, jw[i]))
                row *= (1.0 - w_j)                       # keep the total at 1
                free = np.where(row < 1e-6)[0]
                slot = int(free[0]) if len(free) else int(np.argmin(row))
                row[slot] += w_j
                jt2[i, slot] = new_joint_index
                jaw_verts += 1
            a['JOINTS_0'] = add_accessor(jt2.astype(np.uint8), 'VEC4', 5121)
            a['WEIGHTS_0'] = add_accessor(wt2, 'VEC4', 5126)
        joints.append(len(j['nodes']))
        ibms = acc(skin['inverseBindMatrices']).astype(np.float32)
        ibms = np.concatenate([ibms, np.transpose(ibm_jaw).reshape(1, 16)]).astype(np.float32)
        skin['inverseBindMatrices'] = add_accessor(ibms, 'MAT4', 5126)

    jaw_node = len(j['nodes'])
    j['nodes'].append({'name': 'Jaw', 'translation': list(jaw_local), 'children': []})
    j['nodes'][head].setdefault('children', []).append(jaw_node)
    binchunk = orig + bytes(extra)
    j['buffers'][0]['byteLength'] = len(binchunk)

    js = json.dumps(j, separators=(',', ':')).encode()
    js = js + b' ' * ((4 - len(js) % 4) % 4)
    out = struct.pack('<III', 0x46546C67, 2, 12 + 8 + len(js) + 8 + len(binchunk)) + struct.pack('<II', len(js), 0x4E4F534A) + js + struct.pack('<II', len(binchunk), 0x004E4942) + bytes(binchunk)
    open(ROOT / spec['out'], 'wb').write(out)
    return jaw_verts, len(j['nodes'])


def bake(name, spec):
    rig = Rig(ROOT / spec['out'], 'Idle')
    j = rig.j
    parts = rig.skinned(t=0.0)
    allv = np.concatenate([p[0] for p in parts])
    lo, hi = allv.min(0), allv.max(0)
    scale = 2.3 / (hi[2] - lo[2]); center = (lo + hi) / 2
    joints = [j['nodes'][n].get('name', '') for n in j['skins'][0]['joints']]

    def face_rows(extra=None, t=0.0):
        """(color, group, jaww, 9 coords) for every triangle."""
        rows = []
        data = rig.skinned(extra=extra, t=t)
        # dominant joint per primitive vertex, plus jaw weight
        for pi, (verts, idx, color, matname) in enumerate(data):
            nv = ((verts - center) * scale)[:, [2, 1, 0]]
            jaww = np.clip((spec['hinge'][1] - nv[:, 1]) / max(1e-6, spec['mouth_margin']), 0, 1) * \
                   np.clip((nv[:, 0] - spec['hinge'][0]) / 0.06, 0, 1)
            jaww[nv[:, 0] < spec['hinge'][0] - 0.02] = 0
            tri = idx.reshape(-1, 3)
            for tr in tri:
                c = nv[tr].mean(0)
                # group from the skeleton (per primitive, by material/joint set)
                g = spec.get('_prim_group', {}).get((pi, matname), None)
                if g is None:
                    g = GROUP_ID['head'] if (c[0] > spec['hinge'][0] - 0.02 and c[1] > 0.20) else GROUP_ID['body']
                jw = int(round(9 * float(jaww[tr].mean())))
                rows.append((color, g, jw, nv[tr].ravel()))
        return rows

    # Bone groups are derived from the skin joint that owns each vertex: that is the
    # skeleton the baked frames actually carry, so the runtime and the GLB agree.
    labels = []
    for node in j['nodes']:
        if 'mesh' not in node:
            continue
        skin = j['skins'][node['skin']]
        w = rig.rest
        ib = rig.acc(skin['inverseBindMatrices']).reshape(-1, 4, 4).transpose(0, 2, 1)
        mat = np.stack([w[n] @ ib[k] for k, n in enumerate(skin['joints'])])
        for p in j['meshes'][node['mesh']]['primitives']:
            a = p['attributes']
            pos = rig.acc(a['POSITION']); v4 = np.c_[pos, np.ones(len(pos))]
            wt = rig.acc(a['WEIGHTS_0']); jt = rig.acc(a['JOINTS_0'])
            out = np.zeros_like(v4)
            for k in range(4):
                out += np.einsum('nij,nj->ni', mat[jt[:, k]], v4) * wt[:, k, None]
            dom = jt[np.arange(len(pos)), wt.argmax(1)]
            names = [joints[d] for d in dom]
            labels.append(names)

    frames = []
    for fi in range(16):
        t = rig.duration * fi / 16
        rows = []
        data = rig.skinned(t=t)
        for pi, (verts, idx, color, matname) in enumerate(data):
            nv = ((verts - center) * scale)[:, [2, 1, 0]]
            jaww = np.clip((spec['hinge'][1] - nv[:, 1]) / max(1e-6, spec['mouth_margin']), 0, 1) * \
                   np.clip((nv[:, 0] - spec['hinge'][0]) / 0.06, 0, 1)
            jaww[nv[:, 0] < spec['hinge'][0] - 0.02] = 0
            names = labels[pi]
            for tr in idx.reshape(-1, 3):
                gs = [group_of(names[v], spec) for v in tr]
                g = max(set(gs), key=gs.count)
                c = nv[tr].mean(0)
                if 'Eyes' == matname:
                    g = GROUP_ID['eye']
                jw = int(round(9 * float(jaww[tr].mean())))
                rows.append((color, g, jw, nv[tr].ravel()))
        frames.append(rows)
    return frames, joints, scale, center


def frame_text(rows):
    out = []
    for color, g, jw, v in rows:
        out.append('%d %d %d %s' % (color, g, jw, ' '.join('%.4f' % x for x in v)))
    return '\n'.join(out)


def constants(name, spec, joints):
    rig = Rig(ROOT / spec['out'], 'Idle')
    rest = rig.rest
    names = [n.get('name', '') for n in rig.j['nodes']]

    def pivot(nm):
        return rest[names.index(nm)][:3, 3]

    parts = rig.skinned(t=0.0)
    allv = np.concatenate([p[0] for p in parts]); lo, hi = allv.min(0), allv.max(0)
    scale = 2.3 / (hi[2] - lo[2]); center = (lo + hi) / 2
    nat = lambda p: ((p - center) * scale)[[2, 1, 0]]
    # how far the source model's mouth is already open at rest: the rig closes it at power 0
    fr = json.loads('[]') if False else None
    c = dict(
        hinge=spec['hinge'], lip=spec['lip'], jaw_max=spec['jaw_max'],
        lip_z=spec['lip_z'], cavity=spec['cavity_depth'],
        eye=list(spec['eyes']), eye_r=spec['eye_r'],
        head=list(np.round(nat(pivot('Head')), 4)),
        neck=list(np.round(nat(pivot('Neck')), 4)),
        body=list(np.round(nat(pivot('Body')), 4)),
    )
    for nm in ('Shoulder.L', 'Shoulder.R', 'Wing1.L', 'Wing1.R', 'Tail1', 'Tail2', 'Tail3', 'Tail4', 'Tail5'):
        if nm in names:
            c[nm] = list(np.round(nat(pivot(nm)), 4))
    return c


def rest_open(name, spec):
    """Angle (rad, + = jaw closed) that brings the lower lip up to the upper lip."""
    import math
    lines = (ROOT / 'assets' / (name + '-frames.txt')).read_text().split('\n===\n')[0].strip().splitlines()
    lip = spec['lip'][0]; hinge_y = spec['hinge'][1]
    up, lo = [], []
    for line in lines:
        t = line.split()
        if len(t) != 12:
            continue
        v = [float(x) for x in t[3:]]
        cx = sum(v[0::3]) / 3; cy = sum(v[1::3]) / 3
        if cx > lip - 0.06:
            (lo if int(t[2]) >= 5 else up).append(cy)
    gap = (sum(up) / len(up)) - (sum(lo) / len(lo))
    return round(math.atan2(gap, max(0.05, lip - spec['hinge'][0])), 4)


if __name__ == '__main__':
    summary = {}
    for name, spec in SPEC.items():
        jaw_verts, nodes = add_jaw(ROOT / spec['src'], spec, name)
        CURRENT['name'] = name
        frames, joints, scale, center = bake(name, spec)
        c = constants(name, spec, joints)
        c['rest_open'] = rest_open(name, spec)
        json.dump({'character': name, 'jaw_vertices': jaw_verts, 'nodes': nodes,
                   'joints': joints, 'frames': 16, 'triangles': len(frames[0]),
                   'constants': c},
                  open(ROOT / spec['out'].replace('.glb', '.json'), 'w'), indent=2)
        (ROOT / 'assets' / (name + '-frames.txt')).write_text(
            '\n===\n'.join(frame_text(f) for f in frames))
        summary[name] = dict(jaw_vertices=jaw_verts, triangles=len(frames[0]), joints=len(joints), constants=c)
        print(name, 'jaw verts', jaw_verts, 'triangles', len(frames[0]))
    json.dump(summary, open(ROOT / 'assets/rig-summary.json', 'w'), indent=2)
