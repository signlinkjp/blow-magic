import Foundation

/// No.027: sample math for the recording mix. Kept free of AVFoundation so the same code can be
/// compiled and exercised on Linux (`tests/audio-mix/main.swift`) as well as on iOS.
///
/// The recorded soundtrack is the app's own effect signal plus the microphone. Both are already
/// normalised audio (the effects are scaled by the effect/volume sliders on their player nodes,
/// the microphone is the voice-processing output of the play-and-record session), so they are
/// summed and passed through a soft limiter: linear up to `knee`, then a smooth tanh shoulder
/// that approaches ±1.0 (in single precision it can round all the way to 1.0 for huge input).
/// The result cannot hard-clip: 16-bit PCM conversion clamps to the Int16 range.
enum AudioMix {
    /// Below this magnitude the mix is passed through unchanged.
    static let knee: Float = 0.75
    /// The limiter's upper bound.
    static let ceiling: Float = 1.0

    /// Smooth limiter for one sample. Non-finite input becomes silence.
    static func softLimit(_ value: Float) -> Float {
        guard value.isFinite else { return 0 }
        let magnitude = abs(value)
        if magnitude <= knee { return value }
        let shoulder = ceiling - knee
        let limited = knee + shoulder * tanhf((magnitude - knee) / shoulder)
        return value < 0 ? -limited : limited
    }

    /// Sums effect and microphone samples at the given gains and limits the result.
    static func mix(sfx: Float, mic: Float, sfxGain: Float = 1, micGain: Float = 1) -> Float {
        softLimit(sfx * gain(sfxGain) + mic * gain(micGain))
    }

    /// Signed 16-bit PCM value of the mixed sample. Always inside Int16's range.
    static func int16(sfx: Float, mic: Float, sfxGain: Float = 1, micGain: Float = 1) -> Int16 {
        let value = mix(sfx: sfx, mic: mic, sfxGain: sfxGain, micGain: micGain)
        let scaled = (value * Float(Int16.max)).rounded()
        return Int16(max(Float(Int16.min), min(Float(Int16.max), scaled)))
    }

    /// A silent block of the given length (used when a recording captured no samples, so the
    /// file still carries a valid audio track).
    static func silence(count: Int) -> [Int16] {
        [Int16](repeating: 0, count: max(0, count))
    }

    private static func gain(_ value: Float) -> Float {
        value.isFinite ? min(1, max(0, value)) : 0
    }
}
