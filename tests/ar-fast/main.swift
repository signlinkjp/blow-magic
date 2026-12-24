import Foundation

// No.038 desktop checks: instant front placement (no floor detection) policy helpers.
var checks = 0
func check(_ ok: Bool, _ msg: String) { if !ok { fatalError("FAIL " + msg) }; checks += 1 }

// Default: 1.35 m ahead of the camera, 1.25 m below the lens (virtual floor).
let straight = ARPlacementPolicy.frontPoint(cameraX: 2, cameraY: 3, cameraZ: 4, forwardX: 0, forwardZ: -1)
check(abs(straight.x - 2) < 1e-9 && abs(straight.z - (4 - 1.35)) < 1e-9, "1.35 m straight ahead")
check(abs(straight.y - (3 - 1.25)) < 1e-9, "1.25 m drop to virtual floor")

// Distance is clamped to 1.2–1.5 m and the forward vector is normalised.
let near = ARPlacementPolicy.frontPoint(cameraX: 0, cameraY: 1, cameraZ: 0, forwardX: 0, forwardZ: -2, distance: 0.1)
check(abs(near.z - (-1.2)) < 1e-9, "distance clamped to 1.2 m")
let far = ARPlacementPolicy.frontPoint(cameraX: 0, cameraY: 1, cameraZ: 0, forwardX: 3, forwardZ: 4, distance: 99)
check(abs(far.x - 0.9) < 1e-9 && abs(far.z - 1.2) < 1e-9, "distance clamped to 1.5 m, normalised direction")
let defaulted = ARPlacementPolicy.frontPoint(cameraX: 0, cameraY: 1, cameraZ: 0, forwardX: 1, forwardZ: 0, distance: .nan)
check(abs(defaulted.x - 1.35) < 1e-9, "NaN distance uses default 1.35")
let invalid = ARPlacementPolicy.frontPoint(cameraX: .nan, cameraY: .nan, cameraZ: .nan, forwardX: .nan, forwardZ: .nan)
check(invalid.x.isFinite && invalid.y.isFinite && invalid.z.isFinite, "NaN camera is sanitised")
let zeroForward = ARPlacementPolicy.frontPoint(cameraX: 0, cameraY: 1, cameraZ: 0, forwardX: 0, forwardZ: 0)
check(abs(zeroForward.z - (-1.35)) < 1e-9, "zero forward falls back to -Z")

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
print("AR fast placement Swift \(checks) PASS")
