import Foundation

// No.037 / No.038 desktop checks: the shared layer table, every one of the six spells' four
// layers, the 迫力 slider factors, the LIVE emission budget and the bounded mouth light behind
// the AR MAGIC!! effect refresh (MagicVfxCore.swift). No SceneKit on this side — the renderer's
// contract is checked by tests/no037_vfx_contract.py / tests/no038_vfx_max_contract.py and the
// real capture is on a device.
var checks = 0
func check(_ ok: Bool, _ msg: String) { if !ok { fatalError("FAIL " + msg) }; checks += 1 }

// All six spells leave the sphere path.
for effect in 0...5 { check(MagicVfxCore.handles(effect), "handled effect \(effect)") }
check(!MagicVfxCore.handles(-1) && !MagicVfxCore.handles(6), "out of range")
check(MagicVfxCore.effects == [0, 1, 2, 3, 4, 5], "effect list")

// Four layers per effect, in the documented order.
let expected: [Int: [String]] = [
    0: ["ribbons", "rings", "mist", "debris"],
    1: ["film", "globules", "glints", "mist"],
    2: ["core", "flame", "halo", "smoke", "sparks"],
    3: ["shards", "core", "snow", "mist"],
    4: ["jet", "foam", "droplets", "mist"],
    5: ["petals", "ribbons", "sparkles", "mist"],
]
for (effect, names) in expected {
    let layers = MagicVfxCore.layers(effect)
    check(layers.map { $0.name } == names, "layer names \(effect)")
    check(layers.allSatisfy { $0.birthRate > 0 && $0.lifeSpan > 0 && $0.powerExponent > 0 }, "layer numbers \(effect)")
    check(MagicVfxCore.liveCount(effect, power: 1) <= MagicVfxCore.liveCap, "live cap \(effect)")
    check(MagicVfxCore.liveCount(effect, power: 1, scale: MagicVfxCore.scaleMax) <= MagicVfxCore.liveCap, "MAX live cap \(effect)")
    check(MagicVfxCore.liveCount(effect, power: 0.5) < MagicVfxCore.liveCount(effect, power: 1), "power scales live \(effect)")
    check(MagicVfxCore.liveCount(effect, power: 1, scale: 0.5) < MagicVfxCore.liveCount(effect, power: 1, scale: 2.0), "迫力 scales live \(effect)")
}
check(MagicVfxCore.layers(-1).isEmpty && MagicVfxCore.layers(6).isEmpty, "out of range has no layers")

// 迫力 slider: range 50%–200%, default MAX (200%), presets 控えめ/標準/大/MAX.
check(MagicVfxCore.scaleMin == 0.5 && MagicVfxCore.scaleMax == 2.0 && MagicVfxCore.scaleDefault == 2.0, "迫力 range/default")
check(MagicVfxCore.scalePresets.map { $0.name } == ["控えめ", "標準", "大", "MAX"], "preset names")
check(MagicVfxCore.scalePresets.map { $0.value } == [0.5, 1.0, 1.5, 2.0], "preset values")
check(MagicVfxCore.clampScale(.nan) == MagicVfxCore.scaleDefault, "NaN scale → MAX")
check(MagicVfxCore.clampScale(.infinity) == MagicVfxCore.scaleDefault, "inf scale → MAX")
check(MagicVfxCore.clampScale(-3) == 0.5 && MagicVfxCore.clampScale(9) == 2.0, "clamped scale")
check(MagicVfxCore.clampScale(1.234) == 1.23, "quantised to 1%")
check(MagicVfxCore.percent(2.0) == 200 && MagicVfxCore.percent(0.5) == 50, "percent readout")
check(abs(MagicVfxCore.sizeScale(2.0) - 2.0) < 1e-9, "MAX size = 2× of 標準")
check(abs(MagicVfxCore.sizeScale(0.5) - 0.5) < 1e-9, "MIN size = 0.5×")
check(abs(MagicVfxCore.densityScale(1.0) - 1.0) < 1e-9, "標準 density = 1")
check(abs(MagicVfxCore.densityScale(2.0) - 1.6) < 1e-9, "MAX density = 1.6×")
check(abs(MagicVfxCore.densityScale(0.5) - 0.7) < 1e-9, "MIN density = 0.7×")
check(abs(MagicVfxCore.alphaScale(2.0) - 0.8) < 1e-9, "MAX alpha guard = 0.8×")
check(MagicVfxCore.alphaScale(0.5) == 1.0, "small sprites keep full alpha")
check(MagicVfxCore.speedScale(2.0) > 1.1 && MagicVfxCore.spreadScale(2.0) > 1.3, "MAX speed/spread lift")
check(MagicVfxCore.speedScale(1.0) == 1.0 && MagicVfxCore.spreadScale(1.0) == 1.0 && MagicVfxCore.stretchScale(1.0) == 1.0, "標準 leaves No.037 numbers unchanged")
// The headline requirement: at MAX every spell's live sprite budget and sprite size are
// clearly larger than the old 1.0× look, while never blowing past the frame budget.
for effect in 0...5 {
    let base = MagicVfxCore.liveCount(effect, power: 1, scale: 1.0)
    let maxed = MagicVfxCore.liveCount(effect, power: 1, scale: 2.0)
    check(maxed > base, "MAX emits more than 標準 \(effect)")
    check(maxed <= MagicVfxCore.liveCap, "MAX under liveCap \(effect)")
}
check(MagicVfxCore.liveCap == 280, "liveCap raised to 280 for MAX + fire halo")
check(abs(MagicVfxCore.sizeScale(2.0) / MagicVfxCore.sizeScale(1.0) - 2.0) < 1e-9, "MAX is 2× the 1.0× baseline")

// Emission: off below the gate, clamped at full power, monotonic, safe for NaN.
for effect in MagicVfxCore.effects {
    for layer in MagicVfxCore.layers(effect) {
        check(MagicVfxCore.birthRate(layer, power: 0) == 0, "zero power")
        check(MagicVfxCore.birthRate(layer, power: 0.02) == 0, "gate")
        check(MagicVfxCore.birthRate(layer, power: 1.5) == layer.birthRate, "clamped")
        check(MagicVfxCore.birthRate(layer, power: 0.4) < MagicVfxCore.birthRate(layer, power: 0.9), "monotonic")
        check(MagicVfxCore.birthRate(layer, power: .nan) == 0, "nan power")
        check(MagicVfxCore.birthRate(layer, power: 1, scale: 2.0) > MagicVfxCore.birthRate(layer, power: 1, scale: 1.0), "scale raises rate")
        check(MagicVfxCore.birthRate(layer, power: .nan, scale: .nan) == 0, "nan scale safe")
    }
}

