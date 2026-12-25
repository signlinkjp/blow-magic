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

    // ------------------------------------------------------------------ No.044 自動モード
    //
    // The automatic director (`AutoShowCore`) adds its own natural head / neck motion on top of
    // the user's 顔の左右 / 顔の上下 slider and the face-tracking cue. The offset itself is clamped
    // to a natural look-around range so the creature never wrings its neck; the combined cue is
    // clamped to a wider natural limit only when auto is active. 手動モード (auto cue = 0) leaves
    // every value identical to Build 27.
    static let autoHeadYawLimit: Double = 24
    static let autoHeadPitchLimit: Double = 12
    static let autoCombinedYawLimit: Double = 72
    static let autoCombinedPitchLimit: Double = 33
    static let autoCombinedNeckYawLimit: Double = 38
    static let autoCombinedNeckPitchLimit: Double = 18

    /// Splits an automatic offset (user-facing degrees: +yaw = screen right, +pitch = 上向き) into
    /// the `CreatureLabPose.StageCue` degrees. Same sign rule and 38% neck share as `headCue`.
    static func autoHeadCue(yawDeg: Double, pitchDeg: Double) -> (headYaw: Double, headPitch: Double, neckYaw: Double, neckPitch: Double) {
        guard yawDeg.isFinite, pitchDeg.isFinite else { return (0, 0, 0, 0) }
        let y = min(autoHeadYawLimit, max(-autoHeadYawLimit, yawDeg))
        let p = -min(autoHeadPitchLimit, max(-autoHeadPitchLimit, pitchDeg))
        return (y, p, y * headNeckShare, p * headNeckShare)
    }
    /// Clamp a combined (tracking + manual + automatic) cue to a natural turn range.
    static func clampAutoCombined(_ value: Double, limit: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(limit, max(-limit, value))
    }
}

/// No.044: 自動モード (automatic show mode) — the creature moves its head / neck like a living
/// animal and, with 3秒ごと / 5秒ごと, casts by itself so the user only has to record.
///
/// Request: 「顔の左右、上下調節機能は維持しつつ、先祖返りもしないまま、自動モード(恐竜が自然な感じで
/// 首を動かす)も選択出来るようにしてください(魔法が出るタイミングも自動選択出来たら)ユーザーが撮影するだけの
/// 作業にも出来ますので。」 「３秒ごと、５秒ごと選べるようにお願いします。」
///
/// One pure cue drives every target:
///   * ボーン付き3D (T-Rex / dragon, LIVE + AR): `headYaw` / `headPitch` go on top of the existing
///     face-tracking + 顔の向き offsets (head + neck bones, No.041).
///   * ボーン無し3D (imported GLB): `bodyYaw` / `bodyPitch` (whole-model sway) + `breath` (scale).
///   * 静止画 (imported image): `breath` (scale) + `tilt` (degrees).
///   * All six spells use it through the same `power` value the hold-button / mouth cast uses, so
///     the No.042/043 mouth tip, direction and fire palette stay in force automatically.
///
/// The cycle repeats every `timing` seconds (3 or 5). Just before a burst the creature pulls its
/// head aside and up (windup), then swings through the aim direction while the exhale pulse fires
/// (`power`), then settles back into the slow look-around. `fireTime` is the clock for that
/// cycle: callers restart it at `+fireLead` when auto mode turns on or a recording starts, so
/// the first cast lands about half a second after the record button — inside a 15 s clip.
/// `timing == 0` (手動) keeps the natural motion but never auto-fires.
/// Plain Foundation so `tests/vfx/main.swift` can drive it (wired into run-no007.sh).
enum AutoShowCore {
    static let storageMode = "magic.autoMode"       // Bool — 手動モード (false) / 自動モード (true)
    static let storageTiming = "magic.autoTiming"   // Int — 手動 0 / 3秒ごと 3 / 5秒ごと 5
    static let manualTiming = 0
    static let timingOptions: [Int] = [0, 3, 5]
    /// Default when 自動モード is first switched on: 3秒ごと.
    static let defaultTiming = 3

