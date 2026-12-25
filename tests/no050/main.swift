import Foundation

// No.050 (Build 34): the imported character's framing.
//
//   swiftc ios/BlowMagic/CustomStagePlacement.swift tests/no050/main.swift -o no050 && ./no050
//
// Same file the device build compiles. Checks:
//   1. the No.029 standard framing is unchanged when only the 👀 viewing controls are on screen;
//   2. with the LIVE settings panel open (displayMode 0 full / 1 compact) the imported character
//      is framed in the clear upper area ABOVE the panel — feet over the panel top (the 18:05
//      Build 33 recording put the panel edge at 52% of the height), whole character visible;
//   3. the rig centre follows the feet at any 大きさ (pinch resizes from the feet, shadow stays).

var failures = 0
func check(_ name: String, _ condition: Bool, _ detail: String = "") {
    if !condition { failures += 1 }
    print((condition ? "PASS " : "FAIL ") + name + (detail.isEmpty ? "" : "  [" + detail + "]"))
}
func near(_ a: Double, _ b: Double, _ tolerance: Double = 1e-6) -> Bool { abs(a - b) <= tolerance }

let D = CustomStagePlacement.self

// ------------------------------------------------------------------ 1. standard framing unchanged
let tallLo = (x: -0.4, y: 0.0, z: -0.4)
let tallHi = (x: 0.4, y: 1.8, z: 0.4)
let standardDefault = D.solve(lo: tallLo, hi: tallHi, viewWidth: 390, viewHeight: 844)!
let standardExplicit = D.solve(lo: tallLo, hi: tallHi, viewWidth: 390, viewHeight: 844, frame: D.standard)!
check("the default solve call is the No.029 standard frame (👀 viewing mode)",
      standardDefault == standardExplicit)
let sTall = D.screenFractions(standardDefault, viewHeight: 844)
check("standard: feet still land on 0.66 (No.029)",
      near(sTall.feet, D.groundFraction, 0.005), "\(sTall.feet)")
check("standard: a tall model still takes half the screen height (No.029)",
      near(sTall.feet - sTall.head, D.heightFraction, 0.005), "\(sTall.feet - sTall.head)")
check("standard frame carries no centre override",
      D.standard.centerFraction == nil && D.standard.groundFraction == D.groundFraction
        && D.standard.heightFraction == D.heightFraction)

// ------------------------------------------------------------------ 2. above the open panel
check("the panel frame constants match the measured 52% panel edge",
      D.panelFeetMaxFraction <= 0.52 && D.panelCenterFraction > 0.25 && D.panelCenterFraction < 0.40
        && D.panelHeightFraction > 0.28 && D.panelHeightFraction < D.heightFraction)
let aboveTall = D.solve(lo: tallLo, hi: tallHi, viewWidth: 390, viewHeight: 844, frame: D.abovePanel)!
let aTall = D.screenFractions(aboveTall, viewHeight: 844)
check("panel open: a tall model's feet sit above the panel edge (<= 0.50)",
      aTall.feet <= D.panelFeetMaxFraction + 0.002, "\(aTall.feet)")
check("panel open: the whole tall model is in the clear upper area",
      aTall.head >= 0.12 && aTall.head < 0.30, "head \(aTall.head)")
check("panel open: a tall model is centred on the clear-area centre (0.33)",
      near((aTall.head + aTall.feet) / 2, D.panelCenterFraction, 0.01),
      "centre \((aTall.head + aTall.feet) / 2)")

// Ashwing (custom-dragon-2.glb), the model of the 18:05 recording: bounds −1.868…1.825 ×
// −0.004…3.249 × −7.079…2.290. Wide (tail depth dominates) → pulled back → short on screen.
let ashLo = (x: -1.868, y: -0.004, z: -7.079)
let ashHi = (x: 1.825, y: 3.249, z: 2.290)
let aboveAsh = D.solve(lo: ashLo, hi: ashHi, viewWidth: 588, viewHeight: 1280, frame: D.abovePanel)!
let aAsh = D.screenFractions(aboveAsh, viewHeight: 1280)
check("panel open: Ashwing's feet are above the panel edge, not behind the glass",
      aAsh.feet <= D.panelFeetMaxFraction + 0.002 && aAsh.feet < 0.52, "\(aAsh.feet)")