// LIVE canvas emission budget (MagicVfxCore.liveSpawn) reproduces MagicMath.timedSpawn at 標準.
// (The reference formula below is the original timedSpawn body, kept inline so this desktop
// test compiles without the 50k-line BreathDetector.swift.)
func referenceTimedSpawn(power: Float, live: Int, dt: Double, carry: inout Double) -> Int {
    guard power.isFinite, power > 0.025, dt.isFinite else { carry = 0; return 0 }
    let base = Double(max(1, Int(min(1, power) * 4)))
    let total = min(8, max(0, carry)) + base * 30 * min(0.05, max(0, dt))
    let whole = Int(total)
    carry = total - Double(whole)
    return min(max(0, 160 - live), min(6, whole))
}
var carry = 0.0
var total = 0
for _ in 0..<600 { total += MagicVfxCore.liveSpawn(power: 1, live: min(160, total), dt: 1.0 / 60.0, carry: &carry, scale: 1.0) }
var refCarry = 0.0
var refTotal = 0
for _ in 0..<600 { refTotal += referenceTimedSpawn(power: 1, live: min(160, refTotal), dt: 1.0 / 60.0, carry: &refCarry) }
check(total == refTotal, "liveSpawn matches timedSpawn at 標準 (\(total) vs \(refTotal))")
check(MagicVfxCore.liveCap(scale: 1.0) == 160, "LIVE cap 160 at 標準")
check(MagicVfxCore.liveCap(scale: 2.0) == 256, "LIVE cap 256 at MAX")
check(MagicVfxCore.liveCap(scale: 0.5) == 160, "LIVE cap stays 160 at MIN")
var maxCarry = 0.0
var maxTotal = 0
var live = 0
for _ in 0..<600 {
    let n = MagicVfxCore.liveSpawn(power: 1, live: live, dt: 1.0 / 60.0, carry: &maxCarry, scale: 2.0)
    maxTotal += n
    live = min(MagicVfxCore.liveCap(scale: 2.0), live + n)
}
check(maxTotal > total, "MAX spawns more LIVE particles than 標準")
check(live <= 256, "MAX LIVE live count bounded")
check(MagicVfxCore.liveSpawn(power: 0, live: 0, dt: 0.016, carry: &maxCarry, scale: 2.0) == 0, "LIVE gate")
check(MagicVfxCore.liveSpawn(power: .nan, live: 0, dt: 0.016, carry: &maxCarry, scale: 2.0) == 0, "LIVE NaN power")
check(MagicVfxCore.liveSpawn(power: 1, live: 0, dt: .nan, carry: &maxCarry, scale: 2.0) == 0, "LIVE NaN dt")

// Mouth light: never above the cap, finite, off at zero power.
for effect in 0...5 {
    let off = MagicVfxCore.mouthGlow(effect: effect, power: 0, time: 1.2)
    check(off.intensity == 0, "glow off")
    for p in [0.05, 0.3, 0.6, 0.9, 1.0] {
        for step in 0...200 {
            let g = MagicVfxCore.mouthGlow(effect: effect, power: p, time: Double(step) * 0.01)
            check(g.intensity >= 0 && g.intensity <= MagicVfxCore.maxGlowIntensity, "bounded glow \(effect) \(p) \(step)")
            check(g.r.isFinite && g.g.isFinite && g.b.isFinite, "finite glow")
            for s in [0.5, 1.0, 1.5, 2.0] {
                let gs = MagicVfxCore.mouthGlow(effect: effect, power: p, time: Double(step) * 0.01, scale: s)
                check(gs.intensity >= 0 && gs.intensity <= MagicVfxCore.maxGlowIntensity, "bounded scaled glow \(effect) \(p) \(s)")
            }
        }
    }
    check(MagicVfxCore.mouthGlow(effect: effect, power: .nan, time: .nan).intensity == 0, "nan power")
    let weird = MagicVfxCore.mouthGlow(effect: effect, power: 1, time: .nan)
    check(weird.intensity.isFinite && weird.intensity <= MagicVfxCore.maxGlowIntensity, "nan time")
    let maxedGlow = MagicVfxCore.mouthGlow(effect: effect, power: 1, time: 0.42, scale: 2.0)
    check(maxedGlow.intensity >= MagicVfxCore.mouthGlow(effect: effect, power: 1, time: 0.42, scale: 1.0).intensity, "MAX glow >= 標準 glow \(effect)")
}
let fire = MagicVfxCore.mouthGlow(effect: 2, power: 1, time: 0.42)
check(fire.r > fire.g && fire.g > fire.b, "fire glow is warm orange")
let water = MagicVfxCore.mouthGlow(effect: 4, power: 1, time: 0.42)
check(water.b > water.g && water.g > water.r, "water glow is cool blue-white")
let wind = MagicVfxCore.mouthGlow(effect: 0, power: 1, time: 0.42)
check(wind.b >= wind.g && wind.g > wind.r, "wind glow is pale cyan")
check(MagicVfxCore.mouthGlow(effect: 2, power: 0.9, time: 0.3).intensity
      < MagicVfxCore.mouthGlow(effect: 2, power: 1.0, time: 0.3).intensity, "glow follows power")
let samples = (0..<200).map { MagicVfxCore.mouthGlow(effect: 2, power: 1, time: Double($0) * 0.005).intensity }
let mean = samples.reduce(0, +) / Double(samples.count)
check(samples.min()! < mean * 0.96 && samples.max()! > mean * 1.04, "fire glow pulses")
check(MagicVfxCore.maxGlowIntensity <= 650 * 0.15, "light stays far below the clipping 650")
check(MagicVfxCore.mouthGlow(effect: 2, power: 1, time: 0.42).intensity < 650 * 0.15, "fire glow far below the old 650")