    /// Seconds from auto start / recording start to the first burst (the windup runs during it).
    static let fireLead: Double = 0.55
    /// Gather: pull the head aside and up before the burst.
    static let windupSeconds: Double = 0.55
    /// Exhale pulse: power > 0 for this long each cycle.
    /// No.045 (Build 29): the Build 28 device recording showed the 0.95 s exhale read as a flash
    /// (「自動モードにした時の魔法出してる秒数をもう少しだけ長くしてください、短過ぎ」).
    /// 3秒ごと exhales 1.75 s and 5秒ごと 2.45 s — a full, recordable plume that still leaves
    /// the natural look-around before the next windup (3 s: 0.70 s idle; 5 s: 2.00 s idle).
    static let burstSeconds: Double = 1.75            // 3秒ごと
    static let burstSecondsLong: Double = 2.45        // 5秒ごと
    /// The head settles from the strike pose back to the idle look-around over this much of the
    /// end of the exhale, so the creature keeps aiming through the plume instead of drifting off.
    static let settleSeconds: Double = 0.55
    static let attackSeconds: Double = 0.12
    /// Windup pose → strike pose snap at the start of the burst.
    static let strikeSeconds: Double = 0.16
    static let holdSeconds: Double = 0.35
    /// Peak power of the automatic cast (the LIVE hold button is 0.75, AR uses 0.75).
    static let castLevel: Double = 0.82

    // Natural look-around (user-facing degrees; positive yaw = screen right, positive pitch =上向き)
    static let idleYaw: Double = 15
    static let idleYawSecond: Double = 4
    static let idlePitch: Double = 3.5
    static let idlePitchSecond: Double = 1.5
    static let windupTurn: Double = -13
    static let windupLift: Double = 5
    static let strikeTurn: Double = 7
    static let strikeDrop: Double = 3

    // Boneless 3D (whole model) and still image
    static let bodyYaw: Double = 7
    static let bodyPitch: Double = 2.4
    static let bodyYawFollow: Double = 0.35
    static let breathSeconds: Double = 3.6
    static let meshBreathAmount: Double = 0.02  // ±2% breathing swell for a boneless model
    static let imageBreathAmount: Double = 0.025 // ±2.5% breathing scale for a still image
    static let imageTilt: Double = 2.5           // degrees

    struct Cue: Equatable {
        /// Automatic cast strength 0…1 (0 in 手動 timing).
        var power: Double = 0
        /// Head / neck bone offsets in user-facing degrees (add to the tracked + manual cue).
        var headYaw: Double = 0
        var headPitch: Double = 0
        /// Whole-model sway for a boneless 3D model (degrees) and signed breathing wave −1…1.
        var bodyYaw: Double = 0
        var bodyPitch: Double = 0
        var breath: Double = 0
        /// Gentle tilt sway for a still image (degrees).
        var tilt: Double = 0
        static let zero = Cue()
    }

    /// Only 0 / 3 / 5 are valid timings; anything else is 手動.
    static func timing(_ raw: Int) -> Int { timingOptions.contains(raw) ? raw : manualTiming }

    /// No.045: exhale pulse length for one interval — 3秒ごと 1.75 s, 5秒ごと 2.45 s.
    static func burstDuration(timing raw: Int) -> Double {
        timing(raw) == 5 ? burstSecondsLong : burstSeconds
    }

    static func positiveMod(_ x: Double, _ period: Double) -> Double {
        guard period.isFinite, period > 0, x.isFinite else { return 0 }
        let r = x.truncatingRemainder(dividingBy: period)
        return r < 0 ? r + period : r
    }

    static func smoothstep(_ a: Double, _ b: Double, _ x: Double) -> Double {
        let denom = b - a
        guard denom.isFinite, abs(denom) > 1e-9 else { return x >= b ? 1 : 0 }
        let t = min(1, max(0, (x - a) / denom))
        return t * t * (3 - 2 * t)
    }

