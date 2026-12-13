"""No.026-D source contract: the six-material finish, PBR/contact shadow and the released AR model.

Source-level invariants only. They pin decisions so a later edit cannot quietly undo them:

1. the same six-effect numbers are written on both shipping canvases (glow, wind length, bubble
   film, ice facets, water stretch, petal fold);
2. the ignition orb follows the material instead of flashing white for all six;
3. the contact shadow is a two-layer pool on both platforms, and a brought-in 3D creature gets one;
4. the PBR lighting values that were moved in No.026-D stay as written;
5. the high-detail iOS AR model is compiled in release builds, keeps its procedural fallback, and
   only its developer metrics stay behind the debug/internal gate;
6. the committed shader copies are still generated from `tools/lab/magic_shader.py`;
7. the Android render script sweeps all six magics without any change to `.github/workflows/`.

`tests/no026d_audio.py` covers the layered volume mix separately.

    python3 tests/no026d_contract.py
"""
from pathlib import Path
import subprocess
import sys

root = Path(__file__).resolve().parents[1]
ios = root / 'ios/BlowMagic'
android = root / 'android/app/src/main/java/jp/signlink/blowmagic'

magic = (ios / 'MagicScreen.swift').read_text()
stage = (ios / 'CreatureStage.swift').read_text()
ar = (ios / 'ARPlacement.swift').read_text()
main_kt = (android / 'MainActivity.kt').read_text()
stage_kt = (android / 'CreatureStageView.kt').read_text()
shader_src = (root / 'tools/lab/magic_shader.py').read_text()
render_sh = (root / 'tools/lab/android-render.sh').read_text()
workflow = (root / '.github/workflows/no022-lab.yml').read_text()