// No.038 モデル調整: scale 0.4–2.5, pitch -45…+45, yaw wrap, pitch sign conventions.
check(MagicModelAdjust.scaleMin == 0.4 && MagicModelAdjust.scaleMax == 2.5 && MagicModelAdjust.scaleDefault == 1.0, "model scale range")
check(MagicModelAdjust.pitchMin == -45 && MagicModelAdjust.pitchMax == 45 && MagicModelAdjust.pitchDefault == 0, "pitch range")
check(MagicModelAdjust.liveScale(.nan) == 1.0 && MagicModelAdjust.liveScale(9) == 2.5 && MagicModelAdjust.liveScale(0) == 0.4, "model scale clamp")
check(MagicModelAdjust.arScale(.nan) == 1.0 && MagicModelAdjust.arScale(9) == 5.0 && MagicModelAdjust.arScale(0) == 0.1, "AR scale clamp keeps 0.1–5")
check(MagicModelAdjust.pitch(.nan) == 0 && MagicModelAdjust.pitch(90) == 45 && MagicModelAdjust.pitch(-90) == -45, "pitch clamp")
check(abs(MagicModelAdjust.arPitchAngle(45) - Double.pi / 4) < 1e-9, "AR up pitch is +Z rotation")
check(MagicModelAdjust.livePitchXDegrees(45) == -45, "LIVE up pitch is negative X rotation")
check(MagicModelAdjust.yaw(181) == -179 && MagicModelAdjust.yaw(-181) == 179 && MagicModelAdjust.yaw(.nan) == 0, "yaw wrap")
check(MagicModelAdjust.liveYaw(custom: 170, shared: 20) == -170, "custom + shared yaw wrap")
// 2D fallback: positive pitch lifts the head on both mirrored sides.
let upRight = MagicModelAdjust.liveFallbackPoint(x: 0.6, y: -0.35, flip: false, pitchDeg: 45)
let upLeft = MagicModelAdjust.liveFallbackPoint(x: -0.6, y: -0.35, flip: true, pitchDeg: 45)
let flatRight = MagicModelAdjust.liveFallbackPoint(x: 0.6, y: -0.35, flip: false, pitchDeg: 0)
check(upRight.y < flatRight.y && abs(upRight.x - flatRight.x) > 0.1, "fallback head lifts on 上向き")
check(abs(upRight.y - upLeft.y) < 1e-9 && abs(upRight.x + upLeft.x) < 1e-9, "fallback mirror symmetric")
check(MagicModelAdjust.storageScale == "magic.modelScale" && MagicModelAdjust.storagePitch == "magic.modelPitch"
      && MagicModelAdjust.storageYaw == "magic.modelYaw" && MagicModelAdjust.storageVfxPower == "magic.vfxPower", "storage keys")

// No.039: fire parity with LIVE MAGIC — the fire halo layer and the LIVE glow numbers.
check(MagicVfxCore.fireLayers.contains { $0.name == "halo" }, "fire has the halo glow layer")
check(MagicVfxCore.fireGlowRadius == 2.15 && MagicVfxCore.fireGlowGrowth == 2.3
      && MagicVfxCore.fireGlowStrength == 0.54 && MagicVfxCore.fireGlowCore == 0.50, "LIVE glow numbers shared")
check(MagicVfxCore.fireGlowRGB.r == 1.00 && MagicVfxCore.fireGlowRGB.g == 0.56 && MagicVfxCore.fireGlowRGB.b == 0.16,
      "fire glow is the LIVE warm orange")
check(MagicVfxCore.fireFlameGainLayer(2, "flame") && MagicVfxCore.fireFlameGainLayer(2, "halo"), "fire flame/halo take 炎の大きさ")
for (effect, name) in [(2, "core"), (2, "smoke"), (2, "sparks"), (4, "jet"), (0, "ribbons"), (1, "film")] {
    check(!MagicVfxCore.fireFlameGainLayer(effect, name), "no flame gain on \(effect) \(name)")
}
// Fire at MAX (density 1.6×) stays inside the bounded live budget with the halo layer.
check(MagicVfxCore.liveCount(2, power: 1, scale: 2.0) <= MagicVfxCore.liveCap, "fire MAX incl. halo under liveCap")
check(MagicVfxCore.liveCount(2, power: 1, scale: 1.0) <= MagicVfxCore.liveCap, "fire 標準 incl. halo under liveCap")
check(MagicVfxCore.liveCount(0, power: 1, scale: 2.0) <= MagicVfxCore.liveCap
      && MagicVfxCore.liveCount(1, power: 1, scale: 2.0) <= MagicVfxCore.liveCap
      && MagicVfxCore.liveCount(3, power: 1, scale: 2.0) <= MagicVfxCore.liveCap
      && MagicVfxCore.liveCount(4, power: 1, scale: 2.0) <= MagicVfxCore.liveCap
      && MagicVfxCore.liveCount(5, power: 1, scale: 2.0) <= MagicVfxCore.liveCap, "other five MAX under liveCap")

// No.039: AR orientation — the sliders and drags must actually turn the model.
func close(_ a: Double, _ b: Double, _ eps: Double = 1e-9) -> Bool { abs(a - b) < eps }
let q0 = MagicModelAdjust.arOrientation(yawRadians: 0, pitchDeg: 0)
check(close(q0.x, 0) && close(q0.y, 0) && close(q0.z, 0) && close(q0.w, 1), "identity orientation")
for (yawDeg, pitchDeg) in [(0.0, 0.0), (30.0, 0.0), (-75.0, 0.0), (0.0, 45.0), (0.0, -45.0), (120.0, 20.0), (-170.0, -35.0)] {
    let q = MagicModelAdjust.arOrientation(yawRadians: yawDeg * .pi / 180, pitchDeg: pitchDeg)
    let norm = sqrt(q.x * q.x + q.y * q.y + q.z * q.z + q.w * q.w)
    check(close(norm, 1, 1e-9), "unit quaternion \(yawDeg) \(pitchDeg)")
    // Rotate the local +X by the quaternion and compare with arForward (same rotation).
    let vx = q.w * q.w + q.x * q.x - q.y * q.y - q.z * q.z
    let vy = 2 * (q.x * q.y + q.w * q.z)
    let vz = 2 * (q.x * q.z - q.w * q.y)
    let f = MagicModelAdjust.arForward(yawRadians: yawDeg * .pi / 180, pitchDeg: pitchDeg)
    check(close(vx, f.x, 1e-9) && close(vy, f.y, 1e-9) && close(vz, f.z, 1e-9), "quaternion agrees with forward \(yawDeg) \(pitchDeg)")
}
// Yaw turns the creature; pitch lifts (positive) / drops (negative) its mouth forward.
let fwdFlat = MagicModelAdjust.arForward(yawRadians: 0, pitchDeg: 0)
check(close(fwdFlat.x, 1) && close(fwdFlat.y, 0) && close(fwdFlat.z, 0), "forward is local +X")
let fwdYaw = MagicModelAdjust.arForward(yawRadians: Double.pi / 2, pitchDeg: 0)
check(abs(fwdYaw.x) < 1e-9 && abs(fwdYaw.z + 1) < 1e-9, "yaw 90° turns forward to -Z")
let yawStep = MagicModelAdjust.arForward(yawRadians: 30 * .pi / 180, pitchDeg: 0)
check(yawStep.z < -0.4 && yawStep.x > 0.8, "yaw slider visibly changes the aim")
let up = MagicModelAdjust.arForward(yawRadians: 0, pitchDeg: 45)
let down = MagicModelAdjust.arForward(yawRadians: 0, pitchDeg: -45)
check(close(up.y, sqrt(0.5)) && close(down.y, -sqrt(0.5)), "pitch ±45° lifts / drops the aim")
// Default placement: anchor yaw turns the creature's +X back at the camera (camera at +Z of the anchor).
let anchorYaw = -Double.pi / 2
let facing = MagicModelAdjust.arWorldForward(anchorYawRadians: anchorYaw, yawRadians: 0, pitchDeg: 0)
check(close(facing.x, 0, 1e-9) && close(facing.y, 0, 1e-9) && close(facing.z, 1, 1e-9), "placed creature faces the camera")
let turned = MagicModelAdjust.arWorldForward(anchorYawRadians: anchorYaw, yawRadians: 30 * .pi / 180, pitchDeg: 0)
check(abs(turned.x - facing.x) > 0.2, "slider yaw turns the placed creature")
// Drag: horizontal travel turns yaw, upward travel lifts pitch; both clamp / wrap safely.
check(MagicModelAdjust.dragYaw(startYawDeg: 0, deltaX: 100) == 45, "drag right 100 pt = +45°")
check(MagicModelAdjust.dragYaw(startYawDeg: 170, deltaX: 100) == -145, "drag yaw wraps")
check(MagicModelAdjust.dragYaw(startYawDeg: 10, deltaX: .nan) == 10, "drag yaw NaN safe")
let dragUp = MagicModelAdjust.dragPitch(startPitchDeg: 0, deltaY: -100)
let dragDown = MagicModelAdjust.dragPitch(startPitchDeg: 0, deltaY: 100)
check(dragUp == 20 && dragDown == -20, "drag up lifts pitch, drag down drops it")
check(MagicModelAdjust.dragPitch(startPitchDeg: 0, deltaY: -10000) == 45
      && MagicModelAdjust.dragPitch(startPitchDeg: 0, deltaY: 10000) == -45, "drag pitch clamps ±45°")
