import Foundation

/// No.037 / No.038 / No.039: shared numbers for the AR MAGIC!! effect refresh and the 迫力 slider.
///
/// All six spells (wind 0, bubble 1, fire 2, ice 3, water 4, petals 5) are drawn by the SceneKit
/// rig (`ARPlacement.swift` → `ARMagicVfxRig`): every effect has four layers — fire has a fifth,
/// the additive `halo` glow (No.039) — and the mouth light is the bounded `mouthGlow` table
/// below. Before No.038 only wind / fire / water left the old `SCNSphere` path and bubble / ice /
/// petals stayed as small emissive balls; the 迫力 slider scales size, density, speed, spread and
/// opacity across all six.
///
/// No.039 (fire quality parity with LIVE MAGIC): the AR rig now also reads the LIVE flame table
/// (`FlameStyle.scale(level:creature:)`, T-Rex 1.8× / dragon 1.0×) and the LIVE glow numbers
/// below (`fireGlowRadius` / `fireGlowGrowth` / `fireGlowStrength` / `fireGlowCore`), so the same
/// creature + 炎の大きさ + 迫力 produces the same flame on both cameras.
///
/// No.040 (AR fire coverage guard, `fireLayerGain`): the fire layers take a *bounded* combined
/// gain of 迫力 × 炎の大きさ so the AR plume — drawn in real-world metres about a metre from the
/// lens — keeps its outline and leaves the creature and background visible at MAX 200%.
///
/// The layer table is the 1.0× (標準) baseline. `scale` is the 迫力 multiplier (0.5× … 2.0×,
/// default 2.0× = MAX):
///   size     = scale                      (太さ・大きさ: every sprite is `scale`× bigger)
///   density  = 1 + 0.6·(scale − 1)        (迫力: 1.6× live sprites at MAX)
///   alpha    = 1 / (1 + 0.25·(scale − 1)) (overdraw guard: 0.8× alpha at MAX so big additive
///                                          sprites do not blow the frame to white)
///   speed    = 1 + 0.15·(scale − 1)
///   spread   = 1 + 0.35·(scale − 1)
///   stretch  = 1 + 0.35·(scale − 1)
/// Keeping this file plain Foundation lets the desktop Swift toolchain test it (`tests/vfx`).
enum MagicVfxCore {
    /// SceneKit effects this refresh owns: all six spells of `Magic.allCases` (wind, bubble, fire,
    /// ice, water, petals). The old sphere path in ARPlacement stays as a fallback only.
    static let effects: [Int] = [0, 1, 2, 3, 4, 5]
    static func handles(_ effect: Int) -> Bool { (0...5).contains(effect) }

    struct Layer {
        let name: String
        let birthRate: Double       // particles per second at full power, 標準 (1.0×)
        let lifeSpan: Double        // seconds
        let powerExponent: Double   // emission follows power^exponent
    }

    // Layers ①–④ of each effect. Fire / water / wind keep the No.037 table; bubble, ice and petals
    // get their own four-layer tables. Fire's layers: ① core jet ② flame tongues ③ halo glow
    // (No.039, the additive light-spill LIVE draws with its glow sprite) ④ smoke ⑤ sparks; plus the
    // omni mouth light (`mouthGlow`).
    static let windLayers: [Layer] = [
        Layer(name: "ribbons", birthRate: 52, lifeSpan: 0.55, powerExponent: 0.85),
        Layer(name: "rings", birthRate: 6.5, lifeSpan: 0.55, powerExponent: 0.80),
        Layer(name: "mist", birthRate: 26, lifeSpan: 0.90, powerExponent: 1.10),
        Layer(name: "debris", birthRate: 12, lifeSpan: 0.75, powerExponent: 1.00),
    ]
    static let bubbleLayers: [Layer] = [
        Layer(name: "film", birthRate: 18, lifeSpan: 1.15, powerExponent: 0.85),
        Layer(name: "globules", birthRate: 46, lifeSpan: 0.75, powerExponent: 0.90),
        Layer(name: "glints", birthRate: 46, lifeSpan: 0.60, powerExponent: 1.00),
        Layer(name: "mist", birthRate: 16, lifeSpan: 1.10, powerExponent: 1.10),
    ]
    static let fireLayers: [Layer] = [
        Layer(name: "core", birthRate: 90, lifeSpan: 0.11, powerExponent: 1.00),
        Layer(name: "flame", birthRate: 95, lifeSpan: 0.62, powerExponent: 0.90),
        // No.039: the additive halo behind the flame tongues. LIVE draws the same light spill as a
        // glow sprite per particle (`glowStrength = 0.54`, radius `(2.15 + f·2.3) ×` puff radius).
        // No.040: 60/s over 0.45 s stacked ~43 additive glows into a second plume in AR; 36/s over
        // 0.42 s (24 at MAX, 15 at 標準) keeps it a glow that follows the tongues.
        Layer(name: "halo", birthRate: 36, lifeSpan: 0.42, powerExponent: 0.95),
        Layer(name: "smoke", birthRate: 34, lifeSpan: 0.95, powerExponent: 1.20),
        Layer(name: "sparks", birthRate: 50, lifeSpan: 0.70, powerExponent: 1.10),
    ]

