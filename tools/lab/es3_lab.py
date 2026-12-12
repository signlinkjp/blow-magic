#!/usr/bin/env python3
"""Render the shipping Android OpenGL ES 3.0 batch shader on a real ES3 context.

The vertex and fragment strings are read straight out of
`MagicBatchRenderer.kt`, so this compiles the exact text Android uploads (not a
translation), on EGL/GLES 3.2 (Mesa llvmpipe here). It proves the ES3 dialect compiles
and keeps premultiplied alpha and the six cells intact. Not a phone GPU test.

    python3 tools/lab/es3_lab.py
"""
import ctypes as C
import json
import os
import pathlib
import re
import time

import numpy as np
from PIL import Image

os.environ.setdefault('EGL_PLATFORM', 'surfaceless')
os.environ.setdefault('LIBGL_ALWAYS_SOFTWARE', '1')
ROOT = pathlib.Path(__file__).resolve().parents[2]
KOTLIN = ROOT / 'android/app/src/main/java/jp/signlink/blowmagic/MagicBatchRenderer.kt'
OUT = ROOT / 'downloads/blow-magic-no023f'
OUT.mkdir(parents=True, exist_ok=True)

E = C.CDLL('libEGL.so.1')
I, U, F, P, S = C.c_int, C.c_uint, C.c_float, C.c_void_p, C.c_char_p


def egl(name, ret, *args):
    fn = getattr(E, name)
    fn.restype = ret
    fn.argtypes = args
    return fn


def gl(name, ret, *args):
    flat = []
    for a in args:
        if isinstance(a, (list, tuple)):
            flat.extend(a)
        else:
            flat.append(a)
    args = tuple(flat)
    proc = E.eglGetProcAddress
    proc.restype = P
    proc.argtypes = [S]
    addr = proc(name.encode())
    assert addr, name
    return C.CFUNCTYPE(ret, *args)(addr)


getDisplay = egl('eglGetDisplay', P, P)
init = egl('eglInitialize', U, P, P, P)
bind = egl('eglBindAPI', U, U)
choose = egl('eglChooseConfig', U, P, P, P, I, P)
pbuffer = egl('eglCreatePbufferSurface', P, P, P, P)
context = egl('eglCreateContext', P, P, P, P, P)
make_current = egl('eglMakeCurrent', U, P, P, P, P)

D = getDisplay(None)
maj, mnr = I(), I()
assert init(D, C.byref(maj), C.byref(mnr))
assert bind(0x30A0)  # EGL_OPENGL_ES_API
attrs = (I * 13)(0x3033, 1, 0x3040, 0x40, 0x3024, 8, 0x3023, 8, 0x3022, 8, 0x3021, 8, 0x3038)
cfg = P()
n = I()
assert choose(D, attrs, C.byref(cfg), 1, C.byref(n)) and n.value
W, H = 960, 600
surf = pbuffer(D, cfg, (I * 5)(0x3057, W, 0x3056, H, 0x3038))
ctx = context(D, cfg, None, (I * 3)(0x3098, 3, 0x3038))
assert surf and ctx and make_current(D, surf, surf, ctx)

glGetString = gl('glGetString', S, U)
glCreateShader = gl('glCreateShader', U, [U])
glShaderSource = gl('glShaderSource', None, [U, I, P, P])
glCompileShader = gl('glCompileShader', None, [U])
glGetShaderiv = gl('glGetShaderiv', None, [U, U, P])
glGetShaderInfoLog = gl('glGetShaderInfoLog', None, [U, I, P, P])
glCreateProgram = gl('glCreateProgram', U, [])
glAttachShader = gl('glAttachShader', None, [U, U])
glLinkProgram = gl('glLinkProgram', None, [U])
glGetProgramiv = gl('glGetProgramiv', None, [U, U, P])
glGetProgramInfoLog = gl('glGetProgramInfoLog', None, [U, I, P, P])
glUseProgram = gl('glUseProgram', None, [U])
glGenVertexArrays = gl('glGenVertexArrays', None, [I, P])
glBindVertexArray = gl('glBindVertexArray', None, [U])
glGenBuffers = gl('glGenBuffers', None, [I, P])
glBindBuffer = gl('glBindBuffer', None, [U, U])
glBufferData = gl('glBufferData', None, [U, C.c_ssize_t, P, U])
glBufferSubData = gl('glBufferSubData', None, [U, C.c_ssize_t, C.c_ssize_t, P])
glEnableVertexAttribArray = gl('glEnableVertexAttribArray', None, [U])
glVertexAttribPointer = gl('glVertexAttribPointer', None, [U, I, U, U, I, P])
glVertexAttribDivisor = gl('glVertexAttribDivisor', None, [U, U])
glViewport = gl('glViewport', None, [I, I, I, I])
glClearColor = gl('glClearColor', None, [F, F, F, F])
glClear = gl('glClear', None, [U])
glEnable = gl('glEnable', None, [U])
glDisable = gl('glDisable', None, [U])
glBlendFunc = gl('glBlendFunc', None, [U, U])
glDrawArraysInstanced = gl('glDrawArraysInstanced', None, [U, I, I, I])
glFinish = gl('glFinish', None, [])
glReadPixels = gl('glReadPixels', None, [I, I, I, I, U, U, P])
glGetError = gl('glGetError', U, [])