check(MagicModelAdjust.dragPitch(startPitchDeg: 5, deltaY: .nan) == 5, "drag pitch NaN safe")
// 自由方向: the slider yaw drives the aim immediately; 人物を狙う hands it to the tracker.
check(close(MagicModelAdjust.freeAimYaw(faceMode: false, trackedYaw: 1.234, sliderYawDeg: 30), 30 * .pi / 180),
      "free mode aim follows the yaw slider")
check(close(MagicModelAdjust.freeAimYaw(faceMode: false, trackedYaw: 99, sliderYawDeg: -90), -.pi / 2),
      "free mode ignores the tracked yaw")
check(close(MagicModelAdjust.freeAimYaw(faceMode: true, trackedYaw: 1.234, sliderYawDeg: 30), 1.234),
      "face mode keeps the tracked yaw")
check(MagicModelAdjust.freeAimYaw(faceMode: false, trackedYaw: 0, sliderYawDeg: .nan) == 0, "free aim NaN safe")

// No.040: AR fire coverage guard — the fire layers take a bounded 迫力 × 炎の大きさ gain so the
// additive plume at ~1 m from the lens no longer fills the camera view at MAX 200%.
check(MagicVfxCore.fireSizeSlope == 0.30 && MagicVfxCore.fireFlameSlope == 0.30
      && MagicVfxCore.fireHaloGain == 0.60 && MagicVfxCore.fireMaxSizeGain == 1.70
      && MagicVfxCore.fireHaloOpacity == 0.60, "No.040 guard constants")
// MAX 200% + T-Rex 標準 (flame 1.80): 1.30 × 1.24 = 1.612 (Build 23 was 2.00 × 1.80 = 3.60).
let gFlameMax = MagicVfxCore.fireLayerGain(effect: 2, name: "flame", scale: 2.0, flame: 1.80)
check(close(gFlameMax, 1.612, 1e-9), "MAX + T-Rex flame gain is 1.612")
check(gFlameMax < 3.60 / 2 && gFlameMax <= MagicVfxCore.fireMaxSizeGain, "MAX + T-Rex flame gain is under half of Build 23")
check(close(MagicVfxCore.fireLayerGain(effect: 2, name: "flame", scale: 2.0, flame: 1.0), 1.30, 1e-9), "MAX + dragon flame gain is 1.30")
check(close(MagicVfxCore.fireLayerGain(effect: 2, name: "flame", scale: 1.0, flame: 1.0), 1.0, 1e-9), "標準 + dragon flame gain is 1.0")
check(close(MagicVfxCore.fireLayerGain(effect: 2, name: "flame", scale: 2.0, flame: 2.34), MagicVfxCore.fireMaxSizeGain, 1e-9), "大 T-Rex at MAX clamps to fireMaxSizeGain")
check(MagicVfxCore.fireLayerGain(effect: 2, name: "flame", scale: 2.0, flame: 0.64) < gFlameMax, "小 flame is smaller")
// Halo follows the flame gain × fireHaloGain: 0.967 at MAX + T-Rex, 0.60 for the dragon.
check(close(MagicVfxCore.fireLayerGain(effect: 2, name: "halo", scale: 2.0, flame: 1.80), 1.612 * 0.60, 1e-9), "halo gain is 0.60 × the flame gain")
check(close(MagicVfxCore.fireLayerGain(effect: 2, name: "halo", scale: 1.0, flame: 1.0), 0.60, 1e-9), "halo gain at 標準 dragon is 0.60")
// Monotonic in both controls across the slider range and the 小/標準/大 steps.
for s in stride(from: 0.5, through: 2.0, by: 0.25) {
    let lo = MagicVfxCore.fireLayerGain(effect: 2, name: "flame", scale: s, flame: 1.80)
    check(lo >= 0.5 && lo <= MagicVfxCore.fireMaxSizeGain, "guard stays in range at \(s)")
    if s + 0.25 <= 2.0 {
        check(MagicVfxCore.fireLayerGain(effect: 2, name: "flame", scale: s + 0.25, flame: 1.80) >= lo, "迫力 monotonic at \(s)")
    }
}
let steps: [Double] = [0.80 * 1.8, 1.00 * 1.8, 1.30 * 1.8]
let gains = steps.map { MagicVfxCore.fireLayerGain(effect: 2, name: "flame", scale: 2.0, flame: $0) }
check(gains[0] < gains[1] && gains[1] < gains[2], "炎の大きさ 小<標準<大 at MAX")
// Only the fire's flame + halo take the gain; every other layer and spell stays 1.
for (effect, name) in [(2, "core"), (2, "smoke"), (2, "sparks"), (0, "ribbons"), (1, "film"), (3, "shards"), (4, "jet"), (5, "petals")] {
    check(MagicVfxCore.fireLayerGain(effect: effect, name: name, scale: 2.0, flame: 1.80) == 1, "no coverage guard on \(effect) \(name)")
}
check(MagicVfxCore.fireLayerGain(effect: 2, name: "flame", scale: .nan, flame: .nan) == 1.30, "NaN falls back to MAX + dragon")
// The No.040 halo is lighter: 36/s × 0.42 s → 24.2 live at MAX (was 43.2), opacity 60% of the LIVE a² fade.
let halo = MagicVfxCore.fireLayers.first { $0.name == "halo" }
check(halo?.birthRate == 36 && halo?.lifeSpan == 0.42, "halo layer is lighter")
check(close(MagicVfxCore.liveCount(2, power: 1, scale: 2.0), 241.95, 0.1), "fire MAX live count ~242")
check(MagicVfxCore.liveCount(2, power: 1, scale: 2.0) <= MagicVfxCore.liveCap, "fire MAX under liveCap")
for f in [0.0, 0.35, 0.72] {
    let liveFade = MagicVfxCore.fireGlowStrength * pow(1 - f, 2)
    let arFade = liveFade * MagicVfxCore.fireHaloOpacity
    check(arFade < liveFade && arFade > 0, "halo opacity stays below the LIVE fade at \(f)")
}
check(close(0.54 * 0.60, 0.324, 1e-9) && close(0.23 * 0.60, 0.138, 1e-9) && close(0.04 * 0.60, 0.024, 1e-9), "No.040 halo opacity numbers")