    // ------------------------------------------------------------------ No.039 炎の光 (peak parity)
    //
    // These are the LIVE MAGIC canvas numbers (MagicScreen.swift fire draw: glow radius
    // `(2.15 + f·2.3) × flame`, `glowStrength = 0.54`, glow sprite `renderGlow(1.00, 0.56, 0.16, 0.50)`
    // with alpha `core · (1 − t)^2.2`). The AR halo layer and its texture read the same values so
    // the flame is equally bright on both cameras.
    static let fireGlowRadius: Double = 2.15
    static let fireGlowGrowth: Double = 2.3
    static let fireGlowStrength: Double = 0.54
    static let fireGlowCore: Double = 0.50
    static let fireGlowRGB: (r: Double, g: Double, b: Double) = (1.00, 0.56, 0.16)
    /// Layers of the fire that take the LIVE 炎の大きさ multiplier (T-Rex 1.8× / dragon 1.0×).
    /// LIVE scales the flame puff (and its glow, which is derived from the puff radius) only —
    /// smoke, embers and the core jet stay at their own size.
    static func fireFlameGainLayer(_ effect: Int, _ name: String) -> Bool {
        effect == 2 && (name == "flame" || name == "halo")
    }

    // ------------------------------------------------------------------ No.040 AR fire coverage guard
    //
    // Build 23 (No.039) stacked every fire multiplier in AR — 迫力 size 2.0 × 炎の大きさ T-Rex 1.8
    // × content presence 1.35 — and added the additive halo. The tongues left the mouth ~1 m from
    // the lens as 0.3–0.4 m additive sprites, so a few frames into a cast the whole camera view
    // saturated to white (tools/lab/ar_fire_guard_preview.py reproduces it). The fire layers keep
    // both controls (still monotonic: 50–200% and 小/標準/大 each change the flame) through a
    // bounded gain, and the halo rides inside the tongue outline as a glow:
    //
    //   flame: (1 + 0.30·(s − 1)) × (1 + 0.30·(flame − 1)), capped at fireMaxSizeGain
    //          MAX + T-Rex 標準: 1.30 × 1.24 = 1.61   (Build 23: 2.00 × 1.80 = 3.60)
    //          MAX + T-Rex 大   : 1.30 × 1.40 = 1.82 → capped 1.70
    //          標準 + T-Rex 標準: 1.24   /   標準 + ドラゴン: 1.00
    //   halo : fireHaloGain × the flame gain (0.60 → 0.97 at MAX, 0.60 at 標準 + ドラゴン)
    static let fireSizeSlope: Double = 0.30
    static let fireFlameSlope: Double = 0.30
    static let fireHaloGain: Double = 0.60
    static let fireMaxSizeGain: Double = 1.70
    /// AR halo opacity as a fraction of the LIVE a² fade (`fireGlowStrength` 0.54 → 0.54/0.23/0.04
    /// at f = 0/0.35/0.72). No.040 keeps 60% of it so the additive glow stays a light spill.
    static let fireHaloOpacity: Double = 0.60
    /// Combined bounded size gain of a fire layer (1 for every other layer and spell).
    static func fireLayerGain(effect: Int, name: String, scale rawScale: Double, flame rawFlame: Double) -> Double {
        guard fireFlameGainLayer(effect, name) else { return 1 }
        let s = clampScale(rawScale)
        let f = rawFlame.isFinite ? min(2.34, max(0.64, rawFlame)) : 1
        let gain = min(fireMaxSizeGain, (1 + fireSizeSlope * (s - 1)) * (1 + fireFlameSlope * (f - 1)))
        return name == "halo" ? gain * fireHaloGain : gain
    }
    static let iceLayers: [Layer] = [
        Layer(name: "shards", birthRate: 60, lifeSpan: 0.55, powerExponent: 0.85),
        Layer(name: "core", birthRate: 70, lifeSpan: 0.14, powerExponent: 0.95),
        Layer(name: "snow", birthRate: 55, lifeSpan: 0.95, powerExponent: 1.00),
        Layer(name: "mist", birthRate: 24, lifeSpan: 1.10, powerExponent: 1.10),
    ]
    static let waterLayers: [Layer] = [
        Layer(name: "jet", birthRate: 110, lifeSpan: 0.34, powerExponent: 0.80),
        Layer(name: "foam", birthRate: 54, lifeSpan: 0.50, powerExponent: 1.00),
        Layer(name: "droplets", birthRate: 56, lifeSpan: 0.85, powerExponent: 1.00),
        Layer(name: "mist", birthRate: 24, lifeSpan: 1.00, powerExponent: 1.10),
    ]
    static let petalsLayers: [Layer] = [
        Layer(name: "petals", birthRate: 48, lifeSpan: 1.15, powerExponent: 0.85),
        Layer(name: "ribbons", birthRate: 40, lifeSpan: 0.70, powerExponent: 0.90),
        Layer(name: "sparkles", birthRate: 46, lifeSpan: 0.65, powerExponent: 1.00),
        Layer(name: "mist", birthRate: 18, lifeSpan: 1.10, powerExponent: 1.10),
    ]

