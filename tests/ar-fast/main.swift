import Foundation

// No.038 / No.039 desktop checks: instant front placement (no floor detection) policy helpers
// and the AR size restoration (1.0.2 floor-tap presence at 大きさ 1.00×).
var checks = 0
func check(_ ok: Bool, _ msg: String) { if !ok { fatalError("FAIL " + msg) }; checks += 1 }

// Default: 1.05 m ahead of the camera, 1.10 m below the lens (virtual floor).
let straight = ARPlacementPolicy.frontPoint(cameraX: 2, cameraY: 3, cameraZ: 4, forwardX: 0, forwardZ: -1)
check(abs(straight.x - 2) < 1e-9 && abs(straight.z - (4 - 1.05)) < 1e-9, "1.05 m straight ahead")
check(abs(straight.y - (3 - 1.10)) < 1e-9, "1.10 m drop to virtual floor")

// Distance is clamped to 0.95–1.25 m and the forward vector is normalised.
let near = ARPlacementPolicy.frontPoint(cameraX: 0, cameraY: 1, cameraZ: 0, forwardX: 0, forwardZ: -2, distance: 0.1)
check(abs(near.z - (-0.95)) < 1e-9, "distance clamped to 0.95 m")
let far = ARPlacementPolicy.frontPoint(cameraX: 0, cameraY: 1, cameraZ: 0, forwardX: 3, forwardZ: 4, distance: 99)
check(abs(far.x - 0.75) < 1e-9 && abs(far.z - 1.0) < 1e-9, "distance clamped to 1.25 m, normalised direction")
let defaulted = ARPlacementPolicy.frontPoint(cameraX: 0, cameraY: 1, cameraZ: 0, forwardX: 1, forwardZ: 0, distance: .nan)
check(abs(defaulted.x - 1.05) < 1e-9, "NaN distance uses default 1.05")
let invalid = ARPlacementPolicy.frontPoint(cameraX: .nan, cameraY: .nan, cameraZ: .nan, forwardX: .nan, forwardZ: .nan)
check(invalid.x.isFinite && invalid.y.isFinite && invalid.z.isFinite, "NaN camera is sanitised")
let zeroForward = ARPlacementPolicy.frontPoint(cameraX: 0, cameraY: 1, cameraZ: 0, forwardX: 0, forwardZ: 0)
check(abs(zeroForward.z - (-1.05)) < 1e-9, "zero forward falls back to -Z")

// frontYaw turns the creature's +X forward back toward the camera.
let place = ARPlacementPolicy.frontPoint(cameraX: 0, cameraY: 1.4, cameraZ: 0, forwardX: 0, forwardZ: -1)
let yaw = ARPlacementPolicy.frontYaw(placeX: place.x, placeZ: place.z, cameraX: 0, cameraZ: 0)
check(abs(yaw - (-Double.pi / 2)) < 1e-9, "facing camera from ahead is -90°")
// R_y(yaw) · (1,0,0) = (cos yaw, 0, -sin yaw) must point from the creature to the camera.
let fx = cos(yaw), fz = -sin(yaw)
let dx = 0 - place.x, dz = 0 - place.z
let len = hypot(dx, dz)
check(abs(fx - dx / len) < 1e-9 && abs(fz - dz / len) < 1e-9, "yaw points +X back at the camera")
let sidePlace = ARPlacementPolicy.frontPoint(cameraX: 5, cameraY: 1.4, cameraZ: 2, forwardX: 1, forwardZ: 0)
let sideYaw = ARPlacementPolicy.frontYaw(placeX: sidePlace.x, placeZ: sidePlace.z, cameraX: 5, cameraZ: 2)
let sdx = 5 - sidePlace.x, sdz = 2 - sidePlace.z
let slen = hypot(sdx, sdz)
check(abs(cos(sideYaw) - sdx / slen) < 1e-9 && abs(-sin(sideYaw) - sdz / slen) < 1e-9, "yaw follows arbitrary direction")
check(ARPlacementPolicy.frontYaw(placeX: 0, placeZ: 0, cameraX: 0, cameraZ: 0) == 0, "same point yaw safe")
check(ARPlacementPolicy.frontYaw(placeX: .nan, placeZ: 0, cameraX: 1, cameraZ: 1) == 0, "NaN yaw safe")
// Legacy accept() stays intact for the Android prototype tests.
check(ARPlacementPolicy.accepts(distance: 0.35, belowCamera: 0.18), "legacy accepts boundary")
check(!ARPlacementPolicy.accepts(distance: 1, belowCamera: 0.17), "legacy accepts rejects above floor")

// No.039: AR size restoration — the instant placement must not look smaller than the 1.0.2 floor
// tap, and the 大きさ slider at 1.00× must be the "just right" AR size.
check(abs(ARPlacementPolicy.frontDistance3D - hypot(1.05, 1.10)) < 1e-9, "front 3D distance")
check(ARPlacementPolicy.frontDistance3D < hypot(1.35, 1.25), "instant placement is closer than Build 22")
check(ARPlacementPolicy.frontPresence > 1.0, "presence gain > 1")
check(ARPlacementPolicy.legacyTapDistance == 1.25, "1.0.2 reference tap distance")
for kind in [1, 2] {
    // slider at the default 1.00×: at least the 1.0.2 size (and clearly more than Build 22)
    check(ARPlacementPolicy.frontAtLeastLegacy(kind: kind, userScale: 1.0), "1.00× >= 1.0.2 presence kind \(kind)")
    let legacy = ARPlacementPolicy.legacyApparentSize(kind: kind)
    let front = ARPlacementPolicy.frontApparentSize(kind: kind)
    check(front >= legacy * 1.05, "1.00× has clear presence over the 1.0.2 tap kind \(kind)")
    let build22 = ARPlacementPolicy.apparentSize(kind: kind, userScale: 1.0, distance: hypot(1.35, 1.25))
    check(front > build22 * 1.3, "1.00× is clearly larger than Build 22 kind \(kind)")
    // the slider still scales it up and down
    check(ARPlacementPolicy.frontApparentSize(kind: kind, userScale: 2.0)
          > ARPlacementPolicy.frontApparentSize(kind: kind, userScale: 1.0), "更に大きくできる kind \(kind)")
    check(ARPlacementPolicy.frontApparentSize(kind: kind, userScale: 0.5) < legacy, "小さくもできる kind \(kind)")
    // NaN / absurd distance is safe
    check(ARPlacementPolicy.apparentSize(kind: kind, userScale: 1, distance: .nan).isFinite, "NaN distance safe kind \(kind)")
    check(ARPlacementPolicy.frontApparentSize(kind: kind, userScale: .nan).isFinite, "NaN scale safe kind \(kind)")
}
// ARPlacementPolicy.scale (shared with Android) is untouched.
check(ARPlacementPolicy.scale(kind: 1, userScale: 1) == 0.75, "dragon base scale unchanged")
check(ARPlacementPolicy.scale(kind: 2, userScale: 1) == 0.45, "T-Rex base scale unchanged")
print("AR fast placement Swift \(checks) PASS")
