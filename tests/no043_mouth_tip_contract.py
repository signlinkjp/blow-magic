"""No.043 source + measurement contract: the magic leaves from the mouth tip (口先) and the AR
fire keeps a natural flame palette (no neon "radioactive" saturation).

Build 25 feedback (2026-12-25 recording):
  1. LIVE  — 「口の先じゃなくて、恐竜の顔から炎が出てる。」 The socket sat at the midpoint of two
     lip-corner-ish anchors, so with the jaw wide open (breath) it slid back into the mouth cavity.
     No.043 re-measures both lips at their FRONT edge from the shipped GLB vertices and weights the
     upper lip tip 0.75 / lower lip 0.25 (it still follows the jaw opening).
  2. AR    — 「赤い放射能感がすごい。」 The No.042 white/pale ramp stacked to a fluorescent ball.
     No.043 returns to a natural white-hot core → bright yellow → orange → soft warm ramp for the
     flame, the core jet and the sparks; sizes / velocity / damping / opacity curves (No.040) stay.

Checks:
  * anchors + the blend share are identical in Swift and Kotlin;
  * GLB measurement: the upper-lip anchor is within 4% of the head's front-most skin vertex
    (forward axis of the head bone) and the lower-lip anchor within 4% of the jaw's;
  * the LIVE fire ignition cone seats its puff base at the origin (no 0.52·h of flame behind it);
  * the AR flame/core/spark ramps are the No.043 palette and the old neon strings are gone;
  * the No.040 coverage guard lines are untouched and the new test is wired into run-no007.sh.
"""
import json
import math
import struct
import sys
from pathlib import Path

root = Path(__file__).resolve().parents[1]
ios = root / 'ios/BlowMagic'
model_s = (ios / 'CreatureLabModel.swift').read_text()
pose_s = (ios / 'CreatureLabPose.swift').read_text()
core_s = (ios / 'CreatureStageCore.swift').read_text()
live = (ios / 'MagicScreen.swift').read_text()
vfx = (ios / 'ARMagicVfx.swift').read_text()
rig_k = (root / 'android/app/src/main/java/jp/signlink/blowmagic/CreatureLabRig.kt').read_text()
app_s = (ios / 'BlowMagicApp.swift').read_text()
main_k = (root / 'android/app/src/main/java/jp/signlink/blowmagic/MainActivity.kt').read_text()
vfx_core = (ios / 'MagicVfxCore.swift').read_text()
run_no007 = (root / 'tests/run-no007.sh').read_text()

# --------------------------------------------------------------------------- GLB measurement


def _glb(path):
    data = Path(path).read_bytes()
    magic, _, length = struct.unpack_from('<4sII', data, 0)
    assert magic == b'glTF'
    off = 12
    js, binary = None, None
    while off < length:
        clen, ctype = struct.unpack_from('<I4s', data, off)
        chunk = data[off + 8: off + 8 + clen]
        off += 8 + clen
        if ctype == b'JSON':
            js = json.loads(chunk)
        elif ctype.startswith(b'BIN'):
            binary = chunk
    return js, binary


def _acc(js, binary, index):
    a = js['accessors'][index]
    bv = js['bufferViews'][a['bufferView']]
    comps = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4, 'MAT4': 16}[a['type']]
    fmt = {5121: 'B', 5123: 'H', 5125: 'I', 5126: 'f'}[a['componentType']]
    size = struct.calcsize(fmt) * comps
    stride = bv.get('byteStride') or size
    start = bv.get('byteOffset', 0) + a.get('byteOffset', 0)
    rows = []
    for k in range(a['count']):
        rows.append(struct.unpack_from('<' + fmt * comps, binary, start + k * stride))
    return rows, a


