"""No.023-K: qualify the *shipping* Android AR point shader from its real source file.

The fragment is read out of ARPlacementActivity.kt (not from a copy), compiled and drawn with
Mesa llvmpipe on a GLES 2.0 context — the same client version the activity requests. The legacy
fallback fragment and the failure path are exercised too, so the "one bad driver must not kill
the AR view" claim is checked, not assumed.

Software rendering only: no phone, no FPS, no visual-quality claim.
"""
from pathlib import Path
import ctypes as C, hashlib, json, os, re
import numpy as np
from PIL import Image, ImageDraw

os.environ.setdefault('EGL_PLATFORM', 'surfaceless')
os.environ.setdefault('LIBGL_ALWAYS_SOFTWARE', '1')

root = Path(__file__).resolve().parents[2]
activity = root / 'android/app/src/main/java/jp/signlink/blowmagic/ARPlacementActivity.kt'
out_dir = Path(os.environ.get('NO023K_OUT', root / '_no023k_out'))
out_dir.mkdir(parents=True, exist_ok=True)

source = activity.read_text()
vertex = source.split('private val PARTICLE_VERTEX="""', 1)[1].split('""".trimIndent()', 1)[0]
fragment = source.split('particleProgram=runCatching{program(PARTICLE_VERTEX,"""', 1)[1].split('""".trimIndent())', 1)[0]
legacy = source.split('val legacy="', 1)[1].split('"', 1)[0]

E = C.CDLL('libEGL.so.1'); I = C.c_int; U = C.c_uint; F = C.c_float; P = C.c_void_p; S = C.c_char_p


def fn(lib, name, ret, *args):
    if lib is None:
        proc = E.eglGetProcAddress; proc.restype = P; proc.argtypes = [S]
        addr = proc(name.encode()); assert addr, name
        return C.CFUNCTYPE(ret, *args)(addr)
    f = getattr(lib, name); f.restype = ret; f.argtypes = args; return f


display = fn(E, 'eglGetDisplay', P, P)(None)
major, minor = I(), I()
assert fn(E, 'eglInitialize', U, P, P, P)(display, C.byref(major), C.byref(minor))
assert fn(E, 'eglBindAPI', U, U)(0x30A0)
attrs = (I * 13)(0x3033, 1, 0x3040, 4, 0x3024, 8, 0x3023, 8, 0x3022, 8, 0x3021, 8, 0x3038)
config = P(); count = I()
assert fn(E, 'eglChooseConfig', U, P, P, P, I, P)(display, attrs, C.byref(config), 1, C.byref(count)) and count.value
W, H = 900, 600
surface = fn(E, 'eglCreatePbufferSurface', P, P, P, P)(display, config, (I * 5)(0x3057, W, 0x3056, H, 0x3038))
context = fn(E, 'eglCreateContext', P, P, P, P, P)(display, config, None, (I * 3)(0x3098, 2, 0x3038))
assert surface and context and fn(E, 'eglMakeCurrent', U, P, P, P, P)(display, surface, surface, context)

for name, ret, args in [
    ('glGetString', S, [U]), ('glCreateShader', U, [U]), ('glShaderSource', None, [U, I, P, P]),
    ('glCompileShader', None, [U]), ('glGetShaderiv', None, [U, U, P]),
    ('glGetShaderInfoLog', None, [U, I, P, P]), ('glCreateProgram', U, []),
    ('glAttachShader', None, [U, U]), ('glLinkProgram', None, [U]), ('glGetProgramiv', None, [U, U, P]),
    ('glGetProgramInfoLog', None, [U, I, P, P]), ('glUseProgram', None, [U]),
    ('glGetAttribLocation', I, [U, S]), ('glGetUniformLocation', I, [U, S]),
    ('glUniform1f', None, [I, F]), ('glUniformMatrix4fv', None, [I, I, U, P]),
    ('glGenBuffers', None, [I, P]), ('glBindBuffer', None, [U, U]),
    ('glBufferData', None, [U, C.c_ssize_t, P, U]), ('glEnableVertexAttribArray', None, [U]),
    ('glVertexAttribPointer', None, [U, I, U, U, I, P]), ('glViewport', None, [I, I, I, I]),
    ('glClearColor', None, [F, F, F, F]), ('glClear', None, [U]), ('glEnable', None, [U]),
    ('glBlendFunc', None, [U, U]), ('glDrawArrays', None, [U, I, I]), ('glFinish', None, []),
    ('glReadPixels', None, [I, I, I, I, U, U, P]), ('glGetError', U, []),
]:
    globals()[name] = fn(None, name, ret, *args)


def build(fragment_source):
    """Compile the pair and link. Returns (program, error text); program is 0 on failure."""
    shaders = []
    for kind, text in [(0x8B31, vertex), (0x8B30, fragment_source)]:
        sh = glCreateShader(kind); src = S(text.encode())
        glShaderSource(sh, 1, C.byref(src), None); glCompileShader(sh)
        ok = I(); glGetShaderiv(sh, 0x8B81, C.byref(ok))
        log = C.create_string_buffer(8192); glGetShaderInfoLog(sh, 8192, None, log)
        if not ok.value:
            return 0, log.value.decode(errors='replace')
        shaders.append(sh)
    program = glCreateProgram()
    for sh in shaders:
        glAttachShader(program, sh)
    glLinkProgram(program)
    ok = I(); glGetProgramiv(program, 0x8B82, C.byref(ok))
    log = C.create_string_buffer(8192); glGetProgramInfoLog(program, 8192, None, log)
    return (program, '') if ok.value else (0, log.value.decode(errors='replace'))


