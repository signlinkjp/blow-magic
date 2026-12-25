import Foundation

// No.051 (Build 35): the imported MY MAGIC CREATURE model's mouth aim (CustomMouthAim).
//
//   swiftc ios/BlowMagic/MagicVfxCore.swift tests/no051/main.swift -o no051 && ./no051
//
// Numbers taken from the 19:29 Build 34 device recording (588×1280, 30 fps) and the CC0 black
// dragon GLB it showed (custom-dragon-cc0-black.glb, bounds ±0.949 × ±0.699 × ±0.840, anchor
// [0.502, 0.520, 1.000] = the snout tip; the recording's model was turned about −60° in yaw):
//   * outward vector at yaw −60°: (−0.866, 0.032, 0.500)  → projected travel ≈ (−25, −1) pt
//   * outward vector head-on (yaw 0°): (0, 0.033, 0.999)  → projected travel ≈ (−0.0, −8.5) pt
//   * sideways share: 0 head-on … 1 in the screen plane.

var failures = 0
func check(_ name: String, _ condition: Bool, _ detail: String = "") {
    if !condition { failures += 1 }
    print((condition ? "PASS " : "FAIL ") + name + (detail.isEmpty ? "" : "  [" + detail + "]"))
}
func near(_ a: Double, _ b: Double, _ tolerance: Double = 1e-6) -> Bool { abs(a - b) <= tolerance }
let A = CustomMouthAim.self

// ------------------------------------------------------------------ 1. sideways model (yaw −60°)
let profile = A.direction(worldX: -0.866, worldY: 0.032, worldZ: 0.500, screenX: -25, screenY: -1)
check("yaw −60°: the plume leaves the snout to the left (screen −x)", profile.x < -0.95, "\(profile)")
check("yaw −60°: sideways profile follows the outward direction completely (unit, not blended up)",
      near(profile.y, -1.0/25.0, 0.002) && near((profile.x*profile.x + profile.y*profile.y).squareRoot(), 1.0, 1e-9))

// ------------------------------------------------------------------ 2. pure side (yaw −90°)
let side = A.direction(worldX: -1, worldY: 0, worldZ: 0, screenX: -30, screenY: 0)
check("yaw −90°: straight out to the side (−1, 0)", near(side.x, -1, 1e-9) && near(side.y, 0, 1e-9), "\(side)")

// ------------------------------------------------------------------ 3. head-on = Build 34 upward plume
let headOn = A.direction(worldX: 0, worldY: 0.033, worldZ: 0.999, screenX: -0.0, screenY: -8.5)
check("head-on (yaw 0°): the plume is the Build 34 upward plume (0, −1)",
      near(headOn.x, 0, 1e-9) && near(headOn.y, -1, 1e-9), "\(headOn)")
let belly = A.direction(worldX: 0, worldY: -0.30, worldZ: 0.95, screenX: 0, screenY: 9)
check("head-on with the anchor below the centre: still straight up (never downward)",
      near(belly.x, 0, 1e-9) && near(belly.y, -1, 1e-9), "\(belly)")

// ------------------------------------------------------------------ 4. blend between
let half = A.direction(worldX: -0.5, worldY: 0.03, worldZ: 0.866, screenX: -22, screenY: -1)
let expectT = (0.5009 - A.headOnBelow) / (A.profileFrom - A.headOnBelow)
let sl = (-22.0 * -22.0 + 1.0).squareRoot()
let bx = (-22.0 / sl) * expectT, by = (-1.0 / sl) * expectT + (-1.0) * (1 - expectT)
let bl = (bx*bx + by*by).squareRoot()
check("yaw −30°: blended between the outward direction and up, normalised",
      near(half.x, bx/bl, 0.002) && near(half.y, by/bl, 0.002), "\(half)")
check("blend: unit magnitude at every angle (same emission speed as the built-in mouth ray)",
      near((half.x*half.x + half.y*half.y).squareRoot(), 1.0, 1e-9))
let sideAt = { (x: Double, z: Double) in A.direction(worldX: x, worldY: 0, worldZ: z, screenX: -20, screenY: 0) }
let a0 = sideAt(0.30, 0.954), a1 = sideAt(0.55, 0.835), a2 = sideAt(0.85, 0.527)
check("blend: more turn → more sideways, monotonic and continuous",
      a0.x == 0 && a1.x < 0 && a2.x < a1.x && (a0.y == -1) && abs(a1.y) < 1 && abs(a2.y) < abs(a1.y),
      "\(a0) \(a1) \(a2)")
check("threshold constants: headOnBelow < profileFrom, both in (0, 1)",
      A.headOnBelow > 0 && A.headOnBelow < A.profileFrom && A.profileFrom < 1)

// ------------------------------------------------------------------ 5. bad input never crashes or NaN
let zero = A.direction(worldX: 0, worldY: 0, worldZ: 0, screenX: 10, screenY: 10)
check("zero outward vector → upward fallback", near(zero.x, 0, 1e-9) && near(zero.y, -1, 1e-9))
let nan = A.direction(worldX: .nan, worldY: 0, worldZ: 1, screenX: 0, screenY: 0)
check("NaN input → upward fallback, finite",
      nan.x.isFinite && nan.y.isFinite && near(nan.x, 0, 1e-9) && near(nan.y, -1, 1e-9))
let zeroScreen = A.direction(worldX: -1, worldY: 0, worldZ: 0, screenX: 0, screenY: 0)
check("zero screen travel in profile → still unit and sideways/up finite",
      zeroScreen.x.isFinite && zeroScreen.y.isFinite && near((zeroScreen.x*zeroScreen.x + zeroScreen.y*zeroScreen.y).squareRoot(), 1, 1e-9))

// ------------------------------------------------------------------ 6. pitched model
let up = A.direction(worldX: 0, worldY: 0.7, worldZ: 0.714, screenX: 0, screenY: -20)
check("pitched up, half sideways: blend stays up-left/up, never down", up.y < 0 && up.x == 0, "\(up)")

if failures > 0 { print("No.051 mouth aim: \(failures) FAIL"); exit(1) }
print("No.051 mouth aim: all PASS")
