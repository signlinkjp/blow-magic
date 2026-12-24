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
    2: ["core", "flame", "smoke", "sparks"],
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
check(MagicVfxCore.liveCap == 240, "liveCap raised to 240 for MAX")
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
print("VFX core Swift \(checks) PASS")