checks = {
    # 1. one set of numbers for the six materials
    'six glow strengths match across the canvases':
        'case .wind:glowStrength=0.14;case .bubble:glowStrength=0.09;case .fire:glowStrength=0.54;'
        'case .ice:glowStrength=0.34;case .water:glowStrength=0.09;case .petals:glowStrength=0.08' in magic
        and '0->.14f;1->.09f;2->.54f;3->.34f;4->.09f;else->.08f' in main_kt,
    'fire glow radius is larger and still takes the flame multiplier':
        '(2.15+f*2.3)*flame' in magic and '(2.15f+f*2.3f)*flame' in main_kt,
    'wind length follows the cast speed on both platforms':
        'let speed=CGFloat(min(1.5,max(0.45,abs(p.vx)/240)))' in magic
        and 'let len=r*(2.05+0.85*speed)' in magic
        and 'val speed=min(1.5f,max(.45f,abs(p.vx)/240f));val len=r*(2.05f+.85f*speed)' in main_kt,
    'wind strands fade at both ends and keep a thin trailing gust':
        'StrokeStyle(lineWidth:r*0.38,lineCap:.round)' in magic and 'r*.38f' in main_kt
        and 'tail.move(to:CGPoint(x:x-len*1.55*dir' in magic and 'gust.moveTo(gsx,gsy)' in main_kt,
    'bubble keeps a thin film with an inner lens arc and a caustic':
        'radius:r*0.62,startAngle:.degrees(25),endAngle:.degrees(150)' in magic
        and 'x:bx+r*0.10,y:by+r*0.44' in magic
        and 'bx-r*.62f,by-r*.62f,bx+r*.62f,by+r*.62f,25f,125f' in main_kt
        and 'bx+r*.10f,by+r*.44f' in main_kt,
    'ice has a faceted body and a polished gloss edge':
        'y+CGFloat(sin(angle))*r*0.46' in magic
        and 'let gloss=Double(max(0,sin(p.age*3.1+p.seed)))' in magic
        and 'val gloss=max(0f,sin(p.age*3.1f+p.seed))' in main_kt
        and 'x+cos(ang).toFloat()*r*.46f' in main_kt,
    'water stretches with its fall speed on both platforms':
        'abs(p.vy)/1100' in magic and '0.95-0.16*stretch' in magic and '1+0.40*stretch' in magic
        and 'abs(p.vy)/1100f' in main_kt and '.95f-.16f*stretch' in main_kt and '1f+.40f*stretch' in main_kt,
    'petals fold one half and darken the rim on both platforms':
        'addQuadCurve(to:CGPoint(x:0,y:-r*0.64),control:CGPoint(x:w*0.95,y:0))' in magic
        and 'Color(red:0.60,green:0.04,blue:0.22).opacity(a*0.32)' in magic
        and 'quadTo(w*.95f,0f,0f,-r*.64f)' in main_kt
        and 'Color.argb((a*.32f).toInt(),153,10,56)' in main_kt,

    # 2. the ignition orb follows the material
    'ignition orb strength is per material on both platforms':
        'effect == .fire ? 0.55 : (effect == .ice ? 0.40' in magic
        and 'when(effect){2->.55f;3->.40f;1,4->.24f;else->.30f}' in main_kt,

    # 3. contact shadow
    'iOS contact shadow is a two-lobe texture on a wider plane':
        'let veil = [UIColor(white: 0, alpha: 0.26)' in stage
        and 'let core = [UIColor(white: 0, alpha: 0.40)' in stage
        and 'SCNPlane(width: 1.85, height: 1.35)' in stage,
    'both platforms draw a wide pool and a denser core under the software creature':
        '.black.opacity(0.20)' in magic and '.black.opacity(0.30)' in magic
        and '0x33000000' in main_kt and '0x4D000000' in main_kt
        and '0x55000000' not in main_kt,
    'a brought-in 3D creature gets the stage shadow too':
        'particles.stageShadow={ stage?.takeIf { it.visibility==View.VISIBLE && it.ready }?.feetPoint() }' in main_kt,

    # 4. PBR lighting
    'iOS key, rim, bounce, ambient and environment values are the No.026-D set':
        all(token in stage for token in ('keyLight.intensity = 1950', 'rimLight.intensity = 820',
                                         'bounceLight.intensity = 320', 'ambientLight.intensity = 175',
                                         'lightingEnvironment.intensity = 1.45',
                                         'screenSpaceAmbientOcclusionIntensity = 0.72')),
    'Android key, rim, bounce and indirect light are the No.026-D set':
        all(token in stage_kt for token in ('intensity(108_000f)', 'intensity(40_000f)',
                                            'intensity(14_000f)', 'intensity(24_000f)',
                                            '.color(0.92f, 0.74f, 0.58f)')),

    # 5. the AR model ships, with its fallback
    'the high-detail AR model is outside every debug gate':
        'AR_WORLD_CREATURE ok' in ar
        and ar.index("CreatureStageController(model:model,pose:pose,spec:spec,sceneView:view,worldMode:true)")
            < ar.index('private final class ARDevMetrics'),
    'the procedural AR mesh remains the fallback':
        'if worldCreature==nil {meshNode?.geometry=' in ar
        and 'AR_WORLD_CREATURE fallback' in ar,
    'only the AR developer metrics stay debug/internal':
        '#if DEBUG || BLOWMAGIC_INTERNAL_METRICS\n// Developer console' in ar,
    'AR environment intensity follows the stage':
        'CGFloat(1.25*filteredARLight)' in ar,

    # 6. one shader source of truth
    'the shader body carries the No.026-D material work':
        shader_src.count('No.026-D') >= 6,
    'the three committed shader copies still match the generator':
        subprocess.run([sys.executable, str(root / 'tools/lab/magic_shader.py'), '--check'],
                       capture_output=True).returncode == 0,

    # 7. six real Android captures without touching the workflow
    'the Android render script sweeps all six effects':
        'for effect in 0 1 2 3 4 5; do' in render_sh
        and '--ei magic_lab_effect "$effect"' in render_sh
        and 'capture "05-effect-$effect.png"' in render_sh,
    'the render workflow itself was not edited for No.026-D':
        'No.026' not in workflow and 'magic_lab_effect' not in workflow,
}

for name, ok in checks.items():
    print(('PASS ' if ok else 'FAIL ') + name)
failed = [name for name, ok in checks.items() if not ok]
print('No.026-D contract: %d/%d PASS (source level)' % (len(checks) - len(failed), len(checks)))
if failed:
    print('failed: ' + ', '.join(failed))
    sys.exit(1)