    static func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }

    static func idleYaw(at t: Double) -> Double {
        idleYaw * sin(2 * .pi * t / 6.4) + idleYawSecond * sin(2 * .pi * t / 2.9 + 0.7)
    }
    static func idlePitch(at t: Double) -> Double {
        idlePitch * sin(2 * .pi * t / 4.7 + 0.4) + idlePitchSecond * sin(2 * .pi * t / 2.3)
    }

    static func cue(time: Double, fireTime: Double, timing rawTiming: Int) -> Cue {
        let t = time.isFinite ? time : 0
        let iy = idleYaw(at: t)
        let ip = idlePitch(at: t)
        let bodyIdleYawValue = bodyYaw * sin(2 * .pi * t / 5.8 + 0.8)
        let bodyIdlePitchValue = bodyPitch * sin(2 * .pi * t / 4.1 + 0.5)
        var cue = Cue()
        cue.breath = sin(2 * .pi * t / breathSeconds)
        cue.tilt = imageTilt * sin(2 * .pi * t / 4.9 + 0.3)
        let period = Double(timing(rawTiming))
        if period > 0 {
            let ft = fireTime.isFinite ? fireTime : 0
            let u = positiveMod(ft, period)
            // No.045: exhale length follows the interval (3秒ごと 1.75 s / 5秒ごと 2.45 s).
            let burst = burstDuration(timing: rawTiming)
            if u < burst {
                // Burst: windup pose → strike pose snap → hold → settle back to idle.
                let toStrike = smoothstep(0, strikeSeconds, u)
                let settleStart = max(strikeSeconds + holdSeconds, burst - settleSeconds)
                let settle = smoothstep(settleStart, burst, u)
                let yaw = lerp(lerp(windupTurn, strikeTurn, toStrike), iy, settle)
                let pitch = lerp(lerp(windupLift, -strikeDrop, toStrike), ip, settle)
                cue.headYaw = yaw
                cue.headPitch = pitch
                cue.power = castLevel * smoothstep(0, attackSeconds, u)
                    * (1 - smoothstep(burst - 0.30, burst, u))
                cue.bodyYaw = bodyIdleYawValue * 0.4 + (yaw - iy) * bodyYawFollow
                cue.bodyPitch = bodyIdlePitchValue + (pitch - ip) * bodyYawFollow
                return cue
            }
            let windStart = period - windupSeconds
            if u >= windStart {
                // Windup: pull the head aside and slightly up, gathering for the cast.
                let w = smoothstep(windStart, period, u)
                let yaw = lerp(iy, windupTurn, w)
                let pitch = lerp(ip, windupLift, w)
                cue.headYaw = yaw
                cue.headPitch = pitch
                cue.bodyYaw = bodyIdleYawValue * 0.4 + (yaw - iy) * bodyYawFollow
                cue.bodyPitch = bodyIdlePitchValue + (pitch - ip) * bodyYawFollow
                return cue
            }
        }
        // Idle / 手動 timing: only the natural look-around, never an automatic pulse.
        cue.headYaw = iy
        cue.headPitch = ip
        cue.bodyYaw = bodyIdleYawValue
        cue.bodyPitch = bodyIdlePitchValue
        return cue
    }
}

/// No.044: 魔法の大きさ（太さ） — the 小/標準/大 control that used to be the flame-only
/// 「炎の大きさ」 now sizes all six spells on both LIVE and AR.
///
/// Request: 「ARマジック、🔥だけ太さ調整出来るようになってるので、他の魔法も全部調節出来るようにしてください」
///
///   * fire keeps `FlameStyle.scale(level:creature:)` (小/標準/大 steps 0.80/1.00/1.30 × the measured
///     per-creature base: T-Rex 1.80, dragon 1.00) — Build 27's flame is identical at every level.
///   * the other five spells take the step alone (0.80 / 1.00 / 1.30), so 標準 is 1.0 and their
///     default look is unchanged; 小/大 thin or thicken them.
/// The No.040 fire coverage guard still caps fire only; every other spell's existing 迫力
/// multiplier and size curves stay as they were, multiplied by this step.
enum SpellStyle {
    /// Stored value for "no explicit choice" (same as `FlameStyle.auto`).
    static let auto = -1
    static let steps: [Double] = [0.80, 1.00, 1.30]
    static func shown(_ level: Int) -> Int { level == auto ? 1 : (level == 0 || level == 2 ? level : 1) }
    static func stepScale(level: Int) -> Double { steps[shown(level)] }
    /// Fire carries its own 炎の大きさ in `flame`; returns 1 for fire so it is never doubled.
    static func nonFireScale(level: Int, effect: Int) -> Double {
        effect == 2 ? 1.0 : stepScale(level: level)
    }
    /// Full size multiplier for one spell: `flame` (FlameStyle.scale) for fire, the step otherwise.
    static func scale(level: Int, effect: Int, flame: Double) -> Double {
        effect == 2 ? flame : stepScale(level: level)
    }
}

