import Foundation

// No.027: pure-Swift checks for AudioMix (the recorded effects + microphone mix).
// Compiled together with ios/BlowMagic/AudioMix.swift by tests/recording_audio_contract.py.
var passed = 0
func check(_ name: String, _ condition: Bool) {
    if !condition { fatalError("FAIL " + name) }
    passed += 1
    print("PASS " + name)
}

// Linear region passes the samples through unchanged.
check("silence is digital silence", AudioMix.softLimit(0) == 0 && AudioMix.int16(sfx: 0, mic: 0) == 0)
check("below the knee is unchanged", AudioMix.softLimit(0.5) == 0.5 && AudioMix.softLimit(-0.75) == -0.75)
check("effect alone passes through", AudioMix.mix(sfx: 0.4, mic: 0) == 0.4)
check("microphone alone passes through", AudioMix.mix(sfx: 0, mic: -0.3) == -0.3)

// Sum of two in-range signals stays within the limiter's ceiling.
var worst: Float = 0
for i in -200...200 {
    for j in -200...200 {
        let v = AudioMix.mix(sfx: Float(i) / 100, mic: Float(j) / 100)
        if !v.isFinite { fatalError("non-finite mix at \(i),\(j)") }
        worst = max(worst, abs(v))
        if abs(v) > 1.0 + 1e-5 { fatalError("mix exceeded 1.0: \(v) at \(i),\(j)") }
    }
}
check("40,401 effect/microphone combinations never exceed 1.0 (worst \(worst))", worst <= 1.0 + 1e-5 && worst > 0.9)

// The limiter is continuous at the knee and odd-symmetric.
let justBelow = AudioMix.softLimit(AudioMix.knee - 1e-4)
let justAbove = AudioMix.softLimit(AudioMix.knee + 1e-4)
check("limiter is continuous at the knee", abs(justBelow - justAbove) < 1e-3)
check("limiter is odd-symmetric", abs(AudioMix.softLimit(2.4) + AudioMix.softLimit(-2.4)) < 1e-6)
check("extreme input stays within the ceiling", AudioMix.softLimit(1000) <= 1 && AudioMix.softLimit(1000) > 0.999)
check("non-finite input becomes silence", AudioMix.softLimit(.nan) == 0 && AudioMix.softLimit(.infinity) == 0)

// 16-bit conversion is clamped and rounds.
check("int16 positive peak stays in range", AudioMix.int16(sfx: 1, mic: 1) >= 32765 && AudioMix.int16(sfx: 1, mic: 1) <= Int16.max)
check("int16 negative peak stays in range", AudioMix.int16(sfx: -1, mic: -1) <= -32765 && AudioMix.int16(sfx: -1, mic: -1) >= Int16.min)
check("int16 half", abs(Int(AudioMix.int16(sfx: 0.5, mic: 0)) - 16384) <= 1)
check("gains are clamped to 0...1", AudioMix.mix(sfx: 0.5, mic: 0.5, sfxGain: 9, micGain: Float.nan) == AudioMix.softLimit(0.5))
check("silence block has the requested length", AudioMix.silence(count: 1024).count == 1024 && AudioMix.silence(count: 0).isEmpty)

print("AudioMix: \(passed) PASS")
