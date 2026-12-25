"""No.048 source contract: AR MAGIC!! — Build 32 (MY MAGIC CREATURE 真因修正 + 魔法カクカク対策).

Device feedback on Build 31 (2026-12-25 14:42, ScreenRecording_12-25-2026 14-42-33, 25.8 s):
「全く直ってないですし、魔法もカクカクしてます。」

Frame measurement of the Build 31 recording (compared with Build 30's 13:37 recording):
  * The camera preview is still covered by a flat dark navy frame (pixel (12,18,26) ≈ the
    importer preview scene's background UIColor(0.05,0.08,0.12)) for the whole 25 s. Build 31's
    `custom.background.contents = nil` did not clear it. (Build 31 DID stop the exposure ramp:
    Build 30's backdrop brightened (18,24,32)→(58,79,111) over 30 s, Build 31 stays constant.)
  * The imported Ashwing renders pure white (255,255,255): the importer's own preview lights
    (omni 1300 + ambient 450, no attenuation) were never removed and the scene has no
    lighting environment — the built-in stage, lighting the textured T-Rex correctly in the same
    recording, uses environment 1.45 + key 1950 / rim 820 / bounce 320 / ambient 175.
  * The rendered dragon is yawed ≈150° with a ≈+230 px right / ≈+77 px down offset and ≈0.77×
    scale against the decoded Ashwing geometry, although the contact shadow (rig origin) lands
    exactly on the solver's centre and the mouth anchor projects to the intended spot (the cast
    starts around (280,700) ≈ (294,730)): the stage borrows the importer's preview scene and its
    preview state instead of owning a clean stage scene like the built-in creature does.
  * Casting animates at ≈2 fps: 170 of 194 consecutive 30 fps video frames are identical; only
    ~13 distinct updates in 6 s (Build 30 the same). Every 60 fps magic tick called
    mouthPoint() twice + setPower() once, each walking the node tree and calling bounds(of:)
    (8 convertPosition per part) — and SwiftUI re-ran configure→applyCustomStage (bounds + 8
    SceneKit property writes) on every face pass.

Fixes (custom import path + the magic tick only; built-in stage / AR / UI untouched):
  1. adoptCustom: builds a BRAND-NEW live-stage SCNScene with the built-in recipe (fresh
     SCNScene, background nil, lightingEnvironment + key/rim/bounce/ambient identical to
     addLighting(), short-range mouth omni, contact shadow, camera with the addCamera()
     parameters incl. bloom 0.38 / SSAO 0.72 / exposure adaptation off / near 0.05 far 40).
     The importer's preview scene (navy backdrop, preview lights, preview camera, tilted
     parent) is never handed to the SCNView.
  2. Placement is solved once per input change (view size / モデル調整 / imported 向き) via a
     signature key; geometry bounds and the world-space mouth anchor are cached and refreshed
     only when the placement or pose changes. customMouth() is one projectPoint; setCustomPower()
     uses the cached anchor and the built-in bounded mouthGlow table (no 650·p² light).
  3. MagicParticles: one mouthPoint() per tick (step) reused by draw() via customMouthPoint.
  Regressions kept: No.029 solver placement + contact shadow + offscreen snapshot,
  No.038/044 モデル調整 sliders & 自動モード, No.040–047 (AR fire guard, post-placement UI,
  mouth direction fallback, mouth-tip nozzle + natural fire, 40% translucent panel + 👀 40 pt
  buttons, long-press move, 指で直接可能・首のみ推奨 subtitle, 🌐 言語 (Language)).
"""
import sys
from pathlib import Path

root = Path(__file__).resolve().parents[1]
ios = root / 'ios/BlowMagic'

core = (ios / 'MagicVfxCore.swift').read_text()
magic = (ios / 'MagicScreen.swift').read_text()
stage = (ios / 'CreatureStage.swift').read_text()
app = (ios / 'BlowMagicApp.swift').read_text()
importf = (ios / 'CustomCreatureImport.swift').read_text()
preflight = (ios / 'CustomCreaturePreflight.swift').read_text()
run_no007 = (root / 'tests/run-no007.sh').read_text()
project = (root / 'ios/project.yml').read_text()
pbx = (root / 'ios/BlowMagic.xcodeproj/project.pbxproj').read_text()

adopt = stage.split('private func adoptCustom(_ custom:SCNScene)', 1)[1].split('private func releaseCustom()', 1)[0]
apply_stage = stage.split('private func applyCustomStage()', 1)[1].split('private func applyAnchorWorld()', 1)[0]
anchor_world = stage.split('private func applyAnchorWorld()', 1)[1].split('// No.026-B: static imported meshes', 1)[0]
custom_mouth = stage.split('func customMouth()', 1)[1].split('func customAnchor(at point:CGPoint)', 1)[0]
custom_power = stage.split('func setCustomPower(_ value:Float)', 1)[1].split('func customMouth()', 1)[0]
custom_adjust = stage.split('private func applyCustomAdjust()', 1)[1].split('/// No.044: 自動モード pose', 1)[0]

