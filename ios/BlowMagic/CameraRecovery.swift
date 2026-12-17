import Foundation

// No.029: the rules that decide what the capture pipeline does next, written without
// AVFoundation so a desktop build can test them.
//
// Build 10 froze on the device in two states that had no way out, and both of them were
// decisions rather than broken AVFoundation calls:
//
//   * `start()` returned early when the object still thought it was active, and `stop()` from the
//     AR screen could land after that start, leaving an inactive capture that nothing restarted;
//     the screen sat on a frozen frame with 「カメラ準備中」.
//   * `interrupted` was a latch. It was cleared only by `AVCaptureSessionInterruptionEnded`, a
//     notification iOS does not post while the other client is the app's own ARKit session, so
//     the watchdog skipped the session forever and the screen sat on 「カメラ切替中」.
//
// The state machine below has no latch: an interruption is a timestamp with a grace period, a
// stall is measured from the last frame, and every path ends in a start / restart with a bounded
// backoff and finally a rebuild on a fresh session. Nothing here can stay stuck.
enum CameraRecovery {
    /// What the screen in front of the camera wants. The owning screen sets it; nothing else does.
    enum Mode: String { case off, audioOnly, live }

    /// The one thing to do now.
    enum Action: String { case none, stop, start, restart, rebuild, wait }

    struct State {
        var running = false
        /// When a frame last arrived, or when the last start/restart was issued.
        var lastLifeAt: TimeInterval = 0
        /// When a start/restart was issued, so a session that never delivers still times out.
        var requestedAt: TimeInterval = 0
        /// Set by an interruption notification; cleared when its grace period ends or a frame
        /// arrives, never latched on a notification that may not come.
        var interruptedAt: TimeInterval? = nil
        var interruptionReason = CameraRecovery.otherReason
        /// Consecutive failed recoveries inside one stall, reset by a fresh frame.
        var attempts = 0
        var waitUntil: TimeInterval = 0
        /// The user asked for the other camera. A frame from the camera being left is not
        /// evidence that the switch happened, so this is never cleared by a frame: it clears when
        /// an action that rebuilds the input is issued, or when the camera is not wanted.
        var switchPending = false
    }

    // AVCaptureSession.InterruptionReason raw values. The enum is @available(iOS 9+), but this
    // file is compiled on Linux for the tests, so the numbers are named here instead.
    static let videoInUseReason = 1
    static let audioInUseReason = 2
    static let multipleAppsReason = 3
    static let insufficientResourcesReason = 4
    static let otherReason = 0

    /// A session that never delivered a first frame after a start is given longer than one that
    /// simply stopped: `startRunning()` itself can take a moment on a cold device.
    static let firstFrameTimeout: TimeInterval = 1.8
    /// A running session with no frame for this long is stalled.
    static let silentTimeout: TimeInterval = 1.0
    /// How long an interruption may hold the device before this side starts retrying anyway.
    /// ARKit releases the camera asynchronously after `pause()`, so the video-in-use grace has to
    /// outlast the AR screen's dismissal, not just a notification hop.
    static func grace(reason: Int) -> TimeInterval {
        switch reason {
        case videoInUseReason: return 1.6
        case audioInUseReason: return 0.5
        case multipleAppsReason, insufficientResourcesReason, otherReason: return 1.2
        default: return 1.2
        }
    }
    /// Backoff between recovery attempts, then a rebuild.
    static let backoff: [TimeInterval] = [0.30, 0.60, 1.20, 2.40]
    /// Restarts allowed inside one stall before the session itself is rebuilt.
    static let maxAttempts = 4
    /// A live camera is handed the device only after the AR screen has really let go of it.
    static let arHandoff: TimeInterval = 0.55

    static func timeout(state: State) -> TimeInterval {
        state.lastLifeAt >= state.requestedAt && state.lastLifeAt > 0 ? silentTimeout : firstFrameTimeout
    }

    /// True when the session is running and a frame arrived inside its timeout.
    static func healthy(state: State, running: Bool, now: TimeInterval) -> Bool {
        guard running else { return false }
        let reference = max(state.lastLifeAt, state.requestedAt)
        guard reference > 0 else { return false }
        return now - reference <= timeout(state: state)
    }

    /// Decide the next action and move the state on. `mode` is what the owner wants, `running` is
    /// what AVFoundation says, and `wired` is whether the session really holds the camera that was
    /// asked for.
    ///
    /// No.028-C: `wired` is what settles a camera switch. The camera being left keeps running and
    /// keeps delivering frames after the user taps the switch button, and those frames read as
    /// health: the answer was 「何もしない」, `configure()` was never called, the session kept its
    /// old input, and the only thing that changed was the preview mirror — the device report
    /// #78842 「カメラ切り替えしたらインカメラじゃなくて、画面反転しただけ」.
    static func decide(mode: Mode, wired: Bool = true, running: Bool, state: inout State, now: TimeInterval) -> Action {
        state.running = running
        if mode != .live {
            state.attempts = 0
            state.waitUntil = 0
            state.interruptedAt = nil
            state.switchPending = false
            return running ? .stop : .none
        }
        // A switch or an unwired session is an unfinished job, whatever the frames say.
        if wired && !state.switchPending && healthy(state: state, running: running, now: now) {
            state.attempts = 0
            state.interruptedAt = nil
            return .none
        }
        // The device can still be held by the client that interrupted us (the AR screen's own
        // session, another app, a call). Wait out the grace rather than hammering the session.
        if let at = state.interruptedAt {
            if now - at >= grace(reason: state.interruptionReason) {
                state.interruptedAt = nil
            } else {
                return .wait
            }
        }
        if now < state.waitUntil { return .wait }
        if !running && state.requestedAt == 0 { state.requestedAt = now }
        state.attempts += 1
        if state.attempts > maxAttempts {
            // Four restarts in a row produced nothing: stop trusting this session object.
            state.attempts = 0
            state.requestedAt = now
            state.waitUntil = now + backoff[backoff.count - 1]
            state.switchPending = false
            return .rebuild
        }
        state.requestedAt = now
        state.waitUntil = now + backoff[min(state.attempts - 1, backoff.count - 1)]
        // These two are the actions that rebuild the input, so the switch is now on its way.
        state.switchPending = false
        return running ? .restart : .start
    }

    /// A frame arrived: the pipeline is healthy, whatever it was doing.
    static func noteFrame(state: inout State, now: TimeInterval) {
        state.lastLifeAt = now
        state.requestedAt = now
        state.attempts = 0
        state.interruptedAt = nil
    }

    /// An interruption started. Recorded with its reason; the grace above is what releases it.
    static func noteInterruption(state: inout State, reason: Int, now: TimeInterval) {
        state.interruptedAt = now
        state.interruptionReason = reason
    }

    static func noteInterruptionEnded(state: inout State, now: TimeInterval) {
        state.interruptedAt = nil
        state.waitUntil = 0
        state.requestedAt = now
    }

    /// The user tapped the camera switch: the old session is stopped, so nothing is trusted, and
    /// no frame that arrives from the camera being left can end the switch before it is made.
    static func noteSwitch(state: inout State, now: TimeInterval) {
        state.running = false
        state.lastLifeAt = 0
        state.requestedAt = now
        state.attempts = 0
        state.waitUntil = 0
        state.interruptedAt = nil
        state.switchPending = true
    }
}
