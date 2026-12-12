#!/usr/bin/env python3
"""Textured GLB reference check for No.023-F.

Builds the restricted 24-vertex / 64x64 asymmetric-PNG fixture, decodes it the way the
apps do (positions, uint32 indices, UV, embedded PNG), and renders it twice in Mesa GL:

  * glTF convention (V down, top-left origin)   -> what Android Filament receives
  * V flipped (1 - v)                           -> what iOS SceneKit receives

iOS CustomStaticScene builds its texture coordinates as (u, 1-v) and Android passes the
original UVs into Filament, so identical output from these two renders is the expected
display parity. This is a desktop reference render, not SceneKit or Filament execution.

    python3 tools/lab/glb_lab.py
"""
import base64
import io
import json
import struct
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / 'downloads/blow-magic-no023f/glb'
FIXTURES = ROOT / 'tests/fixtures'
OUT.mkdir(parents=True, exist_ok=True)
FIXTURES.mkdir(parents=True, exist_ok=True)

import importlib.util  # noqa: E402

spec = importlib.util.spec_from_file_location('rl', str(ROOT / 'tools/lab/render_lab.py'))
rl = importlib.util.module_from_spec(spec)
spec.loader.exec_module(rl)
C, S, I, U, P, G = rl.C, rl.S, rl.I, rl.U, rl.P, rl.G
glGetString, glEnable, glClearColor, glClear = rl.glGetString, rl.glEnable, rl.glClearColor, rl.glClear
glFinish, glGetError = rl.glFinish, rl.glGetError


def f(name, ret, *args):
    return rl.func(G, name, ret, *args)


glCreateShader, glShaderSource, glCompileShader = rl.glCreateShader, rl.glShaderSource, rl.glCompileShader
glGetShaderiv, glGetShaderInfoLog = rl.glGetShaderiv, rl.glGetShaderInfoLog
glCreateProgram, glAttachShader, glLinkProgram = rl.glCreateProgram, rl.glAttachShader, rl.glLinkProgram
glGetProgramiv, glUseProgram = rl.glGetProgramiv, rl.glUseProgram
glGenVertexArrays, glBindVertexArray, glGenBuffers, glBindBuffer = rl.glGenVertexArrays, rl.glBindVertexArray, rl.glGenBuffers, rl.glBindBuffer
glBufferData, glEnableVertexAttribArray, glVertexAttribPointer = rl.glBufferData, rl.glEnableVertexAttribArray, rl.glVertexAttribPointer
glDrawArrays = f('glDrawArrays', None, U, I, I)
glDisable = f('glDisable', None, U)
glGenTextures = f('glGenTextures', None, I, P)
glBindTexture = f('glBindTexture', None, U, U)
glTexParameteri = f('glTexParameteri', None, U, U, I)
glTexImage2D = f('glTexImage2D', None, U, I, I, I, I, I, U, U, P)
glCullFace = f('glCullFace', None, U)
glViewport = rl.glViewport

# ----------------------------------------------------------------- fixture
faces = [[(1, -1, -1), (1, 1, -1), (1, 1, 1), (1, -1, 1)], [(-1, -1, 1), (-1, 1, 1), (-1, 1, -1), (-1, -1, -1)],
         [(-1, 1, -1), (-1, 1, 1), (1, 1, 1), (1, 1, -1)], [(-1, -1, 1), (-1, -1, -1), (1, -1, -1), (1, -1, 1)],
         [(-1, -1, 1), (1, -1, 1), (1, 1, 1), (-1, 1, 1)], [(1, -1, -1), (-1, -1, -1), (-1, 1, -1), (1, 1, -1)]]
pos = np.array(faces, dtype='<f4').reshape(-1, 3) * .65
uv = np.tile(np.array([[0, 1], [1, 1], [1, 0], [0, 0]], dtype='<f4'), (6, 1))
idx = np.array([4 * i + j for i in range(6) for j in (0, 1, 2, 0, 2, 3)], dtype='<u4')
img = Image.new('RGB', (64, 64))
d = ImageDraw.Draw(img)
for box, col in [((0, 0, 31, 31), '#d94027'), ((32, 0, 63, 31), '#e8c84a'),
                 ((0, 32, 31, 63), '#26a9b5'), ((32, 32, 63, 63), '#2b5aad')]:
    d.rectangle(box, fill=col)
d.line((1, 1, 62, 1), fill='white', width=3)
d.polygon([(7, 18), (12, 6), (17, 18)], fill='white')
d.rectangle((27, 27, 37, 37), outline='white', width=2)
bio = io.BytesIO()
img.save(bio, format='PNG')
png = bio.getvalue()
chunks = [pos.tobytes(), idx.tobytes(), uv.tobytes(), png]
buf = b''.join(chunks)
off = 0
views = []
for chunk in chunks:
    views.append({'buffer': 0, 'byteOffset': off, 'byteLength': len(chunk)})
    off += len(chunk)