checks = {
    # ------------------------------------------------ 1. the live stage is a clean, built-in-style scene
    'adoptCustom builds a fresh live-stage SCNScene (never the importer preview scene)':
        'let stage=SCNScene()' in adopt
        and 'sceneView.scene=stage' in adopt
        and 'sceneView.scene=custom' not in stage
        and 'custom.background' not in stage,
    'the fresh stage has a nil background from birth (camera shows through, like the built-in stage)':
        'stage.background.contents=nil' in adopt
        and 'scene.background.contents = nil' in stage
        and 'sceneView.backgroundColor = .clear' in adopt
        and 'sceneView.isOpaque = false' in adopt,
    'the fresh stage gets the built-in lighting environment and the same four lights as addLighting()':
        'stage.lightingEnvironment.contents=CreatureStageLighting.environmentImage()' in adopt
        and 'stage.lightingEnvironment.intensity=1.45' in adopt
        and 'keyLight.intensity=1950' in adopt and 'rimLight.intensity=820' in adopt
        and 'bounceLight.intensity=320' in adopt and 'ambientLight.intensity=175' in adopt
        and 'keyLight.intensity = 1950' in stage and 'rimLight.intensity = 820' in stage
        and 'bounceLight.intensity = 320' in stage and 'ambientLight.intensity = 175' in stage,
    'the importer preview lights (1300 / 450) are never carried into the live stage':
        '1300' not in stage and 'ambientLight.intensity=450' not in stage and 'intensity=450' not in stage,
    'the mouth omni uses the built-in short-range attenuation and the bounded mouthGlow table (no 650*p*p)':
        'lamp.attenuationStartDistance=0.02;lamp.attenuationEndDistance=0.60' in adopt
        and 'MagicVfxCore.mouthGlow(effect:customEffectIndex,power:power,time:now-customStageStart)' in custom_power
        and '650*power*power' not in stage,
    'the contact shadow is kept (same texture / blend / depth settings)':
        'material.diffuse.contents=CreatureStageLighting.shadowImage()' in adopt
        and 'shadow.name="custom-shadow"' in adopt
        and 'shadow.renderingOrder = -1' in adopt
        and 'material.writesToDepthBuffer=false' in adopt,
    'the custom camera copies the built-in addCamera() parameters (bloom / SSAO / exposure adapt off / near-far)':
        'cam.fieldOfView=42' in adopt and 'cam.projectionDirection = .vertical' in adopt
        and 'cam.wantsHDR=true' in adopt and 'cam.wantsExposureAdaptation=false' in adopt
        and 'cam.bloomIntensity=0.38;cam.bloomThreshold=0.82;cam.bloomBlurRadius=10' in adopt
        and 'cam.screenSpaceAmbientOcclusionIntensity=0.72' in adopt
        and 'cam.zNear=0.05;cam.zFar=40' in adopt
        and 'camera.wantsExposureAdaptation = false' in stage,

    # ------------------------------------------------ 2. placement & caching (frame cost)
    'placement is solved only when an input changed (signature key instead of every face pass)':
        'if key == customStageKey, customHasBounds { return }' in apply_stage
        and 'let key=' in apply_stage and 'customStageKey=key' in apply_stage
        and 'CustomStagePlacement.solve(lo:' in apply_stage,
    'geometry bounds are cached once per placement (bounds(of:) appears only in applyCustomStage)':
        stage.count('CustomStaticScene.bounds(of:') == 1
        and 'customBoundsLo=lo;customBoundsHi=hi;customHasBounds=true' in apply_stage,
    'the solver values and the shared モデル調整 still drive the rig':
        'customBaseScale=placed.scale*modelScaleValue' in apply_stage
        and 'rig.scale=SCNVector3(Float(customBaseScale)' in apply_stage
        and 'rig.position=SCNVector3(0,Float(customRigY),0)' in apply_stage
        and 'mesh.position=SCNVector3(-(lo.x+hi.x)/2,-(lo.y+hi.y)/2,-(lo.z+hi.z)/2)' in apply_stage
        and 'camera.position=SCNVector3(0,0,Float(placed.cameraDistance))' in apply_stage
        and 'let totalYaw=MagicModelAdjust.liveYaw(custom: customYawValue, shared: modelYawValue)+autoBodyYaw' in custom_adjust
        and 'MagicModelAdjust.livePitchXDegrees(modelPitchValue+autoBodyPitch)' in custom_adjust,
    'the mouth anchor is a cached world point refreshed on placement / pose change':
        'mesh.convertPosition(local,to:nil)' in anchor_world
        and 'customAnchorWorld=SCNVector3(p.x,p.y,p.z)' in anchor_world
        and 'applyAnchorWorld()' in custom_adjust
        and 'anchorKey != customAnchorKey' in stage,
    'customMouth() is a single projectPoint of the cached anchor (no bounds / convertPosition per tick)':
        'sceneView.projectPoint(customAnchorWorld)' in custom_mouth
        and 'bounds(of:' not in custom_mouth and 'convertPosition' not in custom_mouth
        and 'childNode(withName' not in custom_mouth,
    'setCustomPower() uses the cached anchor (no node-tree walk per tick)':
        'customAnchorWorld' in custom_power
        and 'bounds(of:' not in custom_power and 'convertPosition' not in custom_power
        and 'childNode(withName' not in custom_power,
    'the offscreen video/photo snapshot renders the clean live-stage scene':
        'let scene=customStage' in stage
        and 'renderer.scene=scene; renderer.pointOfView=camera; customRenderer=renderer' in stage,

    # ------------------------------------------------ 3. one mouth projection per magic tick
    # No.052: the projected anchor is no longer drawn as a marker ring (the per-tick `@State
    # customMouthPoint` is gone with the ring); the single projection in step() stays for the cast
    # start and for `sourceReady`.
    'MagicParticles projects the custom mouth once per tick (No.052: marker-ring state removed)':
        'let customSource: CGPoint? = custom3D ? stage.mouthPoint() : nil' in magic
        and 'let sourceReady = !custom3D || customSource != nil' in magic
        and 'if custom3D {guard let mouth=customSource else{emissionCarry=0;return};start=mouth}' in magic
        and 'customMouthPoint' not in magic
        and magic.count('stage.mouthPoint()') == 1,   # one call per tick in MagicParticles.step

    # ------------------------------------------------ 4. importer still works
    'the importer, file picker and 3D import reset are unchanged':
        'url.startAccessingSecurityScopedResource()' in importf
        and 'let mesh=try CustomStaticMesh.decode(bytes)' in magic
        and 'guard let scene=CustomImportRender.scene(mesh) else{onMain(.failure(.malformed),token:token);return}' in magic
        and 'self.modelScale=MagicModelAdjust.scaleDefault;self.modelPitch=MagicModelAdjust.pitchDefault;self.modelYaw=0' in magic
        and 'static func diagnose(_ data: Data) -> CustomCreatureIssue?' in preflight,
    'the preview-scene builder (CustomImportRender) is left intact and now only carries the mesh':
        'scene.background.contents=UIColor(red:0.05,green:0.08,blue:0.12,alpha:1)' in (ios / 'CustomStaticScene.swift').read_text()
        and 'sceneView.scene=custom' not in stage,

    # ------------------------------------------------ 5. no regression on No.040–047 UI/features
    'No.046 長押しドラッグで位置を移動 + 位置を戻す + subtitle untouched':
        'static let longPressSeconds: Double = 0.40' in core
        and 'private func armLongPress()' in magic
        and 'Text(tr("長押しドラッグで位置を移動"))' in magic
        and 'Text(tr("指で直接可能・首のみ推奨"))' in magic
        and 'enum FireNozzle' in core,
    'No.045 40% translucent panel + 👀 40 pt buttons untouched':
        'static let maxHeightFactor: Double = 0.40' in core
        and 'static let glassOpacity: Double = 0.70' in core
        and 'static let buttonSize: Double = 40' in core
        and 'struct ViewingModeControls: View' in magic,
    'No.044 自動モード 3/5 s + 全6魔法 大きさ untouched':
        'static let burstSeconds: Double = 1.75' in core
        and 'static let burstSecondsLong: Double = 2.45' in core
        and 'static func nonFireScale(level: Int, effect: Int) -> Double' in core
        and 'AutoModeControls(autoMode:$autoMode,timing:$autoTiming,compact:false)' in magic,
    'No.041 AR post-placement UI untouched':
        'ARPlacementScreen(capture:capture)' in magic
        and 'struct ARPlacementScreen' in (ios / 'ARPlacement.swift').read_text(),
    'No.040 AR fire coverage guard untouched':
        'static func fireLayerGain(effect: Int, name: String, scale rawScale: Double, flame rawFlame: Double) -> Double' in core,
    'T-set 🌐 言語 (Language) label untouched':
        'private var languageSettingLabel: String' in app and '🌐 \\(base) (Language)' in app,

    # ------------------------------------------------ 6. build + wiring
    'Build 37 version bump (1.0.3 / CURRENT_PROJECT_VERSION 37 in project.yml and pbxproj)':
        "MARKETING_VERSION: '1.0.3'" in project and "CURRENT_PROJECT_VERSION: '37'" in project
        and pbx.count('CURRENT_PROJECT_VERSION = 37') == 2
        and pbx.count('MARKETING_VERSION = 1.0.3') == 2,
    'No.048 contract is wired into run-no007.sh':
        'python3 tests/no048_build32_contract.py' in run_no007,
}

failed = [name for name, ok in checks.items() if not ok]
for name, ok in checks.items():
    print(('PASS ' if ok else 'FAIL ') + name)
print(f'No.048 Build 32 (MY MAGIC CREATURE 真因修正 + カクカク対策) contract: '
      f'{len(checks) - len(failed)}/{len(checks)} PASS (source level)')
sys.exit(1 if failed else 0)
