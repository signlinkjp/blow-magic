#!/usr/bin/env python3
"""Mesa software render of the real six-effect particle body.

This is a desktop GL 3.3 translation of the committed Metal body (same text, only
float2/float3 -> vec2/vec3 and atan2 -> atan), so a change in the shipped shader shows
up here without a Mac. It is not an iOS/Android device capture and its timings are
llvmpipe software numbers, not phone FPS.

    python3 tools/lab/render_lab.py --out downloads/blow-magic-no023f
"""
import argparse
import ctypes as C
import hashlib
import json
import os
import pathlib
import re
import time

import numpy as np
from PIL import Image, ImageDraw, ImageFont

os.environ.setdefault('EGL_PLATFORM', 'surfaceless')
os.environ.setdefault('LIBGL_ALWAYS_SOFTWARE', '1')

ROOT = pathlib.Path(__file__).resolve().parents[2]
METAL = ROOT / 'ios/BlowMagic/MagicParticles.metal'
OLD = ROOT / 'tests/fixtures/no023e-body.metal'
FONT = '/usr/share/fonts/truetype/freefont/FreeSans.ttf'

E = C.CDLL('libEGL.so.1')
G = C.CDLL('libGL.so.1')
I = C.c_int
U = C.c_uint
F = C.c_float
P = C.c_void_p
S = C.c_char_p


def func(lib, name, ret, *args):
    f = getattr(lib, name)
    f.restype = ret
    f.argtypes = args
    return f


getDisplay = func(E, 'eglGetDisplay', P, P)
init = func(E, 'eglInitialize', U, P, P, P)
bind = func(E, 'eglBindAPI', U, U)
choose = func(E, 'eglChooseConfig', U, P, P, P, I, P)
pbuffer = func(E, 'eglCreatePbufferSurface', P, P, P, P)
context = func(E, 'eglCreateContext', P, P, P, P, P)
current = func(E, 'eglMakeCurrent', U, P, P, P, P)

D = getDisplay(None)
major, minor = I(), I()
assert init(D, C.byref(major), C.byref(minor))
assert bind(0x30A2)
attrs = (I * 13)(0x3033, 1, 0x3040, 8, 0x3024, 8, 0x3023, 8, 0x3022, 8, 0x3021, 8, 0x3038)
config = P()
n = I()
assert choose(D, attrs, C.byref(config), 1, C.byref(n)) and n.value
W, H = 960, 600
surf = pbuffer(D, config, (I * 5)(0x3057, W, 0x3056, H, 0x3038))
ctx = context(D, config, None, (I * 5)(0x3098, 3, 0x30FB, 3, 0x3038))
assert ctx and surf and current(D, surf, surf, ctx)

for name, ret, args in [
    ('glGetString', S, [U]), ('glCreateShader', U, [U]), ('glShaderSource', None, [U, I, P, P]),
    ('glCompileShader', None, [U]), ('glGetShaderiv', None, [U, U, P]),
    ('glGetShaderInfoLog', None, [U, I, P, P]), ('glCreateProgram', U, []),
    ('glAttachShader', None, [U, U]), ('glLinkProgram', None, [U]), ('glGetProgramiv', None, [U, U, P]),
    ('glGetProgramInfoLog', None, [U, I, P, P]), ('glUseProgram', None, [U]),
    ('glGenVertexArrays', None, [I, P]), ('glBindVertexArray', None, [U]),
    ('glGenBuffers', None, [I, P]), ('glBindBuffer', None, [U, U]),
    ('glBufferData', None, [U, C.c_ssize_t, P, U]), ('glEnableVertexAttribArray', None, [U]),
    ('glVertexAttribPointer', None, [U, I, U, U, I, P]), ('glVertexAttribDivisor', None, [U, U]),
    ('glViewport', None, [I, I, I, I]), ('glClearColor', None, [F, F, F, F]),
    ('glClear', None, [U]), ('glEnable', None, [U]), ('glBlendFunc', None, [U, U]),
    ('glDrawArraysInstanced', None, [U, I, I, I]), ('glFinish', None, []),
    ('glReadPixels', None, [I, I, I, I, U, U, P]), ('glGetError', U, []),
]:
    globals()[name] = func(G, name, ret, *args)