    static func layers(_ effect: Int) -> [Layer] {
        switch effect {
        case 0: return windLayers
        case 1: return bubbleLayers
        case 2: return fireLayers
        case 3: return iceLayers
        case 4: return waterLayers
        case 5: return petalsLayers
        default: return []
        }
    }

    // ------------------------------------------------------------------ 迫力 (power slider)

    static let scaleMin: Double = 0.5
    static let scaleMax: Double = 2.0
    static let scaleStandard: Double = 1.0
    /// Default: MAX (200%) — the "大迫力" look the user asked for, dialable down to 50%.
    static let scaleDefault: Double = 2.0
    /// Presets shown as chips under the slider: 控えめ / 標準 / 大 / MAX.
    static let scalePresets: [(name: String, value: Double)] = [
        ("控えめ", 0.5), ("標準", 1.0), ("大", 1.5), ("MAX", 2.0),
    ]

    /// Clamp to 50%–200% and quantise to 1% steps; NaN / infinity fall back to MAX.
    static func clampScale(_ raw: Double) -> Double {
        guard raw.isFinite else { return scaleDefault }
        let v = min(scaleMax, max(scaleMin, raw))
        return (v * 100).rounded() / 100
    }
    static func sizeScale(_ raw: Double) -> Double { clampScale(raw) }
    static func densityScale(_ raw: Double) -> Double { 1 + 0.6 * (clampScale(raw) - 1) }
    static func alphaScale(_ raw: Double) -> Double {
        let s = clampScale(raw)
        return s <= 1 ? 1 : 1 / (1 + 0.25 * (s - 1))
    }
    static func speedScale(_ raw: Double) -> Double { 1 + 0.15 * (clampScale(raw) - 1) }
    static func spreadScale(_ raw: Double) -> Double { 1 + 0.35 * (clampScale(raw) - 1) }
    static func stretchScale(_ raw: Double) -> Double { 1 + 0.35 * (clampScale(raw) - 1) }
    static func percent(_ raw: Double) -> Int { Int((clampScale(raw) * 100).rounded()) }

    static func birthRate(_ layer: Layer, power: Double, scale: Double = 1) -> Double {
        guard power.isFinite, power > 0.02 else { return 0 }
        return layer.birthRate * densityScale(scale) * pow(min(1, power), layer.powerExponent)
    }

    /// Steady-state live particles (birthRate × lifeSpan) at the given power and 迫力 scale: the
    /// budget the SceneKit systems may hold at once. At 標準 (1.0) the numbers match No.037; at
    /// MAX (2.0) the biggest effect (fire, with its No.040 halo 36/s × 0.42 s) holds ~242 sprites across its five systems (5 draw
    /// calls) — still far below the old 96-node sphere path's per-frame Swift cost, and bounded
    /// by `liveCap` so a stuck breath can never grow without limit.
    static func liveCount(_ effect: Int, power: Double = 1, scale: Double = 1) -> Double {
        layers(effect).reduce(0) { $0 + birthRate($1, power: power, scale: scale) * $1.lifeSpan }
    }
    static let liveCap: Double = 280

