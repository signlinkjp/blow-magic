import Foundation

// No.029: the four shipping blockers as desktop checks.
//
//   swiftc ios/BlowMagic/CameraRecovery.swift ios/BlowMagic/PhotoSave.swift \
//          ios/BlowMagic/MouthAimCore.swift ios/BlowMagic/CustomStagePlacement.swift \
//          tests/no029/main.swift -o stage && ./stage
//
// Every value here comes from the same files the device build compiles. The AVFoundation calls,
// the Photos call and the SceneKit nodes are thin adapters over these decisions.

var failures = 0
func check(_ name: String, _ condition: Bool, _ detail: String = "") {
    if !condition { failures += 1 }
    print((condition ? "PASS " : "FAIL ") + name + (detail.isEmpty ? "" : "  [" + detail + "]"))
}
func near(_ a: Double, _ b: Double, _ tolerance: Double = 1e-6) -> Bool { abs(a - b) <= tolerance }

// ------------------------------------------------------------------ 1. camera recovery
let C = CameraRecovery.self
var st = C.State()
var now = 1000.0

// A fresh live request starts the session.
check("a live camera that is not running is started",
      C.decide(mode: .live, running: false, state: &st, now: now) == .start)
// A session without a first frame yet is given the longer start timeout.
check("a session that just started is not restarted within its first-frame window",
      C.decide(mode: .live, running: true, state: &st, now: now + 0.4) == .none)
check("the same session is recovered once the first-frame window runs out",
      C.decide(mode: .live, running: true, state: &st, now: now + 2.2) == .restart)
// Frames arrive: healthy, no action, attempts reset.
C.noteFrame(state: &st, now: now + 1.0)
check("a running session with a fresh frame does nothing",
      C.decide(mode: .live, running: true, state: &st, now: now + 1.0) == .none)
check("a healthy session has no pending attempts", st.attempts == 0)

// Silence while running: restart with a growing backoff, then a rebuild.
var silence = C.State()
silence.running = true
silence.lastLifeAt = 100
silence.requestedAt = 100
func nextCycle(_ state: inout CameraRecovery.State, _ t: inout Double) -> (CameraRecovery.Action, Double) {
    t = max(state.waitUntil, state.requestedAt + C.firstFrameTimeout) + 0.01
    let action = C.decide(mode: .live, running: true, state: &state, now: t)
    return (action, state.waitUntil - t)
}
var t = 101.05
let (a1, w1) = nextCycle(&silence, &t)
check("a silent running session is restarted", a1 == .restart, a1.rawValue)
let (a2, w2) = nextCycle(&silence, &t)
let (a3, w3) = nextCycle(&silence, &t)
check("the backoff grows between attempts", w1 < w2 && w2 < w3, "\(w1) \(w2) \(w3)")
check("every silent cycle is a restart until the limit", a2 == .restart && a3 == .restart)
var rebuilt = false
for _ in 0..<6 {
    let (action, _) = nextCycle(&silence, &t)
    if action == .rebuild { rebuilt = true; break }
}
check("four failed restarts rebuild the session instead of looping", rebuilt)
check("the backoff is bounded", C.backoff.allSatisfy { $0 > 0.2 && $0 <= 2.5 } && C.backoff == C.backoff.sorted())

// Interruption: a timestamp with a grace, never a latch.
var interruption = C.State()
interruption.running = true
interruption.lastLifeAt = 500
C.noteInterruption(state: &interruption, reason: C.videoInUseReason, now: 501)
check("an interruption inside its grace holds the retry (video in use)",
      C.decide(mode: .live, running: true, state: &interruption, now: 501.5) == .wait)
check("only one wait is needed inside the grace",
      C.decide(mode: .live, running: true, state: &interruption, now: 502.0) == .wait)
let afterGrace = 501 + C.grace(reason: C.videoInUseReason) + 0.01
check("after the grace the camera is retried even without an end notification",
      C.decide(mode: .live, running: true, state: &interruption, now: afterGrace) == .restart)
check("the video-in-use grace outlasts the AR screen hand-off",
      C.grace(reason: C.videoInUseReason) >= C.arHandoff)
check("an audio interruption releases quickly", C.grace(reason: C.audioInUseReason) < C.grace(reason: C.videoInUseReason))
var ended = C.State()
ended.running = true
ended.lastLifeAt = 0
C.noteInterruption(state: &ended, reason: C.videoInUseReason, now: 700)
C.noteInterruptionEnded(state: &ended, now: 700.2)
check("an interruption end clears the grace immediately", ended.interruptedAt == nil)

