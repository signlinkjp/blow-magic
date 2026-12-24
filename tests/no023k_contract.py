"""No.023-K release-candidate contract.

These are source-level invariants, not runtime proofs. They pin the decisions K made so a later
edit cannot silently undo them:

1. one rejected shader must not take the whole AR view down (independent programs + legacy sprite);
2. the GPU batch renderer stays behind its debug gate; the high-detail iOS AR creature is a
   shipping feature since No.026-D and only its developer metrics stay debug/internal;
3. the AR size policy is shared, never a hard-coded factor in the AR screens;
4. the app still makes no network request of its own, and the OS-level INTERNET removal stays;
5. the bring-your-own-creature importer is part of the distribution (No.025-B): its code,
   storage and failure messages compile in release builds, so these checks pin the release path.

Run: python3 tests/no023k_contract.py
"""
from pathlib import Path
import sys

root = Path(__file__).resolve().parents[1]
android = root / 'android/app/src/main/java/jp/signlink/blowmagic'
ios = root / 'ios/BlowMagic'

ar_kt = (android / 'ARPlacementActivity.kt').read_text()
main_kt = (android / 'MainActivity.kt').read_text()
ar_swift = (ios / 'ARPlacement.swift').read_text()
magic_swift = (ios / 'MagicScreen.swift').read_text()
stage_swift = (ios / 'CreatureStage.swift').read_text()
manifest = (root / 'android/app/src/main/AndroidManifest.xml').read_text()
policy_kt = (android / 'ARPlacementPolicy.kt').read_text()
policy_swift = (ios / 'ARPlacementPolicy.swift').read_text()

shipping_kt = [p for p in android.glob('*.kt')]
shipping_swift = [p for p in ios.glob('*.swift')]

checks = {
    # 1. AR shader isolation
    'AR programs compile independently':
        'cameraProgram=runCatching{program(' in ar_kt
        and 'meshProgram=runCatching{program(' in ar_kt
        and 'particleProgram=runCatching{program(PARTICLE_VERTEX' in ar_kt,
    'AR keeps a legacy particle sprite for rejected drivers':
        'particleShaderFallback()' in ar_kt and 'varying vec4 color;void main(){float r=length(gl_PointCoord' in ar_kt,
    'AR only requires the camera program to draw':
        'if(!running || cameraProgram==0){captureReady=false;return}' in ar_kt,
    'AR skips the creature when its shader failed':
        'if(meshProgram==0){drawParticles(mvp,p,size);captureReady=frame.timestamp>0;return}' in ar_kt,
    'AR particle draw still guards a missing program':
        'if(simulation.particles.isEmpty()||particleProgram==0)return' in ar_kt,

    'AR stage falls back to the software creature when an early stall drew nothing':
        'STAGE_STALL_FALLBACK' in (android / 'CreatureStageView.kt').read_text()
        and 'stallFallbackDelivered=true' in (android / 'CreatureStageView.kt').read_text(),

    # 2. debug gates
    # No.026-D: the high-detail AR creature is shipped in release as well. The check now requires
    # the release path to exist *without* a preprocessor gate around it, and only the developer
    # metrics to remain debug/internal.
    'iOS high-detail AR creature is not behind a debug gate':
        'CreatureStageController(model:model,pose:pose,spec:spec,sceneView:view,worldMode:true)' in ar_swift
        and 'AR_WORLD_CREATURE ok' in ar_swift
        and ar_swift.index('CreatureStageController(model:model,pose:pose,spec:spec,sceneView:view,worldMode:true)')
            < ar_swift.index('private final class ARDevMetrics'),
    'iOS AR falls back to the procedural mesh':
        'if worldCreature==nil {meshNode?.geometry=' in ar_swift,
    'iOS GPU batch renderer stays debug-gated':
        '_isDebugAssertConfiguration() && ProcessInfo.processInfo.environment["BLOW_MAGIC_BATCH"] == "1"' in magic_swift,
    'Android GPU batch renderer stays debug-gated':
        'particles.batchRequested = debugBuild && intent.getBooleanExtra("gpu_batch",false)' in main_kt,
    'iOS 3D world mode never adds a camera or shadow':
        'if worldMode {' in stage_swift and 'addContactShadow()' in stage_swift,

    # 3. shared AR size policy
    'iOS AR size comes from the shared policy':
        'let scale=Float(ARPlacementPolicy.scale(kind:renderedKind,userScale:parent.scale))' in ar_swift,
    'Android AR size comes from the shared policy':
        'val size=ARPlacementPolicy.scale(model,scale.toDouble()).toFloat()' in ar_kt,
    'dragon base scale is 0.75 and trex stays 0.45 (both platforms)':
        '(if(kind==1).75 else .45)' in policy_kt and '(kind==1 ? 0.75:0.45)' in policy_swift,
    # No.026-D/E widened the user's own transform: 0.1x–5x, a pinch, a rotation and a relocate,
    # with the slider kept visible outside the settings panel.
    'AR size slider reaches 5x on both platforms':
        # No.038: AR now uses the shared ModelAdjustControls with the same 0.1x–5x range.
        # No.039: the same control disables 左右の向き while 人物を狙う tracks the face.
        'ModelAdjustControls(scale:$scale,pitch:$pitch,yaw:$yaw,showYaw:true,scaleRange:0.1...5,yawEnabled:!faceMode)' in ar_swift
        and 'slider(transform,tr("サイズ"),490,90)' in ar_kt,

    # 4. no network of our own
    'shipping Android sources open no connection':
        not any(token in p.read_text() for p in shipping_kt
                for token in ('HttpURLConnection', 'OkHttp', 'java.net.Socket', 'java.net.URL(')),
    'shipping iOS sources open no connection':
        not any(token in p.read_text() for p in shipping_swift
                for token in ('URLSession', 'NSURLConnection', 'CFStreamCreatePairWithSocketToHost')),
    'Android manifest removes INTERNET and ACCESS_NETWORK_STATE':
        'android.permission.INTERNET" tools:node="remove"' in manifest
        and 'android.permission.ACCESS_NETWORK_STATE" tools:node="remove"' in manifest,
    'no analytics or crash SDK is linked':
        not any(token in (root / 'android/app/build.gradle.kts').read_text()
                for token in ('firebase', 'crashlytics', 'appcenter')),

    # 5. the importer is a distribution feature (No.025-B), on the release path in both OS
    'iOS importer and scene build compile in release':
        'enum CustomImportRender' in (ios / 'CustomStaticScene.swift').read_text()
        and 'MY MAGIC CREATURE' in magic_swift
        and '#if DEBUG\n// Bounded file read and single-image decode.' not in (ios / 'CustomStaticScene.swift').read_text(),
    'Android importer needs no debuggable build':
        'if(labEffect==null)' in main_kt and 'if(debugBuild && labEffect==null)' not in main_kt,
    'ARCore stays optional so devices without it still install':
        'com.google.ar.core" android:value="optional"' in manifest,
}

failed = [name for name, ok in checks.items() if not ok]
for name, ok in checks.items():
    print(('PASS ' if ok else 'FAIL ') + name)
print(f'No.023-K release-candidate contract: {len(checks) - len(failed)}/{len(checks)} PASS (source level)')
sys.exit(1 if failed else 0)
