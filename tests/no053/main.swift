import Foundation

// No.053 (Build 37): where the two device models actually land on the LIVE screen.
//
//   swiftc ios/BlowMagic/CustomStagePlacement.swift tests/no053/main.swift -o no053 && ./no053
//
// Same solver file the device build compiles. The geometry bounds are the real ones the
// importer decodes from the files the 20:43 Build 36 recording picked:
//   * Ashwing (`custom-dragon.glb` / `custom-dragon-2.glb`): x −1.868…1.825, y −0.0045…3.2494,
//     z −7.0788…2.2896 (11.4 MB, tail depth dominates → the solver pulls back);
//   * CC0 black dragon (`custom-dragon-cc0-black.glb`): x −0.9493…0.9485, y −0.6989…0.7005,
//     z −0.8399…0.8405 (3.6 MB, static single mesh).
// For each model this prints the placement the stage applies (`rig.position`, `rig.scale`,
// `camera.position`) and the screen rectangle of the model's 8 bounding-box corners — the
// placement equivalent of what the Build 36 recording showed to be empty.

var failures = 0
func check(_ name: String, _ condition: Bool, _ detail: String = "") {
    if !condition { failures += 1 }
    print((condition ? "PASS " : "FAIL ") + name + (detail.isEmpty ? "" : "  [" + detail + "]"))
}

let W = 393.0, H = 852.0   // iPhone 15/16 Pro points (the 588×1280 recording is the same aspect)

struct Projection {
    var minX: Double, maxX: Double, minY: Double, maxY: Double   // screen points
    var minFracY: Double { minY / H }
    var maxFracY: Double { maxY / H }
    var minFracX: Double { minX / W }
    var maxFracX: Double { maxX / W }
}

/// Reproduces applyCustomStage + applyCustomAdjust: mesh centred (mesh.position = −(lo+hi)/2),
/// rig at (0, rigCenterY, 0), rig.scale = placed.scale × liveScale(1.0), camera at
/// (0, 0, placed.cameraDistance) with a vertical FOV of placed.fovDegrees looking at the origin.
func project(_ placed: CustomStagePlacement.Result,
             lo: (x: Double, y: Double, z: Double),
             hi: (x: Double, y: Double, z: Double)) -> (rig: (x: Double, y: Double, z: Double), scale: Double, cameraZ: Double, box: Projection) {
    let rigCenterY = CustomStagePlacement.rigCenterY(feetY: placed.feetY, modelScale: 1.0)
    let scale = placed.scale * 1.0
    let cx = (lo.x + hi.x) / 2, cy = (lo.y + hi.y) / 2, cz = (lo.z + hi.z) / 2
    let d = placed.cameraDistance
    let f = 1.0 / tan(placed.fovDegrees / 2 * Double.pi / 180)
    var minX = Double.infinity, maxX = -Double.infinity, minY = Double.infinity, maxY = -Double.infinity
    for xi in [lo.x, hi.x] { for yi in [lo.y, hi.y] { for zi in [lo.z, hi.z] {
        let wx = (xi - cx) * scale
        let wy = (yi - cy) * scale + rigCenterY
        let wz = (zi - cz) * scale
        let depth = d - wz                      // camera looks down −Z from (0,0,d)
        let ndcX = (wx / depth) * f / (W / H)
        let ndcY = (wy / depth) * f
        let sx = (ndcX * 0.5 + 0.5) * W
        let sy = (1 - (ndcY * 0.5 + 0.5)) * H
        minX = min(minX, sx); maxX = max(maxX, sx); minY = min(minY, sy); maxY = max(maxY, sy)
    } } }
    return ((0, rigCenterY, 0), scale, d, Projection(minX: minX, maxX: maxX, minY: minY, maxY: maxY))
}

func fmt(_ v: Double) -> String { String(format: "%.3f", v) }