VERTEX = '''#version 330 core
layout(location=0) in vec2 corner;
layout(location=1) in vec4 rect;
layout(location=2) in vec3 params;
out vec2 p;
out vec2 uv;
flat out float kind; flat out float phase; flat out float opacity;
void main(){ p=vec2(corner.x,-corner.y); uv=corner*0.5+0.5; kind=params.x;phase=params.y;opacity=params.z;gl_Position=vec4(rect.xy+corner*rect.zw,0,1); }
'''


def _gl(text):
    text = text.replace('float3', 'vec3').replace('float2', 'vec2').replace('atan2(', 'atan(')
    return text.replace('float4', 'vec4')


def body_from_metal_text(text):
    """Return (helpers, body) translated to GLSL 3.30."""
    start = text.index('// >>> MAGIC-BODY')
    end = text.index('// <<< MAGIC-BODY')
    body = text[text.index('\n', start) + 1:end]
    helpers = ''
    if '// >>> MAGIC-HELPERS' in text:
        hs = text.index('// >>> MAGIC-HELPERS')
        he = text.index('// <<< MAGIC-HELPERS')
        helpers = text[text.index('\n', hs) + 1:he]
    return _gl(helpers), _gl(body)


def load_bodies():
    return {'No.023-E': body_from_metal_text(OLD.read_text()), 'No.023-F': body_from_metal_text(METAL.read_text())}


def program(parts):
    helpers, body = parts
    frag = ('#version 330 core\nin vec2 p; flat in float kind; flat in float phase; flat in float opacity;\n'
            'out vec4 color;\n' + helpers + '\nvoid main(){\n' + body +
            '\ncolor=vec4(clamp(rgb,0.0,1.0)*alpha,alpha);\n}\n')
    shaders = []
    for kind, src in [(0x8B31, VERTEX), (0x8B30, frag)]:
        sh = glCreateShader(kind)
        ss = S(src.encode())
        glShaderSource(sh, 1, C.byref(ss), None)
        glCompileShader(sh)
        ok = I()
        glGetShaderiv(sh, 0x8B81, C.byref(ok))
        log = C.create_string_buffer(8192)
        glGetShaderInfoLog(sh, 8192, None, log)
        assert ok.value, log.value.decode()
        shaders.append(sh)
    pr = glCreateProgram()
    for s in shaders:
        glAttachShader(pr, s)
    glLinkProgram(pr)
    ok = I()
    glGetProgramiv(pr, 0x8B82, C.byref(ok))
    log = C.create_string_buffer(8192)
    glGetProgramInfoLog(pr, 8192, None, log)
    assert ok.value, log.value.decode()
    return pr


vao = U()
glGenVertexArrays(1, C.byref(vao))
glBindVertexArray(vao)
vbo = U()
glGenBuffers(1, C.byref(vbo))
glBindBuffer(0x8892, vbo)
quad = np.array([[-1, -1], [1, -1], [-1, 1], [1, 1]], dtype='f4')
glBufferData(0x8892, quad.nbytes, quad.ctypes.data, 0x88E4)
glEnableVertexAttribArray(0)
glVertexAttribPointer(0, 2, 0x1406, 0, 8, None)
inst = U()
glGenBuffers(1, C.byref(inst))
glBindBuffer(0x8892, inst)
for i, count, offset in [(1, 4, 0), (2, 3, 16)]:
    glEnableVertexAttribArray(i)
    glVertexAttribPointer(i, count, 0x1406, 0, 28, P(offset))
    glVertexAttribDivisor(i, 1)