// No.041: 顔の向き (head / neck) direct hand control shared by LIVE and AR.
check(MagicModelAdjust.headYawMin == -45 && MagicModelAdjust.headYawMax == 45
      && MagicModelAdjust.headPitchMin == -20 && MagicModelAdjust.headPitchMax == 20,
      "No.041 head limits: ±45° yaw, ±20° pitch")
check(MagicModelAdjust.clampHeadYaw(99) == 45 && MagicModelAdjust.clampHeadYaw(-99) == -45
      && MagicModelAdjust.clampHeadPitch(99) == 20 && MagicModelAdjust.clampHeadPitch(-99) == -20,
      "head clamp closes the range")
check(MagicModelAdjust.clampHeadYaw(.nan) == 0 && MagicModelAdjust.clampHeadPitch(.nan) == 0,
      "head clamp NaN safe")
check(MagicModelAdjust.headDragYaw(startDeg: 0, deltaX: 100) > 0
      && MagicModelAdjust.headDragYaw(startDeg: 0, deltaX: -100) < 0,
      "head drag right turns right, left turns left")
check(MagicModelAdjust.headDragPitch(startDeg: 0, deltaY: -100) == 20
      && MagicModelAdjust.headDragPitch(startDeg: 0, deltaY: 100) == -20,
      "head drag up looks up, down looks down")
check(MagicModelAdjust.headDragYaw(startDeg: 0, deltaX: .nan) == 0
      && MagicModelAdjust.headDragPitch(startDeg: 0, deltaY: .nan) == 0, "head drag NaN safe")
check(MagicModelAdjust.headDragYaw(startDeg: 0, deltaX: 10000) == 45, "head yaw drag clamps at 45°")
let headCue = MagicModelAdjust.headCue(yawDeg: 30, pitchDeg: 10)
check(headCue.headYaw == 30 && close(headCue.neckYaw, 30 * 0.38, 1e-9),
      "head cue shares 38% into the neck (yaw)")
check(headCue.headPitch == -10 && close(headCue.neckPitch, -10 * 0.38, 1e-9),
      "head cue negates 上向き for the bone right axis and shares 38% into the neck")
check(MagicModelAdjust.headNeckShare == 0.38, "head neck share matches CreatureStageCore.neckShare")
// AR emitter: the particle emitting direction (+X) turned by arOrientation lands on the head aim.
let straightAim = MagicModelAdjust.arEmitterAim(directionX: 1, directionY: 0, directionZ: 0)
check(close(straightAim.yawRadians, 0) && close(straightAim.pitchDeg, 0), "straight aim keeps the emitter at rest")
for (dx, dy, dz) in [(0.0, 0.0, -1.0), (0.0, 0.5, -0.8660254), (0.5, -0.25, 0.8291562), (0.7071068, 0.0, 0.7071068)] {
    let pair = MagicModelAdjust.arEmitterAim(directionX: dx, directionY: dy, directionZ: dz)
    let f = MagicModelAdjust.arForward(yawRadians: pair.yawRadians, pitchDeg: pair.pitchDeg)
    check(close(f.x, dx, 1e-5) && close(f.y, dy, 1e-5) && close(f.z, dz, 1e-5),
          "emitter aim round-trips through arForward (\(dx),\(dy),\(dz))")
}
let zeroAim = MagicModelAdjust.arEmitterAim(directionX: 0, directionY: 0, directionZ: 0)
check(zeroAim.yawRadians == 0 && zeroAim.pitchDeg == 0, "zero direction falls back to straight")
check(MagicModelAdjust.arEmitterAim(directionX: .nan, directionY: 0, directionZ: 0).yawRadians == 0, "aim NaN safe")
// No.044: 自動モード (AutoShowCore) — natural look-around, windup → strike → exhale cycle, timings.
check(AutoShowCore.timing(0) == 0 && AutoShowCore.timing(3) == 3 && AutoShowCore.timing(5) == 5
      && AutoShowCore.timing(4) == 0 && AutoShowCore.timing(-7) == 0,
      "No.044 timings are 手動 / 3秒ごと / 5秒ごと only")
check(AutoShowCore.timingOptions == [0, 3, 5] && AutoShowCore.defaultTiming == 3
      && AutoShowCore.storageMode == "magic.autoMode" && AutoShowCore.storageTiming == "magic.autoTiming",
      "No.044 storage keys / options / default timing")
check(AutoShowCore.fireLead == 0.55 && AutoShowCore.windupSeconds == 0.55 && AutoShowCore.burstSeconds == 1.75
      && AutoShowCore.burstSecondsLong == 2.45
      && AutoShowCore.burstDuration(timing: 3) == 1.75 && AutoShowCore.burstDuration(timing: 5) == 2.45
      && AutoShowCore.castLevel > 0.75 && AutoShowCore.castLevel <= 1,
      "No.044/045 fire lead / windup / burst (3 s 1.75 s, 5 s 2.45 s) / cast level")
