import Foundation

// No.044 preview dump: samples the shipped AutoShowCore (MagicVfxCore.swift) at 30 fps so the
// desktop preview can chart the real numbers (no re-implementation in Python).
let fps = 30.0
func dump(timing: Int, seconds: Double) -> [[String: Double]] {
    var out: [[String: Double]] = []
    let n = Int(seconds * fps)
    for i in 0...n {
        let t = Double(i) / fps
        let c = AutoShowCore.cue(time: t, fireTime: t, timing: timing)
        out.append(["t": t, "power": c.power, "headYaw": c.headYaw, "headPitch": c.headPitch,
                    "bodyYaw": c.bodyYaw, "bodyPitch": c.bodyPitch, "breath": c.breath, "tilt": c.tilt])
    }
    return out
}

var spellScales: [String: [String: Double]] = [:]
let names = ["wind", "bubble", "fire", "ice", "water", "petals"]
for (e, name) in names.enumerated() {
    var row: [String: Double] = [:]
    for (level, tag) in [(0, "small"), (1, "standard"), (2, "large")] {
        // fire uses FlameStyle.scale (T-Rex 1.8 / dragon 1.0 base); the preview shows dragon (=1.0)
        // and the T-Rex flame as separate columns below.
        row[tag] = SpellStyle.scale(level: level, effect: e, flame: e == 2 ? FlameStyleValues.flameScale(level: level, creature: 1) : 1)
    }
    spellScales[name] = row
}
enum FlameStyleValues {
    static let steps: [Double] = [0.80, 1.00, 1.30]
    static func flameScale(level: Int, creature: Int) -> Double {
        let base = creature == 2 ? 1.80 : 1.0
        return steps[SpellStyle.shown(level)] * base
    }
}
var trexFire: [String: Double] = [:]
for (level, tag) in [(0, "small"), (1, "standard"), (2, "large")] {
    trexFire[tag] = FlameStyleValues.flameScale(level: level, creature: 2)
}

let payload: [String: Any] = [
    "fps": fps,
    "timing3": dump(timing: 3, seconds: 6.5),
    "timing5": dump(timing: 5, seconds: 11.0),
    "manual": dump(timing: 0, seconds: 6.5),
    "constants": ["fireLead": AutoShowCore.fireLead, "windupSeconds": AutoShowCore.windupSeconds,
                  "burstSeconds": AutoShowCore.burstSeconds, "castLevel": AutoShowCore.castLevel],
    "spellScales": spellScales,
    "trexFire": trexFire,
    "timingOptions": AutoShowCore.timingOptions,
]
let data = try! JSONSerialization.data(withJSONObject: payload, options: [])
FileHandle.standardOutput.write(data)
