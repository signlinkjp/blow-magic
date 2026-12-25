"""No.047 source contract: AR MAGIC!! — Build 31 (MY MAGIC CREATURE ファイル読み込み不具合修正).

Device feedback on Build 30 (2026-12-25 13:37, ScreenRecording_12-25-2026 13-37-56):
「ファイル読み込んでも機能しませんでした」. Frame analysis of the 43.5 s recording:
  * t≈7.85 s (picker closes, imported GLB adopted): the whole camera preview is replaced by the
    importer's preview backdrop (flat dark navy, the exact color of CustomImportRender's scene
    background) — the SCNView is no longer transparent over the live camera.
  * t≈8–43 s: that backdrop keeps brightening for ~30 s and the imported dragon washes out to flat
    white: the custom SCNCamera has wantsHDR = true but never turns off SceneKit's automatic
    exposure adaptation (default true; the built-in camera sets it false in addCamera).
  * the imported dragon is turned sideways (~90°) and off-size: the shared モデル調整 values
    (magic.modelYaw / magic.modelPitch / magic.modelScale — persisted and shared with AR and the
    built-in creature) were applied to the freshly imported model.

Fixes (custom import path only; built-in stage / AR / UI untouched):
  1. adoptCustom: custom.background.contents = nil (same as the built-in buildScene), so the live
     camera shows through the SCNView like the built-in creature stage does.
  2. applyCustomStage: the custom stage camera sets wantsExposureAdaptation = false (built-in
     addCamera already does).
  3. MagicScreen.onMain: a successfully loaded 3D custom model resets the shared モデル調整
     (modelScale / modelPitch / modelYaw) to their defaults so it arrives square-on at 1×.
  Regressions kept: No.038 shared モデル調整 controls (sliders still drive the imported rig after
  import), No.040–046 (AR fire guard, AR post-placement UI, direction/off-screen fallback, mouth
  tip + natural fire, bold モデル調整 + 自動モード 3/5 s + 魔法の大きさ, 40% translucent panel + 👀
  40 pt buttons, long-press move + 指で直接可能・首のみ推奨 subtitle + LIVE mouth-tip nozzle),
  🌐 言語 (Language).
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

checks = {
    # ---------------------------------------------------------------- 1. transparent over the camera
    'the custom live stage clears its background with nil like the built-in stage (fresh SCNScene, never the preview backdrop)':
        'let stage=SCNScene()' in stage
        and 'stage.background.contents=nil' in stage
        and 'custom.background.contents' not in stage
        and 'scene.background.contents = nil' in stage,
    'the stage SCNView stays transparent (clear background, not opaque)':
        'sceneView.backgroundColor = .clear' in stage
        and 'sceneView.isOpaque = false' in stage
        and 'backgroundColor = .clear' in stage and 'isOpaque = false' in stage,

    # ---------------------------------------------------------------- 2. no runaway exposure adaptation
    'the custom stage camera turns off SceneKit exposure adaptation (like the built-in addCamera)':
        'cam.wantsHDR=true' in stage
        and 'cam.wantsExposureAdaptation=false' in stage
        and stage.count('wantsExposureAdaptation = false') >= 1,
    'the built-in stage camera still disables exposure adaptation (No.024/No.026 regression guard)':
        'camera.wantsExposureAdaptation = false' in stage,

    # ---------------------------------------------------------------- 3. new import starts square-on
    'a freshly loaded 3D custom model resets the shared モデル調整 to its defaults':
        'self.modelScale=MagicModelAdjust.scaleDefault;self.modelPitch=MagicModelAdjust.pitchDefault;self.modelYaw=0' in magic
        and 'self.customImage=nil;self.customScene=scene;self.customXYZ=anchor;self.customYaw=yaw' in magic
        and 'self.customMessage=tr("3Dを読み込みました。口の位置を表面タップで指定できます")' in magic,
    'the reset happens only for the 3D custom branch (still-image anchor message unchanged)':
        'self.customScene=nil;self.customImage=image;self.customAnchor=CGPoint(x:anchor[0],y:anchor[1]);self.customMessage=tr("画像を読み込みました。口の位置をタップしてください")' in magic,
    'the shared モデル調整 sliders still drive the imported rig after import (No.038/No.044 intact)':
        'let totalYaw=MagicModelAdjust.liveYaw(custom: customYawValue, shared: modelYawValue)+autoBodyYaw' in stage
        and 'MagicModelAdjust.livePitchXDegrees(modelPitchValue+autoBodyPitch)' in stage
        and 'customBaseScale=placed.scale*modelScaleValue' in stage and 'rig.scale=SCNVector3(Float(customBaseScale)' in stage
        and '@AppStorage("magic.modelYaw") private var modelYaw = 0.0' in magic
        and '@AppStorage("magic.modelYaw") private var yaw = 0.0' in (ios / 'ARPlacement.swift').read_text(),

    # ---------------------------------------------------------------- 4. importer keeps working
    'the file picker still accepts GLB + PNG + JPEG and reads the security-scoped URL':
        'allowedContentTypes:[.png,.jpeg,UTType(filenameExtension:"glb") ?? .data]' in magic
        and 'url.startAccessingSecurityScopedResource()' in importf
        and 'defer { if access { url.stopAccessingSecurityScopedResource() } }' in importf,
    'the import result path is unchanged: decode → scene → onMain → customScene/customRevision':
        'let mesh=try CustomStaticMesh.decode(bytes)' in magic
        and 'guard let scene=CustomImportRender.scene(mesh) else{onMain(.failure(.malformed),token:token);return}' in magic
        and 'self.customIssue=nil;self.customBytes=bytes;self.customScale=scale;self.customRevision=UUID()' in magic,
    'preflight reason table and decoder limits untouched':
        'static func diagnose(_ data: Data) -> CustomCreatureIssue?' in preflight
        and 'static let maxBytes = 30 * 1024 * 1024' in preflight,
    'the imported GLB still gets its contact shadow and solver placement':
        'shadow.name="custom-shadow"' in stage
        and 'CustomStagePlacement.solve(lo:' in stage
        and 'camera.position=SCNVector3(0,0,Float(placed.cameraDistance))' in stage,

    # ---------------------------------------------------------------- 5. no regression on No.040–046 UI/features
    'No.046 長押しドラッグで位置を移動 (long-press move) untouched':
        'static let longPressSeconds: Double = 0.40' in core
        and 'private func armLongPress()' in magic
        and 'liveOffset = CGPoint(x: moved.x, y: moved.y)' in magic
        and 'Text(tr("長押しドラッグで位置を移動"))' in magic
        and 'Button(tr("位置を戻す"))' in magic,
    'No.046 モデル調整 subtitle 指で直接可能・首のみ推奨 untouched':
        'Text(tr("指で直接可能・首のみ推奨"))' in magic
        and '指で直接可能・首のみ推奨' in app,
    'No.046 LIVE 炎の口先ノズル untouched':
        'enum FireNozzle' in core
        and 'let pushed = FireNozzle.push(originX: Double(ray.point.x), originY: Double(ray.point.y),' in magic,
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
        and 'struct ARPlacementScreen' in (ios / 'ARPlacement.swift').read_text()
        and 'Image(systemName:"arrow.uturn.backward")' in (ios / 'ARPlacement.swift').read_text(),
    'No.040 AR fire coverage guard untouched':
        'static func fireLayerGain(effect: Int, name: String, scale rawScale: Double, flame rawFlame: Double) -> Double' in core,
    'T-set 🌐 言語 (Language) label untouched':
        'private var languageSettingLabel: String' in app and '🌐 \\(base) (Language)' in app,

    # ---------------------------------------------------------------- 6. build + wiring
    'Build 32 version bump (1.0.3 / CURRENT_PROJECT_VERSION 32 in project.yml and pbxproj)':
        "MARKETING_VERSION: '1.0.3'" in project and "CURRENT_PROJECT_VERSION: '32'" in project
        and pbx.count('CURRENT_PROJECT_VERSION = 32') == 2
        and pbx.count('MARKETING_VERSION = 1.0.3') == 2,
    'No.047 contract is wired into run-no007.sh':
        'python3 tests/no047_build31_contract.py' in run_no007,
}

failed = [name for name, ok in checks.items() if not ok]
for name, ok in checks.items():
    print(('PASS ' if ok else 'FAIL ') + name)
print(f'No.047 Build 31 (MY MAGIC CREATURE ファイル読み込み修正) contract: '
      f'{len(checks) - len(failed)}/{len(checks)} PASS (source level)')
sys.exit(1 if failed else 0)