/// No.045: Build 29 device feedback — the full settings panel hid the cast
/// (「設定画面のせいで、魔法の設定具合がわからない」).
///
/// The full panel on both LIVE MAGIC and AR MAGIC is capped to a compact height so the creature,
/// mouth tip and spell stay visible in the upper ~60% while 魔法の迫力 / 魔法の大きさ / モデル調整 are
/// dragged (the panel scrolls), and its glass is lighter than the opaque material so the cast
/// shows through while the labels stay readable.
/// Shared numbers: unit-tested in tests/vfx/main.swift and asserted by the Build 29 contract.
enum SettingsPanelLayout {
    /// Max height of the full settings panel as a fraction of the screen height.
    /// Build 28 used 0.58 (LIVE) / 0.62 (AR); Build 29 caps both at 0.40 (top 60% stays clear).
    static let maxHeightFactor: Double = 0.40
    /// Build 28's full-panel height factors that this replaces (kept for the before/after check).
    static let previousLiveHeightFactor: Double = 0.58
    static let previousARHeightFactor: Double = 0.62
    /// Opacity of the blurred glass behind the settings panels (1.0 = the old opaque material).
    static let glassOpacity: Double = 0.70
    /// Corner radius shared by the LIVE glass panel and the AR panel.
    static let cornerRadius: Double = 18
    /// Height in points of a panel for a screen of this height (e.g. 852 pt → 340.8 pt, 60% free).
    static func maxHeight(screenHeight: Double) -> Double {
        guard screenHeight.isFinite, screenHeight > 0 else { return 0 }
        return screenHeight * maxHeightFactor
    }
    /// Share of the screen height that stays free above the capped panel.
    static var clearShare: Double { 1 - maxHeightFactor }
}

/// No.045: 👀 viewing-mode (displayMode == 2) mini controls beside the eye button — 魔法 / 写真 / 動画.
/// Round 40 pt buttons (the 38–42 pt guidance) that sit in one compact row next to the 44 pt eye
/// button, so the viewer can cast, take a still or record without bringing the whole panel back.
/// The SwiftUI buttons are siblings of the camera / AR view, so they never appear in a photo or
/// video (the LIVE path composites camera + 3D + canvas layers only; AR captures `ARSCNView`).
enum EyeModeControls {
    static let buttonSize: Double = 40
    static let spacing: Double = 8
    /// A short tap on 魔法 keeps the cast held for this long; a long press casts while pressed.
    static let tapCastSeconds: Double = 0.8
    /// Red glow radius (pt) around the video button while a recording is running.
    static let recordGlowRadius: Double = 8
}

/// No.046 (Build 30): LIVE MAGIC — 長押しドラッグで恐竜・ドラゴンの画面上の位置を移動.
///
/// Feedback: 「基本ど真ん中に恐竜がいるので、恐竜、ドラゴン自体を長押しで画面上に配置する場所を
/// 変えれるようにしてください。」 The LIVE screen keeps its one-finger drag (turn the body / face,
/// No.041) and pinch (size): a press held still for `longPressSeconds` grabs the creature, gives a
/// light haptic and then moves it in the screen plane. The offset is in view points from the
/// framing position, clamped so the creature can never be lost off-screen, and reset to (0, 0)
/// by 位置を戻す (model panel / the pill row). The same offset is applied to the SceneKit root
/// transform, so the mouth ray (magic origin + aim), the mouth light, the contact shadow and the
/// photo/video snapshots all move together with the creature.
/// Plain Foundation so tests/vfx can drive the clamps and the world-offset maths.
enum LiveStageMove {
    /// Press-and-hold time before the drag moves the creature instead of turning it.
    static let longPressSeconds: Double = 0.40
    /// Movement under this many points during the hold still counts as "holding still"; the same
    /// 10 pt the No.041 rotate drag uses before it starts turning.
    static let dragThresholdPoints: Double = 10
    /// Largest offset from the framing centre: 42% of the width and 30% of the height each way.
    static let maxXFraction: Double = 0.42
    static let maxYFraction: Double = 0.30

