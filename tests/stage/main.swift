import Foundation

/// No.022-B stage checks for the iOS side: the same list the Kotlin test runs, plus the
/// cross-language digest that `tools/lab/check_stage_parity.py` compares.
private var failures = 0
private var checks = 0

private func check(_ name: String, _ condition: Bool, _ detail: String = "") {
    checks += 1
    if !condition {
        failures += 1
        print("FAIL \(name) \(detail)")
    }
}

private func close(_ a: Double, _ b: Double, _ tolerance: Double = 1e-3) -> Bool { abs(a - b) <= tolerance }

private func feed(_ spec: CreatureLabSpec, frames: Int, raw: (Int) -> Double,
                  dt: Double = 1.0 / 60.0, targeting: Bool = false,
                  targetX: Double = 0, targetY: Double = 0,
                  anchorX: Double = 0, anchorY: Double = 0) -> CreatureStageCore.State {
    var state = CreatureStageCore.State()
    var t = 0.0
    for i in 0..<frames {
        t += dt
        var input = CreatureStageCore.Input(rawPower: raw(i), seconds: t, dt: dt)
        input.targeting = targeting
        input.targetX = targetX; input.targetY = targetY
        input.anchorX = anchorX; input.anchorY = anchorY
        input.width = 390; input.height = 844
        state = CreatureStageCore.step(previous: state, input: input, spec: spec)
    }
    return state
}

let trex = CreatureLabSpec.trex
let dragon = CreatureLabSpec.fireDragon

// ---- breath smoothing
var p = 0.0
var peak = 0.0
for _ in 0..<30 { p = CreatureStageCore.smoothPower(previous: p, raw: 1, dt: 1.0 / 60.0); peak = max(peak, p) }
check("power reaches the breath in 0.5s", peak > 0.95, "peak=\(peak)")
var decayed = p
for _ in 0..<90 { decayed = CreatureStageCore.smoothPower(previous: decayed, raw: 0, dt: 1.0 / 60.0) }
check("power returns to zero when the breath stops", decayed == 0, "value=\(decayed)")
check("power is clamped", CreatureStageCore.smoothPower(previous: 1, raw: 4, dt: 1.0 / 60.0) <= 1)

// ---- jaw
for spec in [trex, dragon] {
    let idle = CreatureLabPose.jawDegrees(spec: spec, breathPower: 0, seconds: 0.4)
    let full = CreatureLabPose.jawDegrees(spec: spec, breathPower: 1, seconds: 0.4)
    check("\(spec.key) jaw opens with breath", full > idle + 5, "idle=\(idle) full=\(full)")
    check("\(spec.key) jaw caps at the measured limit", full <= spec.maxExtraJawDegrees + 1e-3, "full=\(full)")
    check("\(spec.key) idle jaw keeps breathing", idle > 0 && idle < 3.5, "idle=\(idle)")
}

// ---- cast then release
let casting = feed(trex, frames: 60) { _ in 1 }
check("cast opens the jaw wide", casting.jawDegrees > 30, "jaw=\(casting.jawDegrees)")
check("cast raises the wings", casting.wingKick > 1, "wing=\(casting.wingKick)")
var after = casting
var t = 1.0
for _ in 0..<120 {
    t += 1.0 / 60.0
    var input = CreatureStageCore.Input(rawPower: 0, seconds: t, dt: 1.0 / 60.0)
    input.width = 390; input.height = 844
    after = CreatureStageCore.step(previous: after, input: input, spec: trex)
}
check("settle returns to zero after a cast", after.settle == 0, "settle=\(after.settle)")
check("jaw returns to the breathing idle", after.jawDegrees < 4, "jaw=\(after.jawDegrees)")
check("power returns to rest", after.power == 0, "power=\(after.power)")

// ---- gaze
let right = CreatureStageCore.aimDegrees(targetX: 300, targetY: 420, anchorX: 120, anchorY: 420, width: 390, height: 844)
check("looking right is positive yaw", right.yaw > 5, "yaw=\(right.yaw)")
check("yaw is clamped", CreatureStageCore.aimDegrees(targetX: 390, targetY: 0, anchorX: 0, anchorY: 844, width: 390, height: 844).yaw <= CreatureStageCore.maxHeadYaw + 1e-3)
check("pitch is clamped", CreatureStageCore.aimDegrees(targetX: 0, targetY: 844, anchorX: 0, anchorY: 0, width: 390, height: 844).pitch <= CreatureStageCore.maxHeadPitch + 1e-3)
let still = CreatureStageCore.aimDegrees(targetX: 122, targetY: 421, anchorX: 120, anchorY: 420, width: 390, height: 844)
check("dead zone keeps tiny offsets still", still.yaw == 0 && still.pitch == 0, "\(still)")
let turned = feed(trex, frames: 45, raw: { _ in 0 }, targeting: true, targetX: 340, targetY: 640, anchorX: 90, anchorY: 520)
check("head turns toward the face", turned.headYaw > 15, "yaw=\(turned.headYaw)")
check("neck follows with a smaller share", turned.neckYaw > 0 && turned.neckYaw < turned.headYaw, "neck=\(turned.neckYaw) head=\(turned.headYaw)")
check("target below the head tilts it down", turned.headPitch > 0, "pitch=\(turned.headPitch)")