// Mode changes stop a session that is not wanted.
var off = C.State()
off.running = true
check("the screen asking for the camera to be off stops a running session",
      C.decide(mode: .off, running: true, state: &off, now: 900) == .stop)
check("an off camera that is already stopped does nothing",
      C.decide(mode: .off, running: false, state: &off, now: 900) == .none)
var audio = C.State()
audio.running = true
check("an AR (audio-only) screen releases the camera",
      C.decide(mode: .audioOnly, running: true, state: &audio, now: 900) == .stop)
check("the AR hand-off delay is short enough to feel instant",
      C.arHandoff >= 0.3 && C.arHandoff <= 1.0)

// A frame after a stall clears the attempts, so a second stall starts from the short backoff.
var recover = C.State()
recover.running = true
recover.lastLifeAt = 10
recover.requestedAt = 10
_ = C.decide(mode: .live, running: true, state: &recover, now: 12)
check("a stall counts an attempt", recover.attempts == 1)
C.noteFrame(state: &recover, now: 12.5)
check("a delivered frame resets the attempt counter", recover.attempts == 0 && recover.interruptedAt == nil)

// A session that never runs and keeps failing still ends in a rebuild.
var dead = C.State()
var rebuilds = 0
var clock = 2000.0
for _ in 0..<40 {
    clock += 0.5
    if C.decide(mode: .live, running: false, state: &dead, now: clock) == .rebuild { rebuilds += 1 }
}
check("a camera that never starts keeps trying and rebuilds periodically", rebuilds >= 2, "\(rebuilds)")

// ------------------------------------------------------------------ 1b. the camera switch
// Device report #78842: 「カメラ切り替えしたらインカメラじゃなくて、画面反転しただけになってますよ」.
// The camera being left was still running and still delivering frames, those frames read as
// health, the policy answered 「何もしない」 and `configure()` (the input swap) was never called —
// only the preview mirror flipped. `wired` is what settles a switch now.
var flip = C.State()
let tapAt = 4000.0
flip.running = true
C.noteFrame(state: &flip, now: tapAt - 1)
check("a wired, delivering camera needs no work",
      C.decide(mode: .live, wired: true, running: true, state: &flip, now: tapAt - 0.99) == .none)
C.noteSwitch(state: &flip, now: tapAt)
check("the switch request is remembered", flip.switchPending)
let atTap = C.decide(mode: .live, wired: false, running: true, state: &flip, now: tapAt + 0.01)
check("a switch on a running session rebuilds the input instead of doing nothing",
      atTap == .restart, atTap.rawValue)
check("the switch that was acted on is no longer pending", !flip.switchPending)
// Frames from the camera being left keep arriving while the input is swapped.
var swallowed = false
var clock2 = tapAt + 0.02
var oldCameraKeepsSending = true
var rebuildsWhileUnwired = 0
for _ in 0..<4 {
    clock2 += 1.05
    if oldCameraKeepsSending { C.noteFrame(state: &flip, now: clock2 - 0.01) }
    let act = C.decide(mode: .live, wired: false, running: true, state: &flip, now: clock2)
    if act == .none { swallowed = true }
    if act == .rebuild { rebuildsWhileUnwired += 1 }
}
check("frames from the old camera never make an unwired session look switched", !swallowed)
check("a switch that cannot complete is retried, not rebuilt into a loop", rebuildsWhileUnwired <= 1,
      "\(rebuildsWhileUnwired)")
// The new camera is in the session and delivering.
C.noteFrame(state: &flip, now: clock2 + 0.5)
check("once the new camera is wired and delivering, the pipeline is left alone",
      C.decide(mode: .live, wired: true, running: true, state: &flip, now: clock2 + 0.51) == .none)

// A switch before the session runs asks for the new camera to be built.
var coldFlip = C.State()
C.noteSwitch(state: &coldFlip, now: 5000)
check("a switch on a stopped session builds the new camera",
      C.decide(mode: .live, wired: false, running: false, state: &coldFlip, now: 5000.01) == .start)
check("a pending switch is not lost by the start action", !coldFlip.switchPending)

// Two taps in a row: the second one is not dropped by the first one's backoff.
var doubleTap = C.State()
doubleTap.running = true
C.noteFrame(state: &doubleTap, now: 6000)
C.noteSwitch(state: &doubleTap, now: 6000.10)
_ = C.decide(mode: .live, wired: false, running: true, state: &doubleTap, now: 6000.11)
C.noteSwitch(state: &doubleTap, now: 6000.20)
let secondTap = C.decide(mode: .live, wired: false, running: true, state: &doubleTap, now: 6000.21)
check("a second tap during the switch is answered at once", secondTap == .restart, secondTap.rawValue)