    static func clampX(_ x: Double, viewWidth: Double) -> Double {
        guard x.isFinite, viewWidth.isFinite, viewWidth > 0 else { return 0 }
        let limit = viewWidth * maxXFraction
        return min(limit, max(-limit, x))
    }
    static func clampY(_ y: Double, viewHeight: Double) -> Double {
        guard y.isFinite, viewHeight.isFinite, viewHeight > 0 else { return 0 }
        let limit = viewHeight * maxYFraction
        return min(limit, max(-limit, y))
    }
    /// New offset while dragging: the offset at grab time plus the finger travel since the press
    /// was recognised (`translation − anchor`). No jump when the finger drifted during the hold.
    static func offset(startX: Double, startY: Double,
                       translationX: Double, translationY: Double,
                       anchorX: Double, anchorY: Double,
                       viewWidth: Double, viewHeight: Double) -> (x: Double, y: Double) {
        let sx = startX.isFinite ? startX : 0, sy = startY.isFinite ? startY : 0
        let dx = (translationX.isFinite ? translationX : 0) - (anchorX.isFinite ? anchorX : 0)
        let dy = (translationY.isFinite ? translationY : 0) - (anchorY.isFinite ? anchorY : 0)
        return (clampX(sx + dx, viewWidth: viewWidth), clampY(sy + dy, viewHeight: viewHeight))
    }
    /// World-space translation for a screen-point offset, in the camera's screen plane:
    /// `right · dx + up · (−dy)` scaled by world-per-point at the framing plane
    /// (`2 · d · tan(fovY/2) / viewHeight`). `CreatureStageController` turns this into the
    /// translation it pre-multiplies onto the creature root.
    static func worldOffset(offsetX: Double, offsetY: Double,
                            cameraYawDegrees: Double, cameraPitchDegrees: Double,
                            cameraDistance: Double, fovDegrees: Double,
                            viewHeight: Double) -> (x: Double, y: Double, z: Double) {
        guard offsetX.isFinite, offsetY.isFinite, viewHeight.isFinite, viewHeight > 0,
              cameraDistance.isFinite, cameraDistance > 0, fovDegrees.isFinite, fovDegrees > 0,
              cameraYawDegrees.isFinite, cameraPitchDegrees.isFinite else { return (0, 0, 0) }
        let p = cameraPitchDegrees * .pi / 180
        let y = cameraYawDegrees * .pi / 180
        let worldPerPoint = 2 * cameraDistance * tan(fovDegrees * .pi / 360) / viewHeight
        // right = (cos y, 0, −sin y); up = (−sin y·sin p, cos p, −cos y·sin p)
        let rx = cos(y), rz = -sin(y)
        let ux = -sin(y) * sin(p), uy = cos(p), uz = -cos(y) * sin(p)
        let s = worldPerPoint
        return ((rx * offsetX - ux * offsetY) * s, (-uy * offsetY) * s, (rz * offsetX - uz * offsetY) * s)
    }
}

/// No.046 (Build 30): LIVE 炎の口先ノズル.
///
/// Feedback: 「通常カメラモードの恐竜、顔面から炎が出てるのを、口先から出てるように見えるように
/// してください。」 The mouth projection itself was already at the lip front (No.043); the device
/// recording (12-03-49, 50.5–51.0 s) showed why it still read as “from the face”: the ignition
/// cone and the first particle puffs were as wide as the whole snout (a T-Rex 大 + MAX root puff
/// measured ~95–190 pt wide at the mouth, with a ~160 pt additive glow radius), so the fireball
/// covered the face from the first frame.
///
/// A directional (3D creature) fire cast now:
///   1. ignites a little in FRONT of the mouth tip, pushed along the mouth's screen direction
///      (`forwardPush`, scaled gently with 炎の大きさ);
///   2. starts each particle at `rootRadius` of its full size and fans it out to full size over
///      the first `widenEnd` of its life (`emergence`), so the plume is a teardrop: narrow at the
///      lips, fat downstream — the body of the flame keeps its Build 29 size and power;
///   3. draws a narrower ignition cone (`coneScale`, `coneWidthRoot` → `coneWidthStep`) that
///      starts outside the lips and grows forward; the hot ignition glow shares the same `s`, so
///      it shrinks with the cone.
/// Non-fire spells and the 2D fallback / free-aim casts are untouched.
enum FireNozzle {
    /// Forward push of the ignition point along the aim direction (points) at 標準 flame.
    static let forwardPushBase: Double = 10
    /// 炎の大きさ multiplier where the push stops growing (T-Rex 大 = 2.34 → capped 1.9).
    static let forwardPushFlameCap: Double = 1.9
    static func forwardPush(flame rawFlame: Double) -> Double {
        let f = rawFlame.isFinite ? min(forwardPushFlameCap, max(0.6, rawFlame)) : 1
        return forwardPushBase * f
    }
    /// Push the screen-space origin along the mouth direction (a vector ≤ 1 from mouthRay(); a
    /// near head-on face shrinks it with the ray's own magnitude).
    static func push(originX: Double, originY: Double, dirX: Double, dirY: Double, flame: Double) -> (x: Double, y: Double) {
        guard originX.isFinite, originY.isFinite, dirX.isFinite, dirY.isFinite else { return (originX, originY) }
        let d = forwardPush(flame: flame)
        return (originX + dirX * d, originY + dirY * d)
    }
    /// Size of a freshly emitted directional-fire particle relative to its full size.
    static let rootRadius: Double = 0.20
    /// Life fraction where the jet has fanned out to full size, and where the fan starts.
    static let widenStart: Double = 0.02
    static let widenEnd: Double = 0.34
    /// Smooth teardrop growth: rootRadius at the lips → 1.0 once the puff is downstream.
    static func emergence(_ fraction: Double) -> Double {
        let x = fraction.isFinite ? min(1, max(0, fraction)) : 1
        let t = min(1, max(0, (x - widenStart) / (widenEnd - widenStart)))
        let s = t * t * (3 - 2 * t)
        return rootRadius + (1 - rootRadius) * s
    }
    /// Ignition cone scale for a directional fire cast (the Build 29 sizes stay in the formula;
    /// this multiplies `s` for fire only).
    static let coneScale: Double = 0.42
    /// Narrow-to-wide cone: puff k is `coneWidthRoot + coneWidthStep·k` wide and
    /// `coneHeightBase + coneHeightStep·k` long (× s), with its base on the aim axis.
    static let coneWidthRoot: Double = 0.42
    static let coneWidthStep: Double = 0.34
    static let coneHeightBase: Double = 1.30
    static let coneHeightStep: Double = 0.62
    /// Radius gain of the additive glow sprite for directional fire. No.046: (2.15 + 2.3 f)·flame
    /// made a single particle's glow 2–2.6× wider than its own puff (radius 150–430 pt at T-Rex 大
    /// MAX), so even a small root particle lit the whole head. Keeping the glow at half its old
    /// radius (≈ the puff's own width) keeps it a halo on the flame instead of a screen-wide bloom;
    /// the 迫力 (scale) and 炎の大きさ multipliers still apply, so the body of the plume is as big
    /// as Build 29.
    static let glowScale: Double = 0.5
}

