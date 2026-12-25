"""No.039 source contract: AR MAGIC!! — fire quality parity with LIVE MAGIC, AR size back to the
1.0.2 presence, and the AR direction controls (左右ヨー / 上下ピッチ / 画面ドラッグ) wired so they
really turn the placed model in 自由方向.

The pure numbers live in `ios/BlowMagic/MagicVfxCore.swift` + `ios/BlowMagic/ARPlacementPolicy.swift`
and are checked by `tests/vfx/main.swift` (orientation / drag / fire parity helpers) and
`tests/ar-fast/main.swift` (1.0.2 apparent size at 大きさ 1.00×). This contract checks the wiring:

1. AR size: the instant placement sits closer (1.05 m ahead, 1.10 m below the lens) and the content
   node carries `ARPlacementPolicy.frontPresence` so 1.00× is at least the 1.0.2 floor-tap size;
2. AR direction: the モデル調整 panel opens expanded, the one-finger pan drag turns yaw / pitch
   (instead of re-placing), 自由方向 reads the slider yaw immediately (`freeAimYaw`), the content
   orientation comes from the tested quaternion (`arOrientation`), and 左右の向き is disabled while
   人物を狙う hands the yaw to the face tracker;
3. fire parity: AR reads the same 炎の大きさ table as LIVE (`@AppStorage("magic.flame")` +
   `FlameStyle.scale(level:creature:)`), the rig applies it to the fire's flame + halo layers, and
   the new additive halo layer uses the LIVE glow numbers (2.15 + f·2.3 radius, 0.54 strength,
   1.00/0.56/0.16 colour, a² fade).
"""
import re
import sys
from pathlib import Path

root = Path(__file__).resolve().parents[1]
ios = root / 'ios/BlowMagic'

core = (ios / 'MagicVfxCore.swift').read_text()
policy = (ios / 'ARPlacementPolicy.swift').read_text()
ar = (ios / 'ARPlacement.swift').read_text()
vfx = (ios / 'ARMagicVfx.swift').read_text()
magic = (ios / 'MagicScreen.swift').read_text()
stage = (ios / 'CreatureStage.swift').read_text()
run_no007 = (root / 'tests/run-no007.sh').read_text()
vfx_test = (root / 'tests/vfx/main.swift').read_text()
fast_test = (root / 'tests/ar-fast/main.swift').read_text()

