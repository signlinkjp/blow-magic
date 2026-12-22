import Foundation

// No.037 desktop checks: the shared layer table and the bounded mouth light behind the AR
// fire / wind / water refresh (MagicVfxCore.swift). No SceneKit on this side — the renderer's
// contract is checked by tests/no037_vfx_contract.py and the real capture is on a device.
var checks = 0
func check(_ ok: Bool, _ msg: String) { if !ok { fatalError("FAIL " + msg) }; checks += 1 }

// Only wind (0), fire (2) and water (4) leave the sphere path.
check(MagicVfxCore.handles(0) && MagicVfxCore.handles(2) && MagicVfxCore.handles(4), "handled effects")
check(!MagicVfxCore.handles(1) && !MagicVfxCore.handles(3) && !MagicVfxCore.handles(5), "sphere effects untouched")
check(!MagicVfxCore.handles(-1) && !MagicVfxCore.handles(6), "out of range")
check(MagicVfxCore.effects == [0, 2, 4], "effect list")

// Four layers per effect, in the documented order.
let expected: [Int: [String]] = [
    0: ["ribbons", "rings", "mist", "debris"],
    2: ["core", "flame", "smoke", "sparks"],
    4: ["jet", "foam", "droplets", "mist"],
]
for (effect, names) in expected {
    let layers = MagicVfxCore.layers(effect)
    check(layers.map { $0.name } == names, "layer names \(effect)")
    check(layers.allSatisfy { $0.birthRate > 0 && $0.lifeSpan > 0 && $0.powerExponent > 0 }, "layer numbers \(effect)")
    check(MagicVfxCore.liveCount(effect, power: 1) <= MagicVfxCore.liveCap, "live cap \(effect)")
    check(MagicVfxCore.liveCount(effect, power: 0.5) < MagicVfxCore.liveCount(effect, power: 1), "power scales live \(effect)")
}
check(MagicVfxCore.layers(1).isEmpty && MagicVfxCore.layers(3).isEmpty && MagicVfxCore.layers(5).isEmpty, "sphere effects have no layers")

// Emission: off below the gate, clamped at full power, monotonic, safe for NaN.
for effect in MagicVfxCore.effects {
    for layer in MagicVfxCore.layers(effect) {
        check(MagicVfxCore.birthRate(layer, power: 0) == 0, "zero power")
        check(MagicVfxCore.birthRate(layer, power: 0.02) == 0, "gate")
        check(MagicVfxCore.birthRate(layer, power: 1.5) == layer.birthRate, "clamped")
        check(MagicVfxCore.birthRate(layer, power: 0.4) < MagicVfxCore.birthRate(layer, power: 0.9), "monotonic")
        check(MagicVfxCore.birthRate(layer, power: .nan) == 0, "nan power")
    }
}
let peakLive = MagicVfxCore.effects.map { MagicVfxCore.liveCount($0) }.max() ?? 0
check(peakLive <= 150, "steady-state live sprites per effect stay modest (got \(peakLive))")

// Mouth light: never above the cap, finite, off at zero power.
for effect in 0...5 {
    let off = MagicVfxCore.mouthGlow(effect: effect, power: 0, time: 1.2)
    check(off.intensity == 0, "glow off")
    for p in [0.05, 0.3, 0.6, 0.9, 1.0] {
        for step in 0...200 {
            let g = MagicVfxCore.mouthGlow(effect: effect, power: p, time: Double(step) * 0.01)
            check(g.intensity >= 0 && g.intensity <= MagicVfxCore.maxGlowIntensity, "bounded glow \(effect) \(p) \(step)")
            check(g.r.isFinite && g.g.isFinite && g.b.isFinite, "finite glow")
        }
    }
    check(MagicVfxCore.mouthGlow(effect: effect, power: .nan, time: .nan).intensity == 0, "nan power")
    let weird = MagicVfxCore.mouthGlow(effect: effect, power: 1, time: .nan)
    check(weird.intensity.isFinite && weird.intensity <= MagicVfxCore.maxGlowIntensity, "nan time")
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
// The old omni was 650 at full power and clipped the PBR facets; the refresh caps it far lower.
check(MagicVfxCore.maxGlowIntensity <= 650 * 0.15, "light stays far below the clipping 650")
check(MagicVfxCore.mouthGlow(effect: 2, power: 1, time: 0.42).intensity < 650 * 0.15, "fire glow far below the old 650")
print("VFX core Swift \(checks) PASS")
