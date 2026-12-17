import Foundation

// No.031: the front camera casts the spell while the mouth is open.
//
// The microphone is gone — it never answered on the device, and a spell that does not come out
// reads as a broken app. The face the camera is already tracking gives the same gesture without
// any permission: Vision reports the inner and the outer lip contours on every face pass, and how
// far apart the inner lips are says how wide the mouth is open.
//
// The opening is measured as a ratio (the inner lips' height over the outer lips' width), so it
// does not change when the face moves closer or further from the phone, and a smile or a closed
// mouth stays near zero. Two thresholds (open, then close) keep a mouth held at the edge from
// firing and stopping on every frame, and the strength follows the opening between them the way it
// used to follow the breath.
struct MouthOpenCore {
    /// A closed mouth measures about 0.02–0.06; a mouth opened for a spell measures 0.25 and up.
    static let openThreshold = 0.20
    /// Lower than `openThreshold`: once the spell is out, the mouth has to close properly to stop it.
    static let closeThreshold = 0.10
    /// Below this the lips are only parted; the spell still starts at a light power here.
    static let deadZone = 0.10
    /// How much more opening turns a light spell into a full one.
    static let span = 0.30
    /// The weakest spell a just-open mouth casts, so the first frame already draws particles.
    static let minimumPower = 0.15

    /// The inner-lip height over the outer-lip width, 0…1, or nil when the lips were not found.
    static func measure(innerLips: [(x: Double, y: Double)],
                        outerLips: [(x: Double, y: Double)]) -> Double? {
        guard innerLips.count >= 2, outerLips.count >= 2 else { return nil }
        let width = (outerLips.map { $0.x }.max() ?? 0) - (outerLips.map { $0.x }.min() ?? 0)
        guard width.isFinite, width > 0.01 else { return nil }
        let height = (innerLips.map { $0.y }.max() ?? 0) - (innerLips.map { $0.y }.min() ?? 0)
        let ratio = height / width
        return ratio.isFinite ? min(1, max(0, ratio)) : nil
    }

    /// The strength this face pass asks for, 0…1. `firing` keeps a spell alive down to the lower
    /// threshold instead of stopping the moment the mouth passes back under the upper one.
    static func target(openness: Double?, firing: Bool) -> Double {
        guard let value = openness, value.isFinite else { return 0 }
        guard value >= (firing ? closeThreshold : openThreshold) else { return 0 }
        let power = (value - deadZone) / span
        return power.isFinite ? min(1, max(minimumPower, power)) : 0
    }

    /// Follows the mouth at the 10 Hz face pass: quick to open, a little slower to close, so the
    /// spell does not flicker between frames. A value that has fallen to nearly nothing is 0, so
    /// the emitters stop instead of trailing a hairline of particles forever.
    static func smooth(previous: Double, target: Double, dt: Double) -> Double {
        let step = dt.isFinite ? min(0.2, max(0.01, dt)) : 0.1
        let seconds = target > previous ? 0.10 : 0.16
        let k = max(0.05, 1 - exp(-step / seconds))
        let value = previous + (target - previous) * k
        return value < 0.02 ? 0 : min(1, max(0, value))
    }
}