/// No.051 (Build 35): the imported MY MAGIC CREATURE model's mouth aim.
///
/// Feedback: 「口が開いておらず、炎が変なところから出てました。」 On the 19:29 Build 34 recording
/// the flame bloomed from the chest ring: Build 34's one-finger drag was a mouth-anchor scrub (the
/// user dragged the ring down the body trying to turn the model), and a custom cast had no
/// direction at all — every spell rose straight up from the anchor.
///
/// From Build 35 the imported model aims like the built-in dragon / T-Rex: `customMouthRay()`
/// projects the outward vector through the anchor (bounds centre → anchor) and the plume leaves
/// the snout along it. The outward vector is given in world space so the facing share is exact:
///   side = √(x² + y²) / |(x, y, z)|   (0 = toward the camera, 1 = in the screen plane)
/// Below `headOnBelow` the model faces the camera and the plume is the Build 34 upward plume
/// (0, −1); from `profileFrom` up it follows the projected outward direction completely; between
/// the two the two are blended and normalised to a unit vector, so the emission speed stays the
/// same as the built-in mouth ray at every angle.
/// Plain Foundation so tests/no051/main.swift can drive it (wired into run-no007.sh).
enum CustomMouthAim {
    /// Sideways share of the outward vector below which the model is treated as head-on.
    static let headOnBelow: Double = 0.35
    /// Sideways share at which the plume follows the outward screen direction completely.
    static let profileFrom: Double = 0.80
    /// Result: unit screen direction (x right, y down) the magic leaves in.
    static func direction(worldX x: Double, worldY y: Double, worldZ z: Double,
                          screenX sx: Double, screenY sy: Double) -> (x: Double, y: Double) {
        guard x.isFinite, y.isFinite, z.isFinite, sx.isFinite, sy.isFinite else { return (0, -1) }
        let length = (x*x + y*y + z*z).squareRoot()
        guard length > 1e-9 else { return (0, -1) }
        let side = (x*x + y*y).squareRoot() / length
        let span = profileFrom - headOnBelow
        let t = span > 1e-9 ? min(1, max(0, (side - headOnBelow) / span)) : (side >= profileFrom ? 1 : 0)
        let sl = (sx*sx + sy*sy).squareRoot()
        let ux = sl > 1e-9 ? sx/sl : 0
        let uy = sl > 1e-9 ? sy/sl : -1
        // Blend the projected outward direction with straight up (screen −y), then normalise.
        let bx = ux * t
        let by = uy * t + (-1) * (1 - t)
        let bl = (bx*bx + by*by).squareRoot()
        guard bl > 1e-9 else { return (0, -1) }
        return (bx/bl, by/bl)
    }
}