    /// LIVE canvas (SwiftUI Canvas) fractional emission budget. Matches `MagicMath.timedSpawn`
    /// exactly at 標準 and scales density / cap with the slider: cap 160 at ≤1.0 → 256 at MAX.
    static func liveCap(scale raw: Double) -> Int {
        Int((160 * max(1, densityScale(raw))).rounded())
    }
    static func liveSpawn(power: Float, live: Int, dt: Double, carry: inout Double, scale: Double) -> Int {
        guard power.isFinite, power > 0.025, dt.isFinite else { carry = 0; return 0 }
        let density = densityScale(scale)
        let base = Double(max(1, Int(min(1, power) * 4)))
        let total = min(8, max(0, carry)) + base * 30 * min(0.05, max(0, dt)) * density
        let whole = Int(total)
        carry = total - Double(whole)
        let cap = liveCap(scale: scale)
        let perFrame = max(1, Int((6 * max(1, density)).rounded()))
        return min(max(0, cap - live), min(perFrame, whole))
    }

    /// Layer ⑤ / mouth light: the omni light at the mouth.
    ///
    /// No.037 replaces the old `650 * power²` omni, which clipped every PBR facet near the mouth
    /// to white/yellow against the dark scale grooves (the "zebra" flash on the T-Rex). The
    /// intensity is now bounded (`maxGlowIntensity`) and pulsed so the jaw and chest get a warm
    /// orange bounce while the scales keep their texture; water is a cool blue-white bounce and
    /// wind a pale cyan one. Bubble, ice and petals use the same bounded table.
    ///
    /// No.038: the 迫力 slider lifts the glow by up to 1.25× at MAX, still under the same cap
    /// (`maxGlowIntensity = 96`) so the zebra fix stays intact.
    struct Glow {
        let r: Double
        let g: Double
        let b: Double
        let intensity: Double
    }
    static let maxGlowIntensity: Double = 96
    static func mouthGlow(effect: Int, power raw: Double, time rawTime: Double, scale: Double = 1) -> Glow {
        let p = raw.isFinite ? min(1, max(0, raw)) : 0
        guard p > 0.001 else { return Glow(r: 1, g: 1, b: 1, intensity: 0) }
        let t = rawTime.isFinite ? rawTime : 0
        let firePulse = 0.86 + 0.10 * sin(t * 19.0) + 0.04 * sin(t * 43.0 + 1.1)
        let windPulse = 0.92 + 0.08 * sin(t * 11.0)
        let waterPulse = 0.88 + 0.10 * sin(t * 15.0 + 0.5) + 0.04 * sin(t * 31.0)
        let base = pow(p, 1.5) * (1 + 0.25 * max(0, clampScale(scale) - 1))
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

/// No.038 / No.039: shared limits, storage keys and transforms for the モデル調整 controls — model
/// size and up/down pitch (plus the existing left/right yaw) on both LIVE MAGIC and AR MAGIC.
/// Plain Foundation so the desktop tests can check clamping and the pitch sign.
enum MagicModelAdjust {
    static let scaleMin: Double = 0.4
    static let scaleMax: Double = 2.5
    static let scaleDefault: Double = 1.0
    static let pitchMin: Double = -45
    static let pitchMax: Double = 45
    static let pitchDefault: Double = 0
    static let yawMin: Double = -180
    static let yawMax: Double = 180

    /// UserDefaults / @AppStorage keys (the iOS equivalent of localStorage). Shared by LIVE and AR
    /// so a size or pitch chosen in one mode is already in force in the other.
    static let storageScale = "magic.modelScale"
    static let storagePitch = "magic.modelPitch"
    static let storageYaw = "magic.modelYaw"
    static let storageVfxPower = "magic.vfxPower"

    static func liveScale(_ raw: Double) -> Double {
        guard raw.isFinite else { return scaleDefault }
        return min(scaleMax, max(scaleMin, raw))
    }
    /// AR keeps its wider No.023-K range (0.1×–5×) so the existing pinch / slider contract stays.
    static func arScale(_ raw: Double) -> Double {
        guard raw.isFinite else { return scaleDefault }
        return min(5.0, max(0.1, raw))
    }
    static func pitch(_ raw: Double) -> Double {
        guard raw.isFinite else { return pitchDefault }
        return min(pitchMax, max(pitchMin, raw))
    }
    static func yaw(_ raw: Double) -> Double {
        guard raw.isFinite else { return 0 }
        let x = raw.truncatingRemainder(dividingBy: 360)
        return x > 180 ? x - 360 : (x < -180 ? x + 360 : x)
    }
    /// Total LIVE yaw: the imported model's own saved yaw plus the shared 左右 slider.
    static func liveYaw(custom: Double, shared: Double) -> Double {
        yaw((custom.isFinite ? custom : 0) + yaw(shared))
    }
    static func pitchRadians(_ raw: Double) -> Double { pitch(raw) * .pi / 180 }

    /// AR world space: the creature's forward is local +X, up is +Y, so a positive "上向き" pitch
    /// is a positive rotation around the local Z axis. The rig's particles emit along local +X
    /// from a mouth node under the content transform, so the plume follows automatically.
    static func arPitchAngle(_ raw: Double) -> Double { pitchRadians(raw) }

    /// No.039: the AR content orientation as a unit quaternion (x, y, z, w): yaw around the
    /// vertical axis, then the model pitch around its own local +Z (forward +X → up +Y).
    /// `R_y(yaw) · R_z(pitch)`:
    ///   v = (sin(p/2)·sin(y/2), cos(p/2)·sin(y/2), sin(p/2)·cos(y/2)), w = cos(p/2)·cos(y/2)
    /// Plain Foundation so tests/ar-fast can prove the sliders and drags actually turn the model.
    static func arOrientation(yawRadians: Double, pitchDeg: Double) -> (x: Double, y: Double, z: Double, w: Double) {
        let yaw = yawRadians.isFinite ? yawRadians : 0
        let halfYaw = yaw * 0.5
        let halfPitch = pitchRadians(pitchDeg) * 0.5
        return (sin(halfPitch) * sin(halfYaw),
                cos(halfPitch) * sin(halfYaw),
                sin(halfPitch) * cos(halfYaw),
                cos(halfPitch) * cos(halfYaw))
    }
    /// The creature's forward direction (+X) after `arOrientation` — content space (before the
    /// placement anchor's own yaw). A positive yaw turns it, a positive pitch lifts it.
    static func arForward(yawRadians: Double, pitchDeg: Double) -> (x: Double, y: Double, z: Double) {
        let yaw = yawRadians.isFinite ? yawRadians : 0
        let p = pitchRadians(pitchDeg)
        return (cos(p) * cos(yaw), sin(p), -cos(p) * sin(yaw))
    }
    /// World-space forward including the placement anchor yaw (the anchor is built with
    /// `ARPlacementPolicy.frontYaw`, so anchor 0 / yaw 0 / pitch 0 faces the camera).
    static func arWorldForward(anchorYawRadians: Double, yawRadians: Double, pitchDeg: Double) -> (x: Double, y: Double, z: Double) {
        let f = arForward(yawRadians: yawRadians, pitchDeg: pitchDeg)
        let a = anchorYawRadians.isFinite ? anchorYawRadians : 0
        return (f.x * cos(a) + f.z * sin(a), f.y, -f.x * sin(a) + f.z * cos(a))
    }

    /// No.039: AR drag-to-turn limits (deg per point of finger travel) and the free-mode aim yaw.
    /// In 自由方向 (faceMode off) the slider / drag yaw drives the model immediately; with 人物を狙う
    /// on, the face tracker keeps ownership of the yaw (the slider is disabled on screen).
    static let dragYawDegreesPerPoint: Double = 0.45
    static let dragPitchDegreesPerPoint: Double = 0.20
    static func dragYaw(startYawDeg: Double, deltaX: Double) -> Double {
        guard deltaX.isFinite else { return yaw(startYawDeg) }
        return yaw(startYawDeg + deltaX * dragYawDegreesPerPoint)
    }
    static func dragPitch(startPitchDeg: Double, deltaY: Double) -> Double {
        guard deltaY.isFinite else { return pitch(startPitchDeg) }
        return pitch(startPitchDeg - deltaY * dragPitchDegreesPerPoint)
    }
    static func freeAimYaw(faceMode: Bool, trackedYaw: Double, sliderYawDeg: Double) -> Double {
        if faceMode { return trackedYaw.isFinite ? trackedYaw : 0 }
        guard sliderYawDeg.isFinite else { return 0 }
        return sliderYawDeg * .pi / 180
    }

    /// LIVE MAGIC (built-in stage and imported model): the model faces +Z toward the camera, so
    /// a positive "上向き" pitch is a negative rotation around X. Degrees for the renderer.
    static func livePitchXDegrees(_ raw: Double) -> Double { -pitch(raw) }

    /// 2D fallback creature (before the 3D model loads): rotate a projected local point around the
    /// body centre so the software-drawn creature and its muzzle follow the same pitch slider.
    /// Screen Y grows downward; positive pitch always lifts the head (mirrored for flip).
    static func liveFallbackPoint(x: Double, y: Double, flip: Bool, pitchDeg: Double) -> (x: Double, y: Double) {
        let a = pitch(pitchDeg) * .pi / 180 * (flip ? -1 : 1)
        let px = 0.0, py = -0.35
        let dx = x - px, dy = y - py
        return (px + dx * cos(a) + dy * sin(a), py - dx * sin(a) + dy * cos(a))
    }

    // ------------------------------------------------------------------ No.041 顔の向き (head / neck)
    //
    // Direct hand control of the face direction on both 3D creatures (🦖 T-REX `DEF-head` +
    // `DEF-neck.01–04`, 🐉 ドラゴン `Head` + `Neck1–4`). A one-finger drag in 顔の向き mode (or the
    // 顔の左右 / 顔の上下 sliders) stores a user offset shared by LIVE MAGIC and AR MAGIC; the head
    // bone takes the full value and the last neck bone adds `headNeckShare` of it — the same 0.38
    // share the face-tracking cue uses in `CreatureStageCore.step` (`neckShare`). Positive 左右 is a
    // turn to the screen right; positive 上下 is 上向き (look up), the same sign as 上下の向き.
    static let headYawMin: Double = -45
    static let headYawMax: Double = 45
    static let headPitchMin: Double = -20
    static let headPitchMax: Double = 20
    static let headYawDefault: Double = 0
    static let headPitchDefault: Double = 0
    static let headNeckShare: Double = 0.38
    static let storageHeadYaw = "magic.headYaw"
    static let storageHeadPitch = "magic.headPitch"

    static func clampHeadYaw(_ raw: Double) -> Double {
        guard raw.isFinite else { return headYawDefault }
        return min(headYawMax, max(headYawMin, raw))
    }
    static func clampHeadPitch(_ raw: Double) -> Double {
        guard raw.isFinite else { return headPitchDefault }
        return min(headPitchMax, max(headPitchMin, raw))
    }
    /// One-finger drag in 顔の向き mode: right drag turns the head to the screen right, up drag
    /// lifts it (上向き). Same degrees-per-point as the body drag.
    static func headDragYaw(startDeg: Double, deltaX: Double) -> Double {
        guard deltaX.isFinite else { return clampHeadYaw(startDeg) }
        return clampHeadYaw(startDeg + deltaX * dragYawDegreesPerPoint)
    }
    static func headDragPitch(startDeg: Double, deltaY: Double) -> Double {
        guard deltaY.isFinite else { return clampHeadPitch(startDeg) }
        return clampHeadPitch(startDeg - deltaY * dragPitchDegreesPerPoint)
    }
    /// Splits a manual 顔の向き offset into the `CreatureLabPose.StageCue` degrees. The cue's head
    /// pitch rotates about the bone's right axis where a positive value looks *down* (the
    /// face-tracking cue), so the user-facing 上向き positive is negated here.
    static func headCue(yawDeg: Double, pitchDeg: Double) -> (headYaw: Double, headPitch: Double, neckYaw: Double, neckPitch: Double) {
        let y = clampHeadYaw(yawDeg)
        let p = -clampHeadPitch(pitchDeg)
        return (y, p, y * headNeckShare, p * headNeckShare)
    }
    /// AR: the head aim direction in the content node's space (model aim rotated by the placement
    /// orientation yaw) → the (yawRadians, pitchDeg) pair fed to `arOrientation`, so the VFX mouth
    /// node's local +X — the particle emitting direction — leaves along the way the face looks.
    static func arEmitterAim(directionX x: Double, directionY y: Double, directionZ z: Double) -> (yawRadians: Double, pitchDeg: Double) {
        guard x.isFinite, y.isFinite, z.isFinite else { return (0, 0) }
        let len = sqrt(x * x + y * y + z * z)
        guard len > 1e-6 else { return (0, 0) }
        let nx = x / len, ny = min(1, max(-1, y / len)), nz = z / len
        return (atan2(-nz, nx), asin(ny) * 180 / .pi)
    }
}