def particles_grid():
    rng = np.random.default_rng(20261212)
    data = []
    for kind in range(6):
        col = kind % 3
        row = kind // 3
        cx = -2 / 3 + col * 2 / 3
        cy = .5 - row
        for i in range(24):
            f = (i / 24 + .24) % 1
            x = cx + (f - .5) * .41 + rng.uniform(-.055, .055)
            y = cy + (f - .5) * .32 + rng.uniform(-.21, .21)
            radius = rng.uniform(.036, .10) * (1 + .25 * f)
            alpha = .42 + .45 * (1 - f)
            data.append((x, y, radius, radius * W / H, kind, rng.uniform(0, 6.28), alpha))
    return np.array(data, dtype='f4')


def particles_plume():
    """A rising fire plume: many billows, growth with age, ember sparks. Same instanced draw."""
    rng = np.random.default_rng(7)
    data = []
    for i in range(56):
        u = i / 56
        age = u
        x = 0.16 * np.sin(u * 5.1 + 0.3) * u + rng.uniform(-0.035, 0.035) * (0.4 + u)
        y = -0.52 + u * 1.05
        r = (0.05 + 0.115 * u) * rng.uniform(0.85, 1.15)
        data.append((x, y, r, r * W / H, 2.0, rng.uniform(0, 6.28), max(0.06, 1 - u * 0.92)))
    for i in range(14):
        u = rng.uniform(0, 1)
        x = rng.uniform(-0.20, 0.20)
        y = -0.45 + u * 0.95
        r = 0.012 + 0.012 * rng.uniform()
        data.append((x, y, r, r * W / H, 2.0, rng.uniform(0, 6.28), rng.uniform(0.5, 0.95)))
    return np.array(data, dtype='f4')


def draw(pr, data, w, h):
    glUseProgram(pr)
    glEnable(0x0BE2)
    glBlendFunc(1, 0x0303)
    glViewport(0, 0, w, h)
    glClearColor(.035, .055, .085, 1)
    glClear(0x4000)
    glBindBuffer(0x8892, inst)
    glBufferData(0x8892, data.nbytes, data.ctypes.data, 0x88E8)
    glDrawArraysInstanced(5, 0, 4, len(data))
    glFinish()
    assert glGetError() == 0


def read(w, h):
    a = np.empty((h, w, 4), np.uint8)
    glReadPixels(0, 0, w, h, 0x1908, 0x1401, a.ctypes.data)
    rgba = a[::-1].copy()
    return Image.fromarray(rgba, 'RGBA'), rgba


def scene(pr, data, w=W, h=H):
    glViewport(0, 0, w, h)
    draw(pr, data, w, h)
    return read(w, h)