check("panel open: Ashwing stays whole in the clear area",
      aAsh.head > 0.14 && aAsh.head < aAsh.feet, "head \(aAsh.head) feet \(aAsh.feet)")
check("panel open: Ashwing is centred near the clear-area centre",
      abs((aAsh.head + aAsh.feet) / 2 - D.panelCenterFraction) < 0.03,
      "centre \((aAsh.head + aAsh.feet) / 2)")
let standardAsh = D.solve(lo: ashLo, hi: ashHi, viewWidth: 588, viewHeight: 1280)!
let sAsh = D.screenFractions(standardAsh, viewHeight: 1280)
check("the panel frame is what fixes the Build 33 bug: standard put Ashwing's feet at 66% (behind the panel)",
      near(sAsh.feet, 0.66, 0.005) && sAsh.feet > 0.52 && aAsh.feet < sAsh.feet,
      "standard \(sAsh.feet) → panel \(aAsh.feet)")
check("panel open: the camera distance and scale are unchanged (same model size, just higher)",
      near(aboveAsh.cameraDistance, standardAsh.cameraDistance, 1e-9)
        && near(aboveAsh.scale, standardAsh.scale, 1e-9))

// Same fractions on a larger phone and in landscape.
let bigPhone = D.solve(lo: tallLo, hi: tallHi, viewWidth: 1179, viewHeight: 2556, frame: D.abovePanel)!
let big = D.screenFractions(bigPhone, viewHeight: 2556)
check("panel open: the same fractions hold on a larger phone",
      big.feet <= D.panelFeetMaxFraction + 0.002 && big.head > 0.10, "\(big.feet) / \(big.head)")
let land = D.solve(lo: tallLo, hi: tallHi, viewWidth: 844, viewHeight: 390, frame: D.abovePanel)
check("panel open: landscape still solves to a finite placement",
      land != nil && land!.scale.isFinite && land!.cameraDistance > 0.5)
let bad = D.solve(lo: (x: 1, y: 1, z: 1), hi: (x: 1, y: 1, z: 1), viewWidth: 390, viewHeight: 844, frame: D.abovePanel)
let zero = D.solve(lo: tallLo, hi: tallHi, viewWidth: 0, viewHeight: 0, frame: D.abovePanel)
check("panel open: degenerate models and zero viewports are still refused", bad == nil && zero == nil)

// ------------------------------------------------------------------ 3. feet-anchored 大きさ (pinch)
check("rig centre follows the feet at standard 大きさ (feetY + 0.5)",
      near(D.rigCenterY(feetY: -0.65, modelScale: 1.0), -0.15, 1e-9))
check("pinch to 2× lifts the centre by 0.5 (feet stay on the shadow line)",
      near(D.rigCenterY(feetY: -0.65, modelScale: 2.0), 0.35, 1e-9))
check("pinch to 0.4× keeps the feet: centre = feetY + 0.2",
      near(D.rigCenterY(feetY: -0.65, modelScale: 0.4), -0.45, 1e-9))
check("at 大きさ 1.0 the rig centre equals the solver's rigY",
      near(D.rigCenterY(feetY: aboveTall.feetY, modelScale: 1.0), aboveTall.rigY, 1e-9))
check("the mouth highlight stays inside the model at every 大きさ (centre ± half the scaled height)",
      near(D.rigCenterY(feetY: 0, modelScale: 1.0) - 0.5 * 1.0, 0)
        && near(D.rigCenterY(feetY: 0, modelScale: 2.5) - 0.5 * 2.5, 0))

print(failures == 0 ? "No.050 placement checks: ALL PASS" : "No.050 placement checks: \(failures) FAILED")
if failures > 0 { exit(1) }
