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

// ---- framing: the whole silhouette fits inside the frame on every screen shape
// Measured from the shipped GLBs with the node transforms applied: the same numbers Filament
// reports as its asset bounding box and `CreatureLabPose.computeBounds` now returns.
let trexBounds = CreatureStageCore.Bounds(minX: -0.1436, minY: 0, minZ: -0.499,
                                          maxX: 0.1436, maxY: 0.4158, maxZ: 0.4996)
let dragonBounds = CreatureStageCore.Bounds(minX: -3.9923, minY: 0, minZ: -5.6166,
                                            maxX: 3.9923, maxY: 3.7975, maxZ: 2.5628)
let screens: [(String, Double, Double)] = [
    ("390x844", 390, 844),     // iPhone portrait
    ("1080x2400", 1080, 2400), // tall Android portrait (9:20)
    ("1179x2556", 1179, 2556), // iPhone 15 Pro
    ("768x1024", 768, 1024),   // iPad portrait
    ("2400x1080", 2400, 1080)  // landscape
]
/// Projected height, in view fractions, of one box inside the model's bounds at a given
/// framing. Used to compare the dragon before and after No.028-B on the same box (its body).
private func projectedHeight(bounds: CreatureStageCore.Bounds, box: CreatureStageCore.Bounds,
                             camera: CreatureStageCore.Camera, frame: CreatureStageCore.Frame,
                             w: Double, h: Double) -> Double {
    let scale = 1 / max(1e-4, bounds.maxY - bounds.minY)
    let cx = (bounds.minX + bounds.maxX) * 0.5
    let cz = (bounds.minZ + bounds.maxZ) * 0.5
    let vp = CreatureStageCore.viewProjection(camera, width: w, height: h)
    let root = CreatureStageCore.rootMatrix(frame)
    var top = Double.greatestFiniteMagnitude
    var bottom = -Double.greatestFiniteMagnitude
    for x in [box.minX, box.maxX] {
        for y in [box.minY, box.maxY] {
            for z in [box.minZ, box.maxZ] {
                let local = Vec3((x - cx) * scale, (y - bounds.minY) * scale, (z - cz) * scale)
                let p = CreatureStageCore.project(root.transform(local), vp, width: w, height: h)
                top = min(top, p.y / h)
                bottom = max(bottom, p.y / h)
            }
        }
    }
    return bottom - top
}