// 手動 timing: the head still moves naturally but never fires by itself.
var manualMaxPower = 0.0
var manualMinYaw = 0.0, manualMaxYaw = 0.0
for i in 0..<1200 {
    let t = Double(i) / 30.0
    let c = AutoShowCore.cue(time: t, fireTime: t, timing: 0)
    manualMaxPower = max(manualMaxPower, c.power)
    manualMinYaw = min(manualMinYaw, c.headYaw); manualMaxYaw = max(manualMaxYaw, c.headYaw)
}
check(manualMaxPower == 0, "手動 timing never auto-fires")
check(manualMinYaw < -10 && manualMaxYaw > 10, "the head still looks around at 手動 timing")
// 3秒ごと / 5秒ごと: one burst per period at castLevel, starting at each cycle boundary.
func burstStats(timing: Int, seconds: Double) -> (count: Int, peak: Double, start: [Double]) {
    var count = 0, peak = 0.0, on = false, start: [Double] = []
    let dt = 0.01
    for i in 0..<Int(seconds / dt) {
        let t = Double(i) * dt
        let p = AutoShowCore.cue(time: t, fireTime: t, timing: timing).power
        peak = max(peak, p)
        if p > 0.025 && !on { on = true; count += 1; start.append(t) }
        if p <= 0.025 { on = false }
    }
    return (count, peak, start)
}
let b3 = burstStats(timing: 3, seconds: 12.0)
check(b3.count == 4, "3秒ごと fires once every 3 s (12 s → 4 bursts)")
check(abs(b3.peak - AutoShowCore.castLevel) < 0.01, "3秒ごと peak power is castLevel")
check(abs(b3.start.first ?? -1) < 0.05, "3秒ごと fires right at the cycle start")
for k in 1..<b3.start.count { check(abs((b3.start[k] - b3.start[k - 1]) - 3.0) < 0.03, "3秒ごと interval #\(k) = 3 s") }
let b5 = burstStats(timing: 5, seconds: 15.0)
check(b5.count == 3, "5秒ごと fires once every 5 s (15 s → 3 bursts)")
for k in 1..<b5.start.count { check(abs((b5.start[k] - b5.start[k - 1]) - 5.0) < 0.03, "5秒ごと interval #\(k) = 5 s") }
// No.045: exhale (power > 0.025) is longer — 3秒ごと ≈1.75 s, 5秒ごと ≈2.45 s — and the natural
// look-around gap before the next windup is kept.
func exhaleStats(timing: Int) -> (burst: Double, gap: Double) {
    let dt = 0.01
    let period = Double(timing)
    var first = -1.0, last = -1.0
    for i in 0..<Int(period / dt) {
        let t = Double(i) * dt
        let p = AutoShowCore.cue(time: t, fireTime: t, timing: timing).power
        if p > 0.025 { if first < 0 { first = t }; last = t }
    }
    let on = last - first + dt
    return (on, period - on - AutoShowCore.windupSeconds)
}
let e3 = exhaleStats(timing: 3), e5 = exhaleStats(timing: 5)
check(e3.burst >= 1.70 && e3.burst <= 1.85, "3秒ごと exhale is ~1.75 s (measured \(e3.burst))") 
check(e5.burst >= 2.35 && e5.burst <= 2.60, "5秒ごと exhale is ~2.45 s (measured \(e5.burst))")
check(e3.gap >= 0.5 && e5.gap >= 1.5, "look-around gap kept before windup (3 s gap \(e3.gap), 5 s gap \(e5.gap))")
let midExhale = AutoShowCore.cue(time: 2.0, fireTime: 1.0, timing: 3)
check(midExhale.power > AutoShowCore.castLevel * 0.95 && midExhale.headYaw > 3,
      "head keeps aiming through the whole long exhale")
var worstJump5 = 0.0
var prevCue5 = AutoShowCore.cue(time: 0, fireTime: 0, timing: 5)
for i in 1...500 {
    let u = Double(i) * 0.01
    let c = AutoShowCore.cue(time: 0, fireTime: u, timing: 5)
    worstJump5 = max(worstJump5, abs(c.headYaw - prevCue5.headYaw))
    worstJump5 = max(worstJump5, abs(c.headPitch - prevCue5.headPitch) * 3)
    prevCue5 = c
}
check(worstJump5 < 3.0, "5秒ごと cycle is continuous (wrap included), worst jump \(worstJump5)")
// Windup: pull aside / up with no power; strike: swing toward the fire direction while exhaling.
let windupCue = AutoShowCore.cue(time: 2.0, fireTime: 3.0 - 0.05, timing: 3)
check(windupCue.power == 0 && windupCue.headYaw < -8 && windupCue.headPitch > 2,
      "windup pulls the head aside / up with no power")
let strikeCue = AutoShowCore.cue(time: 2.0, fireTime: 0.30, timing: 3)
check(strikeCue.power > 0.5 && strikeCue.headYaw > 3 && strikeCue.headPitch < -1,
      "strike turns toward the aim while exhaling")
// 録画直後: fireTime = now − (recordStart + fireLead) starts the windup at once and the first
// burst is in full swing at fireLead (0.55 s).
let leadStart = AutoShowCore.cue(time: 0, fireTime: -AutoShowCore.fireLead + 0.10, timing: 3)
let leadWindup = AutoShowCore.cue(time: 0, fireTime: -0.05, timing: 3)
let leadBurst = AutoShowCore.cue(time: 0, fireTime: 0.30, timing: 3)
check(leadStart.power == 0 && leadStart.headYaw < AutoShowCore.idleYaw(at: 0), "windup starts with the recording")
check(leadWindup.power == 0 && leadWindup.headYaw < -8 && leadWindup.headPitch > 2,
      "windup is at its windup pose just before the first burst")
check(leadBurst.power > AutoShowCore.castLevel * 0.9, "first burst is in full swing ~0.55 s after recording")
// Continuity: no jump over 3° per 0.01 s across the whole 3 s cycle (wrap included).
var worstJump = 0.0
var prevCue = AutoShowCore.cue(time: 0, fireTime: 0, timing: 3)
for i in 1...300 {
    let u = Double(i) * 0.01
    let c = AutoShowCore.cue(time: 0, fireTime: u, timing: 3)
    worstJump = max(worstJump, abs(c.headYaw - prevCue.headYaw))
    worstJump = max(worstJump, abs(c.headPitch - prevCue.headPitch) * 3)
    prevCue = c
}
check(worstJump < 3.0, "cycle is continuous (wrap included), worst jump \(worstJump)")
// Bounds: head idle stays inside ±(idleYaw+idleYawSecond), breath in −1…1, tilt in ±imageTilt.
var maxIdleYaw = 0.0, maxBreath = 0.0, maxTilt = 0.0, maxBody = 0.0
for i in 0..<900 {
    let t = Double(i) / 30.0
    let c = AutoShowCore.cue(time: t, fireTime: t, timing: 0)
    maxIdleYaw = max(maxIdleYaw, abs(c.headYaw))
    maxBreath = max(maxBreath, abs(c.breath))
    maxTilt = max(maxTilt, abs(c.tilt))
    maxBody = max(maxBody, abs(c.bodyYaw))
}
check(maxIdleYaw <= AutoShowCore.idleYaw + AutoShowCore.idleYawSecond + 1e-9, "idle look-around stays bounded")
check(maxBreath <= 1 && maxTilt <= AutoShowCore.imageTilt + 1e-9 && maxBody <= AutoShowCore.bodyYaw + 1e-9,
      "breath / tilt / body sway stay bounded")
