#!/usr/bin/env python3
"""Fast visual iteration on one effect: 3 billboards + a rising plume, 360x360 each."""
import importlib.util
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location('rl', str(ROOT / 'tools/lab/render_lab.py'))
rl = importlib.util.module_from_spec(spec)
spec.loader.exec_module(rl)

kind = int(sys.argv[1]) if len(sys.argv) > 1 else 2
out = Path(sys.argv[2]) if len(sys.argv) > 2 else ROOT / 'downloads/blow-magic-no023f' / ('tune-%d.png' % kind)
helpers, body = rl.load_bodies()['No.023-F']
SIZE = 360
frag = ('#version 330 core\nin vec2 p; flat in float kind; flat in float phase; flat in float opacity;\n'
        'out vec4 color;\n' + helpers + '\nvoid main(){\n' + body +
        '\ncolor=vec4(clamp(rgb,0.0,1.0)*alpha,alpha);\n}\n')
sh = rl.glCreateShader(0x8B30)
ss = rl.S(frag.encode())
rl.glShaderSource(sh, 1, __import__('ctypes').byref(ss), None)
rl.glCompileShader(sh)
ok = __import__('ctypes').c_int()
rl.glGetShaderiv(sh, 0x8B81, __import__('ctypes').byref(ok))
log = __import__('ctypes').create_string_buffer(8192)
rl.glGetShaderInfoLog(sh, 8192, None, log)
assert ok.value, log.value.decode()
v = rl.glCreateShader(0x8B31)
s2 = rl.S(rl.VERTEX.encode())
rl.glShaderSource(v, 1, __import__('ctypes').byref(s2), None)
rl.glCompileShader(v)
rl.glGetShaderiv(v, 0x8B81, __import__('ctypes').byref(ok))
assert ok.value, log.value.decode()
pr = rl.glCreateProgram()
rl.glAttachShader(pr, v)
rl.glAttachShader(pr, sh)
rl.glLinkProgram(pr)
rl.glGetProgramiv(pr, 0x8B82, __import__('ctypes').byref(ok))
assert ok.value, 'link'

sheet = Image.new('RGB', (SIZE * 4 + 30, SIZE + 34), '#111827')
d = ImageDraw.Draw(sheet)
font = ImageFont.truetype(rl.FONT, 18)


def render(data, x):
    rl.draw(pr, data, SIZE, SIZE)
    img, _ = rl.read(SIZE, SIZE)
    sheet.paste(img, (x, 30))


for i, phase in enumerate([0.0, 2.0, 4.0]):
    arr = np.array([(0.0, 0.0, 0.42, 0.42, float(kind), phase, 0.92)], dtype='f4')
    render(arr, i * SIZE + 10 * i)
    d.text((i * SIZE + 10 * i + 8, 6), 'phase %.1f' % phase, font=font, fill='white')
rng = np.random.default_rng(7)
plume = []
for i in range(46):
    u = i / 46
    x = 0.05 * np.sin(u * 5.1 + 0.3) * u + rng.uniform(-0.02, 0.02)
    y = -0.62 + u * 1.10
    r = (0.10 + 0.20 * u) * rng.uniform(0.9, 1.1)
    plume.append((x, y, r, r, float(kind), rng.uniform(0, 6.28), max(0.10, 1 - u * 0.9)))
plume.append((0.0, 0.0, 0.30, 0.30, float(kind), 1.0, 0.9))
render(np.array(plume, dtype='f4'), SIZE * 3 + 30)
d.text((SIZE * 3 + 38, 6), 'plume', font=font, fill='white')
sheet.save(out)
print(out)
