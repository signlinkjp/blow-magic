"""Reference implementation of the No.007 creature rig (same math as the Swift/Kotlin cores).

Groups: 0 body · 1 head(+jaw blend) · 2 wingL · 3 wingTipL · 4 tail0 · 5 tail1 · 6 tail2
        7 neck · 8 legs · 9 eye · 10 wingR · 11 wingTipR
"""
import json, math, pathlib

ROOT = pathlib.Path(__file__).resolve().parents[2]
C = {k: json.load(open(ROOT / ('assets/%s-rigged.json' % k)))['constants'] for k in ('Dragon', 'Trex')}
KIND = {'Dragon': 1, 'Trex': 2}
def load_frames(name):
    data = (ROOT / ('assets/%s-frames.txt' % name)).read_text().split('\n===\n')
    out = []
    for block in data:
        faces = []
        for line in block.strip().splitlines():
            n = line.split()
            if len(n) != 12:
                continue
            faces.append((int(n[0]), int(n[1]), int(n[2]) / 9.0, [float(x) for x in n[3:]]))
        out.append(faces)
    return out


def clamp(v, a, b):
    return a if v < a else (b if v > b else v)


def pulse(x, start, dur):
    u = (x - start) / dur
    if u <= 0 or u >= 1:
        return 0.0
    return math.sin(math.pi * u) ** 1.5


def blink(t):
    ph = t % 4.4
    return max(pulse(ph, 3.02, 0.14), 0.85 * pulse(ph, 3.32, 0.12))


def rot2(p, pivot, ang):
    """CCW rotation in the XY plane about pivot."""
    c, s = math.cos(ang), math.sin(ang)
    dx, dy = p[0] - pivot[0], p[1] - pivot[1]
    return [pivot[0] + dx * c - dy * s, pivot[1] + dx * s + dy * c, p[2]]


def rot_y(p, pivot, ang):
    c, s = math.cos(ang), math.sin(ang)
    dx, dz = p[0] - pivot[0], p[2] - pivot[2]
    return [pivot[0] + dx * c + dz * s, p[1], pivot[2] - dx * s + dz * c]


def jaw_ease(power):
    p = clamp(power, 0, 1)
    return p ** 1.35


def bone(name, group, jw, t, power, afterglow=0.0):
    c = C[name]
    breath = clamp(power, 0, 1)
    if group in (0, 8):
        return None
    neck = math.sin(t * 1.15) * 0.020 + breath * 0.045 + afterglow * 0.02
    head = -math.sin(t * 1.15) * 0.012 - breath * 0.030 - afterglow * 0.03
    yaw = math.sin(t * 0.80) * 0.030
    rest = c.get('rest_open', 0.0)
    jaw = -rest + (c['jaw_max'] + rest) * jaw_ease(breath) + 0.008 * (0.5 + 0.5 * math.sin(t * 2.3)) * breath + afterglow * 0.05

    def chain(p, jaww):
        p = rot2(p, c['neck'], neck)
        p = rot_y(p, c['head'], yaw)
        p = rot2(p, c['head'], head)
        if jaww > 0:
            p = rot2(p, c['hinge'], -jaw * jaww)
        return p

    if group == 1:
        return chain
    if group == 7:
        return lambda p: rot2(p, c['neck'], neck * 0.7)
    if group in (2, 3, 10, 11):
        side = 'L' if group in (2, 3) else 'R'
        base = c['Shoulder.' + side]
        tip = c['Wing1.' + side]
        flap = math.sin(t * 2.0) * 0.16 + breath * 0.10
        flap2 = math.sin(t * 2.0 - 0.5) * 0.22 + breath * 0.12
        ang = -flap if side == 'L' else flap
        ang2 = -flap2 if side == 'L' else flap2

        def wing(p, _base=base, _tip=tip, _a=ang, _a2=ang2, tip_only=group in (3, 11)):
            p = rot2(p, _base, _a)
            if tip_only:
                p = rot2(p, _tip, _a2)
            return p
        return wing
    if group in (4, 5, 6):
        chain_pivots = [c['Tail1'], c['Tail2'], c.get('Tail3', c['Tail2'])]
        idx = group - 4

        def tail(p, _i=idx):
            for k in range(_i + 1):
                p = rot2(p, chain_pivots[k], math.sin(t * 1.4 - k * 0.6) * (0.045 + 0.015 * k))
            return p
        return tail
    if group == 9:
        # eye: blink squash about its own centre
        b = blink(t)

        def eye(p):
            best = min(c['eye'], key=lambda e: (p[0] - e[0]) ** 2 + (p[2] - e[2]) ** 2)
            k = 1.0 - 0.90 * b
            return [best[0] + (p[0] - best[0]) * (1 - 0.35 * b), best[1] + (p[1] - best[1]) * k, p[2]]
        return eye
    return None


def transform(name, p, group, jw, t, power, afterglow=0.0):
    f = bone(name, group, jw, t, power, afterglow)
    if f is None:
        return p
    if group == 1:
        return f(p, jw)
    return f(p)


def project(p, flip, t, yaw=0.0):
    ang = 0.24 + math.sin(t * 1.5) * 0.07 + yaw
    xx = p[0] * math.cos(ang) + p[2] * math.sin(ang)
    zz = -p[0] * math.sin(ang) + p[2] * math.cos(ang)
    f = 4 / max(0.5, 4 - zz)
    x = (-xx if flip else xx) * f
    y = -(p[1] + math.sin(t * 2) * 0.035) * f
    return [x, y, zz]