// autoHeadCue mirrors headCue: clamped ±24/±12, 上向き positive → negated bone pitch, 38% neck.
let ac = MagicModelAdjust.autoHeadCue(yawDeg: 40, pitchDeg: 30)
check(ac.headYaw == 24 && ac.headPitch == -12 && close(ac.neckYaw, 24 * 0.38) && close(ac.neckPitch, -12 * 0.38),
      "autoHeadCue clamps and shares the neck like headCue")
let acZero = MagicModelAdjust.autoHeadCue(yawDeg: .nan, pitchDeg: .nan)
check(acZero.headYaw == 0 && acZero.headPitch == 0, "autoHeadCue NaN safe")
check(MagicModelAdjust.clampAutoCombined(100, limit: 72) == 72
      && MagicModelAdjust.clampAutoCombined(-100, limit: 72) == -72
      && MagicModelAdjust.clampAutoCombined(.nan, limit: 72) == 0,
      "combined auto cue clamp")
// No.044: 魔法の大きさ（太さ） for all six spells — fire keeps FlameStyle, other five take the step.
check(SpellStyle.shown(-1) == 1 && SpellStyle.shown(0) == 0 && SpellStyle.shown(2) == 2 && SpellStyle.shown(9) == 1,
      "SpellStyle level normalisation")
for e in 0...5 {
    check(SpellStyle.nonFireScale(level: 1, effect: e) == 1.0, "標準 leaves spell \(e) unchanged")
}
check(SpellStyle.nonFireScale(level: 0, effect: 0) == 0.80 && SpellStyle.nonFireScale(level: 2, effect: 4) == 1.30,
      "小/大 thin or thicken the other five spells")
check(SpellStyle.nonFireScale(level: 2, effect: 2) == 1.0 && SpellStyle.nonFireScale(level: 0, effect: 2) == 1.0,
      "fire is never doubled (its FlameStyle table carries 炎の大きさ)")
check(SpellStyle.scale(level: 2, effect: 2, flame: 1.8) == 1.8 && SpellStyle.scale(level: 2, effect: 1, flame: 1.8) == 1.30,
      "SpellStyle.scale: fire = flame, others = step")
// No.045: compact lighter settings panel + 👀 viewing-mode mini controls.
check(SettingsPanelLayout.maxHeightFactor == 0.40
      && SettingsPanelLayout.maxHeightFactor < SettingsPanelLayout.previousLiveHeightFactor
      && SettingsPanelLayout.maxHeightFactor < SettingsPanelLayout.previousARHeightFactor,
      "No.045 settings panel is capped below the Build 28 LIVE 0.58 / AR 0.62 heights")
check(abs(SettingsPanelLayout.maxHeight(screenHeight: 852) - 340.8) < 0.001
      && SettingsPanelLayout.clearShare >= 0.6
      && SettingsPanelLayout.maxHeight(screenHeight: 0) == 0
      && SettingsPanelLayout.maxHeight(screenHeight: .nan) == 0,
      "852 pt screen keeps 60% clear above the capped settings panel")
check(SettingsPanelLayout.glassOpacity >= 0.6 && SettingsPanelLayout.glassOpacity <= 0.8
      && SettingsPanelLayout.glassOpacity < 1.0,
      "settings glass is lighter than the opaque material and still readable")
check(EyeModeControls.buttonSize == 40 && EyeModeControls.buttonSize >= 38 && EyeModeControls.buttonSize <= 42
      && EyeModeControls.spacing == 8 && EyeModeControls.tapCastSeconds == 0.8,
      "No.045 eye-mode buttons are 40 pt with a 0.8 s tap cast")
for e in 0...5 {
    let a = SpellStyle.scale(level: 0, effect: e, flame: 0.8)
    let b = SpellStyle.scale(level: 1, effect: e, flame: 1.0)
    let c = SpellStyle.scale(level: 2, effect: e, flame: 1.3)
    check(a < b && b < c, "spell \(e) is monotonic 小 < 標準 < 大")
}
// No.046: 長押し移動 + 口先ノズル (Build 30).
// LiveStageMove: clamp, drag offset (no jump at grab) and the screen-plane world offset.
check(LiveStageMove.longPressSeconds >= 0.35 && LiveStageMove.longPressSeconds <= 0.45
      && LiveStageMove.dragThresholdPoints == 10,
      "No.046 long-press grab is 0.40 s and keeps the 10 pt rotate threshold")
check(LiveStageMove.clampX(999, viewWidth: 393) == 393 * 0.42
      && LiveStageMove.clampX(-999, viewWidth: 393) == -393 * 0.42
      && LiveStageMove.clampY(999, viewHeight: 852) == 852 * 0.30
      && LiveStageMove.clampX(.nan, viewWidth: 393) == 0
      && LiveStageMove.clampY(.nan, viewHeight: 852) == 0
      && LiveStageMove.clampX(10, viewWidth: 0) == 0,
      "No.046 offset clamps to 42% width / 30% height and is NaN safe")
let grab = LiveStageMove.offset(startX: 12, startY: -8, translationX: 60, translationY: 30,
                                anchorX: 5, anchorY: 4, viewWidth: 393, viewHeight: 852)
check(close(grab.x, 12 + 55) && close(grab.y, -8 + 26),
      "No.046 offset = start + (translation - anchor): no jump when the hold is recognised")
let clampedGrab = LiveStageMove.offset(startX: 0, startY: 0, translationX: 5000, translationY: -5000,
                                       anchorX: 0, anchorY: 0, viewWidth: 393, viewHeight: 852)
check(clampedGrab.x == 393 * 0.42 && clampedGrab.y == -852 * 0.30,
      "No.046 a long drag stops at the clamp so the creature stays reachable")
// world offset: yaw 0 / pitch 0 → +x for right, −y for down (screen y grows downward)
let w0 = LiveStageMove.worldOffset(offsetX: 100, offsetY: 0, cameraYawDegrees: 0, cameraPitchDegrees: 0,
                                   cameraDistance: 4.2, fovDegrees: 42, viewHeight: 852)
