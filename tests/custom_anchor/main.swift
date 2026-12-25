import Foundation

// No.049 (Build 33): the suggested mouth anchor of an imported GLB.
//
// `CustomStaticMesh.suggestMouthAnchor(parts:suggested:)` maps a rig socket point (or the
// front-most vertex of the central band for a static mesh) into the 0…1 anchor the X / Y / Z
// sliders and `applyAnchorWorld()` use. These checks drive it on synthetic parts:
//   * a box with a snout vertex at (1, 1, 3) in a 2×2×2 box → (0.5, 0.5, 1.0);
//   * a socket point wins over the heuristic and clamps into 0…1;
//   * a degenerate (flat) mesh gives no hint (caller keeps the old default).
//
//   swiftc ios/BlowMagic/CustomStaticMesh.swift ios/BlowMagic/CustomCreaturePreflight.swift \
//          tests/custom_anchor/main.swift

var pass = 0, fail = 0
func check(_ ok: Bool, _ name: String) {
    if ok { pass += 1 } else { fail += 1; print("FAIL " + name) }
}

let box = CustomMeshPart(
    positions: [0,0,0, 2,0,0, 0,2,0, 2,2,0, 0,0,2, 2,0,2, 0,2,2, 2,2,2, 1,1,3],
    indices: [0,1,2], baseColor: [1,1,1,1], metallic: 0, roughness: 1, uv: nil, png: nil,
    normals: nil, doubleSided: false)

let heuristic = CustomStaticMesh.suggestMouthAnchor(parts: [box], suggested: nil)
check(heuristic != nil && abs(heuristic![0] - 0.5) < 1e-4 && abs(heuristic![1] - 0.5) < 1e-4
      && abs(heuristic![2] - 1.0) < 1e-4,
      "snout heuristic picks the front-most vertex of the central band and normalises it")

let socket = CustomStaticMesh.suggestMouthAnchor(parts: [box], suggested: [1, 1, 3])
check(socket != nil && abs(socket![0] - 0.5) < 1e-4 && abs(socket![1] - 0.5) < 1e-4
      && abs(socket![2] - 1.0) < 1e-4,
      "a rig socket point wins over the heuristic and maps to the same 0…1 anchor")

let clamped = CustomStaticMesh.suggestMouthAnchor(parts: [box], suggested: [99, -5, -2])
check(clamped != nil && clamped![0] == 1 && clamped![1] == 0 && clamped![2] == 0,
      "a socket outside the bounds clamps into 0…1 like the anchor sliders")

let flat = CustomMeshPart(
    positions: [0,0,0, 1,0,0, 0,0,1], indices: [0,1,2], baseColor: [1,1,1,1], metallic: 0,
    roughness: 1, uv: nil, png: nil, normals: nil, doubleSided: false)
check(CustomStaticMesh.suggestMouthAnchor(parts: [flat], suggested: nil) == nil,
      "a degenerate mesh gives no hint (the caller keeps the old default anchor)")

check(CustomStaticMesh.suggestMouthAnchor(parts: [box], suggested: [.nan, 1, 1]) != nil,
      "a non-finite socket falls back to the heuristic instead of returning NaN")

print("No.049 custom anchor: \(pass) PASS, \(fail) FAIL")
exit(fail == 0 ? 0 : 1)