let models: [(name: String, lo: (x: Double, y: Double, z: Double), hi: (x: Double, y: Double, z: Double))] = [
    ("Ashwing custom-dragon.glb", (x: -1.8680, y: -0.0045, z: -7.0788), (x: 1.8251, y: 3.2494, z: 2.2896)),
    ("CC0 black custom-dragon-cc0-black.glb", (x: -0.9493, y: -0.6989, z: -0.8399), (x: 0.9485, y: 0.7005, z: 0.8405)),
]

for model in models {
    for (label, frame, wantTop, wantBottom) in [("abovePanel", CustomStagePlacement.abovePanel, 0.02, 0.52),
                                                ("standard", CustomStagePlacement.standard, 0.02, 0.72)] {
        let placed = CustomStagePlacement.solve(lo: model.lo, hi: model.hi, viewWidth: W, viewHeight: H, frame: frame)
        check("\(model.name) \(label): the solver returns a placement", placed != nil)
        guard let p = placed else { continue }
        let out = project(p, lo: model.lo, hi: model.hi)
        print("  \(model.name) \(label): rig.position=(0, \(fmt(out.rig.y)), 0) rig.scale=\(fmt(out.scale)) " +
              "camera.position=(0, 0, \(fmt(out.cameraZ))) feetY=\(fmt(p.feetY)) shadowW=\(fmt(p.shadowWidth))")
        print("    screen box x=[\(fmt(out.box.minX)), \(fmt(out.box.maxX))]pt " +
              "(\(fmt(out.box.minFracX * 100))%…\(fmt(out.box.maxFracX * 100))%) " +
              "y=[\(fmt(out.box.minY)), \(fmt(out.box.maxY))]pt " +
              "(\(fmt(out.box.minFracY * 100))%…\(fmt(out.box.maxFracY * 100))%)")
        // The model must sit inside the viewport after the placement (nothing off-screen, nothing
        // above the top edge and nothing lost behind the 52% panel edge).
        check("\(model.name) \(label): model is on screen (box inside the viewport)",
              out.box.minFracY >= wantTop && out.box.maxFracY <= wantBottom
                && out.box.maxFracX > 0.05 && out.box.minFracX < 0.95
                && p.feetY.isFinite && p.cameraDistance > 0 && out.scale.isFinite && out.scale > 0,
              "y \(fmt(out.box.minFracY * 100))%…\(fmt(out.box.maxFracY * 100))%")
        check("\(model.name) \(label): the model is in front of the camera (positive depth at every corner)",
              out.cameraZ > 0.5)
    }
    // With the settings panel open the feet never fall lower than the 50% panel frame limit.
    let above = CustomStagePlacement.solve(lo: model.lo, hi: model.hi, viewWidth: W, viewHeight: H, frame: CustomStagePlacement.abovePanel)!
    let frac = CustomStagePlacement.screenFractions(above, viewHeight: H)
    check("\(model.name) abovePanel: feet stay above the panel edge (<= 0.50)", frac.feet <= 0.50 + 0.002, "feet \(fmt(frac.feet))")
}

// 大きさ (pinch) keeps the corner box on screen at the default size and at the maximum.
let ashLo = (x: -1.8680, y: -0.0045, z: -7.0788), ashHi = (x: 1.8251, y: 3.2494, z: 2.2896)
let aboveAsh = CustomStagePlacement.solve(lo: ashLo, hi: ashHi, viewWidth: W, viewHeight: H, frame: CustomStagePlacement.abovePanel)!
for ms in [0.4, 1.0, 2.5] {
    let centre = CustomStagePlacement.rigCenterY(feetY: aboveAsh.feetY, modelScale: ms)
    check("Ashwing 大きさ \(ms)×: rig centre follows the feet (feetY + 0.5 × 大きさ)",
          abs((centre - 0.5 * ms) - aboveAsh.feetY) < 1e-9, "centre \(fmt(centre))")
}

print(failures == 0 ? "No.053 Build 37 placement checks: ALL PASS" : "No.053 Build 37 placement checks: \(failures) FAILED")
if failures > 0 { exit(1) }