detailed_program, detailed_error = build(fragment)
assert detailed_program, detailed_error
legacy_program, legacy_error = build(legacy)
assert legacy_program, legacy_error
broken_program, broken_error = build(fragment.replace('void main(){', 'void main(){ syntax error here;', 1))
assert not broken_program, 'the deliberately broken shader compiled — the fallback test proves nothing'

glUseProgram(detailed_program)
rng = np.random.default_rng(23)
colors = [(.78, .94, 1), (.72, .91, 1), (1, .4, .08), (.4, .75, 1), (.12, .61, 1), (1, .38, .67)]
labels = ['WIND', 'BUBBLE', 'FIRE', 'ICE', 'WATER', 'PETALS']
identity = np.eye(4, dtype='f4')
glUniformMatrix4fv(glGetUniformLocation(detailed_program, b'mvp'), 1, 0, identity.ctypes.data)
glUniform1f(glGetUniformLocation(detailed_program, b'pixels'), 600.0)


def draw(rows):
    """Draw one point batch and return its RGB pixels, top row first."""
    data = np.asarray(rows, dtype='f4')
    buffer = U(); glGenBuffers(1, C.byref(buffer)); glBindBuffer(0x8892, buffer)
    glBufferData(0x8892, data.nbytes, data.ctypes.data, 0x88E4)
    for name, n, offset in [(b'origin', 3, 0), (b'motion', 3, 12), (b'dynamics', 4, 24), (b'c', 4, 40), (b'radius', 1, 56)]:
        loc = glGetAttribLocation(detailed_program, name)
        assert loc >= 0, name
        glEnableVertexAttribArray(loc); glVertexAttribPointer(loc, n, 0x1406, 0, 60, P(offset))
    glViewport(0, 0, W, H); glClearColor(.04, .06, .10, 1); glClear(0x4000)
    glEnable(0x0BE2); glBlendFunc(0x0302, 0x0303); glDrawArrays(0, 0, len(data)); glFinish()
    assert glGetError() == 0
    raw = np.empty((H, W, 4), np.uint8); glReadPixels(0, 0, W, H, 0x1908, 0x1401, raw.ctypes.data)
    return raw[::-1, :, :3].copy()


# One render per effect: a fixed camera would hide a difference, so each effect is drawn
# alone and counted on its own, then assembled into the contact sheet.
counts, tiles, shots = [], [], {}
for i, (col, label) in enumerate(zip(colors, labels)):
    rows = []
    for j in range(24):
        # Attribute layout of the shipping buffer: origin(3) motion(3) dynamics(4) colour(4) radius.
        age = rng.uniform(.15, .55)
        phase = rng.uniform(0, 6.28)
        rows.append((rng.uniform(-.42, .42), rng.uniform(-.28, .28), 0.0,
                     0.0, 0.0, 0.0,
                     age, phase, float(i), 0.0,
                     *col, .85,
                     rng.uniform(.06, .12)))
    rgb = draw(rows)
    background = rgb[0, 0].astype(int)
    mask = np.max(np.abs(rgb.astype(int) - background), axis=2) > 10
    counts.append(int(mask.sum()))
    tile = Image.fromarray(rgb, 'RGB')
    ImageDraw.Draw(tile).text((10, 8), label, fill='white')
    tile.save(out_dir / f'no023k-ar-effect-{i}-{label.lower()}.png')
    shots[label] = tile.resize((W // 3, H // 2))
sheet = Image.new('RGB', (W, H))
for index, label in enumerate(labels):
    sheet.paste(shots[label], ((index % 3) * (W // 3), (index // 3) * (H // 2)))
sheet.save(out_dir / 'no023k-ar-six-effects.png')
assert min(counts) > 100, counts

report = {
    'source_file': str(activity.relative_to(root)),
    'source_sha256': hashlib.sha256(activity.read_bytes()).hexdigest(),
    'vertex_sha256': hashlib.sha256(vertex.encode()).hexdigest(),
    'fragment_sha256': hashlib.sha256(fragment.encode()).hexdigest(),
    'renderer': glGetString(0x1F01).decode(),
    'version': glGetString(0x1F02).decode(),
    'particle_count_per_effect': 24,
    'draw_calls': 1,
    'colored_pixels_by_effect': counts,
    'all_effects_nonblank': bool(min(counts) > 100),
    'legacy_fallback_links': bool(legacy_program),
    'broken_fragment_rejected': True,
    'broken_fragment_error_head': broken_error.strip().splitlines()[0] if broken_error else '',
    'native_app_test': False,
    'note': 'Shipping shader text from the app source, software GLES 2.0 context. '
            'App integration, device GPU, FPS and visual quality are not measured here.',
}
(out_dir / 'no023k-ar-shader-metrics.json').write_text(json.dumps(report, indent=2, ensure_ascii=False))
print(json.dumps(report, indent=2, ensure_ascii=False))
