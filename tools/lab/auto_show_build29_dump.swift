import Foundation

// No.045 preview dump: samples the shipped AutoShowCore (MagicVfxCore.swift) at 30 fps for the
// Build 29 before/after exhale chart, and rebuilds the Build 28 power envelope (burst 0.95 s) from
// its old constants so the "before" line is the real Build 28 curve, not a guess.
let fps = 30.0

func dump(timing: Int, seconds: Double) -> [[String: Double]] {
    var out: [[String: Double]] = []
    let n = Int(seconds * fps)
    for i in 0...n {
        let t = Double(i) / fps
        let c = AutoShowCore.cue(time: t, fireTime: t, timing: timing)
        out.append(["t": t, "power": c.power, "headYaw": c.headYaw, "headPitch": c.headPitch])
    }
    return out
}

/// Build 28 AutoShowCore power envelope (burstSeconds 0.95, settle 0.51→0.95, fade 0.65→0.95).
func beforePower(timing: Int, seconds: Double) -> [[String: Double]] {
    let oldBurst = 0.95
    var out: [[String: Double]] = []
    let n = Int(seconds * fps)
    for i in 0...n {
        let t = Double(i) / fps
        let u = t.truncatingRemainder(dividingBy: Double(timing))
        var p = 0.0
        if timing > 0 && u < oldBurst {
            p = AutoShowCore.castLevel * AutoShowCore.smoothstep(0, AutoShowCore.attackSeconds, u)
                * (1 - AutoShowCore.smoothstep(oldBurst - 0.30, oldBurst, u))
        }
        out.append(["t": t, "power": p])
    }
    return out
}

let payload: [String: Any] = [
    "fps": fps,
    "timing3": dump(timing: 3, seconds: 6.5),
    "timing5": dump(timing: 5, seconds: 11.0),
    "before3": beforePower(timing: 3, seconds: 6.5),
    "before5": beforePower(timing: 5, seconds: 11.0),
    "constants": ["fireLead": AutoShowCore.fireLead, "windupSeconds": AutoShowCore.windupSeconds,
                  "burstSeconds": AutoShowCore.burstSeconds, "burstSecondsLong": AutoShowCore.burstSecondsLong,
                  "castLevel": AutoShowCore.castLevel, "settleSeconds": AutoShowCore.settleSeconds,
                  "oldBurstSeconds": 0.95],
]
let data = try! JSONSerialization.data(withJSONObject: payload, options: [])
FileHandle.standardOutput.write(data)