def tiles(pr, w=1440, h=960):
    """Six 480x480 cells, each rendered on its own so the effect is judged large."""
    cw, ch = w // 3, h // 2
    out = Image.new('RGB', (w, h))
    labels = ['WIND', 'BUBBLE', 'FIRE', 'ICE', 'WATER', 'PETALS']
    d = ImageDraw.Draw(out)
    font = ImageFont.truetype(FONT, 20)
    rng = np.random.default_rng(99)
    for kind in range(6):
        c, r = kind % 3, kind // 3
        data = []
        for i in range(18):
            x = rng.uniform(-0.30, 0.30)
            y = rng.uniform(-0.34, 0.34)
            rad = rng.uniform(0.26, 0.40)
            data.append((x, y, rad, rad, float(kind), rng.uniform(0, 6.28), 0.45 + 0.45 * rng.uniform()))
        draw(pr, np.array(data, dtype='f4'), cw, ch)
        img, _ = read(cw, ch)
        out.paste(img, (c * cw, r * ch))
        d.text((c * cw + 10, r * ch + 6), labels[kind], font=font, fill='white')
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--out', default=str(ROOT / 'downloads/blow-magic-no023f'))
    args = ap.parse_args()
    out = pathlib.Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    bodies = load_bodies()
    images, metrics = [], {'renderer': glGetString(0x1F01).decode(), 'version': glGetString(0x1F02).decode(),
                           'resolution': [W, H], 'software_renderer': True, 'runs': {}}
    data = particles_grid()
    for label, body in bodies.items():
        pr = program(body)
        im, rgba = scene(pr, data)
        im.save(out / (label.replace('.', '') + '-grid.png'))
        images.append(im)
        times = []
        for _ in range(60):
            t = time.perf_counter()
            draw(pr, data, W, H)
            times.append((time.perf_counter() - t) * 1000)
        a = np.array(im)
        bg = a[0, 0].astype(int)
        nonbg = np.max(abs(a.astype(int) - bg), axis=2) > 12
        counts = [int(nonbg[r * H // 2:(r + 1) * H // 2, c * W // 3:(c + 1) * W // 3].sum())
                  for r in range(2) for c in range(3)]
        assert min(counts) > 100, counts
        premultiplied = bool((rgba[..., :3].astype(int) <= rgba[..., 3:4].astype(int) + 1).all())
        metrics['runs'][label] = {
            'instances': int(len(data)), 'draw_calls': 1,
            'median_ms': round(float(np.median(times)), 3),
            'p95_ms': round(float(np.percentile(times, 95)), 3),
            'colored_pixels_per_cell': counts,
            'premultiplied_alpha': premultiplied,
            'body_sha256': hashlib.sha256((body[0] + body[1]).encode()).hexdigest(),
        }
        if label == 'No.023-F':
            tiles(pr).save(out / 'BLOW-MAGIC-No023F-six-effects.png')
            plume_pr = pr
    # Fire plume A/B at 480x760 each.
    for label, body in bodies.items():
        pr = program(body)
        glUseProgram(pr)
        draw(pr, particles_plume(), 480, 560)
        img, _ = read(480, 560)
        img.save(out / ('BLOW-MAGIC-No023F-fire-plume-' + label.replace('.', '') + '.png'))
        if label == 'No.023-F':
            new_plume = img
        else:
            old_plume = img
    panes = Image.new('RGB', (480 * 2 + 24, 560 + 70), '#111827')
    d = ImageDraw.Draw(panes)
    font = ImageFont.truetype(FONT, 22)
    panes.paste(old_plume, (0, 56))
    panes.paste(new_plume, (504, 56))
    d.text((14, 14), 'FIRE plume | No.023-E', font=font, fill='white')
    d.text((518, 14), 'FIRE plume | No.023-F', font=font, fill='white')
    panes.save(out / 'BLOW-MAGIC-No023F-fire-plume-comparison.png')
    # Grid comparison with labels.
    comp = Image.new('RGB', (W * 2, H + 78), '#111827')
    d = ImageDraw.Draw(comp)
    for i, (im, label) in enumerate(zip(images, metrics['runs'])):
        x = i * W
        d.text((x + 16, 10), label + ' | 144 instances / one draw', font=font, fill='white')
        comp.paste(im, (x, 44))
        for j, lab in enumerate(['WIND', 'BUBBLE', 'FIRE', 'ICE', 'WATER', 'PETALS']):
            col, row = j % 3, j // 3
            d.text((x + col * 320 + 12, 44 + row * 300 + 8), lab, font=font, fill='white')
    d.text((16, H + 52), 'Mesa software OpenGL - actual generated shader body, not iOS/Android device capture',
           font=font, fill='#cbd5e1')
    comp.save(out / 'BLOW-MAGIC-No023F-render-comparison.png')
    metrics['changed_pixels'] = int(np.any(np.array(images[0]) != np.array(images[1]), axis=2).sum())
    (out / 'metrics.json').write_text(json.dumps(metrics, indent=2))
    print(json.dumps(metrics, indent=2))


if __name__ == '__main__':
    main()