// An unwired session is worked on even when nothing asked for a switch (a failed input swap).
var unwired = C.State()
unwired.running = true
unwired.lastLifeAt = 7000
unwired.requestedAt = 7000
check("a session holding the wrong camera is not healthy",
      C.decide(mode: .live, wired: false, running: true, state: &unwired, now: 7000.02) == .restart)
// Leaving the live screen drops a request that never landed.
var abandoned = C.State()
C.noteSwitch(state: &abandoned, now: 8000)
_ = C.decide(mode: .audioOnly, wired: false, running: true, state: &abandoned, now: 8000.01)
check("closing the screen abandons a switch that never landed", !abandoned.switchPending)

// ------------------------------------------------------------------ 2. photo library
let P = PhotoSave.self
check("a first save asks for the add-only prompt",
      P.step(addOnly: .notDetermined, readWrite: .notDetermined) == .requestAddOnly)
check("add-only granted writes at add-only",
      P.step(addOnly: .authorized, readWrite: .authorized) == .write(.addOnly))
check("add-only limited writes at add-only",
      P.step(addOnly: .limited, readWrite: .limited) == .write(.addOnly))
check("add-only refused but full access granted still writes",
      P.step(addOnly: .denied, readWrite: .authorized) == .write(.readWrite))
check("add-only refused and full access not asked yet asks for it",
      P.step(addOnly: .denied, readWrite: .notDetermined) == .requestReadWrite)
check("both refused means Settings, not a silent failure",
      P.step(addOnly: .denied, readWrite: .denied) == .blocked)
check("restricted means Settings", P.step(addOnly: .restricted, readWrite: .restricted) == .blocked)
check("the blocked message names Settings",
      (P.message(for: .blocked) ?? "").contains("設定"))
check("a granted save has no message", P.message(for: .write(.addOnly)) == nil)
check("only denied/restricted need Settings",
      PhotoAccess.denied.needsSettings && PhotoAccess.restricted.needsSettings
      && !PhotoAccess.notDetermined.needsSettings && !PhotoAccess.limited.needsSettings)

// ------------------------------------------------------------------ 3. mouth aim
let M = MouthAimCore.self
let straight = M.solve(.init(hasNose: true, noseX: 0.5, noseY: 0.5, cornerAngle: 0, hasMouth: true))
check("a face square to the camera throws the magic up",
      near(straight.x, 0, 1e-9) && straight.y < -0.99, "\(straight.x),\(straight.y)")
let right = M.solve(.init(hasNose: true, noseX: 0.78, noseY: 0.5, cornerAngle: 0, hasMouth: true))
check("a face turned to the image right throws the magic right", right.x > 0.25, "\(right.x)")
let left = M.solve(.init(hasNose: true, noseX: 0.22, noseY: 0.5, cornerAngle: 0, hasMouth: true))
check("a face turned to the image left throws the magic left", left.x < -0.25, "\(left.x)")
check("left and right are symmetric", near(left.x, -right.x, 1e-9))
let levelTurn = M.solve(.init(hasNose: true, noseX: 0.78, noseY: 0.5, cornerAngle: 0, hasMouth: true))
let upTurn = M.solve(.init(hasNose: true, noseX: 0.78, noseY: 0.14, cornerAngle: 0, hasMouth: true))
check("looking up steepens a turned throw (more vertical than level)",
      abs(upTurn.x) < abs(levelTurn.x), "\(upTurn.x) vs \(levelTurn.x)")
let downTurn = M.solve(.init(hasNose: true, noseX: 0.78, noseY: 0.86, cornerAngle: 0, hasMouth: true))
check("looking down lowers a turned throw", downTurn.y > levelTurn.y, "\(downTurn.y) vs \(levelTurn.y)")
let down = M.solve(.init(hasNose: true, noseX: 0.5, noseY: 0.9, cornerAngle: 0, hasMouth: true))
check("a face looking straight down sends the magic down", down.y > 0.5, "\(down.y)")
let extreme = M.solve(.init(hasNose: true, noseX: 1.0, noseY: 1.0, cornerAngle: 3.0, hasMouth: true))
check("the throw is always a unit vector",
      near((extreme.x * extreme.x + extreme.y * extreme.y).squareRoot(), 1, 1e-6))
check("the throw never points into the user's lap",
      extreme.y <= M.maxDown + 1e-9 && down.y <= M.maxDown + 1e-9, "\(extreme.y)")
