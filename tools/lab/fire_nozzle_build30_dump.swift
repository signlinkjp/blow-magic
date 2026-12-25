import Foundation

// No.046 (Build 30) nozzle dump: runs the real MagicVfxCore.FireNozzle / FlameStyle numbers for the
// LIVE fire before/after preview (tools/lab/ar_build30_nozzle_preview.py).
// Build with: swiftc ios/BlowMagic/MagicVfxCore.swift tools/lab/fire_nozzle_build30_dump.swift (main).
let screenW = 390.0, screenH = 852.0, power = 0.82

struct Case { let key: String; let label: String; let flame: Double; let vfx: Double }
let cases = [
    Case(key: "trex-big", label: "LIVE 恐竜 T-Rex・炎の大きさ 大・迫力 200%", flame: 1.30 * 1.80, vfx: 2.0),
    Case(key: "trex-std", label: "LIVE 恐竜 T-Rex・標準・迫力 200%", flame: 1.00 * 1.80, vfx: 2.0),
    Case(key: "dragon-std", label: "LIVE ドラゴン・標準・迫力 200%", flame: 1.00 * 1.00, vfx: 2.0),
]

var out: [[String: Any]] = []
for c in cases {
    let sizeMul = MagicVfxCore.sizeScale(c.vfx)
    let sOld = min(screenW, screenH) * 0.042 * (0.55 + 0.85 * power) * c.flame * sizeMul
    let sNew = sOld * FireNozzle.coneScale
    let push = FireNozzle.forwardPush(flame: c.flame)
    // particle spawn radius: CGFloat.random(in:7...15)*(0.6+strength)*sizeMul*spellMul(=1 for fire)
    let rrMin = 7.0 * (0.6 + power) * sizeMul
    let rrMax = 15.0 * (0.6 + power) * sizeMul
    var emerge: [[Double]] = []
    for i in 0...20 { let f = Double(i) / 20.0; emerge.append([f, FireNozzle.emergence(f)]) }
    out.append([
        "key": c.key, "label": c.label, "flame": c.flame, "vfx": c.vfx, "power": power,
        "sOld": sOld, "sNew": sNew, "push": push,
        "coneOld": [[sOld * 1.0, sOld * 1.55], [sOld * 1.5, sOld * 2.30], [sOld * 2.0, sOld * 3.05]],
        "coneNew": [
            [sNew * FireNozzle.coneWidthRoot, sNew * FireNozzle.coneHeightBase],
            [sNew * (FireNozzle.coneWidthRoot + FireNozzle.coneWidthStep), sNew * (FireNozzle.coneHeightBase + FireNozzle.coneHeightStep)],
            [sNew * (FireNozzle.coneWidthRoot + 2 * FireNozzle.coneWidthStep), sNew * (FireNozzle.coneHeightBase + 2 * FireNozzle.coneHeightStep)]
        ],
        "coneStepOld": sOld * 0.42, "coneStepNew": sNew * 0.42,
        "rrMin": rrMin, "rrMax": rrMax,
        "glowRootOld": rrMax * 2.15 * c.flame, "glowRootMax": rrMax * 2.15 * c.flame,
        "glowScale": FireNozzle.glowScale,
        "glowRootNew": rrMax * FireNozzle.rootRadius * 2.15 * c.flame * FireNozzle.glowScale,
        "emerge": emerge,
    ])
}
let data = try! JSONSerialization.data(withJSONObject: out, options: [.prettyPrinted, .sortedKeys])
FileHandle.standardOutput.write(data)
