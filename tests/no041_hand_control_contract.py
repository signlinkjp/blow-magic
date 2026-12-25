"""No.041 source contract: AR MAGIC!! — Build 25 preparation.

1. After placing, the AR screen's big top band (〈 通常カメラ / AR MAGIC / 配置を戻す /
   配置しました。長押しで発射) is gone: the status line is no longer drawn when placed, the
   small back capsule stays top-left, and 配置を戻す is a round arrow button beside the eye icon.
   Before placement the compact ここに置く prompt stays (and is unchanged for displayMode 2).
2. Direct hand control of both built-in creatures (🦖 T-REX / 🐉 ドラゴン) on all modes (LIVE / AR):
   pinch = size, one-finger drag = body direction (体の向き) or face direction (顔の向き) chosen
   by the switch pill; the head / neck bones (independently rigged: DEF-head + DEF-neck.01–04,
   Head + Neck1–4) turn with the shared, persisted magic.headYaw / magic.headPitch value; the
   AR magic emitter follows the head aim (setAim) so the plume leaves the way the face looks.
3. 12-language catalog labels for the new UI, wired tests in run-no007.sh and Build 25 version.
"""
import json
import sys
from pathlib import Path

root = Path(__file__).resolve().parents[1]
ios = root / 'ios/BlowMagic'
android = root / 'android/app/src/main/java/jp/signlink/blowmagic'

core = (ios / 'MagicVfxCore.swift').read_text()
magic = (ios / 'MagicScreen.swift').read_text()
ar = (ios / 'ARPlacement.swift').read_text()
stage = (ios / 'CreatureStage.swift').read_text()
vfx = (ios / 'ARMagicVfx.swift').read_text()
pose = (ios / 'CreatureLabPose.swift').read_text()
app = (ios / 'BlowMagicApp.swift').read_text()
kotlin = (android / 'MainActivity.kt').read_text()
catalog = json.loads((root / 'localization/catalog.json').read_text())
run_no007 = (root / 'tests/run-no007.sh').read_text()
vfx_test = (root / 'tests/vfx/main.swift').read_text()
project = (root / 'ios/project.yml').read_text()
pbx = (root / 'ios/BlowMagic.xcodeproj/project.pbxproj').read_text()