let jitter = M.solve(.init(hasNose: true, noseX: 0.54, noseY: 0.47, cornerAngle: 0, hasMouth: true))
check("a small tracking wobble is deadzoned", near(jitter.x, 0, 1e-9) && near(jitter.y, -1, 1e-9))
let rolled = M.solve(.init(hasNose: true, noseX: 0.5, noseY: 0.5, cornerAngle: 0.5, hasMouth: true))
check("a tilted head sends the magic diagonally", abs(rolled.x) > 0.15, "\(rolled.x)")
let noNose = M.solve(.init(hasNose: false, noseX: 0.9, noseY: 0.1, cornerAngle: nil, hasMouth: true))
check("no nose means no invented direction, just up with less authority",
      near(noNose.x, 0, 1e-9) && noNose.confidence > 0 && noNose.confidence < 1)
let noFace = M.solve(.init(hasNose: false, noseX: 0.5, noseY: 0.5, cornerAngle: nil, hasMouth: false))
check("no face at all has no confidence", noFace.confidence == 0)

// Smoothing: a step is approached gradually, never jumped, and the first frame is taken as-is.
let first = M.smooth(previous: nil, target: right, dt: 0.1)
check("the first aim frame is adopted", near(first.x, right.x, 1e-9))
var smoothed = (x: 0.0, y: -1.0)
var lastX = smoothed.x
var moved = 0.0
for _ in 0..<7 {
    let out = M.smooth(previous: smoothed, target: right, dt: 0.1)
    moved = max(moved, abs(out.x - smoothed.x))
    smoothed = (out.x, out.y)
}
check("the aim slides towards the face instead of snapping", moved < 0.85 * right.x, "\(moved)")
check("the aim reaches the face within a few frames", abs(smoothed.x - right.x) < 0.06, "\(smoothed.x) vs \(right.x)")
check("a smoothed aim stays a unit vector",
      near((smoothed.x * smoothed.x + smoothed.y * smoothed.y).squareRoot(), 1, 1e-6))

// ------------------------------------------------------------------ 4. imported character placement
let D = CustomStagePlacement.self
let tall = D.solve(lo: (x: -0.4, y: 0, z: -0.4), hi: (x: 0.4, y: 1.8, z: 0.4), viewWidth: 390, viewHeight: 844)!
let screenTall = D.screenFractions(tall, viewHeight: 844)
check("the imported character's feet land on the ground line",
      near(screenTall.feet, D.groundFraction, 0.005), "\(screenTall.feet)")
check("the imported character takes half the screen height",
      near(screenTall.feet - screenTall.head, D.heightFraction, 0.005), "\(screenTall.feet - screenTall.head)")
check("the whole character is above the control panel",
      screenTall.head > 0.05 && screenTall.feet <= D.groundFraction + 0.001)
check("the character sits in the upper half where the built-ins are framed",
      screenTall.head > 0.10 && screenTall.head < 0.30, "\(screenTall.head)")
check("the camera sits in front of the character", tall.cameraDistance > 0.5 && tall.cameraDistance < 20)
check("the contact shadow is wider than the character",
      tall.shadowWidth > tall.modelWidth && tall.shadowWidth > 0.3)
let wide = D.solve(lo: (x: -3, y: 0, z: -0.2), hi: (x: 3, y: 1.6, z: 0.2), viewWidth: 390, viewHeight: 844)!
let wideVisibleWidth = 2 * wide.cameraDistance * tan(21 * Double.pi / 180) * (390.0 / 844.0)
check("a wide character is pulled back instead of clipped",
      wide.cameraDistance > tall.cameraDistance && wide.modelWidth <= 0.92 * wideVisibleWidth + 1e-6,
      "width=\(wide.modelWidth) visible=\(wideVisibleWidth)")
check("the radius and depth of a model are normalised to one unit tall",
      near(tall.modelHeight, 1) && near(tall.scale, 1 / 1.8, 1e-9))
let tiny = D.solve(lo: (x: -0.5, y: 0, z: -0.5), hi: (x: 0.5, y: 0.02, z: 0.5), viewWidth: 390, viewHeight: 844)
check("a flat or empty model is refused instead of dividing by zero", tiny == nil || tiny!.scale.isFinite)
let flat = D.solve(lo: (x: -0.5, y: 0.5, z: -0.5), hi: (x: 0.5, y: 0.5, z: 0.5), viewWidth: 390, viewHeight: 844)
check("a flat model (a card) is fitted by its longest side instead of left unplaced",
      flat != nil && flat!.scale.isFinite && flat!.cameraDistance > 0.5)