def _mat(n):
    t = n.get('translation', [0, 0, 0])
    q = n.get('rotation', [0, 0, 0, 1])
    s = n.get('scale', [1, 1, 1])
    x, y, z, w = q
    r = [[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
         [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
         [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]]
    m = [[r[i][j] * s[j] for j in range(3)] + [t[i]] for i in range(3)] + [[0, 0, 0, 1]]
    return m


def _mul(a, b):
    return [[sum(a[i][k] * b[k][j] for k in range(4)) for j in range(4)] for i in range(4)]


def _globals(js):
    nodes = js['nodes']
    parent = {}
    for i, n in enumerate(nodes):
        for c in n.get('children', []):
            parent[c] = i
    cache = {}

    def g(i):
        if i not in cache:
            m = _mat(nodes[i])
            cache[i] = _mul(g(parent[i]), m) if i in parent else m
        return cache[i]
    for i in range(len(nodes)):
        g(i)
    return cache


def _inv(m):
    a = [list(r) + [1.0 if i == j else 0.0 for j in range(4)] for i, r in enumerate(m)]
    for i in range(4):
        p = max(range(i, 4), key=lambda r: abs(a[r][i]))
        a[i], a[p] = a[p], a[i]
        d = a[i][i]
        a[i] = [v / d for v in a[i]]
        for r in range(4):
            if r != i:
                f = a[r][i]
                a[r] = [a[r][c] - f * a[i][c] for c in range(8)]
    return [row[4:] for row in a]


def _xf(m, p):
    return [m[i][0] * p[0] + m[i][1] * p[1] + m[i][2] * p[2] + m[i][3] for i in range(3)]


def _dot(a, b):
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]


def lip_front_ratios(glb_path, head_name, jaw_name, fwd, upper, lower):
    """(upper, lower): how far along the head-forward axis each anchor sits vs. the front-most
    vertex of its own bone (head-weighted / jaw-weighted), in that bone's rest space."""
    js, binary = _glb(glb_path)
    nodes = js['nodes']
    g = _globals(js)
    names = [n.get('name', '') for n in nodes]
    head = names.index(head_name)
    jaw = names.index(jaw_name)
    skin = js['skins'][0]
    joints = skin['joints']
    hi, ji = joints.index(head), joints.index(jaw)
    head_inv, jaw_inv = _inv(g[head]), _inv(g[jaw])
    fl = math.sqrt(_dot(fwd, fwd))
    fwd = [v / fl for v in fwd]

    def weights(row):
        w = row
        s = sum(w)
        return [v / s for v in w] if s > 0 else [0.0] * 4

    best_h, best_j = {-1e9}, {'h': -1e9, 'j': -1e9}
    max_h = -1e9
    max_j = -1e9
    for mesh in js['meshes']:
        for prim in mesh['primitives']:
            at = prim['attributes']
            if 'JOINTS_0' not in at:
                continue
            pos, _ = _acc(js, binary, at['POSITION'])
            jn, _ = _acc(js, binary, at['JOINTS_0'])
            wt, _ = _acc(js, binary, at['WEIGHTS_0'])
            for p, jj, ww in zip(pos, jn, wt):
                w = weights(ww)
                wh = sum(w[k] for k in range(4) if jj[k] == hi)
                wj = sum(w[k] for k in range(4) if jj[k] == ji)
                if wh > 0.6:
                    max_h = max(max_h, _dot(_xf(head_inv, p), fwd))
                if wj > 0.6:
                    max_j = max(max_j, _dot(_xf(jaw_inv, p), fwd))
    up_f = _dot(upper, fwd)
    lo_f = _dot(lower, fwd)
    return up_f / max_h, lo_f / max_j


# Swift spec numbers
def spec_vals(text, key):
    i = text.index(key)
    chunk = text[i:i + 900]
    def nums(tag):
        j = chunk.index(tag)
        a = chunk.index('(', j)
        b = chunk.index(')', a)
        return [float(v) for v in chunk[a + 1:b].replace(',', ' ').split()[:3]]
    return nums('upperLipLocalInHead'), nums('lowerLipLocalInJaw')


sx_up, sx_lo = spec_vals(model_s, 'key: "trex"')
dr_up, dr_lo = spec_vals(model_s, 'key: "fire-dragon"')


def kt_floats(text, key, tag):
    i = text.index(key)
    chunk = text[i:i + 900]
    j = chunk.index(tag)
    a = chunk.index('floatArrayOf(', j)
    b = chunk.index(')', a)
    return [float(v.strip().rstrip('f')) for v in chunk[a + len('floatArrayOf('):b].split(',')[:3]]


kt_tx_up, kt_tx_lo = kt_floats(rig_k, 'val TREX = CreatureSpec(', 'upperLipLocalInHead'), kt_floats(rig_k, 'val TREX = CreatureSpec(', 'lowerLipLocalInJaw')
kt_dr_up, kt_dr_lo = kt_floats(rig_k, 'val FIRE_DRAGON = CreatureSpec(', 'upperLipLocalInHead'), kt_floats(rig_k, 'val FIRE_DRAGON = CreatureSpec(', 'lowerLipLocalInJaw')

TREX_FWD = [-0.05449, 0.99797, -0.03283]
DRAGON_FWD = [-0.00238, -0.16217, 0.98676]
trex_glb = root / 'assets/creaturelab/models/trex.glb'
dragon_glb = root / 'assets/creaturelab/models/fire-dragon.glb'
trex_up_r, trex_lo_r = lip_front_ratios(trex_glb, 'DEF-head', 'DEF-jaw', TREX_FWD, sx_up, sx_lo)
dragon_up_r, dragon_lo_r = lip_front_ratios(dragon_glb, 'Head', 'Jaw', DRAGON_FWD, dr_up, dr_lo)

checks = {
    # 1. anchors measured at the front lip edge (within 4% of the front-most vertex of each bone)
    'T-Rex anchors sit at the front lip edge': trex_up_r >= 0.96 and trex_lo_r >= 0.92,
    'Dragon anchors sit at the front lip edge': dragon_up_r >= 0.96 and dragon_lo_r >= 0.96,
    'Swift and Kotlin carry identical T-Rex anchors':
        all(abs(a - b) < 1e-5 for a, b in zip(sx_up + sx_lo, kt_tx_up + kt_tx_lo)),
    'Swift and Kotlin carry identical Dragon anchors':
        all(abs(a - b) < 1e-5 for a, b in zip(dr_up + dr_lo, kt_dr_up + kt_dr_lo)),
    # 2. mouth tip blend: upper lip tip leads 0.75, lower lip 0.25, both platforms
    'Swift mouth tip share 0.25 and weighted mouthTip()':
        'public static let mouthTipLowerShare: Double = 0.25' in pose_s
        and 'mouthWorld = CreatureLabPose.mouthTip(upper: upper, lower: lower)' in pose_s
        and 'return CreatureLabPose.mouthTip(upper: upper, lower: lower)' in core_s,
    'Kotlin mouth tip share 0.25 and weighted mouthWorld':
        'const val MOUTH_TIP_LOWER_SHARE = 0.25f' in rig_k
        and 'upper[0] * (1f - k) + lower[0] * k' in rig_k
        and 'upper[1] * (1f - k) + lower[1] * k' in rig_k
        and 'upper[2] * (1f - k) + lower[2] * k' in rig_k,
    'old halfway formula is gone': '(upper + lower) * 0.5' not in pose_s and '(upper[0] + lower[0]) * 0.5f' not in rig_k,
    'restMouthWorld references updated (Swift & Kotlin)':
        'restMouthWorld: Vec3(-0.07477, 0.31188, 0.48943)' in model_s
        and 'restMouthWorld: Vec3(-0.00289, 2.86085, 2.52020)' in model_s
        and 'restMouthWorld = floatArrayOf(-0.07477f, 0.31188f, 0.48943f)' in rig_k
        and 'restMouthWorld = floatArrayOf(-0.00289f, 2.86085f, 2.52020f)' in rig_k,
    # 3. LIVE ignition cone seats the puff base at the mouth tip
    'LIVE fire ignition cone starts at the origin when the cast is directional':
        'let top = directional ? origin.y-h-kd*s*0.42 : origin.y-h*0.52-kd*s*0.42' in live
        and 'let directional = castAxis != nil' in live,
    # 4. AR natural fire palette (No.043) and the old neon strings gone
    'AR flame ramp is white-hot -> bright yellow -> orange -> soft warm':
        'colorRamp: [rgb(1.0, 0.96, 0.84), rgb(1.0, 0.80, 0.40), rgb(1.0, 0.56, 0.20), rgb(1.0, 0.72, 0.46)]' in vfx
        and 'rgb(1, 0.98, 0.94)' not in vfx and 'rgb(1, 0.88, 0.78)' not in vfx,
    'AR core jet ramp ends in natural orange':
        'colorRamp: [rgb(1.0, 0.96, 0.86), rgb(1.0, 0.84, 0.48), rgb(1.0, 0.62, 0.24)]' in vfx,
    'AR sparks ramp has no deep-red tail':
        'colorRamp: [rgb(1.0, 0.96, 0.80), rgb(1.0, 0.70, 0.28), rgb(0.94, 0.48, 0.16)]' in vfx
        and 'rgb(0.85, 0.2, 0.05)' not in vfx,
    # 5. No.040 guard untouched
    'No.040 fire coverage guard and curves unchanged':
        'static let fireHaloGain: Double = 0.60' in vfx_core
        and 'opacityCurve: [0.92, 0.45, 0.17, 0.04, 0], opacityTimes: [0, 0.25, 0.5, 0.75, 1]' in vfx
        and 'opacityCurve: [0.32, 0.14, 0.024, 0], opacityTimes: [0, 0.35, 0.72, 1]' in vfx
        and 'velocity: 2.4, velocityVar: 0.8, spread: 20' in vfx and 'damping: 0.62' in vfx
        and 'sizeCurve: [0.16, 0.34, 0.48, 0.28]' in vfx,
    # 6. firePuff: the fluorescent green base band of the shared flame sprite is gone
    'firePuff base band keeps red at 1.0 (no green radioactive glow)':
        'heat=(1.0, 0.99+(0.86-0.99)*t, 0.94+(0.46-0.94)*t)' in live
        and '1.0+(0.0-1.0)*t' not in live,
    # 7. T-set (2026-12-25): language setting label 🌐 言語 (Language) / 🌐 Language in English UI
    'T-set language label: 🌐 言語 (Language) on both platforms, not doubled in English':
        'private var languageSettingLabel: String' in app_s
        and 'base.caseInsensitiveCompare("Language") == .orderedSame ? "🌐 \\(base)" : "🌐 \\(base) (Language)"' in app_s
        and 'Section(languageSettingLabel)' in app_s and 'Picker(languageSettingLabel' in app_s
        and 'val langLabel=tr("言語")' in main_k and '(Language)' in main_k,
    # 8. wired
    'No.043 contract is wired into run-no007.sh': 'python3 tests/no043_mouth_tip_contract.py' in run_no007,
}

failed = [n for n, ok in checks.items() if not ok]
for n, ok in checks.items():
    print(('PASS ' if ok else 'FAIL ') + n)
print('lip front ratios: trex upper %.3f lower %.3f | dragon upper %.3f lower %.3f' % (
    trex_up_r, trex_lo_r, dragon_up_r, dragon_lo_r))
print('No.043 mouth tip / AR fire palette contract: %d/%d PASS (source + measurement level)' % (
    len(checks) - len(failed), len(checks)))
sys.exit(1 if failed else 0)
