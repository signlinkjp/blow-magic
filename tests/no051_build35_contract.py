"""No.051 source contract: AR MAGIC!! — Build 35.

Device feedback on Build 34 (2026-12-25 19:29, ScreenRecording_12-25-2026 19-29-44, 22.9 s, 588×1280):
  指で大きくなったり、配置はかえれたけど
  向きは変えれませんでした。
  口が開いておらず、炎が変なところから出てました。

Frame measurement of the 19:29 recording (ffmpeg 4 fps + pixel probe, 588×1280):
  * The model is the CC0 black dragon (custom-dragon-cc0-black.glb, 18 217 verts, single static
    mesh, no skin / no animations) turned about −60° in yaw, scaled up and long-press moved down
    (◎ 位置を戻す visible from 0 s), so its feet sit at 65% instead of the 50% panel frame.
  * The white mouth ring (yellow dot) starts at the feet — (261, 675) at 0.0 s — and the
    one-finger drags in 0–12 s move it around the body (Build 34's custom drag = mouth-anchor
    scrub). It ends on the chest at (271, 582) at 14.0 s; 魔法を放つ at 14–18 s then blooms the
    flame from that ring: snout tip measured at (141, 516) → ring was +130 px right, +66 px
    down (≈ +87 pt, +44 pt) = the chest, not the mouth.
  * The GLB's own snout anchor (No.049 `suggestMouthAnchor`: front-most +Z vertex of the central
    band) is [0.502, 0.520, 1.000] — the belly in the rest pose because the model's snout drops
    forward at mid height; it was the drag scrub, not the anchor heuristic, that parked the ring
    on the chest.
  * Casting had no direction for custom 3D (`castAxis = (custom3D || customImage != nil) ? nil :
    axis`), so every spell rose straight up from the anchor as a vertical plume.

Fixes:
  1. Custom 3D one-finger drag TURNS the body (shared modelYaw / modelPitch, same 10 pt threshold
     and 0.45°/pt yaw · 0.20°/pt pitch as the built-in dragon / T-Rex). Two-finger pinch = size
     (feet-anchored, No.050), 0.40 s 長押しドラッグ = move (No.049), plain tap = mouth anchor
     (No.049). The anchor scrub (`customXYZ=stage.customAnchor(...)`) during drag is removed.
  2. Custom 3D casts with a mouth ray: `customMouthRay()` = anchor point + outward direction
     (bounds centre → anchor, world space, `mesh.convertVector`), projected and passed through
     the pure `CustomMouthAim.direction` (sideways share ≥ 0.80 = profile → follows the outward
     screen direction; ≤ 0.35 = head-on → Build 34's upward plume (0, −1); blended & normalised
     in between). Fire ignites just in front of the anchor (FireNozzle, 口先ノズル). Built-in
     mouthRay and the 2D fallback are untouched.
  3. Mouth closed: the CC0 black dragon has NO jaw / animation at all (static mesh); Ashwing
     (custom-dragon.glb) has bite / roar clips whose jaw opens 38° / 47° mid-clip, but the
     decoder bakes the FIRST FRAME of the first clip (bite frame 0 = closed) — unchanged
     (documented honestly in NO051-STATUS.md; no impossible deformation added).
"""
import sys
from pathlib import Path

root = Path(__file__).resolve().parents[1]
ios = root / 'ios/BlowMagic'

core = (ios / 'MagicVfxCore.swift').read_text()
magic = (ios / 'MagicScreen.swift').read_text()
stage = (ios / 'CreatureStage.swift').read_text()
mesh = (ios / 'CustomStaticMesh.swift').read_text()
placement = (ios / 'CustomStagePlacement.swift').read_text()
run_no007 = (root / 'tests/run-no007.sh').read_text()
project = (root / 'ios/project.yml').read_text()
pbx = (root / 'ios/BlowMagic.xcodeproj/project.pbxproj').read_text()
harness = (root / 'tests/no051/main.swift').read_text()

handle = stage.split('final class CreatureStageHandle', 1)[1].split('struct CreatureStageView', 1)[0]
anchor_world = stage.split('private func applyAnchorWorld()', 1)[1].split('// No.026-B', 1)[0]
custom_ray = stage.split('func customMouthRay()', 1)[1].split('/// No.029: the imported scene used to be snapshotted', 1)[0]
apply_fire = magic.split('if custom3D {guard let mouth=customSource else{emissionCarry=0;return};start=mouth}', 1)[1].split('if let r=customRect(size)', 1)[0]

