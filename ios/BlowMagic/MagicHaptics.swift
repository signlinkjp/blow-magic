import Foundation
import UIKit

/// No.028-C: the vibration the phone gives while the magic happens (T-set「バイブ」).
///
/// `HapticCore` is the whole decision layer and is mirrored line for line in `HapticCore.kt`:
/// which moment vibrates, how hard, and the edge detection that turns a continuous breath into a
/// start, a peak and a release instead of a buzz that runs for as long as the child blows. The
/// renderers and the audio engine only call it, so both phones feel the same thing and the
/// desktop tests can check the timings without a device.
///
/// `MagicHaptics` is the thin iOS player: it reads the 設定 「バイブ」 switch and drives
/// `UIImpactFeedbackGenerator` / `UINotificationFeedbackGenerator`.
public enum HapticCore {

    /// One thing the player feels. The raw table lives in `cue(_:power:)`.
    public enum Event: String, CaseIterable {
        case castStart      // a breath or a hold becomes a cast
        case castPeak       // the breath climbs into the strong end of the same cast
        case castEnd        // the cast is released
        case magicSelect    // another magic was picked
        case cameraSwitch   // front / back camera
        case creatureToggle // 3D character on / off
        case panelToggle    // the control panel was shown or hidden
        case captureShutter // a photo was taken
        case recordStart    // a video recording started
        case recordStop     // …and stopped
        case saved          // a photo or video reached the library
        case failed         // a cast, a save or a recording failed
    }

    /// What the player should do, in the terms both platforms have.
    public struct Cue: Equatable {
        public enum Kind: String { case impact, selection, success, warning, error }
        public var kind: Kind
        /// 0…1. On iOS this is `impactOccurred(intensity:)`, on Android the vibration amplitude.
        public var intensity: Double
        /// 0…1. Android keeps the sharp end short; iOS picks the impact style from it.
        public var sharpness: Double
        /// How long the buzz lasts on Android, in seconds (iOS ignores it).
        public var duration: Double
        public init(kind: Kind, intensity: Double, sharpness: Double, duration: Double) {
            self.kind = kind; self.intensity = intensity; self.sharpness = sharpness; self.duration = duration
        }
    }

    // ---------------------------------------------------------------- the table

    /// Breath that reaches this much power starts a cast; dropping below `releasePower` ends it.
    public static let startPower = 0.12
    public static let releasePower = 0.05
    /// A cast that climbs to this power gives the deep second pulse, once.
    public static let peakPower = 0.80
    /// The same moment cannot re-trigger inside this many seconds (a breath wobbles at the edges).
    public static let retriggerSeconds = 0.35

    public static func cue(_ event: Event, power: Double = 0.5) -> Cue {
        let p = power.isFinite ? min(1, max(0, power)) : 0.5
        switch event {
        case .castStart:
            // A gentle breath is a light tick; a full blow is a solid thump.
            return Cue(kind: .impact, intensity: 0.45 + 0.55 * p, sharpness: 0.35, duration: 0.045)
        case .castPeak:
            return Cue(kind: .impact, intensity: 1.0, sharpness: 0.8, duration: 0.07)
        case .castEnd:
            return Cue(kind: .impact, intensity: 0.3, sharpness: 0.2, duration: 0.03)
        case .magicSelect:
            return Cue(kind: .selection, intensity: 0.55, sharpness: 0.5, duration: 0.02)
        case .cameraSwitch:
            return Cue(kind: .impact, intensity: 0.55, sharpness: 0.4, duration: 0.04)
        case .creatureToggle:
            return Cue(kind: .impact, intensity: 0.7, sharpness: 0.5, duration: 0.05)
        case .panelToggle:
            return Cue(kind: .selection, intensity: 0.4, sharpness: 0.3, duration: 0.02)
        case .captureShutter:
            return Cue(kind: .impact, intensity: 0.85, sharpness: 0.9, duration: 0.05)
        case .recordStart:
            return Cue(kind: .impact, intensity: 0.75, sharpness: 0.6, duration: 0.05)
        case .recordStop:
            return Cue(kind: .success, intensity: 0.7, sharpness: 0.4, duration: 0.06)
        case .saved:
            return Cue(kind: .success, intensity: 0.8, sharpness: 0.4, duration: 0.06)
        case .failed:
            return Cue(kind: .error, intensity: 0.9, sharpness: 0.6, duration: 0.09)
        }
    }