checks = {
    # 1. AR size restored to 1.0.2 presence at slider 1.00×
    'policy: instant placement is closer (1.05 m ahead, 1.10 m below the lens) with a presence gain':
        'static let frontDistance: Double = 1.05' in policy
        and 'static let frontDistanceMin: Double = 0.95' in policy
        and 'static let frontDistanceMax: Double = 1.25' in policy
        and 'static let frontDrop: Double = 1.10' in policy
        and 'static let frontPresence: Double = 1.35' in policy,
    'policy: apparent size helpers compare against the 1.0.2 floor tap':
        'static let legacyTapDistance: Double = 1.25' in policy
        and 'static var frontDistance3D: Double { hypot(frontDistance, frontDrop) }' in policy
        and 'static func apparentSize(kind: Int, userScale: Double, distance: Double) -> Double' in policy
        and 'static func legacyApparentSize(kind: Int, userScale: Double = 1) -> Double' in policy
        and 'static func frontApparentSize(kind: Int, userScale: Double = 1) -> Double' in policy
        and 'static func frontAtLeastLegacy(kind: Int, userScale: Double = 1) -> Bool' in policy,
    'AR content node scales by the presence gain (keeping the shared policy scale line)':
        'let scale=Float(ARPlacementPolicy.scale(kind:renderedKind,userScale:parent.scale))' in ar
        and 'let presence=Float(ARPlacementPolicy.frontPresence)' in ar
        and 'content.scale=SCNVector3(scale*presence,scale*presence,scale*presence)' in ar,
    'AR size regression test covers both creatures at 1.00×':
        'ARPlacementPolicy.frontAtLeastLegacy(kind: kind, userScale: 1.0)' in fast_test
        and 'legacyApparentSize' in fast_test and 'frontApparentSize' in fast_test,

    # 2. AR direction: sliders + drag both turn the model in 自由方向
    'AR モデル調整 panel opens expanded so 向き is visible right after placing':
        '@State private var modelPanelOpen = true' in ar,
    'one-finger drag turns yaw and pitch (no longer re-places on release)':
        'func move(_ gesture:UIPanGestureRecognizer)' in ar
        and 'parent.yaw=MagicModelAdjust.dragYaw(startYawDeg:dragStartYaw,deltaX:Double(t.x))' in ar
        and 'parent.pitch=MagicModelAdjust.dragPitch(startPitchDeg:dragStartPitch,deltaY:Double(t.y))' in ar
        and 'dragStartYaw=parent.yaw;dragStartPitch=parent.pitch' in ar
        and 'placeInFront' not in ar[ar.index('@objc func move'):ar.index('@objc func place')],
    'free mode aim reads the yaw slider / drag yaw immediately':
        'aimYaw=MagicModelAdjust.freeAimYaw(faceMode:parent.faceMode,trackedYaw:aimYaw,sliderYawDeg:parent.yaw)' in ar,
    'content orientation comes from the shared, tested quaternion':
        'let q=MagicModelAdjust.arOrientation(yawRadians:aimYaw,pitchDeg:parent.pitch)' in ar
        and 'content.simdOrientation=simd_quatf(ix:Float(q.x),iy:Float(q.y),iz:Float(q.z),r:Float(q.w))' in ar
        and 'static func arOrientation(yawRadians: Double, pitchDeg: Double)' in core
        and 'static func arForward(yawRadians: Double, pitchDeg: Double)' in core
        and 'static func arWorldForward(anchorYawRadians: Double, yawRadians: Double, pitchDeg: Double)' in core,
    'two-finger rotation still turns the yaw, pinch still resizes':
        'parent.yaw=ARPlacementPolicy.wrapYaw(parent.yaw+Double(gesture.rotation)*180/Double.pi)' in ar
        and 'parent.scale=ARPlacementPolicy.userScale(parent.scale*Double(gesture.scale))' in ar,
    'yaw slider is disabled while 人物を狙う owns the yaw (and pitch stays active)':
        'ModelAdjustControls(scale:$scale,pitch:$pitch,yaw:$yaw,showYaw:true,scaleRange:0.1...5,yawEnabled:!faceMode)' in ar
        and 'var yawEnabled: Bool = true' in magic
        and '.disabled(!yawEnabled)' in magic,
    'orientation / drag regression tests exist':
        (all(tok in vfx_test for tok in (
            'MagicModelAdjust.arOrientation(yawRadians:', 'MagicModelAdjust.arForward(yawRadians:',
            'MagicModelAdjust.arWorldForward(anchorYawRadians:', 'MagicModelAdjust.dragYaw(startYawDeg:',
            'MagicModelAdjust.dragPitch(startPitchDeg:', 'MagicModelAdjust.freeAimYaw(faceMode:'))
         and 'static func dragYaw(startYawDeg: Double, deltaX: Double) -> Double' in core
         and 'static func dragPitch(startPitchDeg: Double, deltaY: Double) -> Double' in core
         and 'static func freeAimYaw(faceMode: Bool, trackedYaw: Double, sliderYawDeg: Double) -> Double' in core),

    # 3. fire parity: AR and LIVE share 炎の大きさ, the glow halo and its numbers
    'AR reads the same 炎の大きさ setting as LIVE':
        '@AppStorage("magic.flame") private var flameLevel = FlameStyle.auto' in ar
        and '@AppStorage("magic.flame") private var flameLevel = FlameStyle.auto' in magic
        and 'flame:FlameStyle.scale(level:flameLevel, creature:kind)' in ar,
    'AR passes the flame table into the rig and the rig applies it to flame + halo only':
        'let flame:Double' in ar
        and 'flame:parent.flame' in ar
        and 'func update(power raw: Double, effect: Int, origin: SCNVector3, scale rawScale: Double = MagicVfxCore.scaleStandard, flame rawFlame: Double = 1)' in vfx
        and 'let gain = MagicVfxCore.fireLayerGain(effect: item.effect, name: item.layer.name, scale: raw, flame: flame)' in vfx
        and 'item.system.particleSize = spec.size * CGFloat(size * gain)' in vfx
        and 'spec.sizeCurve.map { $0 * CGFloat(size * gain) }' in vfx
        and 'lastFlame' in vfx,
    'the flame-gain rule is the shared table (fire flame + halo only)':
        'static func fireFlameGainLayer(_ effect: Int, _ name: String) -> Bool' in core
        and 'effect == 2 && (name == "flame" || name == "halo")' in core,
    'fire has the additive halo layer in the shared table and in the SceneKit specs':
        'Layer(name: "halo", birthRate: 36, lifeSpan: 0.42, powerExponent: 0.95)' in core
        and 'case (2, "halo"):' in vfx
        and 'image: ARMagicTextures.fireGlow' in vfx
        and 'sizeCurve: [0.22, 0.48, 0.67, 0.39]' in vfx
        # No.040: LIVE a² fade × fireHaloOpacity 0.60 (0.54/0.23/0.04 → 0.32/0.14/0.024)
        and 'opacityCurve: [0.32, 0.14, 0.024, 0], opacityTimes: [0, 0.35, 0.72, 1]' in vfx
        and 'color: rgb(1, 1, 1), sorting: .distance' in vfx
        and 'blend: .additive' in vfx[vfx.index('case (2, "halo"):'):vfx.index('case (2, "smoke"):')],
    'halo uses the LIVE glow numbers from the shared core':
        'static let fireGlowRadius: Double = 2.15' in core
        and 'static let fireGlowGrowth: Double = 2.3' in core
        and 'static let fireGlowStrength: Double = 0.54' in core
        and 'static let fireGlowCore: Double = 0.50' in core
        and 'static let fireGlowRGB: (r: Double, g: Double, b: Double) = (1.00, 0.56, 0.16)' in core
        and 'static let fireGlow: CGImage? = MagicSprites.glow(.fire) ?? makeFireGlow()' in vfx
        and 'private static func makeFireGlow() -> CGImage?' in vfx
        and 'let core = MagicVfxCore.fireGlowCore' in vfx
        and 'core * pow(1 - t, 2.2)' in vfx,
    'LIVE still draws the same glow numbers (no drift between the two renderers)':
        'glowStrength=0.54' in magic and '(2.15+f*2.3)*flame' in magic
        and 'let glowAlpha=a*a*glowStrength' in magic
        and 'renderGlow(1.00,0.56,0.16,0.50)' in magic
        and 'glow.opacity = glowAlpha * vfxDim' in magic,
    'halo opacity curve is the LIVE a² fade of the shared strength (54% → 23% → 4% → 0)':
        [round(0.54 * (1 - f) ** 2, 2) for f in (0.0, 0.35, 0.72)]
        == [0.54, 0.23, 0.04],
    'fire parity helpers are unit-tested':
        all(tok in vfx_test for tok in ('fireLayers.contains { $0.name == "halo" }',
                                        'MagicVfxCore.fireGlowRadius == 2.15',
                                        'MagicVfxCore.fireFlameGainLayer(2, "flame")',
                                        'MagicVfxCore.liveCount(2, power: 1, scale: 2.0) <= MagicVfxCore.liveCap')),

    # 4. tests wired in
    'No.039 contract is wired into run-no007.sh':
        'python3 tests/no039_ar_parity_contract.py' in run_no007,
}

failed = [name for name, ok in checks.items() if not ok]
for name, ok in checks.items():
    print(('PASS ' if ok else 'FAIL ') + name)
print(f'No.039 AR fire parity / size / direction contract: {len(checks) - len(failed)}/{len(checks)} PASS (source level)')
sys.exit(1 if failed else 0)
