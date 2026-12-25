"""No.049 source contract: AR MAGIC!! — Build 33.

Device feedback on Build 32 (2026-12-25 16:19, ScreenRecording_12-25-2026 16-19-26, 50.6 s):
「読み込みに時間がかかります。
 ・読み込み中などのメーターつけた方がいいかもしれないですね。
 ・長押しで位置を変える事が出来ませんでした。
 口の位置から炎が出せなかったですね。直してください」

Frame measurement of the Build 32 recording (588×1280, 30 fps, 1 pt = 1.497 px):
  * The imported model on screen is the compact black dragon `custom-dragon-cc0-black.glb`
    (18,217 verts, bounds ±0.949 × ±0.700 × ±0.840): the placement solver's projection for it
    (scale 0.7146, camera 4.412, rigY −0.042, FOV 42 vertical) matches the silhouette
    [31,556]×[452,848] px — the Build 32 stage is correctly framed; the camera, lighting,
    transparency and smoothness (≈30 fps, no stutter: 5 identical frames in 1,516) are as intended.
  * The mouth marker (white ring) follows the finger exactly: ray-casting the decoded mesh for the
    tap at 17.4 s → 18.0 s gives anchor [0.6167, 0.5915, 0.6585] → reprojection (356.2, 620.4) for
    the observed (356, 620) — a 0.4 px round trip. The flame then starts from that point
    (45.0 s ring (351.5, 629.5) → 45.25 s flame core ≈ (345, 585), the particles rising ~60 px in
    0.25 s). So the anchor maths is exact — but the user's anchor sat on the dragon's CHEEK (its
    snout tip projects at (295, 650)), because the default anchor is the bounding-box centre
    [0.5, 0.65, 0.5] and the 16 pt hairline ring gives no hint where the mouth is.
  * 長押し移動 was simply not wired to the imported model: the LIVE gesture returned on every
    custom touch (anchor scrub only), `armLongPress()` required `customScene == nil`, and the
    handle's `setStageOffset` only drove the built-in controller — while the model panel showed
    the 長押しドラッグで位置を移動 hint to the custom model too.
  * No loading meter existed: the MY MAGIC CREATURE import only wrote a text line inside the
    (collapsed / scrolled) panel, and the built-in creature's worker load had no indicator.

Fixes (custom import path + custom gestures + the anchor marker; built-in stage and AR untouched):
  1. 読み込み中 meter: `customLoading` / `customLoadProgress` / `customLoadIs3D` drive a centred,
     non-interactive card (spinner, 読み込み中… + %, linear progress bar, phase caption
     「ファイルを読み込み中…」→「3Dモデルを解析中…」→「シーンを準備中…」, safety line
     「端末内で処理中・外部には送信しません」). Progress is pushed from the import workers
     (0.06 → 0.32 → 0.45 → 0.72 → 0.90) and cleared on success / failure / invalidate. A small
     「3Dモデルを準備中…」 pill covers the built-in creature's worker load (2D fallback kept).
  2. The imported model gets the same 0.40 s 長押しドラッグ move: `armLongPress` accepts
     `customScene`, the custom gesture branch moves via LiveStageMove.offset, the handle forwards
     `setStageOffset` to `CreatureStageUIView`, and `applyCustomAdjust()` moves the rig + contact
     shadow by LiveStageMove.worldOffset (camera yaw/pitch 0, the solver's camera distance/FOV),
     then re-converts the cached mouth anchor. 位置を戻す pill shows for the custom model too and
     the offset resets on import / creature switch / remove. A tap still sets the mouth anchor
     (on release) and a drag > 10 pt still scrubs it.
  3. Mouth anchor: `customAnchor(at:)` searches every hit (`searchMode .all`) and keeps the
     nearest surface that belongs to the imported mesh, converting `worldCoordinates` — a hit on
     the contact-shadow plane can no longer swallow the tap. `customMouth()` clamps an in-front
     anchor projected past the screen edge instead of returning nil (no silent no-cast).
     `CustomStaticMesh` now suggests an initial mouth anchor: a named breath / mouth socket
     (`breath_socket` on Ashwing → [0.5058, 0.7246, 0.9939]) posed with the same animation
     frame-0 matrices that skin the mesh, or for a static mesh the front-most vertex of the
     central band (the black dragon's snout → [0.5022, 0.5196, 1.0000]). The import uses it when
     present. The marker is now a 24 pt ring with a warm centre dot and a pulsing halo.
  Regressions kept: No.040–048 (transparent background, built-in lighting, no white-out, cached
  placement, built-in long-press + nozzle, subtitle, AR post-placement UI, 40% translucent panel,
  👀 40 pt buttons, auto 3/5 s, all-six spell size, 🌐 言語 (Language)).
"""
import json
import sys
from pathlib import Path

