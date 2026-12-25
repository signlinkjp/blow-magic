import Foundation

// Desktop checks for the iOS creature-lab model pipeline.
// Runs on Linux with swiftc (no SceneKit), so the container reader, the skeleton maths,
// the measured mouth position and the breath curves are verified before any device build.
//
//   swiftc ios/BlowMagic/CreatureLabMath.swift ios/BlowMagic/CreatureLabModel.swift \
//          ios/BlowMagic/CreatureLabPose.swift tests/lab/main.swift -o /tmp/lab && /tmp/lab

var failures = 0
func check(_ condition: Bool, _ label: String, _ detail: String = "") {
    if condition {
        print("PASS \(label) \(detail)")
    } else {
        failures += 1
        print("FAIL \(label) \(detail)")
    }
}

func approx(_ a: Double, _ b: Double, _ tol: Double) -> Bool { abs(a - b) <= tol }

func approxVec(_ a: Vec3, _ b: Vec3, _ tol: Double) -> Bool {
    approx(a.x, b.x, tol) && approx(a.y, b.y, tol) && approx(a.z, b.z, tol)
}

let base = FileManager.default.currentDirectoryPath
let models = [
    (CreatureLabSpec.trex, "ios/BlowMagic/models/trex.bmc", 84),
    (CreatureLabSpec.fireDragon, "ios/BlowMagic/models/fire-dragon.bmc", 55),
]

for (spec, relative, expectedJoints) in models {
    let url = URL(fileURLWithPath: base).appendingPathComponent(relative)
    guard let data = try? Data(contentsOf: url) else {
        print("SKIP \(relative) (missing; run tools/lab/convert_model.py)")
        failures += 1
        continue
    }
    do {
        let model = try CreatureModel(data: data)
        check(model.nodes.count > 20, "\(spec.key) nodes", "\(model.nodes.count)")
        check(model.jointNodes.count == expectedJoints, "\(spec.key) joints", "\(model.jointNodes.count)")
        check(!model.meshes.isEmpty, "\(spec.key) meshes", "\(model.meshes.count)")
        check(!model.materials.isEmpty, "\(spec.key) materials", "\(model.materials.count)")
        check(!model.textures.isEmpty, "\(spec.key) textures", "\(model.textures.count)")
        check(!model.animations.isEmpty, "\(spec.key) animations", model.animations.map { $0.name }.joined(separator: ","))
        check(model.animations.contains { $0.channels.count > 20 }, "\(spec.key) animated channels")

        let pose = CreatureLabPose(model: model, spec: spec)
        check(pose.jawNode != nil, "\(spec.key) jaw bone \(spec.jawBone)")
        check(pose.headNode != nil, "\(spec.key) head bone \(spec.headBone)")

        // rest pose: no breath, clip time 0
        pose.update(time: 0, breathPower: 0, jawDegreesOverride: 0)
        print(String(format: "     mouth=%.4f,%.4f,%.4f aim=%.3f,%.3f,%.3f",
                     pose.mouthWorld.x, pose.mouthWorld.y, pose.mouthWorld.z,
                     pose.aimWorld.x, pose.aimWorld.y, pose.aimWorld.z))
        check(pose.mouthWorld.length > 0, "\(spec.key) mouth socket computed")
        check(pose.boundsMax.y > pose.boundsMin.y, "\(spec.key) bounds", String(format: "%.2f..%.2f", pose.boundsMin.y, pose.boundsMax.y))

        // jaw opens downward
        let closed = pose.mouthWorld
        pose.update(time: 0, breathPower: 0, jawDegreesOverride: spec.maxExtraJawDegrees)
        let open = pose.mouthWorld
        check(open.y < closed.y - 0.005, "\(spec.key) jaw opens downward",
              String(format: "closed.y=%.4f open.y=%.4f", closed.y, open.y))

        // No.043: the mouth tip (front lip edge) leads. With the jaw wide open the socket must
        // stay at the front of the mouth (near the upper lip tip), not slide back into the face.
        let headWorld = pose.worldMatrices[pose.headNode!]
        let upperTip = headWorld.transform(spec.upperLipLocalInHead)
        let vx = open.x - upperTip.x, vy = open.y - upperTip.y, vz = open.z - upperTip.z
        let gap = (vx * vx + vy * vy + vz * vz).squareRoot()
        let bodyHeight = max(1e-6, pose.boundsMax.y - pose.boundsMin.y)
        check(gap < 0.10 * bodyHeight, "\(spec.key) open jaw keeps the socket at the mouth tip",
              String(format: "gap=%.4f (%.3f of body)", gap, gap / bodyHeight))
        let ahead = vx * pose.aimWorld.x + vy * pose.aimWorld.y + vz * pose.aimWorld.z
        check(ahead > -0.06 * bodyHeight, "\(spec.key) open jaw does not pull the socket back into the face",
              String(format: "ahead=%.4f", ahead))
        check(abs(CreatureLabPose.mouthTipLowerShare - 0.25) < 1e-12, "No.043 mouth tip lower-lip share", "\(CreatureLabPose.mouthTipLowerShare)")

        // the aim direction is a unit vector pointing away from the head
        pose.update(time: 0, breathPower: 0)
        check(approx(pose.aimWorld.length, 1.0, 1e-6), "\(spec.key) aim is normalised")

        // the clip actually moves bones
        pose.update(time: 0.0, breathPower: 0, jawDegreesOverride: 0)
        let first = pose.worldMatrices
        pose.update(time: 1.7, breathPower: 0, jawDegreesOverride: 0)
        let later = pose.worldMatrices
        var moved = 0
        for i in 0..<first.count where first[i] != later[i] { moved += 1 }
        check(moved > 5, "\(spec.key) idle clip animates bones", "moved=\(moved)")

        // breath opens the jaw progressively
        var previous = -1.0
        var monotonic = true
        for power in [0.0, 0.25, 0.5, 0.75, 1.0] {
            pose.update(time: 2.0, breathPower: power)
            let degrees = pose.jawDegrees
            if degrees < previous - 1e-9 { monotonic = false }
            previous = degrees
        }
        check(monotonic, "\(spec.key) jaw angle rises with breath", String(format: "%.1f deg", previous))
        check(previous <= spec.maxExtraJawDegrees + 0.001, "\(spec.key) jaw stays within the model limit")
    } catch {
        failures += 1
        print("FAIL \(spec.key) parse: \(error)")
    }
}

