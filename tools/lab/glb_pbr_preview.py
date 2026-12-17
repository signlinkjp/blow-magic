#!/usr/bin/env python3
"""Desktop PBR preview of a creature GLB, posed by its own animation clip.

Why this exists: the shipping iOS render is SceneKit and the shipping Android render is
Filament, and neither can run on this Linux box without Xcode or an Android device. This is
a CPU/llvmpipe OpenGL (Mesa) preview of the *same* asset, texture maps, joint pose and camera
maths the app uses, so a texture or pose change can be looked at before a build. It is not a
device capture and it must never be reported as one.

What it does:
  * reads a GLB, samples one animation clip at `--time`, applies the measured jaw hinge,
  * skins every vertex/normal on the CPU with the file's inverse bind matrices,
  * draws the primitives with a GGX PBR shader: base colour, normal map (cotangent frame from
    screen derivatives), metallic/roughness map, emissive, alpha blend and double-sided faces,
  * places the camera with the same framing numbers as `CreatureStageCore.framing` (vertical
    FOV, portrait viewport, whole silhouette fitted), so the preview matches what the phone
    frames.

    python3 tools/lab/glb_pbr_preview.py assets/creaturelab/models/fire-dragon.glb out.png \
        --size 786x1704 --anim Idle --time 0.35 --fit

Needs `moderngl` and a Mesa EGL driver (see the note in NO028-STATUS.md).
"""
import argparse
import io
import os
import json
import math
import struct
import sys
from pathlib import Path

import numpy as np
from PIL import Image

CT = {5120: ('b', 1), 5121: ('B', 1), 5122: ('h', 2), 5123: ('H', 2), 5125: ('I', 4), 5126: ('f', 4)}
NC = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4, 'MAT4': 16}

# The two bundled characters, exactly as `CreatureLabSpec` measures them on both platforms.
SPECS = {
    'trex': dict(jaw='DEF-jaw', head='DEF-head', sign=-1.0, anim='01_Idle'),
    'fire-dragon': dict(jaw='Jaw', head='Head', sign=1.0, anim='Idle'),
}


# --------------------------------------------------------------------------- glTF

def load_glb(path):
    data = Path(path).read_bytes()
    magic, version, length = struct.unpack_from('<III', data, 0)
    if magic != 0x46546C67:
        raise SystemExit('not a GLB: ' + str(path))
    off, js, binary = 12, None, None
    while off < len(data):
        clen, ctype = struct.unpack_from('<II', data, off)
        off += 8
        chunk = data[off:off + clen]
        off += clen
        if ctype == 0x4E4F534A:
            js = json.loads(chunk)
        elif ctype == 0x004E4942:
            binary = chunk
    return js, binary


def accessor(g, b, index):
    a = g['accessors'][index]
    bv = g['bufferViews'][a['bufferView']]
    fmt, size = CT[a['componentType']]
    comps = NC[a['type']]
    start = bv.get('byteOffset', 0) + a.get('byteOffset', 0)
    stride = bv.get('byteStride') or size * comps
    count = a['count']
    if stride == size * comps:
        flat = np.frombuffer(b, dtype=np.dtype('<' + fmt), count=count * comps, offset=start)
        out = flat.reshape(count, comps).astype(np.float64)
    else:
        out = np.zeros((count, comps), dtype=np.float64)
        for k in range(count):
            out[k] = struct.unpack_from('<' + fmt * comps, b, start + k * stride)
    if a.get('normalized'):
        div = {5121: 255.0, 5123: 65535.0, 5120: 127.0, 5122: 32767.0}.get(a['componentType'])
        if div:
            out = out / div
    return out


def image_of(g, b, texture_index):
    src = g['textures'][texture_index].get('source')
    if src is None:
        return None
    image = g['images'][src]
    bv = g['bufferViews'][image['bufferView']]
    raw = b[bv.get('byteOffset', 0): bv.get('byteOffset', 0) + bv['byteLength']]
    return np.asarray(Image.open(io.BytesIO(raw)).convert('RGB'), dtype=np.uint8)


# --------------------------------------------------------------------------- pose / skin