for (label, bounds, key) in [("trex", trexBounds, "trex"), ("dragon", dragonBounds, "fire-dragon")] {
    let guide = CreatureStageCore.FramingGuide.forCreature(key)
    for (name, w, h) in screens {
        let fr = CreatureStageCore.framing(bounds: bounds, width: w, height: h, guide: guide)
        let tag = "\(label) \(name)"
        check("\(tag) box fits the frame", fr.fits, "w=\(fr.widthFraction) h=\(fr.heightFraction)")
        check("\(tag) stays within the guide width", fr.widthFraction <= guide.maxWidthFraction + 0.01,
              "w=\(fr.widthFraction)")
        // A guide that frames a body box may fall back to the shipped whole-silhouette fit where
        // that already fills more of the frame (iPad, landscape); then the guide's gate is not
        // the one that decided it.
        let fellBack = fr.heightFraction > guide.maxHeightFraction + 0.01
        if fellBack {
            let shipped = CreatureStageCore.framing(bounds: bounds, width: w, height: h)
            check("\(tag) falls back to the shipped fit",
                  abs(fr.camera.distance - shipped.camera.distance) < 1e-9 &&
                  abs(fr.heightFraction - shipped.heightFraction) < 1e-9,
                  "h=\(fr.heightFraction) shipped=\(shipped.heightFraction)")
        } else {
            check("\(tag) stays within the guide height", fr.heightFraction <= guide.maxHeightFraction + 0.01,
                  "h=\(fr.heightFraction)")
        }
        check("\(tag) is inside the screen",
              fr.left >= -0.01 && fr.right <= 1.01 && fr.top >= -0.01 && fr.bottom <= 1.01,
              "x=[\(fr.left),\(fr.right)] y=[\(fr.top),\(fr.bottom)]")
        check("\(tag) keeps the ground line on screen", fr.bottom <= 0.89 && fr.bottom > 0.35, "bottom=\(fr.bottom)")
        // on a tall phone the width is what binds, so the framed box must actually fill it
        // (the dragon's fit is height-bound on purpose: its body is taller than it is wide)
        if w / h < 0.6 && guide.focus == nil {
            check("\(tag) still fills the width", fr.widthFraction >= 0.80, "w=\(fr.widthFraction)")
        }
        print(String(format: "framing %@ %4.0fx%-4.0f distance=%.2f width=%.1f%% height=%.1f%% full=%.0f%%x%.0f%% x=[%.0f,%.0f] y=[%.0f,%.0f]",
                     label, w, h, fr.camera.distance, fr.widthFraction * 100, fr.heightFraction * 100,
                     fr.fullWidthFraction * 100, fr.fullHeightFraction * 100,
                     fr.left * w, fr.right * w, fr.top * h, fr.bottom * h))
        // the mouth the magic leaves from must stay on screen with the resolved camera
        let frVp = CreatureStageCore.viewProjection(fr.camera, width: w, height: h)
        let mouth = CreatureStageCore.project(CreatureStageCore.mouthWorld(spec: trex, headWorld: headWorld, jawWorld: jawOpen),
                                              frVp, width: w, height: h)
        check("\(tag) keeps the magic origin on screen", mouth.visible, "\(mouth)")
        // running the solver on its own answer must not drift (the renderers reuse one result)
        let again = CreatureStageCore.framing(bounds: bounds, camera: fr.camera, frame: fr.frame,
                                              width: w, height: h, guide: guide)
        check("\(tag) framing is stable",
              abs(again.widthFraction - fr.widthFraction) < 2e-3 && abs(again.heightFraction - fr.heightFraction) < 2e-3,
              "\(again.widthFraction)/\(fr.widthFraction)")
    }
}

