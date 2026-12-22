"""No.024 source contract: the quality-boost decisions that must not silently regress.

Source-level invariants, not runtime proofs:

1. the shipping flame is one cached, noise-torn sprite per particle, drawn additively from the
   emission origin — not seven gradient ellipses per particle;
2. every effect lays down an additive glow first (light spill) and off-screen particles are culled;
3. iOS and Android build the sprite from the same maths (same constants), so the two apps show
   the same flame;
4. the AGSL caller hands the shared body its normalised coordinate, so the Android GPU preview
   compiles instead of dying inside `runCatching`;
5. the creature finish (environment, effect-tinted rim, MSAA) and the HUD glass panels stay;
6. the debug gates on the GPU renderers are untouched (No.023-K still holds).

Run: python3 tests/no024_contract.py
"""
from pathlib import Path
import re
import subprocess
import sys

root = Path(__file__).resolve().parents[1]
android = root / 'android/app/src/main/java/jp/signlink/blowmagic'
ios = root / 'ios/BlowMagic'

magic_swift = (ios / 'MagicScreen.swift').read_text()
stage_swift = (ios / 'CreatureStage.swift').read_text()
main_kt = (android / 'MainActivity.kt').read_text()
sprites_swift = magic_swift[magic_swift.index('enum MagicSprites {'):]
sprites_kt = (android / 'MagicSprites.kt').read_text()
agsl = (android / 'MagicGpuParticles.kt').read_text()

fire_swift = magic_swift[magic_swift.index('case .fire:\n                            // No.024'):magic_swift.index('case .bubble:', magic_swift.index('case .fire:\n                            // No.024'))]
fire_kt = main_kt[main_kt.index('2->{ // No.024'):main_kt.index('0->{ // No.026-D 風', main_kt.index('2->{ // No.024'))]

checks = {
    # 1. one sprite per flame particle
    'iOS flame draws the cached puff additively':
        'MagicSprites.firePuff(p.seed)' in fire_swift and 'layer.blendMode = .plusLighter' in fire_swift,
    'iOS flame no longer allocates a gradient per particle':
        'radialGradient' not in fire_swift and 'Gradient(colors' not in fire_swift,
    'Android flame draws the cached puff additively':
        'MagicSprites.puff(p.seed)' in fire_kt and 'PorterDuff.Mode.ADD' in fire_kt,
    'Android flame no longer allocates a gradient per particle':
        'RadialGradient' not in fire_kt and 'LinearGradient' not in fire_kt,
    'iOS flame is anchored at the emission origin':
        'castOrigin = power > 0.025 ? start : nil' in magic_swift
        and 'if power > 0.05, let origin=castOrigin' in magic_swift,
    'Android flame is anchored at the emission origin':
        'if(castActive){ castX=sx; castY=sy }' in main_kt and 'if(castActive && power>.05f)' in main_kt,

    # 2. light spill and culling
    'iOS draws an additive glow pass before the bodies':
        'var glow=ctx\n                    glow.blendMode = .plusLighter' in magic_swift,
    'Android draws an additive glow pass before the bodies':
        'paint.xfermode=PorterDuffXfermode(PorterDuff.Mode.ADD)' in main_kt
        and 'MagicSprites.glow(p.kind)' in main_kt,
    'iOS culls off-screen particles':
        'let margin = p.kind == .fire ? r*3*max(1,flame) : r*3' in magic_swift
        and 'if rect.maxX < -margin || rect.minX > size.width + margin' in magic_swift,
    'Android culls off-screen particles':
        'if(p.x<-cr||p.x>width+cr||p.y<-cr||p.y>height+cr)continue' in main_kt,

    # 3. one set of sprite maths on both platforms
    'both sprite generators share the puff silhouette constants':
        all(token in sprites_swift for token in ('0.26*taper*lump*tear', '0.41*lump*(1.0+0.12*max(0,sa))'))
        and all(token in sprites_kt for token in ('0.26 * taper * lump * tear', '0.41 * lump * (1.0 + 0.12 * max(0.0, sa))')),
    'both sprite generators share the noise and heat ramp':
        '0.56*noise(x,y)+0.28*noise(x*2.03+5.1' in sprites_swift
        and '0.56 * noise(x, y) + 0.28 * noise(x * 2.03 + 5.1' in sprites_kt
        and 'pow(a,2.6)' in magic_swift and 'av.pow(2.6f)' in main_kt,
    'both sprite generators are per-pixel (no drawing-API drift)':
        'makeImage' in sprites_swift and 'CGImageAlphaInfo.premultipliedLast' in sprites_swift
        and 'makeBitmap' in sprites_kt and 'Bitmap.createBitmap(pixels' in sprites_kt,
    'six effect glows and a smoke sprite exist on both platforms':
        'renderGlow(0.55,0.88,1.00,0.42)' in sprites_swift and 'glow(0.55, 0.88, 1.00, 0.42)' in sprites_kt
        and 'smoke' in sprites_swift and 'smokePuff' in sprites_kt,

    # 4. the AGSL preview compiles
    'AGSL caller defines the normalised coordinate':
        'float2 p=(pos-center)/max(radius,1.0);' in agsl,
    'AGSL still takes the shared body from the generator':
        '// >>> MAGIC-BODY' in agsl and '// <<< MAGIC-BODY' in agsl,

    # 5. creature finish and HUD
    'iOS creature environment is a full equirect with a sun':
        'width: 256, height: 128' in stage_swift and 'Sun: a hot disc' in stage_swift,
    'iOS cast light responds from the first breath':
        # No.037: the omni now comes from the shared bounded glow table (still 0 at rest, rising
        # from the first breath through power^1.5, never clipping the PBR facets).
        'MagicVfxCore.mouthGlow(effect: activeEffect, power: state.power, time: seconds)' in stage_swift
        and 'pow(p, 1.5)' in (ios / 'MagicVfxCore.swift').read_text(),
    'iOS rim light takes the effect colour':
        'rim.color = UIColor(red: CGFloat(base.0+(tint.0-base.0)*mix)' in stage_swift,
    'iOS stage antialiases at 4x':
        'sceneView.antialiasingMode = .multisampling4X' in stage_swift,
    'HUD panels are glass, not flat black':
        '.ultraThinMaterial, in: RoundedRectangle' in magic_swift
        and magic_swift.count('.glassPanel(') >= 3,
    'selected effect tile uses its own accent':
        'm.accent.opacity(0.85)' in magic_swift and 'var accent: Color' in magic_swift,
    'cast button has press feedback':
        '.scaleEffect(held ? 1.015 : 1)' in magic_swift and '.animation(.easeOut(duration: 0.15), value: held)' in magic_swift,

    # 6. No.023-K gates unchanged
    'GPU batch renderers stay debug-gated':
        'ProcessInfo.processInfo.environment["BLOW_MAGIC_BATCH"] == "1"' in magic_swift
        and 'particles.batchRequested = debugBuild && intent.getBooleanExtra("gpu_batch",false)' in main_kt,
}

# the three shader copies must still be generated from one body
shader = subprocess.run([sys.executable, str(root / 'tools/lab/magic_shader.py'), '--check'],
                        capture_output=True, text=True)
checks['three shader copies still in sync'] = shader.returncode == 0

failed = [name for name, ok in checks.items() if not ok]
for name, ok in checks.items():
    print(('PASS ' if ok else 'FAIL ') + name)
print(f'No.024 quality-boost contract: {len(checks)-len(failed)}/{len(checks)} PASS (source level)')
sys.exit(1 if failed else 0)
