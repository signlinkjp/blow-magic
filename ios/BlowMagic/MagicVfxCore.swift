import Foundation

/// No.037: shared numbers for the AR MAGIC!! fire / wind / water effect refresh.
///
/// The AR screen draws those three effects in SceneKit (`ARPlacement.swift` → `ARMagicVfxRig`):
/// fire is a five-layer plume (white-hot core jet, turbulent flame tongues, black smoke, sparks
/// and the omni mouth light), wind is a four-layer vortex (streaks, twisted rings, mist, debris)
/// and water is a four-layer jet (high-pressure stream, foam, gravity droplets, mist). This file
/// keeps the layer table and the bounded mouth light in plain Foundation so the desktop Swift
/// toolchain can test them, and the SceneKit rig reads the same numbers.
enum MagicVfxCore {
    /// SceneKit effects this refresh owns (indices of `Magic.allCases`: wind = 0, fire = 2,
    /// water = 4). Bubble, ice and petals keep their existing sphere sprites.
    static let effects: [Int] = [0, 2, 4]
    static func handles(_ effect: Int) -> Bool { effect == 0 || effect == 2 || effect == 4 }

    struct Layer {
        let name: String
        let birthRate: Double       // particles per second at full power
        let lifeSpan: Double        // seconds
        let powerExponent: Double   // emission follows power^exponent
    }

    // Layers ①–④ of each effect. Fire's layer ⑤ is the omni mouth light (`mouthGlow` below).
    static let windLayers: [Layer] = [
        Layer(name: "ribbons", birthRate: 52, lifeSpan: 0.55, powerExponent: 0.85),
        Layer(name: "rings", birthRate: 6.5, lifeSpan: 0.55, powerExponent: 0.80),
        Layer(name: "mist", birthRate: 26, lifeSpan: 0.90, powerExponent: 1.10),
        Layer(name: "debris", birthRate: 12, lifeSpan: 0.75, powerExponent: 1.00),
    ]
    static let fireLayers: [Layer] = [
        Layer(name: "core", birthRate: 90, lifeSpan: 0.11, powerExponent: 1.00),
        Layer(name: "flame", birthRate: 95, lifeSpan: 0.62, powerExponent: 0.90),
        Layer(name: "smoke", birthRate: 34, lifeSpan: 0.95, powerExponent: 1.20),
        Layer(name: "sparks", birthRate: 50, lifeSpan: 0.70, powerExponent: 1.10),
    ]
    static let waterLayers: [Layer] = [
        Layer(name: "jet", birthRate: 110, lifeSpan: 0.34, powerExponent: 0.80),
        Layer(name: "foam", birthRate: 54, lifeSpan: 0.50, powerExponent: 1.00),
        Layer(name: "droplets", birthRate: 56, lifeSpan: 0.85, powerExponent: 1.00),
        Layer(name: "mist", birthRate: 24, lifeSpan: 1.00, powerExponent: 1.10),
    ]

    static func layers(_ effect: Int) -> [Layer] {
        switch effect {
        case 0: return windLayers
        case 2: return fireLayers
        case 4: return waterLayers
        default: return []
        }
    }

    static func birthRate(_ layer: Layer, power: Double) -> Double {
        guard power.isFinite, power > 0.02 else { return 0 }
        return layer.birthRate * pow(min(1, power), layer.powerExponent)
    }

    /// Steady-state live particles (birthRate × lifeSpan) at the given power: the budget the
    /// SceneKit systems may hold at once. Each particle is one sprite in one system draw, so
    /// this stays far below the old 96-sphere-node ceiling and keeps 60 fps headroom.
    static func liveCount(_ effect: Int, power: Double = 1) -> Double {
        layers(effect).reduce(0) { $0 + birthRate($1, power: power) * $1.lifeSpan }
    }
    static let liveCap: Double = 160

    /// Layer ⑤ / mouth light: the omni light at the mouth.
    ///
    /// No.037 replaces the old `650 * power²` omni, which clipped every PBR facet near the mouth
    /// to white/yellow against the dark scale grooves (the "zebra" flash on the T-Rex). The
    /// intensity is now bounded (`maxGlowIntensity`) and pulsed so the jaw and chest get a warm
    /// orange bounce while the scales keep their texture; water is a cool blue-white bounce and
    /// wind a pale cyan one. Bubble, ice and petals use the same bounded table.
    struct Glow {
        let r: Double
        let g: Double
        let b: Double
        let intensity: Double
    }
    static let maxGlowIntensity: Double = 96
    static func mouthGlow(effect: Int, power raw: Double, time rawTime: Double) -> Glow {
        let p = raw.isFinite ? min(1, max(0, raw)) : 0
        guard p > 0.001 else { return Glow(r: 1, g: 1, b: 1, intensity: 0) }
        let t = rawTime.isFinite ? rawTime : 0
        let firePulse = 0.86 + 0.10 * sin(t * 19.0) + 0.04 * sin(t * 43.0 + 1.1)
        let windPulse = 0.92 + 0.08 * sin(t * 11.0)
        let waterPulse = 0.88 + 0.10 * sin(t * 15.0 + 0.5) + 0.04 * sin(t * 31.0)
        let base = pow(p, 1.5)
        switch effect {
        case 2: return Glow(r: 1.00, g: 0.55, b: 0.20, intensity: min(maxGlowIntensity, 88 * base * firePulse))
        case 0: return Glow(r: 0.78, g: 0.92, b: 1.00, intensity: min(maxGlowIntensity, 42 * base * windPulse))
        case 4: return Glow(r: 0.62, g: 0.86, b: 1.00, intensity: min(maxGlowIntensity, 72 * base * waterPulse))
        case 1: return Glow(r: 0.65, g: 0.90, b: 1.00, intensity: min(maxGlowIntensity, 44 * base))
        case 3: return Glow(r: 0.48, g: 0.78, b: 1.00, intensity: min(maxGlowIntensity, 66 * base))
        default: return Glow(r: 1.00, g: 0.55, b: 0.75, intensity: min(maxGlowIntensity, 50 * base))
        }
    }
}