def pose(name, t, power, afterglow=0.0):
    frames = load_frames(name)
    ph = max(0.0, t) * (9.365853440683564 if name == 'Dragon' else 6.4)
    i = int(ph) % len(frames)
    f = ph - math.floor(ph)
    a, b = frames[i], frames[(i + 1) % len(frames)]
    out = []
    for n in range(len(a)):
        ca, ga, jwa, va = a[n]
        _, _, jwb, vb = b[n]
        jw = jwa + (jwb - jwa) * f
        v = [va[k] + (vb[k] - va[k]) * f for k in range(9)]
        out.append((ca, ga, jw, v))
    return out


MOUTH = {
    'Dragon': dict(roof=0x3c0f16, wall=0x2c0a10, floor=0x410f18, tongue=0xc4586e, throat=0x2b070b),
    'Trex': dict(roof=0x4a1118, wall=0x350c12, floor=0x50131b, tongue=0xd05a6e, throat=0x300809),
}


def mouth_faces(name, t, power, afterglow=0.0):
    """Mouth interior, generated only while the jaw is open (keeps the closed mouth identical)."""
    c = C[name]
    open_amount = jaw_ease(power) + 0.5 * afterglow
    if open_amount < 0.02:
        return []
    col = MOUTH[name]
    hx, hy = c['hinge'][0], c['hinge'][1]
    lx, ly = c['lip'][0], c['lip'][1]
    z = c['lip_z']
    fx = lx - 0.075                                  # cavity front stays inside the lips
    up_l, up_r = [fx, ly + 0.004, z * 0.50], [fx, ly + 0.004, -z * 0.50]
    ub_l, ub_r = [hx + 0.05, ly + 0.010, z * 0.34], [hx + 0.05, ly + 0.010, -z * 0.34]
    lo_l, lo_r = [fx, ly - 0.004, z * 0.44], [fx, ly - 0.004, -z * 0.44]
    lb_l, lb_r = [hx + 0.05, ly - 0.028, z * 0.30], [hx + 0.05, ly - 0.028, -z * 0.30]
    tg_l, tg_r = [fx - z * 0.22, ly - 0.002, z * 0.22], [fx - z * 0.22, ly - 0.002, -z * 0.22]
    out = []
    def add(a, b, d, color, jaww):
        out.append((color, 1, jaww, a + b + d))
    add(up_l, up_r, ub_r, col['roof'], 0.0)
    add(up_l, ub_r, ub_l, col['roof'], 0.0)
    add(ub_l, ub_r, lb_r, col['throat'], 0.5)
    add(ub_l, lb_r, lb_l, col['throat'], 0.5)
    add(lo_l, lb_l, lb_r, col['floor'], 1.0)
    add(lo_l, lb_r, lo_r, col['floor'], 1.0)
    add(tg_l, tg_r, [hx + 0.02, ly - 0.004, 0.0], col['tongue'], 1.0)
    return out


def eye_faces(name, t):
    """Eyelids. The Dragon has real eye geometry; the T-rex pack has none, so only the lid crease is drawn."""
    """Eyes (drawn for characters without eye geometry) and eyelids (both)."""
    c = C[name]
    b = blink(t)
    out = []
    for side, (ex, ey, ez) in zip((1, -1), c['eye']):
        r = c['eye_r']
        surf = ez * 1.06
        if b > 0.01:
            color = 0x6f7452 if name == 'Trex' else 0x8c2a24
            top = ey + r * 0.95
            bottom = top - 2.0 * r * b
            out.append((color, 9, 0, [ex - r * 1.15, top, surf, ex + r * 1.15, top, surf, ex + r * 1.15, bottom, surf]))
            out.append((color, 9, 0, [ex - r * 1.15, top, surf, ex + r * 1.15, bottom, surf, ex - r * 1.15, bottom, surf]))
    return out


def frame(name, flip, t, power, afterglow=0.0, yaw=0.0):
    from math import sqrt
    faces = []
    rows = pose(name, t, power, afterglow) + mouth_faces(name, t, power, afterglow) + eye_faces(name, t)
    for color, g, jw, v in rows:
        pts = [transform(name, v[k * 3:k * 3 + 3], g, jw, t, power, afterglow) for k in range(3)]
        pr = [project(p, flip, t, yaw) for p in pts]
        ux, uy, uz = pr[1][0] - pr[0][0], pr[1][1] - pr[0][1], pr[1][2] - pr[0][2]
        wx, wy, wz = pr[2][0] - pr[0][0], pr[2][1] - pr[0][1], pr[2][2] - pr[0][2]
        nx, ny, nz = uy * wz - uz * wy, uz * wx - ux * wz, ux * wy - uy * wx
        ln = max(1e-5, sqrt(nx * nx + ny * ny + nz * nz))
        shade = 0.58 + 0.42 * abs((nx * 0.3 - ny * 0.6 + nz * 0.74) / ln)
        faces.append((color, shade, pr, (pr[0][2] + pr[1][2] + pr[2][2]) / 3))
    faces.sort(key=lambda f: f[3])
    return faces


def muzzle_local(name, t, power, afterglow=0.0):
    c = C[name]
    lip = c['lip']
    up = [lip[0], lip[1] + 0.018, 0.0]
    lo = [lip[0], lip[1] - 0.018, 0.0]
    up = transform(name, up, 1, 0.0, t, power, afterglow)
    lo = transform(name, lo, 1, 1.0, t, power, afterglow)
    mid = [(up[0] + lo[0]) / 2 - c['cavity'] * 0.06, (up[1] + lo[1]) / 2, (up[2] + lo[2]) / 2]
    return mid


if __name__ == '__main__':
    for n in ('Dragon', 'Trex'):
        f = frame(n, False, 0.4, 0.0)
        print(n, 'faces', len(f), 'muzzle', [round(x, 3) for x in muzzle_local(n, 0.4, 0.0)])