// breath envelope and sparks are platform-independent curves
check(CreatureLabPose.breathEnvelope(0) == 0, "envelope zero at start")
check(CreatureLabPose.breathEnvelope(2.6) == 0, "envelope zero at end")
check(CreatureLabPose.breathEnvelope(1.0) > 0.99, "envelope full in the middle")
let burst = CreatureLabPose.burst(origin: Vec3(0, 0, 0), direction: Vec3(0, 0, 1), power: 1)
check(burst.count == 14, "burst size", "\(burst.count)")
var sparks = burst
for _ in 0..<60 { sparks = CreatureLabPose.step(sparks, dt: 1.0 / 60.0) }
check(sparks.allSatisfy { $0.age < 1.6 }, "sparks expire", "\(sparks.count) alive")
let firstStep = CreatureLabPose.step(burst, dt: 1.0 / 60.0)
let forward = firstStep.map { $0.z }.reduce(0, +) / Double(firstStep.count)
check(forward > 0.003, "sparks fly forward", String(format: "%.4f", forward))

// measurement reference: the rest mouth must match what the GLB geometry gave us
if let data = try? Data(contentsOf: URL(fileURLWithPath: base).appendingPathComponent("ios/BlowMagic/models/trex.bmc")),
   let model = try? CreatureModel(data: data) {
    let pose = CreatureLabPose(model: model, spec: .trex)
    pose.update(time: 0, breathPower: 0, jawDegreesOverride: 0)
    // The measured point is the bind pose; the authored idle clip already lifts the neck at
    // t = 0, so compare the forward/lateral axes tightly and allow the known vertical lift.
    let reference = CreatureLabSpec.trex.restMouthWorld
    check(approx(pose.mouthWorld.z, reference.z, 0.02) && approx(pose.mouthWorld.x, reference.x, 0.02),
          "trex mouth sits on the measured snout",
          String(format: "%.3f,%.3f,%.3f vs %.3f,%.3f,%.3f",
                 pose.mouthWorld.x, pose.mouthWorld.y, pose.mouthWorld.z,
                 reference.x, reference.y, reference.z))
    check(pose.mouthWorld.y > reference.y - 0.01 && pose.mouthWorld.y < reference.y + 0.06,
          "trex mouth height follows the idle neck lift",
          String(format: "%.3f vs bind %.3f", pose.mouthWorld.y, reference.y))
}

print(failures == 0 ? "ALL LAB CHECKS PASSED" : "\(failures) LAB CHECK(S) FAILED")
exit(failures == 0 ? 0 : 1)