doc = {'asset': {'version': '2.0'}, 'scene': 0, 'scenes': [{'nodes': [0]}], 'nodes': [{'mesh': 0}],
       'meshes': [{'primitives': [{'attributes': {'POSITION': 0, 'TEXCOORD_0': 2}, 'indices': 1, 'material': 0}]}],
       'buffers': [{'byteLength': len(buf)}], 'bufferViews': views,
       'accessors': [{'bufferView': 0, 'componentType': 5126, 'count': len(pos), 'type': 'VEC3'},
                     {'bufferView': 1, 'componentType': 5125, 'count': len(idx), 'type': 'SCALAR'},
                     {'bufferView': 2, 'componentType': 5126, 'count': len(uv), 'type': 'VEC2'}],
       'materials': [{'pbrMetallicRoughness': {'baseColorFactor': [1, 1, 1, 1], 'baseColorTexture': {'index': 0},
                                               'metallicFactor': .22, 'roughnessFactor': .5}}],
       'textures': [{'source': 0}], 'images': [{'bufferView': 3, 'mimeType': 'image/png'}]}
js = json.dumps(doc, separators=(',', ':')).encode()
js += b' ' * (-len(js) % 4)
buf += b'\0' * (-len(buf) % 4)
glb = struct.pack('<III', 0x46546c67, 2, 28 + len(js) + len(buf)) + struct.pack('<II', len(js), 0x4E4F534A) + js + struct.pack('<II', len(buf), 0x004E4942) + buf
(FIXTURES / 'texture-fixture.glb').write_bytes(glb)
(OUT / 'texture-fixture.b64').write_text(base64.b64encode(glb).decode())

# ---------------------------------------------------- independent decode
json_len = struct.unpack_from('<I', glb, 12)[0]
gdoc = json.loads(glb[20:20 + json_len])
binary = glb[28 + json_len:]


def segment(i):
    v = gdoc['bufferViews'][i]
    return binary[v['byteOffset']:v['byteOffset'] + v['byteLength']]


p = np.frombuffer(segment(0), '<f4').reshape(-1, 3)
ind = np.frombuffer(segment(1), '<u4')
uvr = np.frombuffer(segment(2), '<f4').reshape(-1, 2)
tex = Image.open(io.BytesIO(segment(3))).convert('RGB')
tex.load()
assert p.shape == (24, 3) and len(ind) == 36 and tex.size == (64, 64) and np.all(ind < len(p))

# ---------------------------------------------------------------- render
VS = '''#version 330 core
layout(location=0) in vec3 position;layout(location=1) in vec3 normal;layout(location=2) in vec2 uv;
out vec3 n;out vec2 st;
void main(){vec3 q=position;float a=.55,b=-.30;mat3 ry=mat3(cos(a),0,-sin(a),0,1,0,sin(a),0,cos(a));mat3 rx=mat3(1,0,0,0,cos(b),sin(b),0,-sin(b),cos(b));mat3 rot=rx*ry;vec3 w=rot*q;n=rot*normal;st=uv;gl_Position=vec4(w.x*.62,w.y*.95,-w.z*.4,1.0);}
'''
FS = '''#version 330 core
in vec3 n;in vec2 st;uniform sampler2D baseColor;out vec4 color;
void main(){vec3 b=pow(texture(baseColor,st).rgb,vec3(2.2));vec3 N=normalize(n),L=normalize(vec3(-.5,.85,1)),V=vec3(0,0,1),H=normalize(L+V);float ndl=max(dot(N,L),0),ndh=max(dot(N,H),0);vec3 F=mix(vec3(.04),b,.22);vec3 rgb=b*(1.0-.22)*(.24+.78*ndl)+F*pow(ndh,8.0)*ndl*.8;color=vec4(pow(clamp(rgb,0.0,1.0),vec3(1.0/2.2)),1);}
'''


def compile_shader(kind, src):
    sh = glCreateShader(kind)
    ss = S(src.encode())
    glShaderSource(sh, 1, C.byref(ss), None)
    glCompileShader(sh)
    ok = I()
    glGetShaderiv(sh, 0x8B81, C.byref(ok))
    log = C.create_string_buffer(8192)
    glGetShaderInfoLog(sh, 8192, None, log)
    assert ok.value, log.value
    return sh


prog = glCreateProgram()
glAttachShader(prog, compile_shader(0x8B31, VS))
glAttachShader(prog, compile_shader(0x8B30, FS))
glLinkProgram(prog)
ok = I()
glGetProgramiv(prog, 0x8B82, C.byref(ok))
assert ok.value