let wpp = 2 * 4.2 * tan(42.0 * .pi / 360) / 852
check(close(w0.x, 100 * wpp) && close(w0.y, 0) && close(w0.z, 0),
      "No.046 worldOffset moves right along camera right at yaw 0")
let w1 = LiveStageMove.worldOffset(offsetX: 0, offsetY: 100, cameraYawDegrees: 0, cameraPitchDegrees: 0,
                                   cameraDistance: 4.2, fovDegrees: 42, viewHeight: 852)
check(close(w1.y, -100 * wpp) && close(w1.x, 0),
      "No.046 worldOffset moves down = camera up × (−1)")
let w90 = LiveStageMove.worldOffset(offsetX: 100, offsetY: 0, cameraYawDegrees: 90, cameraPitchDegrees: 0,
                                    cameraDistance: 4.2, fovDegrees: 42, viewHeight: 852)
check(close(w90.x, 0) && close(w90.z, -100 * wpp),
      "No.046 worldOffset turns with the framing camera yaw")
let wp = LiveStageMove.worldOffset(offsetX: 50, offsetY: 70, cameraYawDegrees: 22, cameraPitchDegrees: 8,
                                   cameraDistance: 4.2, fovDegrees: 42, viewHeight: 852)
check(close((wp.x * wp.x + wp.y * wp.y + wp.z * wp.z).squareRoot(), hypot(50.0, 70.0) * wpp),
      "No.046 worldOffset length is world-per-point × screen distance (pitch included)")
let wn = LiveStageMove.worldOffset(offsetX: .nan, offsetY: 0, cameraYawDegrees: 0, cameraPitchDegrees: 0,
                                   cameraDistance: 4.2, fovDegrees: 42, viewHeight: 852)
check(wn.x == 0 && wn.y == 0 && wn.z == 0
      && LiveStageMove.worldOffset(offsetX: 10, offsetY: 10, cameraYawDegrees: 0, cameraPitchDegrees: 0,
                                   cameraDistance: 4.2, fovDegrees: 42, viewHeight: 0).x == 0,
      "No.046 worldOffset is NaN / zero-size safe")
// FireNozzle: forward push + teardrop emergence + narrower ignition cone
check(FireNozzle.forwardPush(flame: 1.0) == 10 && close(FireNozzle.forwardPush(flame: 2.34), 19)
      && FireNozzle.forwardPush(flame: 99) == 19 && FireNozzle.forwardPush(flame: .nan) == 10,
      "No.046 forward push is 10 pt at 標準 and capped at 19 pt for T-Rex 大")
let pushed = FireNozzle.push(originX: 100, originY: 200, dirX: 0.6, dirY: -0.8, flame: 1.0)
check(close(pushed.x, 106) && close(pushed.y, 192),
      "No.046 push moves the ignition point along the mouth aim direction")
let pushedZero = FireNozzle.push(originX: 100, originY: 200, dirX: 0, dirY: 0, flame: 1.0)
check(pushedZero.x == 100 && pushedZero.y == 200, "No.046 head-on (zero direction) does not push")
check(FireNozzle.emergence(0) == FireNozzle.rootRadius && close(FireNozzle.emergence(1), 1)
      && close(FireNozzle.emergence(FireNozzle.widenEnd), 1)
      && FireNozzle.emergence(0.1) > FireNozzle.rootRadius && FireNozzle.emergence(0.1) < 0.6
      && FireNozzle.emergence(.nan) == 1,
      "No.046 nozzle emergence starts at rootRadius (0.20) and reaches full size downstream")
var prevE = -1.0
for i in 0...40 {
    let e = FireNozzle.emergence(Double(i) / 40)
    check(e >= prevE, "No.046 emergence is monotonic at \(i)/40")
    prevE = e
}
// Size comparison at the Build 29 worst case: T-Rex 大 (flame 2.34) + 迫力 200% on a 390×852 screen.
let flameBig = 2.34, powerCast = 0.82, vfx = 2.0
let sOld = 390 * 0.042 * (0.55 + 0.85 * powerCast) * flameBig * vfx
let sNew = sOld * FireNozzle.coneScale
let rootConeOldW = sOld * 1.0                        // k=0, old w = s·(1.0 + 0.5k)
let rootConeNewW = sNew * FireNozzle.coneWidthRoot   // k=0, new w = s·coneWidthRoot
let rootConeNewH = sNew * FireNozzle.coneHeightBase
let tipConeNewW = sNew * (FireNozzle.coneWidthRoot + 2 * FireNozzle.coneWidthStep)
check(rootConeNewW < rootConeOldW * 0.25,
      "No.046 T-Rex 大 MAX root ignition puff is < 25% of the Build 29 width (\(rootConeNewW) vs \(rootConeOldW))")
check(tipConeNewW > rootConeNewW && rootConeNewH > rootConeNewW,
      "No.046 ignition cone is a teardrop: taller than wide at the root and widening downstream")
let fullRadiusOld = 15 * (0.6 + powerCast) * vfx            // biggest spawn radius (rr max)
check(fullRadiusOld * FireNozzle.rootRadius < fullRadiusOld * 0.25
      && fullRadiusOld * FireNozzle.emergence(0.5) > fullRadiusOld * 0.8,
      "No.046 root particle radius is ~20% at the lips and back to full size downstream")
check(FireNozzle.glowScale == 0.5 && FireNozzle.glowScale > 0 && FireNozzle.glowScale < 1,
      "No.046 nozzle glow radius is half of Build 29 (halo stays on the flame, not over the face)")
// No.049: the imported (MY MAGIC CREATURE) stage reuses LiveStageMove.worldOffset with its own
// solver camera distance (e.g. the compact black dragon: 4.41) — same maths, yaw/pitch 0.
let wCustom = LiveStageMove.worldOffset(offsetX: 100, offsetY: 0, cameraYawDegrees: 0, cameraPitchDegrees: 0,
                                        cameraDistance: 4.41, fovDegrees: 42, viewHeight: 852)
let wppCustom = 2 * 4.41 * tan(42.0 * .pi / 360) / 852
check(close(wCustom.x, 100 * wppCustom) && close(wCustom.y, 0) && close(wCustom.z, 0),
      "No.049 custom stage offset uses LiveStageMove at the imported model's camera distance")
let wCustomY = LiveStageMove.worldOffset(offsetX: 0, offsetY: 60, cameraYawDegrees: 0, cameraPitchDegrees: 0,
                                          cameraDistance: 4.41, fovDegrees: 42, viewHeight: 852)
check(close(wCustomY.y, -60 * wppCustom) && close(wCustomY.x, 0) && close(wCustomY.z, 0),
      "No.049 custom stage offset moves up/down along camera up (negative screen y)")
print("VFX core Swift \(checks) PASS")
