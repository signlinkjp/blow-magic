import Foundation

// No.029: where the magic leaves the mouth, in image space (x to the right, y downward — the
// same space as `MouthSample.point`, so `MagicMath.aspectFill` carries it onto the screen).
//
// The front camera used to throw every cast straight up with a random sideways spread. The
// request from the device was: 「口を認識出来てたら、方向を口の向きや方向性に合わせて発射する」.
//
// The direction is read from the geometry the face already gives, not from a pose convention
// whose sign would have to be guessed:
//
//   * the nose tip is the most forward point of the face, so it projects toward whichever side
//     the face is turned — right of the face-box centre means the face points right, above the
//     centre means it points up (yaw and pitch, whichever way Vision signs them);
//   * the line between the mouth corners is the head's roll, so a tilted head throws the magic
//     diagonally instead of straight up.
//
// A 2D stream cannot show "toward the camera", so a face square to the phone keeps the cast
// going up; turning the head swings it sideways, looking down flattens it towards the floor, and
// every extreme is clamped, deadzoned and smoothed so a jittery 10 Hz face pass cannot wag it.
struct MouthAimCore {
    struct Input {
        /// True when the nose landmarks were present in this frame.
        var hasNose = false
        /// Nose tip inside the face box, 0…1 (x to the image right).
        var noseX = 0.5
        /// Nose tip inside the face box, 0…1 (0 = top of the box).
        var noseY = 0.5
        /// Angle of the mouth-corner line in image space, or nil when the lips were not found.
        var cornerAngle: Double? = nil
        /// True when the lips were found at all.
        var hasMouth = false
    }

    /// Unit vector in image space, plus how much it should be trusted.
    struct Output: Equatable {
        var x: Double
        var y: Double
        var confidence: Double
        static let neutral = Output(x: 0, y: -1, confidence: 0)
    }

    /// Below these the nose offset is tracking noise, not a turn.
    static let deadZoneX = 0.10
    static let deadZoneY = 0.08
    /// How far a full nose offset swings the stream sideways.
    static let gainX = 1.25
    /// Looking up steepens the stream (already vertical), so it only needs a little weight;
    /// looking down has to flatten it against the up baseline, so it needs more.
    static let upGain = 1.05
    static let downGain = 2.60
    /// The head's roll is followed at a little over half strength; a head tilt is not a cast aim.
    static let rollGain = 0.55
    static let maxRoll = 0.55
    /// Nothing may point further than this below the horizon (cos ≈ 0.8 → 37° down), so an
    /// extreme angle never throws the magic into the user's lap.
    static let maxDown = 0.80
    /// Seconds for the aim to catch up with the face; long enough to smooth, short enough to aim.
    static let smoothingSeconds = 0.16
    static let minStep = 0.08

    static func solve(_ input: Input) -> Output {
        guard input.hasNose else {
            // The face is there but the nose was not: keep the cast going up, with less authority.
            return Output(x: 0, y: -1, confidence: input.hasMouth ? 0.55 : 0)
        }
        var dx = (clamp(input.noseX, 0, 1) - 0.5) * 2
        let dyUp = (0.5 - clamp(input.noseY, 0, 1)) * 2
        if abs(dx) < deadZoneX { dx = 0 }
        var dy = dyUp
        if abs(dy) < deadZoneY { dy = 0 }
        var vx = dx * gainX
        var vy = dy >= 0 ? -1.0 - dy * upGain : -1.0 + (-dy) * downGain
        if let roll = input.cornerAngle, roll.isFinite {
            vx = clamp(vx, -4, 4)
            vy = clamp(vy, -4, 4)
            let angle = clamp(roll, -maxRoll, maxRoll) * rollGain
            let c = cos(angle), s = sin(angle)
            let rx = vx * c - vy * s
            let ry = vx * s + vy * c
            vx = rx
            vy = ry
        }
        return limit(x: vx, y: vy, confidence: 1)
    }

    /// Normalise and keep the stream out of the floor.
    static func limit(x: Double, y: Double, confidence: Double) -> Output {
        guard x.isFinite, y.isFinite else { return Output.neutral }
        var length = (x * x + y * y).squareRoot()
        if length < 0.0001 { return Output(x: 0, y: -1, confidence: confidence) }
        var ux = x / length, uy = y / length
        if uy > maxDown {
            uy = maxDown
            length = (1 - uy * uy).squareRoot()
            ux = ux < 0 ? -length : length
        }
        return Output(x: ux, y: uy, confidence: confidence)
    }

    /// Exponential smoothing towards the target; the first frame is taken as-is.
    static func smooth(previous: (x: Double, y: Double)?, target: Output, dt: Double) -> Output {
        guard target.confidence > 0 else {
            return previous.map { Output(x: $0.x, y: $0.y, confidence: 0) } ?? .neutral
        }
        guard let previous = previous else {
            return limit(x: target.x, y: target.y, confidence: target.confidence)
        }
        let step = max(0, min(0.08, dt.isFinite ? dt : 0.1))
        let k = max(minStep, 1 - exp(-step / smoothingSeconds))
        let x = previous.x + (target.x - previous.x) * k
        let y = previous.y + (target.y - previous.y) * k
        return limit(x: x, y: y, confidence: target.confidence)
    }

    static func clamp(_ value: Double, _ low: Double, _ high: Double) -> Double {
        value.isFinite ? min(high, max(low, value)) : low
    }
}