checks = {
    # ---------------------------------------------------------------- 1. custom 1-finger = turn
    'custom drag turns the body with the shared modelYaw / modelPitch (same contract as built-in)':
        'if !liveDragging {\n                                liveDragging=true\n                                dragStartYaw=modelYaw;dragStartPitch=modelPitch\n                            }' in magic
        and 'modelYaw=MagicModelAdjust.dragYaw(startYawDeg:dragStartYaw,deltaX:tx)' in magic
        and 'modelPitch=MagicModelAdjust.dragPitch(startPitchDeg:dragStartPitch,deltaY:ty)' in magic,
    'custom drag no longer scrubs the mouth anchor (the Build 33/34 scrub is gone)':
        'if !capture.media.busy,let anchor=stage.customAnchor(at:value.location){customXYZ=anchor}' not in magic,
    'custom branch keeps the 10 pt rotate threshold and the 長押し arm in the else branch':
        'if hypot(tx,ty) > LiveStageMove.dragThresholdPoints {' in magic
        and '} else if !capture.media.busy {\n                            armLongPress()' in magic
        and magic.count('let moved = LiveStageMove.offset(startX: Double(moveStartOffset.x), startY: Double(moveStartOffset.y),') == 2,
    'pinch (No.050) and 30 seconds hold (No.049) untouched in the custom branch':
        magic.count('if pinchActive || suppressTap { suppressTap=true; return }') >= 2
        and 'guard longPressWork == nil, !liveDragging, !pinchActive, !suppressTap, creature != 0 || customScene != nil else { return }' in magic
        and 'guard customImage == nil,(creature != 0 || customScene != nil),!capture.media.busy else{ return }' in magic
        and 'modelScale=MagicModelAdjust.liveScale(pinchStartScale*Double(value))' in magic,
    'plain tap still sets the mouth anchor on release (onEnded unchanged)':
        'if !didManipulate,travel <= LiveStageMove.dragThresholdPoints,!capture.media.busy,' in magic
        and 'let anchor=stage.customAnchor(at:value.location){\n                            customXYZ=anchor' in magic,
    'rotation reaches the imported rig (liveYaw(custom:shared:) + livePitchXDegrees in applyCustomAdjust)':
        'let totalYaw=MagicModelAdjust.liveYaw(custom: customYawValue, shared: modelYawValue)+autoBodyYaw' in stage
        and 'MagicModelAdjust.livePitchXDegrees(modelPitchValue+autoBodyPitch)' in stage
        and '|\\(modelPitchValue)|\\(modelYawValue)|' in stage,

    # ---------------------------------------------------------------- 2. custom mouth ray
    'CustomMouthAim lives in MagicVfxCore.swift (pure Foundation, head-on / profile thresholds)':
        'enum CustomMouthAim {' in core
        and 'static let headOnBelow: Double = 0.35' in core
        and 'static let profileFrom: Double = 0.80' in core
        and 'static func direction(worldX x: Double, worldY y: Double, worldZ z: Double,' in core
        and 'let side = (x*x + y*y).squareRoot() / length' in core
        and 'let by = uy * t + (-1) * (1 - t)' in core
        and 'return (bx/bl, by/bl)' in core,
    'customMouthRay(): anchor point + outward aim through CustomMouthAim (built-in mouthRay shape)':
        'func customMouthRay()->(point: CGPoint,direction: CGPoint)?' in stage
        and 'let aim=customAimWorld' in custom_ray
        and 'let tip=sceneView.projectPoint(SCNVector3(customAnchorWorld.x+aim.x*0.10,customAnchorWorld.y+aim.y*0.10,customAnchorWorld.z+aim.z*0.10))' in custom_ray
        and 'CustomMouthAim.direction(worldX: Double(aim.x),worldY: Double(aim.y),worldZ: Double(aim.z),' in custom_ray
        and 'screenX: Double(tip.x-p.x),screenY: Double(tip.y-p.y))' in custom_ray,
    'outward aim cached in applyAnchorWorld (world space, refreshed with pose / rotation)':
        'private var customAimWorld=SCNVector3Zero' in stage
        and 'let out=mesh.convertVector(SCNVector3(local.x-(lo.x+hi.x)/2,local.y-(lo.y+hi.y)/2,local.z-(lo.z+hi.z)/2),to:nil)' in anchor_world
        and 'customAimWorld=(out.x.isFinite && out.y.isFinite && out.z.isFinite) ? out : SCNVector3Zero' in anchor_world,
    'handle routes mouthRay to the imported stage when it is on (built-in controller fallback kept)':
        'func mouthRay() -> (point: CGPoint, direction: CGPoint)? { customView?.customMouthRay() ?? controller?.mouthRay() }' in handle,
    'LIVE custom cast now has a direction: axis from the custom mouth ray + fire nozzle push':
        'if custom3D,customSource != nil,let ray=stage.mouthRay() {' in apply_fire
        and 'axis=ray.direction' in apply_fire
        and 'let pushed=FireNozzle.push(originX: Double(ray.point.x), originY: Double(ray.point.y),' in apply_fire
        and 'flame: FlameStyle.scale(level: flameSize, creature: creature))' in apply_fire
        and 'start=CGPoint(x: pushed.x, y: pushed.y)' in apply_fire,
    'custom3D is no longer forced directionless (customImage / 2D still are)':
        'castAxis = customImage != nil ? nil : axis' in magic
        and 'castAxis = (custom3D || customImage != nil) ? nil : axis' not in magic
        and 'if custom3D {guard let mouth=customSource else{emissionCarry=0;return};start=mouth}' in magic,
    'no per-tick cost added to the idle path: customMouthRay only runs while casting and is not in customMouth()':
        'func customMouthRay()' not in stage.split('func customMouth()', 1)[1].split('func customAnchor(at point:CGPoint)', 1)[0]
        and 'let customSource: CGPoint? = custom3D ? stage.mouthPoint() : nil' in magic
        and magic.count('stage.mouthPoint()') == 1,

    # ---------------------------------------------------------------- 3. mouth-closed investigation facts kept honest
    'static-mesh snout heuristic and named sockets unchanged (No.049)':
        'static func suggestMouthAnchor(parts: [CustomMeshPart], suggested: [Float]?) -> [Double]?' in mesh
        and 'let socketNames = ["breath_socket", "breathsocket", "mouth_socket", "mouthsocket", "mouth", "muzzle"]' in mesh,
    'no jaw deformation was invented for imported models (decoder still bakes the first animation frame)':
        'first animation frame' in mesh
        and 'jaw' not in custom_ray and 'jaw' not in apply_fire,
    'importer still tells the user animations show their first frame':
        'アニメーションは先頭フレームのポーズで表示します' in magic,

    # ---------------------------------------------------------------- 4. harness + wiring + build
    'No.051 harness drives CustomMouthAim with the measured recording vectors':
        'let A = CustomMouthAim.self' in harness
        and 'A.direction(worldX: -0.866, worldY: 0.032, worldZ: 0.500, screenX: -25, screenY: -1)' in harness
        and 'A.direction(worldX: 0, worldY: 0.033, worldZ: 0.999, screenX: -0.0, screenY: -8.5)' in harness
        and 'profile.x < -0.95' in harness,
    'No.051 harness + contract are wired into run-no007.sh':
        'tests/no051/main.swift' in run_no007
        and 'python3 tests/no051_build35_contract.py' in run_no007
        and 'ios/BlowMagic/MagicVfxCore.swift tests/no051/main.swift' in run_no007,
    'Build 37 version bump (1.0.3 / CURRENT_PROJECT_VERSION 37 in project.yml and pbxproj)':
        "MARKETING_VERSION: '1.0.3'" in project and "CURRENT_PROJECT_VERSION: '37'" in project
        and pbx.count('CURRENT_PROJECT_VERSION = 37') == 2
        and pbx.count('MARKETING_VERSION = 1.0.3') == 2,
    'NO051-STATUS.md records the recording measurement, fixes and the mouth-closed answer':
        (root / 'NO051-STATUS.md').exists()
        and '19:29' in (root / 'NO051-STATUS.md').read_text()
        and '口が開' in (root / 'NO051-STATUS.md').read_text(),
}

failed = [name for name, ok in checks.items() if not ok]
for name, ok in checks.items():
    print(('PASS ' if ok else 'FAIL ') + name)
print(f'No.051 Build 35 (カスタム3D 指回転 / カスタム口レイ / 炎発射位置) contract: '
      f'{len(checks) - len(failed)}/{len(checks)} PASS (source level)')
sys.exit(1 if failed else 0)