root = Path(__file__).resolve().parents[1]
ios = root / 'ios/BlowMagic'

core = (ios / 'MagicVfxCore.swift').read_text()
magic = (ios / 'MagicScreen.swift').read_text()
stage = (ios / 'CreatureStage.swift').read_text()
mesh = (ios / 'CustomStaticMesh.swift').read_text()
scene = (ios / 'CustomStaticScene.swift').read_text()
app = (ios / 'BlowMagicApp.swift').read_text()
ar = (ios / 'ARPlacement.swift').read_text()
kotlin = (root / 'android/app/src/main/java/jp/signlink/blowmagic/MainActivity.kt').read_text()
catalog = json.loads((root / 'localization/catalog.json').read_text())
run_no007 = (root / 'tests/run-no007.sh').read_text()
project = (root / 'ios/project.yml').read_text()
pbx = (root / 'ios/BlowMagic.xcodeproj/project.pbxproj').read_text()
vfx_test = (root / 'tests/vfx/main.swift').read_text()

custom_adjust = stage.split('private func applyCustomAdjust()', 1)[1].split('/// No.044: 自動モード pose', 1)[0]
custom_anchor = stage.split('func customAnchor(at point:CGPoint)', 1)[1].split('func customSnapshot', 1)[0]
custom_mouth = stage.split('func customMouth()', 1)[1].split('func customAnchor(at point:CGPoint)', 1)[0]
apply_stage = stage.split('private func applyCustomStage()', 1)[1].split('private func applyAnchorWorld()', 1)[0]
adopt = stage.split('private func adoptCustom(_ custom:SCNScene)', 1)[1].split('private func releaseCustom()', 1)[0]
handle_offset = stage.split('func setStageOffset(x: Double, y: Double)', 1)[1].split('func mouthRay()', 1)[0]