var snapInput = CreatureStageCore.Input(rawPower: 0, seconds: 0, dt: 1.0 / 60.0)
snapInput.targeting = true; snapInput.targetX = 390; snapInput.targetY = 0
snapInput.anchorX = 0; snapInput.anchorY = 844; snapInput.width = 390; snapInput.height = 844
let snap = CreatureStageCore.step(previous: CreatureStageCore.State(), input: snapInput, spec: trex)
check("head turn is damped", snap.headYaw < CreatureStageCore.maxHeadYaw * 0.3, "yaw=\(snap.headYaw)")

// ---- blink
var maxBlink = 0.0
var framesClosed = 0
var blinkSamples = 0
for i in 0..<(60 * 9) {
    let cue = CreatureStageCore.blink(seconds: Double(i) / 60.0, breathPower: 0)
    if cue.amount > 0.5 { framesClosed += 1 }
    if cue.amount > 0 { blinkSamples += 1 }
    maxBlink = max(maxBlink, cue.amount)
}
check("blink reaches a full close", maxBlink > 0.95, "max=\(maxBlink)")
check("blink is brief", framesClosed >= 6 && framesClosed <= 40, "frames=\(framesClosed)")
check("blink happens a few times in 9s", blinkSamples >= 15 && blinkSamples <= 120, "samples=\(blinkSamples)")
check("no blink mid-cast", CreatureStageCore.blink(seconds: 1.0, breathPower: 0.9).amount == 0)
var blinkInput = CreatureStageCore.Input(rawPower: 0, seconds: 0.06, dt: 1.0 / 60.0)
blinkInput.width = 390; blinkInput.height = 844
let blinkState = CreatureStageCore.step(previous: CreatureStageCore.State(), input: blinkInput, spec: trex)
check("blink dips the head", blinkState.blinkDip > 0 && blinkState.blink > 0, "blink=\(blinkState.blink) dip=\(blinkState.blinkDip)")
check("blink moves the wings and tail", blinkState.wingKick > 0 && blinkState.tailKick > 0)

// ---- projection
let vp = CreatureStageCore.viewProjection(width: 390, height: 844)
let centre = CreatureStageCore.project(Vec3(0, CreatureStageCore.camera.targetY, 0), vp, width: 390, height: 844)
check("camera target lands in the middle", close(centre.x, 195, 2) && close(centre.y, 422, 2), "\(centre)")
let higher = CreatureStageCore.project(Vec3(0, CreatureStageCore.camera.targetY + 0.4, 0), vp, width: 390, height: 844)
check("up is up", higher.y < centre.y, "y=\(higher.y)")
check("depth is inside the frustum", centre.depth > -1.2 && centre.depth < 1.2, "z=\(centre.depth)")
let behind = CreatureStageCore.project(Vec3(0, 0, -40), vp, width: 390, height: 844)
check("points behind the camera are not visible", !behind.visible)

let headWorld = Mat4.translation(0, 0.95, 0.18)
let jawClosed = headWorld * Mat4.rotation(axis: trex.jawAxis, degrees: 0)
let jawOpen = headWorld * Mat4.rotation(axis: trex.jawAxis, degrees: trex.jawOpenSign * 40)
let mouthClosed = CreatureStageCore.mouthWorld(spec: trex, headWorld: headWorld, jawWorld: jawClosed)
let mouthOpen = CreatureStageCore.mouthWorld(spec: trex, headWorld: headWorld, jawWorld: jawOpen)
let screenClosed = CreatureStageCore.project(mouthClosed, vp, width: 390, height: 844)
let screenOpen = CreatureStageCore.project(mouthOpen, vp, width: 390, height: 844)
check("mouth socket is on screen", screenClosed.visible, "\(screenClosed)")
check("open jaw moves the mouth socket", abs(screenOpen.y - screenClosed.y) > 0.5, "closed=\(screenClosed.y) open=\(screenOpen.y)")
check("magic origin stays near the head", abs(screenOpen.x - screenClosed.x) < 40, "dx=\(screenOpen.x - screenClosed.x)")

// ---- framing
let root = CreatureStageCore.rootMatrix()
let feet = CreatureStageCore.project(root.transform(Vec3(0, 0, 0)), vp, width: 390, height: 844)
let top = CreatureStageCore.project(root.transform(Vec3(0, 1, 0)), vp, width: 390, height: 844)
check("creature is placed on the left", feet.x < 195, "x=\(feet.x)")
let heightFraction = abs(feet.y - top.y) / 844
check("creature is a readable size", heightFraction >= 0.15 && heightFraction <= 0.55, "fraction=\(heightFraction)")
check("creature stands on screen", feet.y > 0 && feet.y < 844, "y=\(feet.y)")

// ---- digest shared with the Kotlin test
var digestState = CreatureStageCore.State()
var digest = 0.0
var tt = 0.0
for i in 0..<120 {
    tt += 1.0 / 60.0
    let raw: Double = (i >= 30 && i <= 70) ? 0.75 : 0
    var input = CreatureStageCore.Input(rawPower: raw, seconds: tt, dt: 1.0 / 60.0)
    input.targeting = i > 40
    input.targetX = 300; input.targetY = 380
    input.anchorX = 110; input.anchorY = 500
    input.width = 390; input.height = 844
    digestState = CreatureStageCore.step(previous: digestState, input: input, spec: trex)
    digest += digestState.jawDegrees * Double(i + 1) * 0.5 + digestState.headYaw * 0.9 + digestState.blink * 3.0 + digestState.settle
}
let digestRounded = (digest * 1000).rounded() / 1000
print(String(format: "stage-digest=%.3f", digestRounded))
check("digest is finite", digestRounded > 0, "\(digestRounded)")

print("CreatureStage checks: \(checks - failures)/\(checks) PASS")
if failures > 0 { exit(1) }