    /// The media layer already announces itself through the kit's sound names; the same moment
    /// gets the same buzz without every button having to remember.
    public static func event(forSound name: String) -> Event? {
        switch name {
        case "ui_switch_camera": return .cameraSwitch
        case "ui_shutter": return .captureShutter
        case "rec_start": return .recordStart
        case "rec_stop": return .recordStop
        default: return nil
        }
    }

    // ---------------------------------------------------------------- breath -> events

    /// Turns the breath stream into the few moments worth a buzz. Pure state: feed it the same
    /// numbers and both platforms emit the same sequence (the tests do exactly that).
    public struct Session {
        public private(set) var casting = false
        public private(set) var peaked = false
        private var lastStart = -1.0e9

        public init() {}

        public mutating func update(power: Double, touch: Bool, seconds: Double) -> [Event] {
            let p = power.isFinite ? min(1, max(0, power)) : 0
            let t = seconds.isFinite ? seconds : 0
            let active = touch || p > (casting ? releasePower : startPower)
            var out: [Event] = []
            if active && !casting {
                casting = true
                peaked = false
                // A breath that wobbles around the threshold must not machine-gun the motor.
                if t - lastStart >= retriggerSeconds {
                    lastStart = t
                    out.append(.castStart)
                }
            } else if active && !peaked && p >= peakPower {
                peaked = true
                out.append(.castPeak)
            } else if !active && casting {
                casting = false
                peaked = false
                out.append(.castEnd)
            }
            return out
        }

        /// Leaves a cast that was cut off by leaving the screen, so returning starts fresh.
        public mutating func reset() {
            casting = false
            peaked = false
        }
    }
}

/// The iOS player for `HapticCore`. Main-thread only, like `MagicAudio`.
public final class MagicHaptics {
    private var session = HapticCore.Session()
    private let impact = UIImpactFeedbackGenerator(style: .medium)
    private let soft = UIImpactFeedbackGenerator(style: .soft)
    private let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private let selection = UISelectionFeedbackGenerator()
    private let notification = UINotificationFeedbackGenerator()
    /// The 設定 「バイブ」 switch. Absent means on, which is what a fresh install should feel.
    public var enabled: Bool { UserDefaults.standard.object(forKey: "magic.haptic") as? Bool ?? true }

    public init() { prepare() }

    /// Warms the Taptic Engine so the first cast of a session is not late.
    public func prepare() {
        impact.prepare(); soft.prepare(); rigid.prepare(); selection.prepare(); notification.prepare()
    }

    public func play(_ event: HapticCore.Event, power: Double = 0.5) {
        guard enabled else { return }
        let cue = HapticCore.cue(event, power: power)
        let intensity = CGFloat(min(1, max(0.05, cue.intensity)))
        switch cue.kind {
        case .impact:
            let generator: UIImpactFeedbackGenerator = cue.sharpness >= 0.7 ? rigid : (cue.intensity < 0.5 ? soft : impact)
            generator.impactOccurred(intensity: intensity)
            generator.prepare()
        case .selection:
            selection.selectionChanged()
            selection.prepare()
        case .success:
            notification.notificationOccurred(.success)
            notification.prepare()
        case .warning:
            notification.notificationOccurred(.warning)
            notification.prepare()
        case .error:
            notification.notificationOccurred(.error)
            notification.prepare()
        }
    }

    /// A sound the media layer just played, translated into its haptic (if it has one).
    public func play(sound: String) {
        guard let event = HapticCore.event(forSound: sound) else { return }
        play(event)
    }

    /// Called from the same frame tick that drives the magic: `power` is the breath (or the held
    /// cast button), `ready` false means there is no source yet so nothing should buzz.
    public func update(power: Double, touch: Bool, ready: Bool, seconds: Double = ProcessInfo.processInfo.systemUptime) {
        guard enabled, ready else {
            session.reset()
            return
        }
        for event in session.update(power: power, touch: touch, seconds: seconds) {
            play(event, power: power)
        }
    }

    public func reset() { session.reset() }
}