let degenerate = D.solve(lo: (x: 1, y: 1, z: 1), hi: (x: 1, y: 1, z: 1), viewWidth: 390, viewHeight: 844)
check("a model with no extent at all is refused", degenerate == nil)
let tinyView = D.solve(lo: (x: -1, y: 0, z: -1), hi: (x: 1, y: 2, z: 1), viewWidth: 0, viewHeight: 0)
check("a zero viewport is refused", tinyView == nil)
let portrait = D.solve(lo: (x: -1, y: 0, z: -1), hi: (x: 1, y: 2, z: 1), viewWidth: 1179, viewHeight: 2556)!
check("the same fractions hold on a larger phone",
      near(D.screenFractions(portrait, viewHeight: 2556).feet, D.groundFraction, 0.005))
let landscape = D.solve(lo: (x: -1, y: 1, z: -1), hi: (x: 1, y: 3, z: 1), viewWidth: 844, viewHeight: 390)!
let land = D.screenFractions(landscape, viewHeight: 390)
check("a non-zero origin is handled (feet use the model's own bottom)",
      near(land.feet, D.groundFraction, 0.005) && near(land.feet - land.head, D.heightFraction, 0.005))


// ------------------------------------------------------------------ 5. mouth opening (No.031)
// The front camera casts while the mouth is open. The numbers below are the ones the phone runs:
// Vision's lip landmarks in, the spell's strength out.
let MO = MouthOpenCore.self
let closedLips: [(x: Double, y: Double)] = [(0.30, 0.50), (0.50, 0.502), (0.70, 0.50), (0.50, 0.498)]
let partedLips: [(x: Double, y: Double)] = [(0.30, 0.48), (0.50, 0.49), (0.70, 0.48), (0.50, 0.47)]
let wideLips: [(x: Double, y: Double)] = [(0.30, 0.40), (0.50, 0.62), (0.70, 0.40), (0.50, 0.18)]
let outer: [(x: Double, y: Double)] = [(0.25, 0.45), (0.50, 0.60), (0.75, 0.45), (0.50, 0.30)]

let mouthShut = MO.measure(innerLips: closedLips, outerLips: outer)
check("a shut mouth measures near zero", mouthShut != nil && mouthShut! < 0.05, "\(mouthShut ?? -1)")
check("a shut mouth casts nothing", MO.target(openness: mouthShut, firing: false) == 0)
let mouthParted = MO.measure(innerLips: partedLips, outerLips: outer)
check("lips merely parted stay under the start threshold",
      mouthParted != nil && mouthParted! < MO.openThreshold, "\(mouthParted ?? -1)")
let mouthWide = MO.measure(innerLips: wideLips, outerLips: outer)
check("a wide open mouth is measured as such", mouthWide != nil && mouthWide! > 0.2, "\(mouthWide ?? -1)")
check("a wide open mouth casts", MO.target(openness: mouthWide, firing: false) > 0.3)
check("a half open mouth keeps a spell alive that already started",
      MO.target(openness: 0.14, firing: true) > 0)
check("the same opening does not start a spell", MO.target(openness: 0.14, firing: false) == 0)
check("no lips, no spell", MO.target(openness: nil, firing: true) == 0)
check("a mouth getting wider gives a stronger spell",
      MO.target(openness: 0.30, firing: true) < MO.target(openness: 0.45, firing: true))
check("the same face at another distance measures the same",
      MO.measure(innerLips: wideLips.map { (x: $0.x * 2, y: $0.y * 2) },
                outerLips: outer.map { (x: $0.x * 2, y: $0.y * 2) }).map { near($0, mouthWide!) } == true)
check("no lips in the frame is nil, not zero", MO.measure(innerLips: [], outerLips: outer) == nil)
check("a degenerate face box is refused",
      MO.measure(innerLips: [(0.5, 0.5), (0.5, 0.6)], outerLips: [(0.5, 0.5), (0.5, 0.6)]) == nil)
var mouthOpen = 0.0
for _ in 0..<3 { mouthOpen = MO.smooth(previous: mouthOpen, target: 1, dt: 0.1) }
check("the spell rises within a third of a second", mouthOpen > 0.6, "\(mouthOpen)")
var mouthShutAgain = mouthOpen
for _ in 0..<8 { mouthShutAgain = MO.smooth(previous: mouthShutAgain, target: 0, dt: 0.1) }
check("the spell fades out after the mouth closes", mouthShutAgain == 0, "\(mouthShutAgain)")
check("smoothing never leaves 0…1", MO.smooth(previous: 0.5, target: 5, dt: 0.1) <= 1 && MO.smooth(previous: 0.5, target: -5, dt: 0.1) >= 0)

print(failures == 0 ? "No.029 desktop checks: ALL PASS" : "No.029 desktop checks: \(failures) FAILED")
if failures > 0 { exit(1) }