// No.028-B: the dragon is framed on its body and head so it reads as large as the T. rex, while
// the T. rex keeps the whole-silhouette numbers it shipped with.
for (name, w, h) in screens {
    let dragonGuide = CreatureStageCore.FramingGuide.forCreature("fire-dragon")
    let dragonFraming = CreatureStageCore.framing(bounds: dragonBounds, width: w, height: h, guide: dragonGuide)
    let before = CreatureStageCore.framing(bounds: dragonBounds, width: w, height: h)
    let body = dragonGuide.focus!
    let beforeBody = projectedHeight(bounds: dragonBounds, box: body, camera: before.camera,
                                     frame: before.frame, w: w, h: h)
    let afterBody = projectedHeight(bounds: dragonBounds, box: body, camera: dragonFraming.camera,
                                    frame: dragonFraming.frame, w: w, h: h)
    let grow = afterBody / max(1e-6, beforeBody)
    // No.028-D: the follow-up pulls the dragon back to 33-34% of the height (about 1.75-1.8x
    // the No.028 body); the wing roots stay in and only the tips leave the sides.
    let portraitPhone = w / h < 0.6
    let wanted = portraitPhone ? 1.7 : 1.0
    check("dragon body is \(grow)x the No.028 size on \(name)", grow >= wanted && grow <= 1.85,
          "before=\(beforeBody) after=\(afterBody)")
    if portraitPhone {
        check("dragon body is 33-34% of the screen height on \(name)",
              dragonFraming.heightFraction >= 0.33 - 0.001 && dragonFraming.heightFraction <= 0.34 + 0.001,
              "h=\(dragonFraming.heightFraction)")
    }
    // on a tall phone the whole silhouette is wider than the screen: the wing tips are out
    if portraitPhone {
        check("dragon wings leave the sides on \(name)", dragonFraming.fullWidthFraction > 1.05,
              "full=\(dragonFraming.fullWidthFraction)")
    }
    // the head and the mouth stay inside: the flame must have somewhere to go
    let vpFramed = CreatureStageCore.viewProjection(dragonFraming.camera, width: w, height: h)
    let rootFramed = CreatureStageCore.rootMatrix(dragonFraming.frame)
    let modelScale = 1 / (dragonBounds.maxY - dragonBounds.minY)
    let modelCX = (dragonBounds.minX + dragonBounds.maxX) * 0.5
    let modelCZ = (dragonBounds.minZ + dragonBounds.maxZ) * 0.5
    func onScreen(_ point: Vec3) -> CreatureStageCore.Projected {
        let local = Vec3((point.x - modelCX) * modelScale,
                         (point.y - dragonBounds.minY) * modelScale,
                         (point.z - modelCZ) * modelScale)
        return CreatureStageCore.project(rootFramed.transform(local), vpFramed, width: w, height: h)
    }
    let headTop = onScreen(Vec3(0, 3.49, 2.3))
    let headMouth = onScreen(Vec3(0, 2.847, 2.477))
    check("dragon head stays in frame on \(name)", headTop.visible && headTop.y >= 0 && headTop.y <= h,
          "top=\(headTop)")
    check("dragon mouth stays in frame on \(name)", headMouth.visible && headMouth.y >= 0 && headMouth.y <= h,
          "mouth=\(headMouth)")
    // the T. rex is untouched: same distance and box as before the guide existed
    let trexNow = CreatureStageCore.framing(bounds: trexBounds, width: w, height: h)
    let trexWhole = CreatureStageCore.framing(bounds: trexBounds, width: w, height: h,
                                              guide: CreatureStageCore.FramingGuide.whole)
    check("T. rex framing is unchanged on \(name)",
          abs(trexNow.camera.distance - trexWhole.camera.distance) < 1e-9 &&
          abs(trexNow.widthFraction - trexWhole.widthFraction) < 1e-9 &&
          abs(trexNow.heightFraction - trexWhole.heightFraction) < 1e-9,
          "\(trexNow.camera.distance)/\(trexWhole.camera.distance)")
}

// a wide dragon on a tall phone needs a longer lens than the long, narrow T. rex
let trexPortrait = CreatureStageCore.framing(bounds: trexBounds, width: 1080, height: 2400)
let dragonPortrait = CreatureStageCore.framing(bounds: dragonBounds, width: 1080, height: 2400)
check("wide creature pulls the camera back further",
      dragonPortrait.camera.distance > trexPortrait.camera.distance + 1,
      "trex=\(trexPortrait.camera.distance) dragon=\(dragonPortrait.camera.distance)")
let short = CreatureStageCore.framing(bounds: trexBounds, width: 2400, height: 1080)
check("wide screen frames by height instead", short.heightFraction > 0.70 && short.widthFraction < 0.40,
      "w=\(short.widthFraction) h=\(short.heightFraction)")
check("framing clamps a degenerate viewport",
      CreatureStageCore.framing(bounds: trexBounds, width: 0, height: 0).fits)
let root = CreatureStageCore.rootMatrix()
let feet = CreatureStageCore.project(root.transform(Vec3(0, 0, 0)), vp, width: 390, height: 844)
let top = CreatureStageCore.project(root.transform(Vec3(0, 1, 0)), vp, width: 390, height: 844)
check("the default placement is centred", abs(feet.x - 195) < 2, "x=\(feet.x)")
check("creature stands on screen", feet.y > 0 && feet.y < 844, "y=\(feet.y)")
check("default placement is a readable size", abs(feet.y - top.y) / 844 >= 0.15 && abs(feet.y - top.y) / 844 <= 0.85,
      "fraction=\(abs(feet.y - top.y) / 844)")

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