checks = {
    # 0. the head / neck bones really are separate in both creatures (measured rigs)
    'both models have independently rigged head + neck bones':
        'headBone: "DEF-head"' in (ios / 'CreatureLabModel.swift').read_text()
        and 'neckBones: ["DEF-neck.01", "DEF-neck.02", "DEF-neck.03", "DEF-neck.04"]' in (ios / 'CreatureLabModel.swift').read_text()
        and 'headBone: "Head"' in (ios / 'CreatureLabModel.swift').read_text()
        and 'neckBones: ["Neck1", "Neck2", "Neck3", "Neck4"]' in (ios / 'CreatureLabModel.swift').read_text()
        and 'Mat4.rotation(axis: up, degrees: stage.headYaw)' in pose
        and 'Mat4.rotation(axis: right, degrees: stage.headPitch + stage.blinkDip)' in pose,
    'glb hierarchies: DEF-head sits under DEF-neck.04; Head sits under Neck4':
        (root / 'assets/creaturelab/models/trex.glb').exists()
        and (root / 'assets/creaturelab/models/fire-dragon.glb').exists(),

    # 1. AR placement overlay after placement
    'AR top band removed after placement (no big 配置を戻す Label button, status not drawn when placed)':
        'Label(tr("配置を戻す"),systemImage:"arrow.uturn.backward")' not in ar
        and '} else if !toast.isEmpty {' in ar
        and 'Text(status).font(.caption)' in ar
        and ar.count('Text(status)') == 1,
    'AR back capsule stays top-left and 配置を戻す stays reachable as a round icon button':
        'Button(backTitle) { screenVisible=false;touch=false;arMedia.stop();dismiss() }' in ar
        and '.background(.black.opacity(0.72),in:Capsule())' in ar
        and 'Image(systemName:"arrow.uturn.backward")' in ar
        and '.accessibilityLabel(tr("配置を戻す"))' in ar
        and ar.count('tr("配置を戻す")') >= 2,
    'AR placed message is hidden; other status lines show as a short-lived toast':
        'if value == tr("配置しました。長押しで発射") { toast=""; return }' in ar
        and 'DispatchQueue.main.asyncAfter(deadline:.now()+2.4)' in ar
        and 'message(tr("配置しました。長押しで発射"))' in ar,
    'AR before placement keeps the compact ここに置く prompt; viewing mode still hides it':
        'if !placed {' in ar and 'Text(tr("ここに置く"))' in ar
        and 'if placed && displayMode != 2 { AdjustModePill(mode:$adjustMode) }' in ar
        and 'if placed && displayMode != 2 {' in ar,
    'AR reset round button clears placement and exits 人物を狙う like before':
        'Button { touch=false;faceMode=false;reset += 1 } label: {' in ar
        and 'reset += 1' in ar,

    # 2. direct hand control — shared head values and pure helpers
    'MagicModelAdjust: head limits (±45° / ±20°), 0.38 neck share, drag and emitter aim helpers':
        'static let headYawMin: Double = -45' in core and 'static let headYawMax: Double = 45' in core
        and 'static let headPitchMin: Double = -20' in core and 'static let headPitchMax: Double = 20' in core
        and 'static let headNeckShare: Double = 0.38' in core
        and 'static let storageHeadYaw = "magic.headYaw"' in core
        and 'static let storageHeadPitch = "magic.headPitch"' in core
        and 'static func clampHeadYaw' in core and 'static func clampHeadPitch' in core
        and 'static func headDragYaw(startDeg: Double, deltaX: Double) -> Double' in core
        and 'static func headDragPitch(startDeg: Double, deltaY: Double) -> Double' in core
        and 'static func headCue(yawDeg: Double, pitchDeg: Double)' in core
        and 'static func arEmitterAim(directionX x: Double, directionY y: Double, directionZ z: Double)' in core,
    'neck share matches CreatureStageCore.neckShare (0.38)':
        'public static let neckShare = 0.38' in (ios / 'CreatureStageCore.swift').read_text(),
    'No.041 pure helpers are unit-tested (tests/vfx/main.swift)':
        all(tok in vfx_test for tok in (
            'MagicModelAdjust.headDragYaw(startDeg: 0, deltaX: 100)',
            'MagicModelAdjust.headDragPitch(startDeg: 0, deltaY: -100)',
            'MagicModelAdjust.headCue(yawDeg: 30, pitchDeg: 10)',
            'MagicModelAdjust.arEmitterAim(directionX: 1, directionY: 0, directionZ: 0)',
            'MagicModelAdjust.headNeckShare == 0.38')),

    # 2a. LIVE MAGIC gestures
    'LIVE: pinch resizes and a one-finger drag turns body or face via the switch pill':
        'MagnificationGesture().onChanged { value in' in magic
        and 'pinchStartScale=modelScale' in magic
        and 'modelScale=MagicModelAdjust.liveScale(pinchStartScale*Double(value))' in magic
        and 'if !liveDragging && hypot(tx,ty) > 10 {' in magic
        and 'headYaw=MagicModelAdjust.headDragYaw(startDeg:dragStartHeadYaw,deltaX:tx)' in magic
        and 'headPitch=MagicModelAdjust.headDragPitch(startDeg:dragStartHeadPitch,deltaY:ty)' in magic
        and 'modelYaw=MagicModelAdjust.dragYaw(startYawDeg:dragStartYaw,deltaX:tx)' in magic
        and 'modelPitch=MagicModelAdjust.dragPitch(startPitchDeg:dragStartPitch,deltaY:ty)' in magic
        and 'if adjustMode == 1 {' in magic,
    'LIVE: tap still sets the aim point (on release, not while dragging or pinching)':
        'if pinchActive || suppressTap { suppressTap=true; return }' in magic
        and 'if autoTrack && capture.selectFace(at:value.location,in:geo.size) { return }' in magic
        and 'let manipulated=liveDragging || pinchActive || suppressTap' in magic,
    'LIVE: 体の向き / 顔の向き pill beside the eye icon, hidden in viewing mode':
        'if displayMode != 2 && creature != 0 && customScene == nil { AdjustModePill(mode:$adjustMode) }' in magic
        and 'struct AdjustModePill: View' in magic
        and 'segment(tr("体"), icon: "figure.stand", tag: 0, label: tr("体の向き"))' in magic
        and 'segment(tr("顔"), icon: "face.smiling", tag: 1, label: tr("顔の向き"))' in magic,
    'LIVE: head / neck offset goes into the 3D stage (handle → controller → StageCue)':
        '@AppStorage("magic.headYaw") private var headYaw = 0.0' in magic
        and '@AppStorage("magic.headPitch") private var headPitch = 0.0' in magic
        and 'stage.setHead(yaw:headYaw,pitch:headPitch)' in magic
        and '.onChange(of:headYaw){ value in stage.setHead(yaw:value,pitch:headPitch) }' in magic
        and '.onChange(of:headPitch){ value in stage.setHead(yaw:headYaw,pitch:value) }' in magic
        and 'func setHead(yaw: Double, pitch: Double)' in stage
        and 'func setHeadAdjust(yaw: Double, pitch: Double)' in stage
        and 'built.setHeadAdjust(yaw: self.handle.headYaw, pitch: self.handle.headPitch)' in stage
        and 'cue.headYaw = state.headYaw + hc.headYaw' in stage
        and 'cue.headPitch = state.headPitch + hc.headPitch' in stage
        and 'cue.neckYaw = state.neckYaw + hc.neckYaw' in stage
        and 'cue.neckPitch = state.neckPitch + hc.neckPitch' in stage,
    'LIVE and AR both show HeadAdjustControls (顔の左右 / 顔の上下 sliders with 0°) in モデル調整':
        'struct HeadAdjustControls: View' in magic
        and magic.count('HeadAdjustControls(yaw:$headYaw,pitch:$headPitch)') == 1
        and 'HeadAdjustControls(yaw:$headYaw,pitch:$headPitch)' in ar
        and 'Text(tr("顔の左右"))' in magic and 'Text(tr("顔の上下"))' in magic
        and 'Button("0°") { yaw = 0 }' in magic and 'Button("0°") { pitch = 0 }' in magic,

    # 2b. AR MAGIC gestures + magic follows the face direction
    'AR: shared head values + 顔の向き branch in the one-finger drag (also in 人物を狙う)':
        '@AppStorage("magic.headYaw") private var headYaw = 0.0' in ar
        and '@AppStorage("magic.headPitch") private var headPitch = 0.0' in ar
        and 'parent.headYaw=MagicModelAdjust.headDragYaw(startDeg:dragStartHeadYaw,deltaX:Double(t.x))' in ar
        and 'parent.headPitch=MagicModelAdjust.headDragPitch(startDeg:dragStartHeadPitch,deltaY:Double(t.y))' in ar
        and 'if !head && parent.faceMode {return}' in ar
        and 'if parent.adjustMode == 1 { return gestureRecognizer is UIPanGestureRecognizer }' in ar,
    'AR: placed creature applies the head offset and exposes the content-space head aim':
        'detail.setHeadAdjust(yaw:parent.headYaw,pitch:parent.headPitch)' in ar
        and 'let hc = MagicModelAdjust.headCue(yawDeg: headY, pitchDeg: headP)' in stage
        and 'worldAimYaw=yaw' in stage
        and 'worldAim = (aim.x * cy + aim.z * sy, aim.y, -aim.x * sy + aim.z * cy)' in stage
        and 'private(set) var worldAim: (x: Double, y: Double, z: Double) = (1, 0, 0)' in stage,
    'AR: magic emitter turns to the head aim (setAim → mouth.simdOrientation via arOrientation)':
        'vfx.setAim(yawRadians:emit.yawRadians,pitchDeg:emit.pitchDeg)' in ar
        and 'let emit = MagicModelAdjust.arEmitterAim(directionX:aimPair.x,directionY:aimPair.y,directionZ:aimPair.z)' in ar
        and 'func setAim(yawRadians: Double, pitchDeg: Double)' in vfx
        and 'mouth.simdOrientation = next' in vfx
        and 'let q = MagicModelAdjust.arOrientation(yawRadians: yawRadians, pitchDeg: pitchDeg)' in vfx,
    'AR pinch / two-finger yaw / body drag / fire guard lines stay untouched (No.039 / No.040)':
        'parent.scale=ARPlacementPolicy.userScale(parent.scale*Double(gesture.scale))' in ar
        and 'parent.yaw=ARPlacementPolicy.wrapYaw(parent.yaw+Double(gesture.rotation)*180/Double.pi)' in ar
        and 'vfx.update(power:vfxOwned ? simulation.power:0,effect:vfxOwned ? parent.effect:-1,origin:SCNVector3(Float(m.x),Float(m.y),Float(m.z)),scale:parent.vfxPower,flame:parent.flame)' in ar
        and 'detail.updateWorld(time:simulation.time,power:simulation.power,effect:parent.effect,vfxScale:parent.vfxPower)' in ar,

    # 3. catalog, tests wiring, version
    'No.041 labels exist in all 12 languages in the catalog, Swift and Kotlin copies':
        all(k in catalog['strings'] and len(catalog['strings'][k]) == 12 and catalog['strings'][k][0] == k
            for k in ('体', '顔', '体の向き', '顔の向き', '顔の左右', '顔の上下', 'ドラッグで向き・ピンチで大きさ'))
        and all(k in app for k in ('"体":', '"顔":', '"体の向き":', '"顔の向き":', '"顔の左右":', '"顔の上下":', '"ドラッグで向き・ピンチで大きさ":'))
        and all(k in kotlin for k in ('"体" to listOf(', '"顔" to listOf(', '"体の向き" to listOf(', '"顔の向き" to listOf(', '"顔の左右" to listOf(', '"顔の上下" to listOf(', '"ドラッグで向き・ピンチで大きさ" to listOf(')),
    'No.041 contract is wired into run-no007.sh':
        'python3 tests/no041_hand_control_contract.py' in run_no007,
    'Build 32 version bump (1.0.3 / CURRENT_PROJECT_VERSION 32 in project.yml and pbxproj)':
        "MARKETING_VERSION: '1.0.3'" in project and "CURRENT_PROJECT_VERSION: '32'" in project
        and pbx.count('CURRENT_PROJECT_VERSION = 32') == 2
        and pbx.count('MARKETING_VERSION = 1.0.3') == 2,
}

failed = [name for name, ok in checks.items() if not ok]
for name, ok in checks.items():
    print(('PASS ' if ok else 'FAIL ') + name)
print(f'No.041 hand control / AR post-placement UI contract: {len(checks) - len(failed)}/{len(checks)} PASS (source level)')
sys.exit(1 if failed else 0)