def kotlin_shader(name):
    text = KOTLIN.read_text()
    start = text.index('private const val %s="""' % name)
    start = text.index('"""', start) + 3
    end = text.index('"""', start)
    return text[start:end]


VERTEX = kotlin_shader('VERTEX')
FRAGMENT = kotlin_shader('FRAGMENT')
assert '#version 300 es' in FRAGMENT and 'MAGIC-BODY' in FRAGMENT


def compile_shader(kind, src):
    sh = glCreateShader(kind)
    ss = S(src.encode())
    glShaderSource(sh, 1, C.byref(ss), None)
    glCompileShader(sh)
    ok = I()
    glGetShaderiv(sh, 0x8B81, C.byref(ok))
    log = C.create_string_buffer(8192)
    glGetShaderInfoLog(sh, 8192, None, log)
    assert ok.value, '%s: %s' % (kind, log.value.decode())
    return sh


prog = glCreateProgram()
glAttachShader(prog, compile_shader(0x8B31, VERTEX))
glAttachShader(prog, compile_shader(0x8B30, FRAGMENT))
glLinkProgram(prog)
ok = I()
glGetProgramiv(prog, 0x8B82, C.byref(ok))
log = C.create_string_buffer(8192)
glGetProgramInfoLog(prog, 8192, None, log)
assert ok.value, log.value.decode()

# Same instance layout as MagicBatchRenderer: rect(4 floats) + params(4 floats).
vao = U()
glGenVertexArrays(1, C.byref(vao))
glBindVertexArray(vao)
vbo = U()
glGenBuffers(1, C.byref(vbo))
glBindBuffer(0x8892, vbo)
glBufferData(0x8892, 160 * 32, None, 0x88E8)
glEnableVertexAttribArray(0)
glVertexAttribPointer(0, 4, 0x1406, False, 32, 0)
glVertexAttribDivisor(0, 1)
glEnableVertexAttribArray(1)
glVertexAttribPointer(1, 4, 0x1406, False, 32, C.c_void_p(16))
glVertexAttribDivisor(1, 1)

rng = np.random.default_rng(20261212)
items = []
for kind in range(6):
    col, row = kind % 3, kind // 3
    cx = -2 / 3 + col * 2 / 3
    cy = .5 - row
    for i in range(24):
        f = (i / 24 + .24) % 1
        x = cx + (f - .5) * .41 + rng.uniform(-.055, .055)
        y = cy + (f - .5) * .32 + rng.uniform(-.21, .21)
        extent = rng.uniform(.036, .10) * (1 + .25 * f)
        items.append((x, y, extent, extent * H / W, float(kind), rng.uniform(0, 6.28), .42 + .45 * (1 - f), 0.0))
data = np.array(items, dtype='f4')

glViewport(0, 0, W, H)
glClearColor(0, 0, 0, 0)
glEnable(0x0BE2)
glBlendFunc(1, 0x0303)
glDisable(0x0B71)
glClear(0x4000)
glUseProgram(prog)
glBindBuffer(0x8892, vbo)
glBufferSubData(0x8892, 0, data.nbytes, data.ctypes.data)
glDrawArraysInstanced(5, 0, 4, len(data))
glFinish()
assert glGetError() == 0

raw = np.empty((H, W, 4), np.uint8)
glReadPixels(0, 0, W, H, 0x1908, 0x1401, raw.ctypes.data)
raw = raw[::-1].copy()
assert raw[:, :, 3].min() == 0 and raw[:, :, 3].max() > 220
assert np.all(raw[:, :, :3].astype(int) <= raw[:, :, 3, None].astype(int) + 1), 'premultiplied alpha broken'
counts = [int((raw[r * H // 2:(r + 1) * H // 2, c * W // 3:(c + 1) * W // 3, 3] > 12).sum())
          for r in range(2) for c in range(3)]
assert min(counts) > 100, counts

# Straight-alpha PNG for viewing; the GPU buffer stays premultiplied.
a = raw[:, :, 3:4].astype(np.float32) / 255
rgb = np.divide(raw[:, :, :3], a, out=np.zeros_like(raw[:, :, :3], dtype=np.float32), where=a > 0)
Image.fromarray(np.concatenate([np.clip(np.rint(rgb), 0, 255).astype(np.uint8), raw[:, :, 3:4]], axis=2)).save(
    OUT / 'ES3-transparent-effects.png')

y, x = np.mgrid[0:H, 0:W]
bg = np.stack([45 + 75 * x / W, 70 + 85 * y / H, 92 + 75 * x / W], axis=2).astype(np.uint8)
composite = np.clip(np.rint(raw[:, :, :3] + bg * (1 - raw[:, :, 3:4].astype(np.float32) / 255)), 0, 255).astype(np.uint8)
Image.fromarray(composite).save(OUT / 'ES3-shared-frame-composite.png')

report = {
    'renderer': glGetString(0x1F01).decode(),
    'version': glGetString(0x1F02).decode(),
    'shader_source': 'MagicBatchRenderer.kt (shipping ES3 strings)',
    'instances': int(len(data)), 'draw_calls': 1, 'resolution': [W, H],
    'nontransparent_by_cell': counts,
    'premultiplied_alpha_check': True,
    'native_device': False,
}
(OUT / 'es3-metrics.json').write_text(json.dumps(report, indent=2))
print(json.dumps(report, indent=2))