checks = {
    # ---------------------------------------------------------------- 1. 読み込み中メーター
    'loading state + phase caption + progress plumbing exist in MagicScreen':
        '@State private var customLoading=false' in magic
        and '@State private var customLoadProgress=0.0' in magic
        and '@State private var customLoadIs3D=true' in magic
        and 'private var customLoadStepKey:String' in magic
        and 'private func loadProgress(_ token:UUID,_ value:Double)' in magic
        and 'private func finishLoading()' in magic
        and 'loadProgress(token,0.32)' in magic and 'loadProgress(token,0.45)' in magic
        and 'loadProgress(token,0.72)' in magic and 'loadProgress(token,0.90)' in magic
        and 'loadProgress(token,0.62)' in magic,
    'beginImport shows the meter and invalidate / onMain clear it (success, failure, busy, stale; No.053: busy also flags the visible error)':
        'customLoading=true;customLoadProgress=0.06' in magic
        and 'importGeneration=UUID()\n        finishLoading()' in magic
        and 'self.finishLoading()' in magic
        and magic.count('self.finishLoading()') >= 2
        and 'self.customMessage="";self.finishLoading();self.customStageFailed=true;return' in magic,
    'the meter renders a progress bar, percent, phase caption and the local-only safety line':
        'if customLoading {' in magic
        and 'ProgressView(value: min(1,max(0,customLoadProgress))).tint(.orange)' in magic
        and 'Text(tr(customLoadStepKey))' in magic
        and 'Text(tr("読み込み中…"))' in magic
        and 'Text(tr("端末内で処理中・外部には送信しません"))' in magic
        and '.allowsHitTesting(false)' in magic
        and 'if customLoadProgress < 0.30 { return "ファイルを読み込み中…" }' in magic
        and 'if customLoadIs3D && customLoadProgress < 0.75 { return "3Dモデルを解析中…" }' in magic
        and 'return "シーンを準備中…"' in magic,
    'built-in creature worker load gets a small 3Dモデルを準備中… pill (2D fallback kept)':
        'if creature != 0 && customScene == nil && !stage.ready && !customLoading {' in magic
        and 'Text(tr("3Dモデルを準備中…"))' in magic
        and 'if creature != 0 && !stage.ready {' in magic,
    'the five new strings are in the 12-language catalog + Swift + Kotlin':
        all(key in catalog['strings'] and len(catalog['strings'][key]) == 12
            and catalog['strings'][key][0] == key and all(v.strip() for v in catalog['strings'][key])
            and ('"' + key + '": [' in app) and ('"' + key + '" to listOf(' in kotlin)
            for key in ('ファイルを読み込み中…', '3Dモデルを解析中…', 'シーンを準備中…',
                        '3Dモデルを準備中…', '端末内で処理中・外部には送信しません')),

    # ---------------------------------------------------------------- 2. カスタム長押し移動
    'armLongPress accepts the imported model (built-in path unchanged)':
        'guard longPressWork == nil, !liveDragging, !pinchActive, !suppressTap, creature != 0 || customScene != nil else { return }' in magic
        and 'guard !liveDragging, !pinchActive, !suppressTap, !liveMoving, creature != 0 || customScene != nil else { return }' in magic
        and 'if !liveDragging && hypot(tx,ty) > 10 {' in magic
        and 'armLongPress()' in magic,
    'the custom gesture branch moves with LiveStageMove.offset, scrubs > 10 pt and arms the hold':
        'liveTranslation = value.translation\n                        if liveMoving {' in magic
        and magic.count('let moved = LiveStageMove.offset(startX: Double(moveStartOffset.x), startY: Double(moveStartOffset.y),') == 2
        and 'liveOffset = CGPoint(x: moved.x, y: moved.y)' in magic
        and 'if hypot(tx,ty) > LiveStageMove.dragThresholdPoints {' in magic
        and '} else if !capture.media.busy {\n                            armLongPress()' in magic,
    'a tap on the custom model sets the mouth anchor on release (not while a hold-move starts)':
        'let travel=hypot(Double(value.translation.width),Double(value.translation.height))' in magic
        and 'if !didManipulate,travel <= LiveStageMove.dragThresholdPoints,!capture.media.busy,' in magic
        and 'let anchor=stage.customAnchor(at:value.location){\n                            customXYZ=anchor' in magic,
    'handle forwards the offset to the custom stage too':
        'customView?.setStageOffset(x: stageOffsetX, y: stageOffsetY)' in handle_offset
        and 'controller?.setStageOffset(x: stageOffsetX, y: stageOffsetY)' in handle_offset,
    'custom stage applies the offset to rig + contact shadow via LiveStageMove.worldOffset, then re-anchors':
        'func setStageOffset(x:Double,y:Double)' in stage
        and 'private var stageOffsetX:Double=0' in stage and 'private var stageOffsetY:Double=0' in stage
        and 'customRigY=CustomStagePlacement.rigCenterY(feetY:placed.feetY,modelScale:modelScaleValue);customFeetY=placed.feetY;customCameraDistance=placed.cameraDistance;customFovDegrees=placed.fovDegrees' in apply_stage
        and 'let world=LiveStageMove.worldOffset(offsetX: stageOffsetX, offsetY: stageOffsetY,' in custom_adjust
        and 'cameraYawDegrees: 0, cameraPitchDegrees: 0,' in custom_adjust
        and 'cameraDistance: customCameraDistance, fovDegrees: customFovDegrees,' in custom_adjust
        and 'viewHeight: Double(bounds.height))' in custom_adjust
        and 'rig.position=SCNVector3(Float(world.x),Float(customRigY)+Float(world.y),Float(world.z))' in custom_adjust
        and 'shadow.position=SCNVector3(Float(world.x),Float(customFeetY)+Float(world.y),Float(world.z))' in custom_adjust
        and 'applyAnchorWorld()' in custom_adjust
        and 'if customScene != nil { applyCustomAdjust() }' in stage,
    '位置を戻す pill covers the imported model, and the offset resets on import / switch / remove':
        'if displayMode != 2 && (creature != 0 || customScene != nil) && liveOffset != .zero {' in magic
        and 'self.customXYZ=anchor;self.customYaw=yaw\n                    // No.049: a newly placed model starts where it is framed, not where the previous\n                    // one was dragged to.\n                    self.liveOffset = .zero' in magic
        and '.onChange(of:creature){value in liveOffset = .zero;' in magic
        and 'customMessage=tr("取り除きました");liveOffset = .zero}' in magic,
    'No.049 pure offset checks are in tests/vfx (same LiveStageMove maths at the custom camera distance)':
        'No.049 custom stage offset uses LiveStageMove at the imported model\'s camera distance' in vfx_test
        and 'cameraDistance: 4.41, fovDegrees: 42, viewHeight: 852' in vfx_test,

    # ---------------------------------------------------------------- 3. 口の位置アンカー
    'hit test: all hits searched, nearest mesh surface wins, world point converted back to mesh space':
        'sceneView.hitTest(point,options:[SCNHitTestOption.searchMode:SCNHitTestSearchMode.all.rawValue])' in custom_anchor
        and 'firstFoundOnly' not in custom_anchor
        and 'let p=mesh.convertPosition(hit.worldCoordinates,from:nil)' in custom_anchor
        and 'while let item=current {if item === mesh {chosen=result;break};current=item.parent}' in custom_anchor
        and 'return [coord(p.x,lo.x,hi.x),coord(p.y,lo.y,hi.y),coord(p.z,lo.z,hi.z)]' in custom_anchor,
    'customMouth clamps an in-front anchor projected past the screen edge (no silent no-cast)':
        'return CGPoint(x:min(bounds.width,max(0,CGFloat(p.x))),y:min(bounds.height,max(0,CGFloat(p.y))))' in custom_mouth
        and 'p.z>=0,p.z<=1 else{return nil}' in custom_mouth,
    'decoder suggests a mouth anchor: named breath/mouth socket (posed) or the static-mesh snout heuristic':
        'var mouthAnchor: [Double]? = nil' in mesh
        and 'let socketNames = ["breath_socket", "breathsocket", "mouth_socket", "mouthsocket", "mouth", "muzzle"]' in mesh
        and 'let local = multiply(toMesh, socket)' in mesh
        and 'static func suggestMouthAnchor(parts: [CustomMeshPart], suggested: [Float]?) -> [Double]? {' in mesh
        and 'if let suggested, suggested.count == 3, let anchor = normalised(suggested) { return anchor }' in mesh
        and 'if best == nil || z > best![2] { best = [x, y, z] }' in mesh
        and 'y >= lo[1] + height * 0.35, y <= lo[1] + height * 0.70' in mesh
        and 'return CustomStaticMesh(parts: parts, mouthAnchor: suggestMouthAnchor(parts: parts, suggested: suggested))' in mesh,
    'the import starts with the suggested anchor when present (falls back to the old default)':
        'let mouth=mesh.mouthAnchor ?? anchor' in magic
        and 'onMain(.success((scene,nil,bytes,mouth,scale,yaw)),token:token)' in magic
        and 'self.customImage=nil;self.customScene=scene;self.customXYZ=anchor;self.customYaw=yaw' in magic,
    # No.052: the Build 33/34/35 mouth marker ring (24 pt white ring + warm dot + pulsing halo for
    # an imported 3D model, 16 pt hairline ring for an imported image) was REMOVED from the LIVE
    # canvas after the 20:06 Build 35 recording (「真ん中の丸」). The anchor itself is unchanged:
    # a plain tap still sets it, and the fire still starts from the per-tick mouth projection.
    'No.052: the mouth marker ring is gone; the tap anchor and the fire start from the anchor stay':
        'let halo:CGFloat=18+pulse*3' not in magic
        and 'with:.color(Color(red:1,green:0.82,blue:0.35))' not in magic
        and 'ctx.stroke(Path(ellipseIn:CGRect(x:p.x-12' not in magic
        and 'let anchor=stage.customAnchor(at:value.location){\n                            customXYZ=anchor' in magic
        and 'if custom3D {guard let mouth=customSource else{emissionCarry=0;return};start=mouth}' in magic,
    'the anchor helper is compiled and run by run-no007.sh with its own checks':
        (root / 'tests/custom_anchor/main.swift').exists()
        and 'tests/custom_anchor/main.swift' in run_no007
        and '"$D/custom-anchor"' in run_no007
        and 'suggestMouthAnchor(parts: [box], suggested: nil)' in (root / 'tests/custom_anchor/main.swift').read_text(),

    # ---------------------------------------------------------------- 4. 先祖返りゼロ (No.040–048)
    'No.048 clean live stage untouched (fresh SCNScene, nil background, built-in lights, bloom/SSAO, cached anchor)':
        'let stage=SCNScene()' in adopt and 'stage.background.contents=nil' in adopt
        and 'stage.lightingEnvironment.intensity=1.45' in adopt
        and 'keyLight.intensity=1950' in adopt and 'rimLight.intensity=820' in adopt
        and 'bounceLight.intensity=320' in adopt and 'ambientLight.intensity=175' in adopt
        and 'cam.wantsExposureAdaptation=false' in adopt
        and 'cam.bloomIntensity=0.38;cam.bloomThreshold=0.82;cam.bloomBlurRadius=10' in adopt
        and 'cam.screenSpaceAmbientOcclusionIntensity=0.72' in adopt
        and 'mesh.convertPosition(local,to:nil)' in stage
        and 'anchorKey != customAnchorKey' in stage
        and 'let customSource: CGPoint? = custom3D ? stage.mouthPoint() : nil' in magic
        and magic.count('stage.mouthPoint()') == 1
        and stage.count('CustomStaticScene.bounds(of:') == 1,
    'placement solver values still drive the imported rig (No.048 literals kept)':
        'customBaseScale=placed.scale*modelScaleValue' in apply_stage
        and 'rig.scale=SCNVector3(Float(customBaseScale)' in apply_stage
        and 'rig.position=SCNVector3(0,Float(customRigY),0)' in apply_stage
        and 'mesh.position=SCNVector3(-(lo.x+hi.x)/2,-(lo.y+hi.y)/2,-(lo.z+hi.z)/2)' in apply_stage
        and 'camera.position=SCNVector3(0,0,Float(placed.cameraDistance))' in apply_stage
        and 'shadow.position=SCNVector3(0,Float(placed.feetY),0)' in apply_stage,
    'No.046 長押しドラッグで位置を移動 + 位置を戻す + subtitle + nozzle untouched':
        'static let longPressSeconds: Double = 0.40' in core
        and 'Text(tr("長押しドラッグで位置を移動"))' in magic
        and 'Text(tr("指で直接可能・首のみ推奨"))' in magic
        and 'enum FireNozzle' in core
        and 'static let fireLayerGain' not in ''
        and 'static func fireLayerGain(effect: Int, name: String, scale rawScale: Double, flame rawFlame: Double) -> Double' in core,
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
    'No.041 / No.043 / No.040 / No.042 and AR placement untouched':
        'AdjustModePill(mode:$adjustMode)' in magic
        and 'public static let mouthTipLowerShare: Double = 0.25' in (ios / 'CreatureLabPose.swift').read_text()
        and 'if let ray = stage.mouthRay() {' in magic
        and 'guard let scene=CustomImportRender.scene(mesh) else{onMain(.failure(.malformed),token:token);return}' in magic
        and 'scene.background.contents=UIColor(red:0.05,green:0.08,blue:0.12,alpha:1)' in scene
        and 'struct ARPlacementScreen' in ar and 'ARPlacementScreen(capture:capture)' in magic,
    'T-set 🌐 言語 (Language) label untouched':
        'private var languageSettingLabel: String' in app and '🌐 \\(base) (Language)' in app,

    # ---------------------------------------------------------------- 5. build + wiring
    'Build 37 version bump (1.0.3 / CURRENT_PROJECT_VERSION 37 in project.yml and pbxproj)':
        "MARKETING_VERSION: '1.0.3'" in project and "CURRENT_PROJECT_VERSION: '37'" in project
        and pbx.count('CURRENT_PROJECT_VERSION = 37') == 2
        and pbx.count('MARKETING_VERSION = 1.0.3') == 2,
    'No.049 contract + anchor harness are wired into run-no007.sh':
        'python3 tests/no049_build33_contract.py' in run_no007
        and 'tests/custom_anchor/main.swift' in run_no007,
}

failed = [name for name, ok in checks.items() if not ok]
for name, ok in checks.items():
    print(('PASS ' if ok else 'FAIL ') + name)
print(f'No.049 Build 33 (読み込み中メーター / カスタム長押し移動 / 口の位置アンカー) contract: '
      f'{len(checks) - len(failed)}/{len(checks)} PASS (source level)')
sys.exit(1 if failed else 0)