def quat_to_mat(q):
    x, y, z, w = q
    n = math.sqrt(x * x + y * y + z * z + w * w) or 1.0
    x, y, z, w = x / n, y / n, z / n, w / n
    return np.array([
        [1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
        [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
        [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)],
    ])


def axis_rotation(axis, degrees):
    a = np.array(axis, dtype=float)
    a /= np.linalg.norm(a)
    th = math.radians(degrees)
    c, s = math.cos(th), math.sin(th)
    t = 1 - c
    x, y, z = a
    m = np.eye(4)
    m[:3, :3] = np.array([
        [t * x * x + c, t * x * y - s * z, t * x * z + s * y],
        [t * x * y + s * z, t * y * y + c, t * y * z - s * x],
        [t * x * z - s * y, t * y * z + s * x, t * z * z + c],
    ])
    return m


def sample(times, values, t):
    if len(times) == 0:
        return None
    if t <= times[0]:
        return values[0]
    if t >= times[-1]:
        return values[-1]
    i = int(np.searchsorted(times, t) - 1)
    span = times[i + 1] - times[i]
    a = 0.0 if span <= 0 else (t - times[i]) / span
    return values[i] * (1 - a) + values[i + 1] * a


def posed_world(g, b, anim_name, time, jaw_degrees, jaw_name, jaw_sign):
    nodes = g['nodes']
    names = [n.get('name', '') for n in nodes]
    parent = {c: i for i, n in enumerate(nodes) for c in n.get('children', [])}
    t = [list(n.get('translation', [0, 0, 0])) for n in nodes]
    r = [list(n.get('rotation', [0, 0, 0, 1])) for n in nodes]
    s = [list(n.get('scale', [1, 1, 1])) for n in nodes]
    anims = g.get('animations', [])
    if anims and anim_name is not None:
        anim = next((a for a in anims if (a.get('name') or '').lower().startswith(anim_name.lower())), anims[0])
        for ch in anim['channels']:
            path = ch['target']['path']
            if path not in ('translation', 'rotation', 'scale'):
                continue
            sm = anim['samplers'][ch['sampler']]
            times = accessor(g, b, sm['input'])[:, 0]
            values = accessor(g, b, sm['output'])
            if sm.get('interpolation') == 'CUBICSPLINE':
                values = values[1::3]
            v = sample(times, values, time)
            if v is None:
                continue
            node = ch['target']['node']
            if path == 'translation':
                t[node] = list(v)
            elif path == 'rotation':
                r[node] = list(v)
            else:
                s[node] = list(v)
    mats = []
    for i in range(len(nodes)):
        m = np.eye(4)
        m[:3, :3] = quat_to_mat(r[i]) @ np.diag(s[i])
        m[:3, 3] = t[i]
        mats.append(m)
    if jaw_degrees and jaw_name in names:
        j = names.index(jaw_name)
        mats[j] = mats[j] @ axis_rotation((1, 0, 0), jaw_sign * jaw_degrees)
    world = [np.eye(4)] * len(nodes)
    order, seen = [], set()

    def visit(i):
        if i in seen:
            return
        if i in parent:
            visit(parent[i])
        seen.add(i)
        order.append(i)

    for i in range(len(nodes)):
        visit(i)
    for i in order:
        world[i] = world[parent[i]] @ mats[i] if i in parent else mats[i]
    return world


def skinned(g, b, world, time):
    """Returns a list of primitives with world-space positions, normals, uvs and material index."""
    skin = (g.get('skins') or [None])[0]
    joints = skin['joints'] if skin else []
    ibm = accessor(g, b, skin['inverseBindMatrices']) if skin and 'inverseBindMatrices' in skin else None
    ibm = [np.array(row).reshape(4, 4).T for row in ibm] if ibm is not None else []
    out = []
    for mesh in g.get('meshes', []):
        for p in mesh['primitives']:
            attrs = p['attributes']
            pos = accessor(g, b, attrs['POSITION'])
            nrm = accessor(g, b, attrs['NORMAL']).astype(np.float64)
            uv = accessor(g, b, attrs['TEXCOORD_0']) if 'TEXCOORD_0' in attrs else np.zeros((len(pos), 2))
            if 'COLOR_0' in attrs:
                col = accessor(g, b, attrs['COLOR_0']).astype(np.float32)
                if col.shape[1] == 3:
                    col = np.c_[col, np.ones(len(col), dtype=np.float32)]
            else:
                col = np.ones((len(pos), 4), dtype=np.float32)
            idx = accessor(g, b, p['indices'])[:, 0].astype(np.int64) if 'indices' in p else np.arange(len(pos))
            if 'JOINTS_0' in attrs and 'WEIGHTS_0' in attrs and joints:
                jnt = accessor(g, b, attrs['JOINTS_0']).astype(np.int64)
                wgt = accessor(g, b, attrs['WEIGHTS_0']).astype(np.float64)
                wgt = wgt / np.maximum(wgt.sum(axis=1, keepdims=True), 1e-12)
                pts = np.zeros((len(pos), 3))
                nrs = np.zeros((len(pos), 3))
                for c in range(4):
                    w = wgt[:, c][:, None]
                    if not np.any(w > 0):
                        continue
                    m = np.stack([world[joints[i]] @ ibm[i] for i in jnt[:, c]])
                    p4 = np.concatenate([pos, np.ones((len(pos), 1))], axis=1)
                    pts += np.einsum('nij,nj->ni', m, p4)[:, :3] * w
                    nrs += np.einsum('nij,nj->ni', m[:, :3, :3], nrm) * w
            else:
                node = next((n for n in g['nodes'] if n.get('mesh') == g['meshes'].index(mesh)), None)
                mi = g['nodes'].index(node) if node is not None else 0
                M = world[mi]
                pts = pos @ M[:3, :3].T + M[:3, 3]
                nrs = nrm @ M[:3, :3].T
            out.append(dict(pos=pts.astype(np.float32), nrm=nrs.astype(np.float32), uv=uv.astype(np.float32),
                            col=col.astype(np.float32), idx=idx.astype(np.uint32), material=p.get('material', 0)))
    return out


# --------------------------------------------------------------------------- camera

def framing_camera(bounds_lo, bounds_hi, width, height, fov=42.0, yaw_deg=22.0, pitch_deg=8.0,
                   max_w=0.85, max_h=0.72, center_y=0.55, size_scale=1.0,
                   focus_lo=None, focus_hi=None):
    """Faithful port of `CreatureStageCore.framing` (Swift) / `CreatureStageCore.kt`.

    Input is the rest-pose box in *model* units; the solver only uses extents, so it is
    scale-invariant and matches whatever the phone computes for the same box.

    `focus_lo` / `focus_hi` are the box the fit is measured on (No.028: the dragon is framed on
    its body and head, so its wing tips may leave the sides). When they are omitted the whole
    bounds box is framed, which is the T. rex behaviour and the old numbers.
    """
    tan_half = math.tan(math.radians(fov) / 2)
    aspect = width / height
    model_h = max(1e-4, float(bounds_hi[1] - bounds_lo[1]))
    scale = 1.0 / model_h
    cx_full = (bounds_lo[0] + bounds_hi[0]) * 0.5
    cz_full = (bounds_lo[2] + bounds_hi[2]) * 0.5
    if focus_lo is None or focus_hi is None:
        focus_lo, focus_hi = bounds_lo, bounds_hi
        half_w = (bounds_hi[0] - bounds_lo[0]) * 0.5 * scale
        half_d = (bounds_hi[2] - bounds_lo[2]) * 0.5 * scale
        f_lo = (-half_w, 0.0, -half_d)
        f_hi = (half_w, 1.0, half_d)
    else:
        f_lo = (float(focus_lo[0] - cx_full) * scale, float(focus_lo[1] - bounds_lo[1]) * scale,
                float(focus_lo[2] - cz_full) * scale)
        f_hi = (float(focus_hi[0] - cx_full) * scale, float(focus_hi[1] - bounds_lo[1]) * scale,
                float(focus_hi[2] - cz_full) * scale)
    yaw = math.radians(yaw_deg)
    cy, sy = math.cos(yaw), math.sin(yaw)
    corners = []
    for x in (f_lo[0], f_hi[0]):
        for y in (f_lo[1], f_hi[1]):
            for z in (f_lo[2], f_hi[2]):
                corners.append((x * cy + z * sy, y, -x * sy + z * cy))
    corners = np.array(corners, dtype=np.float64)

    def view_matrix(d, ty):
        pr = math.radians(pitch_deg)
        eye = np.array([d * math.cos(pr) * math.sin(yaw), ty + d * math.sin(pr), d * math.cos(pr) * math.cos(yaw)])
        center = np.array([0.0, ty, 0.0])
        f = center - eye
        f /= np.linalg.norm(f)
        s = np.cross(f, np.array([0.0, 1.0, 0.0]))
        s /= np.linalg.norm(s)
        u = np.cross(s, f)
        vm = np.eye(4)
        vm[0, :3], vm[1, :3], vm[2, :3] = s, u, -f
        vm[:3, 3] = -vm[:3, :3] @ eye
        return vm, eye, center

    def rect(d, ty, ox, oy):
        vm, _, _ = view_matrix(d, ty)
        pts = corners * size_scale + np.array([ox, oy, 0.0])
        p = (vm @ np.c_[pts, np.ones(len(pts))].T).T
        depth = np.maximum(1e-6, -p[:, 2])
        ndc_x = (p[:, 0] / depth) / tan_half / aspect
        ndc_y = (p[:, 1] / depth) / tan_half
        x = (ndc_x * 0.5 + 0.5)
        y = (0.5 - ndc_y * 0.5)
        return x.min(), y.min(), x.max() - x.min(), y.max() - y.min()

    def visible_w(d):
        return 2 * d * tan_half * aspect

    def visible_h(d):
        return 2 * d * tan_half

    dist, ty, ox, oy = 4.2, 0.54, 0.0, 0.0
    for _ in range(2):
        for _ in range(10):
            _, _, w, h = rect(dist, ty, ox, oy)
            need = max(w / max_w, h / max_h)
            if abs(need - 1) <= 1e-4:
                break
            dist = min(20.0, max(1.6, dist * need))
        for _ in range(4):
            x, _, w, _ = rect(dist, ty, ox, oy)
            delta = (0.5 - (x + w * 0.5)) * visible_w(dist)
            if abs(delta) <= 1e-4:
                break
            ox += delta
        for _ in range(4):
            _, y, _, h = rect(dist, ty, ox, oy)
            desired = min(max(center_y, 0.06 + h * 0.5), 0.88 - h * 0.5)
            delta = (y + h * 0.5 - desired) * visible_h(dist)
            if abs(delta) <= 1e-4:
                break
            oy += delta
    _, eye, target = view_matrix(dist, ty)
    return eye, target, fov, dist, (ox, oy)


# --------------------------------------------------------------------------- render

VERT = """
#version 330
uniform mat4 u_view, u_proj;
uniform mat4 u_model;
in vec3 in_pos; in vec3 in_nrm; in vec2 in_uv; in vec4 in_col;
out vec3 v_pos; out vec3 v_nrm; out vec2 v_uv; out vec4 v_col; out vec4 v_clip;
void main(){
    vec4 w = u_model * vec4(in_pos,1.0);
    v_pos = w.xyz;
    v_nrm = mat3(u_model) * in_nrm;
    v_uv = in_uv;
    v_col = in_col;
    v_clip = u_proj * u_view * w;
    gl_Position = v_clip;
}
"""

FRAG = """
#version 330
uniform sampler2D u_base, u_normal, u_mr, u_occ;
uniform int u_has_base, u_has_normal, u_has_mr, u_has_occ;
uniform vec4 u_base_factor;
uniform float u_metallic, u_roughness, u_normal_scale, u_occlusion, u_alpha_cutoff;
uniform int u_alpha_mode;          // 0 opaque, 1 mask, 2 blend
uniform vec3 u_eye;
uniform vec3 u_key_dir, u_key_col, u_fill_dir, u_fill_col, u_rim_dir, u_rim_col, u_bounce_dir, u_bounce_col, u_amb_col;
uniform vec3 u_env_top, u_env_bot, u_env_sun;
uniform vec3 u_emissive;
in vec3 v_pos; in vec3 v_nrm; in vec2 v_uv; in vec4 v_col; in vec4 v_clip;
out vec4 frag;

vec3 aces(vec3 x){ return clamp((x*(2.51*x+0.03))/(x*(2.43*x+0.59)+0.14), 0.0, 1.0); }

float d_ggx(float NoH, float a){
    float a2 = a*a;
    float d = NoH*NoH*(a2-1.0)+1.0;
    return a2/(3.14159265*d*d+1e-7);
}
float g_smith(float NoV, float NoL, float a){
    float k = a*0.5;
    float gv = NoV/(NoV*(1.0-k)+k);
    float gl = NoL/(NoL*(1.0-k)+k);
    return gv*gl;
}
vec3 f_schlick(vec3 f0, float VoH){ return f0 + (1.0-f0)*pow(1.0-VoH,5.0); }

// Cotangent frame from screen-space derivatives (no tangents in the asset).
vec3 perturb_normal(vec3 N, vec3 p, vec2 uv, vec3 ntex){
    vec3 dp1 = dFdx(p), dp2 = dFdy(p);
    vec2 duv1 = dFdx(uv), duv2 = dFdy(uv);
    vec3 dp2perp = cross(dp2, N);
    vec3 dp1perp = cross(N, dp1);
    vec3 T = dp2perp*duv1.x + dp1perp*duv2.x;
    vec3 B = dp2perp*duv1.y + dp1perp*duv2.y;
    float invmax = inversesqrt(max(dot(T,T), dot(B,B))+1e-8);
    mat3 TBN = mat3(T*invmax, B*invmax, N);
    return normalize(TBN * ntex);
}

void main(){
    vec4 base = u_base_factor * v_col;
    if (u_has_base==1) base *= texture(u_base, v_uv);
    if (u_alpha_mode==1 && base.a < u_alpha_cutoff) discard;
    vec3 N = normalize(v_nrm);
    if (!gl_FrontFacing) N = -N;
    if (u_has_normal==1){
        vec3 ntex = texture(u_normal, v_uv).xyz*2.0-1.0;
        ntex.xy *= u_normal_scale;
        N = perturb_normal(N, v_pos, v_uv, ntex);
    }
    float rough = u_roughness;
    float metal = u_metallic;
    if (u_has_mr==1){ vec3 mr = texture(u_mr, v_uv).rgb; rough = mr.g*u_roughness; metal = mr.b*u_metallic; }
    float ao = 1.0;
    if (u_has_occ==1) ao = mix(1.0, texture(u_occ, v_uv).r, u_occlusion);
    rough = clamp(rough, 0.045, 1.0);
    vec3 V = normalize(u_eye - v_pos);
    vec3 albedo = base.rgb;
    vec3 diffuse_col = albedo*(1.0-metal);
    vec3 f0 = mix(vec3(0.04), albedo, metal);
    // Hemispheric environment + a warm sun lobe, standing in for the app's IBL.
    vec3 sky = mix(u_env_bot, u_env_top, clamp(N.y*0.5+0.5, 0.0, 1.0));
    float sun_lobe = pow(max(dot(N, normalize(vec3(0.35,0.72,0.60))), 0.0), 24.0);
    vec3 env = sky + u_env_sun*sun_lobe;
    vec3 col = diffuse_col*env*ao*0.9;
    vec3 R = reflect(-V, N);
    float NoV = max(dot(N,V), 1e-4);
    vec3 env_spec = mix(u_env_bot, u_env_top, clamp(R.y*0.5+0.5,0.0,1.0));
    col += env_spec * mix(f0, vec3(1.0), 0.0) * (1.0-rough*0.75) * ao;
    // Three analytic lights (key, rim, warm bounce) matching CreatureStage's light rig.
    vec3 lights[3]; vec3 lcols[3];
    lights[0]=normalize(u_key_dir); lcols[0]=u_key_col;
    lights[1]=normalize(u_rim_dir); lcols[1]=u_rim_col;
    lights[2]=normalize(u_bounce_dir); lcols[2]=u_bounce_col;
    for(int i=0;i<3;i++){
        vec3 L = lights[i];
        float NoL = max(dot(N,L), 0.0);
        if (NoL <= 0.0) continue;
        vec3 H = normalize(L+V);
        float NoH = max(dot(N,H),0.0);
        float VoH = max(dot(V,H),0.0);
        float D = d_ggx(NoH, rough*rough);
        float G = g_smith(NoV, NoL, rough*rough);
        vec3 F = f_schlick(f0, VoH);
        vec3 spec = D*G*F/(4.0*NoV*NoL+1e-5);
        col += (diffuse_col/3.14159265 + spec) * lcols[i] * NoL;
    }
    col += u_amb_col*diffuse_col*ao*0.35;
    col += u_emissive;
    // Filmic-ish tone map and an sRGB encode done by the framebuffer-less readback below.
    col = aces(col*1.05);
    frag = vec4(col, base.a);
}
"""


def srgb_to_linear(x):
    x = np.asarray(x, dtype=np.float64)
    return np.where(x <= 0.04045, x / 12.92, ((x + 0.055) / 1.055) ** 2.4)


def render(glb, out, size, anim=None, time=0.35, jaw=0.0, yaw=22.0, pitch=8.0, fov=42.0,
           bg=(0.035, 0.045, 0.06), fit=True, dist=4.2, label=None, expose=1.0, zoom=1.0,
           focus=None, fit_w=0.85, fit_h=0.72, fit_focus=None):
    import moderngl
    g, b = load_glb(glb)
    key = 'fire-dragon' if 'fire' in str(glb).lower() or 'dragon' in str(glb).lower() else 'trex'
    spec = SPECS[key]
    # The stage frames the creature from its REST-pose bounds (`CreatureLabPose.computeBounds`)
    # and only then animates it, so the preview does the same: camera from rest, mesh from clip.
    rest_world = posed_world(g, b, None, time, 0.0, spec['jaw'], spec['sign'])
    rest_prims = skinned(g, b, rest_world, time)
    world = posed_world(g, b, anim or spec['anim'], time, jaw, spec['jaw'], spec['sign'])
    prims = skinned(g, b, world, time)

    width, height = size
    ctx = moderngl.create_standalone_context(backend='egl')
    target_tex = ctx.texture((width, height), 4)
    depth_tex = ctx.depth_texture((width, height))
    fbo = ctx.framebuffer(color_attachments=[target_tex], depth_attachment=depth_tex)
    fbo.use()
    fbo.clear(*bg, 1.0)
    ctx.enable(moderngl.DEPTH_TEST)
    prog = ctx.program(vertex_shader=VERT, fragment_shader=FRAG)

    # Normalise the same way the stage does: about 1 unit tall, feet on y = 0, centred in x/z.
    allpos = np.concatenate([p['pos'] for p in rest_prims])
    lo, hi = allpos.min(0), allpos.max(0)
    s_norm = 1.0 / max(1e-4, float(hi[1] - lo[1]))
    origin = np.array([(lo[0] + hi[0]) * 0.5, lo[1], (lo[2] + hi[2]) * 0.5], dtype=np.float32)
    for p in prims:
        p['pos'] = ((p['pos'] - origin) * s_norm).astype(np.float32)
    allpos = np.concatenate([p['pos'] for p in prims])
    if fit:
        eye, target, fov_used, dist_used, (ox, oy) = framing_camera(lo, hi, width, height, fov=fov,
                                                                   yaw_deg=yaw, pitch_deg=pitch,
                                                                   max_w=fit_w, max_h=fit_h,
                                                                   focus_lo=(fit_focus[0:3] if fit_focus else None),
                                                                   focus_hi=(fit_focus[3:6] if fit_focus else None))
        if focus:
            node = next((n for n in g['nodes'] if n.get('name') == focus), None)
            if node is not None:
                index = g['nodes'].index(node)
                head = world[index][:3, 3]
                target_pos = (head - origin) * s_norm
                shift = target_pos - np.array([0.0, target[1], 0.0])
                eye = eye + shift
                target = target + shift
        if zoom != 1.0:
            # A detail crop of the same camera line: distance scaled toward the creature.
            eye = target + (eye - target) * zoom
            fov_used = fov
    else:
        lo, hi = allpos.min(0), allpos.max(0)
        center = (lo + hi) * 0.5
        size_max = float((hi - lo).max())
        yr, pr = math.radians(yaw), math.radians(pitch)
        eye = center + np.array([dist * math.cos(pr) * math.sin(yr), dist * math.sin(pr), dist * math.cos(pr) * math.cos(yr)]) * size_max * 0.35
        target = center
        fov_used = fov

    def look_at(eye, target, up=(0, 1, 0)):
        f = target - eye
        f = f / np.linalg.norm(f)
        s = np.cross(f, up)
        s = s / np.linalg.norm(s)
        u = np.cross(s, f)
        m = np.eye(4)
        m[0, :3], m[1, :3], m[2, :3] = s, u, -f
        m[:3, 3] = -m[:3, :3] @ eye
        return m.T.astype('f4')

    view = look_at(eye, target)
    f = 1.0 / math.tan(math.radians(fov_used) / 2)
    aspect = width / height
    proj = np.zeros((4, 4))
    proj[0, 0] = f / aspect
    proj[1, 1] = f
    proj[2, 2] = (50 + 0.05) / (0.05 - 50)
    proj[2, 3] = (2 * 50 * 0.05) / (0.05 - 50)
    proj[3, 2] = -1
    proj = proj.T.astype('f4')

    # No.028: the stage places the model with `rootMatrix` — a yaw that turns the model's own
    # +Z forward toward the camera, then the solver's centring offsets. Applying the same
    # matrix here keeps the preview on the same view (head-on, symmetric wings) as the app.
    rot = np.eye(4)
    yr_ = math.radians(yaw)
    rot[0, 0], rot[0, 2], rot[2, 0], rot[2, 2] = math.cos(yr_), math.sin(yr_), -math.sin(yr_), math.cos(yr_)
    model = np.eye(4)
    model[:3, 3] = np.array([ox, oy, 0.0]) if fit else np.array([0.0, 0.0, 0.0])
    prog['u_model'].write((model @ rot).T.astype('f4').tobytes())
    prog['u_view'].write(view.tobytes())
    prog['u_proj'].write(proj.tobytes())
    prog['u_eye'].value = tuple(float(v) for v in eye)
    # Light rig: the same directions/intensities as CreatureStage (key ~1950, rim ~820, bounce ~320).
    def dirv(yaw_d, pitch_d):
        y, p = math.radians(yaw_d), math.radians(pitch_d)
        return (math.cos(p) * math.sin(y), math.sin(p), math.cos(p) * math.cos(y))

    prog['u_key_dir'].value = dirv(-31, 43)
    prog['u_key_col'].value = (1.30, 1.24, 1.17)
    prog['u_rim_dir'].value = dirv(138, 14)
    prog['u_rim_col'].value = (0.30, 0.40, 0.62)
    prog['u_bounce_dir'].value = dirv(8, -58)
    prog['u_bounce_col'].value = (0.26, 0.20, 0.15)
    prog['u_amb_col'].value = (0.16, 0.19, 0.25)
    prog['u_env_top'].value = (0.30, 0.40, 0.60)
    prog['u_env_bot'].value = (0.10, 0.09, 0.08)
    prog['u_env_sun'].value = (0.55, 0.48, 0.40)

    textures = {}
    for p in prims:
        if p['material'] not in textures:
            textures[p['material']] = mat_textures(g, b, ctx, p['material'], prog)

    order = sorted(range(len(prims)), key=lambda i: 0 if material_alpha(g, prims[i]['material']) == 0 else 1)
    for i in order:
        p = prims[i]
        bind_material(g, textures[p['material']], prog)
        vbo_pos = ctx.buffer(p['pos'].tobytes())
        vbo_nrm = ctx.buffer(p['nrm'].tobytes())
        vbo_uv = ctx.buffer(p['uv'].tobytes())
        vbo_col = ctx.buffer(p['col'].tobytes())
        ibo = ctx.buffer(p['idx'].tobytes())
        vao = ctx.vertex_array(prog, [(vbo_pos, '3f', 'in_pos'), (vbo_nrm, '3f', 'in_nrm'),
                                      (vbo_uv, '2f', 'in_uv'), (vbo_col, '4f', 'in_col')], ibo)
        alpha = material_alpha(g, p['material'])
        double = g['materials'][p['material']].get('doubleSided', False)
        # The bundled exports mix winding orders; the shader flips the normal per face, so
        # drawing both faces is both simpler and closer to what SceneKit/Filament show here.
        ctx.disable(moderngl.CULL_FACE)
        if alpha == 2:
            ctx.enable(moderngl.BLEND)
            ctx.blend_func = moderngl.SRC_ALPHA, moderngl.ONE_MINUS_SRC_ALPHA
        else:
            ctx.disable(moderngl.BLEND)
        vao.render()
        if os.environ.get('BM_PREVIEW_DEBUG'):
            print('  prim', i, 'mat', p['material'], 'verts', len(p['pos']), 'tris', len(p['idx'])//3,
                  'alpha', alpha, 'double', double, 'gl', ctx.error)
        vbo_pos.release(); vbo_nrm.release(); vbo_uv.release(); vbo_col.release(); ibo.release(); vao.release()

    raw = fbo.read(components=4, dtype='f1')
    img = Image.frombytes('RGBA', (width, height), raw).transpose(Image.FLIP_TOP_BOTTOM)
    arr = np.asarray(img.convert('RGB'), dtype=np.float64) / 255.0
    # Encode from linear light to sRGB.
    srgb = np.where(arr <= 0.0031308, arr * 12.92, 1.055 * np.power(arr, 1 / 2.4) - 0.055)
    srgb = np.clip(srgb * expose, 0, 1)
    out_img = Image.fromarray((srgb * 255).astype(np.uint8))
    out_img.save(out)
    print('%s  %dx%d  eye=(%.2f, %.2f, %.2f) target=(%.2f, %.2f, %.2f) fov=%.1f' % (
        out, width, height, eye[0], eye[1], eye[2], target[0], target[1], target[2], fov_used))
    return out


def material_alpha(g, index):
    m = g['materials'][index]
    return {'OPAQUE': 0, 'MASK': 1, 'BLEND': 2}.get(m.get('alphaMode', 'OPAQUE'), 3)


def mat_textures(g, b, ctx, index, prog):
    import moderngl
    m = g['materials'][index]
    pbr = m.get('pbrMetallicRoughness', {})

    def tex(kind, key):
        t = pbr.get(key) or m.get(key)
        if not t or 'index' not in t:
            return None
        img = image_of(g, b, t['index'])
        if img is None:
            return None
        h, w, _ = img.shape
        pixels = np.asarray(img, dtype=np.float64)
        if kind == 'base':
            # glTF base colour textures are sRGB-encoded; the shader works in linear light.
            pixels = srgb_to_linear(pixels / 255.0) * 255.0
        data = np.clip(pixels, 0, 255).astype(np.uint8).tobytes()
        texture = ctx.texture((w, h), 3, data)
        texture.filter = (moderngl.LINEAR_MIPMAP_LINEAR, moderngl.LINEAR)
        texture.build_mipmaps()
        texture.repeat_x = texture.repeat_y = True
        return texture

    base = tex('base', 'baseColorTexture')
    normal = tex('normal', 'normalTexture')
    mr = tex('mr', 'metallicRoughnessTexture')
    occ = tex('occ', 'occlusionTexture')
    base_factor = pbr.get('baseColorFactor', [1.0, 1.0, 1.0, 1.0])
    return dict(base=base, normal=normal, mr=mr, occ=occ,
                base_factor=[float(v) for v in base_factor],
                metallic=float(pbr.get('metallicFactor', 1.0)),
                roughness=float(pbr.get('roughnessFactor', 1.0)),
                normal_scale=float((m.get('normalTexture') or {}).get('scale', 1.0)),
                occlusion=float((m.get('occlusionTexture') or {}).get('strength', 1.0)),
                alpha_mode=material_alpha(g, index),
                alpha_cutoff=float(m.get('alphaCutoff', 0.5)),
                emissive=[float(v) for v in m.get('emissiveFactor', [0.0, 0.0, 0.0])])


def bind_material(g, t, prog):
    # glTF factors are linear; the shader works in linear light and encodes to sRGB at the end.
    prog['u_base_factor'].value = tuple(t['base_factor'])
    prog['u_metallic'].value = t['metallic']
    prog['u_roughness'].value = t['roughness']
    prog['u_normal_scale'].value = t['normal_scale']
    prog['u_occlusion'].value = t['occlusion']
    prog['u_alpha_mode'].value = t['alpha_mode']
    prog['u_alpha_cutoff'].value = t['alpha_cutoff']
    prog['u_emissive'].value = tuple(t['emissive'])
    prog['u_has_base'].value = 1 if t['base'] else 0
    prog['u_has_normal'].value = 1 if t['normal'] else 0
    prog['u_has_mr'].value = 1 if t['mr'] else 0
    prog['u_has_occ'].value = 1 if t['occ'] else 0
    if t['base']:
        t['base'].use(location=0)
        prog['u_base'].value = 0
    if t['normal']:
        t['normal'].use(location=1)
        prog['u_normal'].value = 1
    if t['mr']:
        t['mr'].use(location=2)
        prog['u_mr'].value = 2
    if t['occ']:
        t['occ'].use(location=3)
        prog['u_occ'].value = 3


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('glb')
    ap.add_argument('out')
    ap.add_argument('--size', default='786x1704')
    ap.add_argument('--anim', default=None)
    ap.add_argument('--time', type=float, default=0.35)
    ap.add_argument('--jaw', type=float, default=0.0)
    ap.add_argument('--yaw', type=float, default=22.0)
    ap.add_argument('--pitch', type=float, default=8.0)
    ap.add_argument('--fov', type=float, default=42.0)
    ap.add_argument('--expose', type=float, default=1.0)
    ap.add_argument('--zoom', type=float, default=1.0)
    ap.add_argument('--focus', default=None, help='node name to aim at, e.g. Head')
    ap.add_argument('--no-fit', action='store_true')
    ap.add_argument('--dist', type=float, default=4.2)
    # No.028: the frame gates. The dragon is framed on body and head with its wing tips allowed
    # past the sides, which is simply a wider width gate (1.0 = exactly the screen width).
    ap.add_argument('--fit-w', type=float, default=0.85)
    ap.add_argument('--fit-h', type=float, default=0.72)
    ap.add_argument('--fit-focus', default=None,
                    help='x0,y0,z0,x1,y1,z1 box the fit is measured on (dragon body and head)')
    a = ap.parse_args()
    w, h = (int(x) for x in a.size.lower().split('x'))
    render(a.glb, a.out, (w, h), anim=a.anim, time=a.time, jaw=a.jaw, yaw=a.yaw, pitch=a.pitch,
           fov=a.fov, fit=not a.no_fit, dist=a.dist, expose=a.expose, zoom=a.zoom, focus=a.focus,
           fit_w=a.fit_w, fit_h=a.fit_h,
           fit_focus=([float(v) for v in a.fit_focus.split(',')] if a.fit_focus else None))


if __name__ == '__main__':
    main()