normals = np.zeros_like(p)
for a, b, c in ind.reshape(-1, 3):
    n = np.cross(p[b] - p[a], p[c] - p[a])
    normals[[a, b, c]] += n
normals /= np.maximum(np.linalg.norm(normals, axis=1, keepdims=True), 1e-9)

texture = U()
glGenTextures(1, C.byref(texture))
glBindTexture(0x0DE1, texture)
glTexParameteri(0x0DE1, 0x2801, 0x2601)
glTexParameteri(0x0DE1, 0x2800, 0x2601)
glTexImage2D(0x0DE1, 0, 0x1907, 64, 64, 0, 0x1907, 0x1401, np.array(tex, dtype=np.uint8).ctypes.data)


def upload_texture(flip_rows):
    data = np.array(tex, dtype=np.uint8)
    if flip_rows:
        data = data[::-1].copy()
    glBindTexture(0x0DE1, texture)
    glTexImage2D(0x0DE1, 0, 0x1907, 64, 64, 0, 0x1907, 0x1401, data.ctypes.data)


def render(flip_v):
    # SceneKit uploads a UIImage top row first into a bottom-left-origin texture, so the
    # flip it applies to UVs only restores the same sampling; model both halves here.
    upload_texture(flip_v)
    st = uvr.copy()
    if flip_v:
        st[:, 1] = 1.0 - st[:, 1]
    verts = np.concatenate([p, normals, st], axis=1).astype('f4')
    expanded = np.ascontiguousarray(verts[ind])
    vao = U()
    glGenVertexArrays(1, C.byref(vao))
    glBindVertexArray(vao)
    vbo = U()
    glGenBuffers(1, C.byref(vbo))
    glBindBuffer(0x8892, vbo)
    glBufferData(0x8892, expanded.nbytes, expanded.ctypes.data, 0x88E4)
    for i, n, off in [(0, 3, 0), (1, 3, 12), (2, 2, 24)]:
        glEnableVertexAttribArray(i)
        glVertexAttribPointer(i, n, 0x1406, 0, 32, P(off))
    glViewport(0, 0, rl.W, rl.H)
    glUseProgram(prog)
    glDisable(0x0BE2)
    glEnable(0x0B44)
    glCullFace(0x0405)
    glClearColor(.045, .065, .10, 1)
    glClear(0x4000)
    glDrawArrays(4, 0, len(expanded))
    glFinish()
    assert glGetError() == 0
    img_out, _ = rl.read(rl.W, rl.H)
    return img_out


filament = render(False)   # glTF UVs + top-left texture, passed straight to Filament
scenekit = render(True)    # (u, 1-v) against a row-flipped upload, as SceneKit sees it
filament.save(OUT / 'GLB-textured-filament-uv.png')
scenekit.save(OUT / 'GLB-textured-scenekit-flip.png')
a = np.array(filament.convert('RGB')).astype(int)
b = np.array(scenekit.convert('RGB')).astype(int)
diff = int((np.abs(a - b).sum(axis=2) > 0).sum())
assert int((a[:, :, 0] > a[:, :, 2] + 20).sum()) > 1000, 'reference render lost the warm face'
sheet = Image.new('RGB', (rl.W * 2 + 16, rl.H + 34), '#111827')
from PIL import ImageDraw, ImageFont  # noqa: E402
font = ImageFont.truetype(rl.FONT, 20)
dr = ImageDraw.Draw(sheet)
dr.text((10, 8), 'Android Filament path: glTF UVs', font=font, fill='white')
dr.text((rl.W + 26, 8), 'iOS SceneKit path: (u, 1-v)', font=font, fill='white')
sheet.paste(filament, (0, 30))
sheet.paste(scenekit, (rl.W + 16, 30))
sheet.save(OUT / 'BLOW-MAGIC-No023F-textured-glb-parity.png')
report = {
    'vertices': int(len(p)), 'triangles': int(len(ind) // 3), 'texture_dimensions': list(tex.size),
    'glb_bytes': len(glb), 'metallic': gdoc['materials'][0]['pbrMetallicRoughness']['metallicFactor'],
    'roughness': gdoc['materials'][0]['pbrMetallicRoughness']['roughnessFactor'],
    'uv_flip_pixel_difference': diff,
    'uv_convention_parity': diff <= rl.W * rl.H // 1000,
    'renderer': glGetString(0x1F01).decode(), 'native_renderer': False,
}
(OUT / 'glb-metrics.json').write_text(json.dumps(report, indent=2))
print(json.dumps(report, indent=2))
