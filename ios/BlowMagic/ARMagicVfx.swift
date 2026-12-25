import Foundation
import QuartzCore
import SceneKit
import UIKit
import simd

/// No.037: the SceneKit half of the AR MAGIC!! fire / wind / water refresh.
///
/// The AR screen used to draw every magic as a stack of flat-emissive `SCNSphere` nodes; the
/// recording of 2026-12-23 showed them as a sausage of orange balls (fire), a few faint dots
/// (wind) and a row of blue beads (water). This rig replaces those three effects (and only those
/// three — bubble, ice and petals keep the spheres) with layered `SCNParticleSystem`s plus
/// procedural textures generated here at runtime, and the mouth light handled in
/// `CreatureStageController.updateWorld` through `MagicVfxCore.mouthGlow`.
///
/// Fire  — ① core jet (white→yellow additive) ② turbulent flame tongues (noise-torn, white→yellow
///         →orange→deep red, buoyant cone) ③ black smoke trail (alpha, dark grey curls) ④ sparks /
///         embers (fast additive streaks) ⑤ pulsing warm omni light on the jaw (bounded).
/// Wind  — ① velocity-stretched ribbons ② twisted vortex rings expanding + spinning out
///         ③ mist pushed by the gust ④ a few tumbling debris flecks.
/// Water — ① high-pressure jet core (continuous stretched streak) ② irregular white foam crest
///         ③ droplets arcs under gravity ④ light mist at the tail.
///
/// Every system runs in the rig's local space (`isLocal = true`) so the same numbers work at any
/// AR size scale (0.45× T-Rex … 5× user scale), and emission is driven per frame from
/// `MagicVfxCore.layers(effect)` by breath power: `birthRate` carries the emission (0 stops new
/// particles while the live ones finish their life), so no extra emitting flag is needed.

final class ARMagicVfxRig {
    private struct Attached {
        let effect: Int
        let layer: MagicVfxCore.Layer
        let spec: ARMagicLayerSpec
        let system: SCNParticleSystem
    }
    private let mouth = SCNNode()
    private var attached: [Attached] = []
    private var lastEffect = -2
    private var lastScale = -1.0
    private var lastFlame = -1.0
    /// No.044: 魔法の大きさ（太さ） level for the other five spells (小/標準/大, shared setting
    /// `magic.flame`). Fire keeps its FlameStyle table in `flame`.
    private var sizeLevel: Int = SpellStyle.auto

    /// No.044: called before `update` every frame with the shared 炎の大きさ / 魔法の大きさ level.
    /// A change forces `applyScale` on the next update (the flame value changes with the level too).
    func setSizeLevel(_ level: Int) {
        let next = SpellStyle.shown(level)
        if next != sizeLevel { sizeLevel = next; lastScale = -1.0 }
    }

    init() {
        mouth.name = "magicVfxMouth"
        for effect in MagicVfxCore.effects {
            for layer in MagicVfxCore.layers(effect) {
                if let built = ARMagicVfxBuilder.system(effect: effect, layer: layer) {
                    mouth.addParticleSystem(built.system)
                    attached.append(Attached(effect: effect, layer: layer, spec: built.spec, system: built.system))
                }
            }
        }
    }

    /// Adds the emitter to the placed creature's content node (the node that carries the AR
    /// size and aim yaw). Safe to call again after the content node was rebuilt.
    func attach(to content: SCNNode) {
        if mouth.parent !== content { content.addChildNode(mouth) }
    }

    func detach() { mouth.removeFromParentNode() }

    /// Called once per AR frame. `origin` is the mouth point in the content node's space — the
    /// same point the old sphere particles started from. `effect` is the `Magic.allCases` index
    /// (0 wind, 1 bubble, 2 fire, 3 ice, 4 water, 5 petals); anything else drops every layer's
    /// birth rate to 0 and lets the live sprites finish their life.
    ///
    /// No.038: `scale` is the 迫力 slider (0.5× … 2.0×). It multiplies the birth rate (density),
    /// sprite size (also the lifetime size curves), velocity, spread, stretch and the opacity
    /// curve (0.8× at MAX so overlapping additive sprites do not blow out to white). The mouth
    /// node is a child of the scaled content node, so model size and pitch carry the whole rig.
    ///
    /// No.039: `flame` is the LIVE 炎の大きさ table (`FlameStyle.scale(level:creature:)`: 小/標準/大
    /// × T-Rex 1.8 / dragon 1.0). LIVE multiplies its flame puff and glow by it; here the fire's
    /// `flame` and `halo` layers take the same multiplier so the AR and LIVE flames match.
    /// No.040: the fire layers take the bounded `MagicVfxCore.fireLayerGain` instead of the raw
    /// 迫力 × 炎の大きさ product, so MAX + T-Rex stays a flame instead of a screen-filling wall.
    /// No.041: turns the emitter mouth node so the plume leaves along the head's aim direction
    /// (content space) instead of the body's +X — 顔の向き drag / slider moves where the magic
    /// flies from the mouth. Pair of (yawRadians, pitchDeg) for `MagicModelAdjust.arOrientation`.
    func setAim(yawRadians: Double, pitchDeg: Double) {
        let q = MagicModelAdjust.arOrientation(yawRadians: yawRadians, pitchDeg: pitchDeg)
        let next = simd_quatf(ix: Float(q.x), iy: Float(q.y), iz: Float(q.z), r: Float(q.w))
        if mouth.simdOrientation != next { mouth.simdOrientation = next }
    }

    func update(power raw: Double, effect: Int, origin: SCNVector3, scale rawScale: Double = MagicVfxCore.scaleStandard, flame rawFlame: Double = 1) {
        mouth.position = origin
        let p = raw.isFinite ? min(1, max(0, raw)) : 0
        let s = MagicVfxCore.clampScale(rawScale)
        let flame = rawFlame.isFinite ? min(2.34, max(0.64, rawFlame)) : 1
        if effect != lastEffect {
            // A new magic starts clean instead of burning the old one's trailing sprites.
            for item in attached where item.effect != effect {
                item.system.reset()
                item.system.birthRate = 0
            }
            lastEffect = effect
        }
        if abs(s - lastScale) > 0.0001 || abs(flame - lastFlame) > 0.0001 {
            applyScale(s, flame: flame)
            lastScale = s
            lastFlame = flame
        }
        for item in attached {
            let rate = item.effect == effect ? MagicVfxCore.birthRate(item.layer, power: p, scale: s) : 0
            let cg = CGFloat(rate)
            if item.system.birthRate != cg { item.system.birthRate = cg }
        }
    }

    /// Push the 迫力 slider into every system once per change. SceneKit's property controllers
    /// override the static `particleSize` / opacity curves, so both curves are rebuilt with the
    /// same size and alpha factors; layers without a size curve use `particleSize` directly.
    private func applyScale(_ raw: Double, flame: Double = 1) {
        let size = MagicVfxCore.sizeScale(raw)
        let speed = MagicVfxCore.speedScale(raw)
        let spread = MagicVfxCore.spreadScale(raw)
        let stretch = MagicVfxCore.stretchScale(raw)
        let alpha = MagicVfxCore.alphaScale(raw)
        for item in attached {
            let spec = item.spec
            // No.040: fire's flame + halo take the bounded No.039 gain (迫力 × 炎の大きさ, capped
            // and with the halo smaller); every other layer / spell keeps 1.
            let gain = MagicVfxCore.fireLayerGain(effect: item.effect, name: item.layer.name, scale: raw, flame: flame)
            item.system.particleSize = spec.size * CGFloat(size * gain)
            item.system.particleVelocity = spec.velocity * CGFloat(speed)
            item.system.spreadingAngle = min(179, spec.spread * CGFloat(spread))
            if spec.stretch > 1.01 { item.system.stretchFactor = spec.stretch * CGFloat(stretch) }
            var controllers = item.system.propertyControllers ?? [:]
            controllers[.opacity] = ARMagicVfxBuilder.curve(spec.opacityCurve.map { $0 * CGFloat(alpha) }, spec.opacityTimes)
            if !spec.sizeCurve.isEmpty {
                controllers[.size] = ARMagicVfxBuilder.curve(spec.sizeCurve.map { $0 * CGFloat(size * gain) }, nil)
            }
            item.system.propertyControllers = controllers
            // No.044: 魔法の大きさ（太さ） — the other five spells take the same 小/標準/大 step as the
            // flame (fire stays on its No.040 bounded gain; step 1.0 at 標準 leaves them unchanged).
            let spell = SpellStyle.nonFireScale(level: sizeLevel, effect: item.effect)
            if spell != 1 {
                item.system.particleSize = spec.size * CGFloat(size * gain) * CGFloat(spell)
                if !spec.sizeCurve.isEmpty {
                    controllers[.size] = ARMagicVfxBuilder.curve(spec.sizeCurve.map { $0 * CGFloat(size * gain) * CGFloat(spell) }, nil)
                    item.system.propertyControllers = controllers
                }
            }
        }
    }
}

// MARK: - Layer configuration

struct ARMagicLayerSpec {
    var image: CGImage?
    var life: CGFloat
    var lifeVar: CGFloat = 0
    var size: CGFloat
    var sizeVar: CGFloat = 0
    var sizeCurve: [CGFloat] = []
    var opacityCurve: [CGFloat] = [1, 1, 0]
    var opacityTimes: [CGFloat]? = [0, 0.6, 1]
    var velocity: CGFloat
    var velocityVar: CGFloat = 0
    var spread: CGFloat = 0
    var direction = SCNVector3(Float(1), Float(0), Float(0))
    var acceleration = SCNVector3(Float(0), Float(0), Float(0))
    var damping: CGFloat = 0
    var stretch: CGFloat = 1
    var blend: SCNParticleBlendMode = .additive
    var orientation: SCNParticleOrientationMode = .billboardScreenAligned
    var angle: CGFloat = 0
    var angleVar: CGFloat = 0
    var spin: CGFloat = 0
    var spinVar: CGFloat = 0
    var color = UIColor.white
    var colorVar = SCNVector4(x: 0, y: 0, z: 0, w: 0)
    var colorRamp: [UIColor]? = nil
    var colorTimes: [CGFloat]? = nil
    var sorting: SCNParticleSortingMode = .none
}

enum ARMagicVfxBuilder {
    private static func v3(_ x: Double, _ y: Double, _ z: Double) -> SCNVector3 {
        SCNVector3(Float(x), Float(y), Float(z))
    }
    private static func v4(_ x: Double, _ y: Double, _ z: Double, _ w: Double) -> SCNVector4 {
        SCNVector4(x: Float(x), y: Float(y), z: Float(z), w: Float(w))
    }
    private static func rgb(_ r: Double, _ g: Double, _ b: Double) -> UIColor {
        UIColor(red: CGFloat(r), green: CGFloat(g), blue: CGFloat(b), alpha: 1)
    }

    /// One SCNParticleSystem per layer. Birth rate starts at 0 and is driven per frame from the
    /// shared layer table (see ARMagicVfxRig.update). Returns the spec too so the rig can rescale
    /// size / velocity / spread / opacity when the 迫力 slider moves.
    static func system(effect: Int, layer: MagicVfxCore.Layer) -> (system: SCNParticleSystem, spec: ARMagicLayerSpec)? {
        guard let s = spec(effect: effect, name: layer.name) else { return nil }
        let system = SCNParticleSystem()
        system.loops = true
        system.emissionDuration = 1
        system.idleDuration = 0
        system.birthRate = 0
        system.isLocal = true
        system.isLightingEnabled = false
        system.isAffectedByGravity = false
        system.isAffectedByPhysicsFields = false
        system.writesToDepthBuffer = false
        system.particleLifeSpan = s.life
        system.particleLifeSpanVariation = s.lifeVar
        system.particleSize = s.size
        system.particleSizeVariation = s.sizeVar
        system.particleVelocity = s.velocity
        system.particleVelocityVariation = s.velocityVar
        system.spreadingAngle = s.spread
        system.emittingDirection = s.direction
        system.acceleration = s.acceleration
        system.dampingFactor = s.damping
        system.stretchFactor = s.stretch
        system.blendMode = s.blend
        system.orientationMode = s.orientation
        system.particleAngle = s.angle
        system.particleAngleVariation = s.angleVar
        system.particleAngularVelocity = s.spin
        system.particleAngularVelocityVariation = s.spinVar
        system.particleColor = s.color
        system.particleColorVariation = s.colorVar
        if let image = s.image { system.particleImage = image }
        system.sortingMode = s.sorting
        var controllers: [SCNParticleSystem.ParticleProperty: SCNParticlePropertyController] = [:]
        controllers[.opacity] = curve(s.opacityCurve, s.opacityTimes)
        if !s.sizeCurve.isEmpty { controllers[.size] = curve(s.sizeCurve, nil) }
        if let ramp = s.colorRamp { controllers[.color] = colorCurve(ramp, s.colorTimes) }
        system.propertyControllers = controllers
        return (system: system, spec: s)
    }

    /// keyframe controller over the particle's own lifetime (0 → 1).
    static func curve(_ values: [CGFloat], _ times: [CGFloat]?) -> SCNParticlePropertyController {
        let animation = CAKeyframeAnimation()
        animation.values = values.map { NSNumber(value: Double($0)) }
        if let times, times.count == values.count {
            animation.keyTimes = times.map { NSNumber(value: Double($0)) }
        }
        animation.duration = 1
        animation.calculationMode = .linear
        return SCNParticlePropertyController(animation: animation)
    }

    /// Colour ramp over the particle's lifetime; SceneKit's particle colour controller reads
    /// UIColor values (white-hot → yellow → orange → deep red for flame and embers).
    private static func colorCurve(_ colors: [UIColor], _ times: [CGFloat]?) -> SCNParticlePropertyController {
        let animation = CAKeyframeAnimation()
        animation.values = colors
        if let times, times.count == colors.count {
            animation.keyTimes = times.map { NSNumber(value: Double($0)) }
        }
        animation.duration = 1
        animation.calculationMode = .linear
        return SCNParticlePropertyController(animation: animation)
    }

    static func spec(effect: Int, name: String) -> ARMagicLayerSpec? {
        switch (effect, name) {
        // ------------------------------------------------------------------ BUBBLE (index 1)
        case (1, "film"):
            // ① Soap-bubble films: big translucent iridescent bubbles with a bright rim and two
            // specular highlights, drifting and swelling as they rise.
            return ARMagicLayerSpec(
                image: ARMagicTextures.bubble, life: 1.15, lifeVar: 0.35,
                size: 0.30, sizeVar: 0.10,
                sizeCurve: [0.10, 0.24, 0.38, 0.48],
                opacityCurve: [0, 0.92, 0.72, 0], opacityTimes: [0, 0.15, 0.65, 1],
                velocity: 1.05, velocityVar: 0.5, spread: 20,
                direction: v3(1, 0.10, 0), acceleration: v3(0.15, 0.55, 0), damping: 0.5,
                stretch: 1, blend: .alpha, angleVar: 40, spin: 30, spinVar: 40,
                color: rgb(0.94, 0.99, 1.0), colorVar: v4(0.06, 0.06, 0.04, 0),
                sorting: .distance)
        case (1, "globules"):
            // ② Smaller bubbles filling the cloud out behind the big films.
            return ARMagicLayerSpec(
                image: ARMagicTextures.bubble, life: 0.80, lifeVar: 0.30,
                size: 0.11, sizeVar: 0.05,
                sizeCurve: [0.06, 0.12, 0.18, 0.22],
                opacityCurve: [0, 0.85, 0.6, 0], opacityTimes: [0, 0.18, 0.62, 1],
                velocity: 1.6, velocityVar: 0.7, spread: 26,
                direction: v3(1, 0.06, 0), acceleration: v3(0.15, 0.65, 0), damping: 0.55,
                stretch: 1, blend: .alpha, angleVar: 180, spin: 45, spinVar: 60,
                color: rgb(0.80, 0.96, 1.0), colorVar: v4(0.1, 0.08, 0.04, 0),
                sorting: .distance)
        case (1, "glints"):
            // ③ Iridescent sparkle stars: additive white → cyan → pink glints.
            return ARMagicLayerSpec(
                image: ARMagicTextures.glint, life: 0.60, lifeVar: 0.25,
                size: 0.06, sizeVar: 0.028,
                sizeCurve: [0.03, 0.075, 0.05, 0.02],
                opacityCurve: [0, 1, 0.8, 0], opacityTimes: [0, 0.2, 0.6, 1],
                velocity: 1.8, velocityVar: 0.9, spread: 30,
                direction: v3(1, 0.10, 0), acceleration: v3(0.12, 0.5, 0), damping: 0.6,
                stretch: 1, blend: .additive, angleVar: 180, spin: 90, spinVar: 120,
                color: rgb(1, 1, 1),
                colorRamp: [rgb(1.0, 1.0, 1.0), rgb(0.72, 0.98, 1.0), rgb(1.0, 0.72, 0.92)],
                colorTimes: [0, 0.55, 1])
        case (1, "mist"):
            // ④ Soft pale-blue haze around the bubble cloud.
            return ARMagicLayerSpec(
                image: ARMagicTextures.mist, life: 1.10, lifeVar: 0.35,
                size: 0.26, sizeVar: 0.08,
                sizeCurve: [0.16, 0.36, 0.58, 0.66],
                opacityCurve: [0, 0.42, 0.30, 0], opacityTimes: [0, 0.25, 0.65, 1],
                velocity: 1.3, velocityVar: 0.5, spread: 24,
                direction: v3(1, 0.08, 0), acceleration: v3(0.12, 0.45, 0), damping: 0.9,
                stretch: 1, blend: .alpha, angleVar: 180, spin: 14, spinVar: 14,
                color: rgb(0.82, 0.95, 1.0), sorting: .distance)

        // ------------------------------------------------------------------ FIRE (index 2)
        case (2, "core"):
            // ① White-hot core jet: tight, fast, additive white → yellow → orange.
            // No.040: shorter reach (2.0 / damping 0.8) so the nib stays at the lips.
            // No.043: natural fire palette — white core → bright yellow → orange (no neon red).
            return ARMagicLayerSpec(
                image: ARMagicTextures.coreJet, life: 0.11, lifeVar: 0.04,
                size: 0.15, sizeVar: 0.05, sizeCurve: [0.13, 0.11, 0.05],
                opacityCurve: [1, 0.95, 0], opacityTimes: [0, 0.55, 1],
                velocity: 2.0, velocityVar: 0.6, spread: 7,
                direction: v3(1, 0.06, 0), acceleration: v3(0, 0.5, 0), damping: 0.8,
                stretch: 1, blend: .additive, angleVar: 20,
                color: rgb(1.0, 0.97, 0.86), colorVar: v4(0.02, 0.05, 0.05, 0),
                colorRamp: [rgb(1.0, 0.96, 0.86), rgb(1.0, 0.84, 0.48), rgb(1.0, 0.62, 0.24)],
                colorTimes: [0, 0.55, 1])
        case (2, "flame"):
            // ② Turbulent flame tongues: noise-torn sprites that spread into a cone and rise,
            // with a temperature ramp white → yellow → orange → deep red across their life.
            // No.040: (a) the LIVE a^2.6 fade (`pow(a, 2.6)·0.86 + 0.06·a` at f = 0/0.25/0.5/0.75/1)
            // — the old [0.95, 0.85, 0.55, 0] kept old tongues bright so 90 of them piled into a
            // white wall; (b) a warm ramp so overlapping tongues keep their colour instead of
            // clipping to white; (c) a shorter reach (velocity 2.4, damping 0.62) so the
            // plume stops ~0.4 m from the mouth instead of walking into the lens ~1 m away.
            // No.043: the build-25 ramp (white → pale pink) stacked to a fluorescent white-yellow
            // ball with a hot orange rim that read as "radioactive". The ramp now runs white-hot →
            // bright yellow → natural orange → soft warm, eating the green channel at the same
            // time as red so the additive plume settles in orange instead of saturated neon.
            return ARMagicLayerSpec(
                image: ARMagicTextures.flame, life: 0.62, lifeVar: 0.24,
                size: 0.30, sizeVar: 0.11,
                sizeCurve: [0.16, 0.34, 0.48, 0.28],
                opacityCurve: [0.92, 0.45, 0.17, 0.04, 0], opacityTimes: [0, 0.25, 0.5, 0.75, 1],
                velocity: 2.4, velocityVar: 0.8, spread: 20,
                direction: v3(1, 0.16, 0), acceleration: v3(0.2, 1.5, 0), damping: 0.62,
                stretch: 1, blend: .additive, angleVar: 180, spin: 0, spinVar: 120,
                color: rgb(1, 1, 1), colorVar: v4(0.02, 0.05, 0.05, 0),
                colorRamp: [rgb(1.0, 0.96, 0.84), rgb(1.0, 0.80, 0.40), rgb(1.0, 0.56, 0.20), rgb(1.0, 0.72, 0.46)],
                colorTimes: [0, 0.28, 0.68, 1])
        case (2, "halo"):
            // ③ No.039: additive light spill behind the flame — the AR counterpart of the LIVE
            // canvas glow sprite (same colour, same 0.54 strength, same (2.15 + f·2.3) growth of
            // the radius around the flame puff). Shared numbers live in MagicVfxCore.fireGlow*.
            // It rides the same velocity/acceleration as the flame layer so every puff keeps its
            // halo. Opacity is the LIVE a² fade: strength · (1 − f)². Size is the flame curve
            // × 1.4 — the LIVE glow diameter ÷ puff height (`2·(2.15 + f·2.3) ÷ (3.1·(1 + f))` ≈ 1.4).
            // No.040: opacity = LIVE a² fade × fireHaloOpacity 0.60 ([0.54, 0.23, 0.04, 0] × 0.6),
            // life 0.42 s, and the same shorter reach as the flame — a glow, not a second plume.
            return ARMagicLayerSpec(
                image: ARMagicTextures.fireGlow, life: 0.42, lifeVar: 0.22,
                size: 0.30, sizeVar: 0.09,
                sizeCurve: [0.22, 0.48, 0.67, 0.39],
                opacityCurve: [0.32, 0.14, 0.024, 0], opacityTimes: [0, 0.35, 0.72, 1],
                velocity: 2.4, velocityVar: 0.8, spread: 20,
                direction: v3(1, 0.16, 0), acceleration: v3(0.2, 1.5, 0), damping: 0.62,
                stretch: 1, blend: .additive, angleVar: 180,
                color: rgb(1, 1, 1), sorting: .distance)
        case (2, "smoke"):
            // ④ LIVE smoke fades in after 42% of its life and peaks at 7.2% opacity near the
            // flame's outer edge. The sprite already contains the smoke colour.
            // No.040: shorter reach (velocity 1.5, damping 0.9) so the soot stays behind the flame.
            return ARMagicLayerSpec(
                image: ARMagicTextures.smoke, life: 0.95, lifeVar: 0.35,
                size: 0.24, sizeVar: 0.10,
                sizeCurve: [0.16, 0.36, 0.56, 0.66],
                opacityCurve: [0, 0, 0.072, 0], opacityTimes: [0, 0.42, 0.71, 1],
                velocity: 1.5, velocityVar: 0.5, spread: 24,
                direction: v3(1, 0.30, 0), acceleration: v3(0.25, 1.5, 0), damping: 0.9,
                stretch: 1, blend: .alpha, angleVar: 180, spin: 40, spinVar: 50,
                color: rgb(1, 1, 1),
                sorting: .distance)
        case (2, "sparks"):
            // ⑤ Sparks / embers: small, fast, additive streaks with a white → amber → warm orange
            // ramp. No.043: the old deep-red tail (0.85, 0.2, 0.05) is gone (natural palette).
            return ARMagicLayerSpec(
                image: ARMagicTextures.ember, life: 0.70, lifeVar: 0.35,
                size: 0.044, sizeVar: 0.022,
                sizeCurve: [0.05, 0.04, 0.014],
                opacityCurve: [1, 0.95, 0], opacityTimes: [0, 0.6, 1],
                velocity: 3.0, velocityVar: 1.3, spread: 30,
                direction: v3(1, 0.25, 0), acceleration: v3(0.6, 1.1, 0), damping: 0.4,
                stretch: 2.8, blend: .additive,
                color: rgb(1.0, 0.9, 0.55), colorVar: v4(0.04, 0.1, 0.1, 0),
                colorRamp: [rgb(1.0, 0.96, 0.80), rgb(1.0, 0.70, 0.28), rgb(0.94, 0.48, 0.16)],
                colorTimes: [0, 0.5, 1])

        // ------------------------------------------------------------------ WIND (index 0)
        case (0, "ribbons"):
            // ① Wind ribbons: long velocity-stretched white-cyan streaks that sweep ahead.
            return ARMagicLayerSpec(
                image: ARMagicTextures.ribbon, life: 0.55, lifeVar: 0.25,
                size: 0.15, sizeVar: 0.05,
                sizeCurve: [0.10, 0.17, 0.22, 0.13],
                opacityCurve: [0, 0.85, 0.5, 0], opacityTimes: [0, 0.18, 0.6, 1],
                velocity: 4.2, velocityVar: 1.3, spread: 8,
                direction: v3(1, 0.04, 0), acceleration: v3(0.5, 0.12, 0), damping: 0.15,
                stretch: 5.2, blend: .alpha, angleVar: 8,
                color: rgb(0.92, 0.98, 1.0),
                colorRamp: [rgb(0.98, 1.0, 1.0), rgb(0.78, 0.94, 1.0), rgb(0.55, 0.85, 1.0), rgb(0.45, 0.75, 0.95)],
                colorTimes: [0, 0.3, 0.7, 1],
                sorting: .distance)
        case (0, "rings"):
            // ② Vortex rings: twisted rings that leave the mouth every ~0.18 s, expand, spin and
            // fade — two to three stages in the air at once.
            return ARMagicLayerSpec(
                image: ARMagicTextures.ring, life: 0.55, lifeVar: 0.10,
                size: 0.34, sizeCurve: [0.10, 0.36, 0.62, 0.74],
                opacityCurve: [0, 0.85, 0.55, 0], opacityTimes: [0, 0.14, 0.58, 1],
                velocity: 1.9, velocityVar: 0.25, spread: 0,
                direction: v3(1, 0.02, 0), acceleration: v3(0.3, 0, 0), damping: 0.25,
                stretch: 1, blend: .additive, orientation: .billboardViewAligned,
                angleVar: 180, spin: 240, spinVar: 60,
                color: rgb(0.82, 0.95, 1.0),
                colorRamp: [rgb(0.95, 1.0, 1.0), rgb(0.72, 0.92, 1.0), rgb(0.55, 0.82, 1.0)],
                colorTimes: [0, 0.5, 1])
        case (0, "mist"):
            // ③ Mist / air dust pushed along by the gust.
            return ARMagicLayerSpec(
                image: ARMagicTextures.mist, life: 0.90, lifeVar: 0.30,
                size: 0.28, sizeVar: 0.08,
                sizeCurve: [0.16, 0.34, 0.52, 0.58],
                opacityCurve: [0, 0.40, 0.30, 0], opacityTimes: [0, 0.25, 0.65, 1],
                velocity: 2.0, velocityVar: 0.6, spread: 18,
                direction: v3(1, 0.06, 0), acceleration: v3(0.2, 0.15, 0), damping: 0.9,
                stretch: 1, blend: .alpha, angleVar: 180, spin: 15, spinVar: 15,
                color: rgb(0.80, 0.91, 1.0), sorting: .distance)
        case (0, "debris"):
            // ④ Debris: a few fairly opaque flecks that tumble in the flow — the cue that says
            // "wind" at a glance even on a bright camera image.
            return ARMagicLayerSpec(
                image: ARMagicTextures.leaf, life: 0.75, lifeVar: 0.30,
                size: 0.055, sizeVar: 0.030,
                opacityCurve: [0, 1, 1, 0], opacityTimes: [0, 0.08, 0.75, 1],
                velocity: 2.6, velocityVar: 1.0, spread: 28,
                direction: v3(1, 0.10, 0), acceleration: v3(0.1, -0.45, 0), damping: 0.35,
                stretch: 1, blend: .alpha, angleVar: 360, spin: 360, spinVar: 300,
                color: rgb(1, 1, 1), colorVar: v4(0.35, 0.3, 0.2, 0),
                sorting: .distance)

        // ------------------------------------------------------------------ ICE (index 3)
        case (3, "shards"):
            // ① Ice shards: fast, tumbling faceted crystals that fan out and drop slightly.
            return ARMagicLayerSpec(
                image: ARMagicTextures.iceShard, life: 0.55, lifeVar: 0.22,
                size: 0.17, sizeVar: 0.06,
                sizeCurve: [0.10, 0.22, 0.28, 0.12],
                opacityCurve: [1, 0.95, 0.62, 0], opacityTimes: [0, 0.28, 0.68, 1],
                velocity: 3.1, velocityVar: 1.1, spread: 15,
                direction: v3(1, 0.06, 0), acceleration: v3(0.25, -0.5, 0), damping: 0.3,
                stretch: 1.5, blend: .additive, angleVar: 360, spin: 200, spinVar: 220,
                color: rgb(1, 1, 1),
                colorRamp: [rgb(1.0, 1.0, 1.0), rgb(0.72, 0.94, 1.0), rgb(0.28, 0.66, 1.0)],
                colorTimes: [0, 0.5, 1])
        case (3, "core"):
            // ② White-blue core flash: a tight cold spear leaving the mouth.
            return ARMagicLayerSpec(
                image: ARMagicTextures.coreJet, life: 0.14, lifeVar: 0.05,
                size: 0.19, sizeVar: 0.05,
                sizeCurve: [0.15, 0.13, 0.05],
                opacityCurve: [1, 0.95, 0], opacityTimes: [0, 0.55, 1],
                velocity: 2.6, velocityVar: 0.6, spread: 6,
                direction: v3(1, 0.04, 0), acceleration: v3(0.2, -0.2, 0), damping: 0.45,
                stretch: 1, blend: .additive, angleVar: 18,
                color: rgb(0.94, 0.99, 1.0), colorVar: v4(0.02, 0.02, 0.02, 0),
                colorRamp: [rgb(1.0, 1.0, 1.0), rgb(0.74, 0.93, 1.0), rgb(0.42, 0.76, 1.0)],
                colorTimes: [0, 0.55, 1])
        case (3, "snow"):
            // ③ Snow sparkles: twinkling additive stars that drift down in the cold gust.
            return ARMagicLayerSpec(
                image: ARMagicTextures.glint, life: 0.95, lifeVar: 0.35,
                size: 0.06, sizeVar: 0.03,
                sizeCurve: [0.04, 0.07, 0.05, 0.015],
                opacityCurve: [0, 1, 0.85, 0], opacityTimes: [0, 0.12, 0.6, 1],
                velocity: 2.0, velocityVar: 0.9, spread: 28,
                direction: v3(1, 0.08, 0), acceleration: v3(0.2, -0.45, 0), damping: 0.65,
                stretch: 1, blend: .additive, angleVar: 180, spin: 110, spinVar: 140,
                color: rgb(1, 1, 1),
                colorRamp: [rgb(1.0, 1.0, 1.0), rgb(0.72, 0.94, 1.0), rgb(0.36, 0.72, 1.0)],
                colorTimes: [0, 0.5, 1])
        case (3, "mist"):
            // ④ Frost mist: a cold pale haze around the crystal cloud.
            return ARMagicLayerSpec(
                image: ARMagicTextures.mist, life: 1.10, lifeVar: 0.35,
                size: 0.27, sizeVar: 0.08,
                sizeCurve: [0.16, 0.38, 0.60, 0.68],
                opacityCurve: [0, 0.40, 0.28, 0], opacityTimes: [0, 0.25, 0.65, 1],
                velocity: 1.4, velocityVar: 0.5, spread: 22,
                direction: v3(1, 0.02, 0), acceleration: v3(0.1, -0.45, 0), damping: 1.0,
                stretch: 1, blend: .alpha, angleVar: 180, spin: 12, spinVar: 12,
                color: rgb(0.76, 0.90, 1.0), sorting: .distance)

        // ------------------------------------------------------------------ WATER (index 4)
        case (4, "jet"):
            // ① High-pressure jet core: dense stretched streaks, translucent white-cyan → deep
            // aqua, so the stream reads as one continuous column instead of separate drops.
            return ARMagicLayerSpec(
                image: ARMagicTextures.waterJet, life: 0.34, lifeVar: 0.08,
                size: 0.13, sizeVar: 0.03,
                sizeCurve: [0.07, 0.15, 0.19, 0.13],
                opacityCurve: [0.95, 0.85, 0.45, 0], opacityTimes: [0, 0.35, 0.75, 1],
                velocity: 3.0, velocityVar: 0.5, spread: 4.5,
                direction: v3(1, -0.02, 0), acceleration: v3(0.2, -1.0, 0), damping: 0.12,
                stretch: 4.8, blend: .alpha, angleVar: 5,
                color: rgb(0.85, 0.95, 1.0),
                colorRamp: [rgb(0.95, 0.99, 1.0), rgb(0.55, 0.85, 1.0), rgb(0.12, 0.50, 0.92), rgb(0.05, 0.30, 0.72)],
                colorTimes: [0, 0.35, 0.72, 1],
                sorting: .distance)
        case (4, "foam"):
            // ② Foam / crest: irregular bubble-noise sprites wrapping the jet.
            return ARMagicLayerSpec(
                image: ARMagicTextures.foam, life: 0.50, lifeVar: 0.20,
                size: 0.14, sizeVar: 0.06,
                sizeCurve: [0.08, 0.18, 0.27, 0.30],
                opacityCurve: [0, 0.85, 0.65, 0], opacityTimes: [0, 0.15, 0.6, 1],
                velocity: 2.4, velocityVar: 0.7, spread: 15,
                direction: v3(1, 0.02, 0), acceleration: v3(0.1, -1.2, 0), damping: 0.45,
                stretch: 1, blend: .alpha, angleVar: 360, spin: 90, spinVar: 70,
                color: rgb(1, 1, 1), colorVar: v4(0, 0.02, 0.03, 0), sorting: .distance)
        case (4, "droplets"):
            // ③ Droplets / splash: bright beads thrown radially, pulled into a gravity parabola.
            return ARMagicLayerSpec(
                image: ARMagicTextures.droplet, life: 0.85, lifeVar: 0.30,
                size: 0.048, sizeVar: 0.030,
                opacityCurve: [1, 0.92, 0], opacityTimes: [0, 0.62, 1],
                velocity: 2.6, velocityVar: 1.3, spread: 24,
                direction: v3(1, 0.15, 0), acceleration: v3(0.15, -3.2, 0), damping: 0.1,
                stretch: 2.4, blend: .additive,
                color: rgb(0.80, 0.95, 1.0),
                colorRamp: [rgb(0.95, 1.0, 1.0), rgb(0.55, 0.88, 1.0), rgb(0.15, 0.55, 0.95)],
                colorTimes: [0, 0.55, 1])
        case (4, "mist"):
            // ④ Light mist spreading at the tail of the stream.
            return ARMagicLayerSpec(
                image: ARMagicTextures.mist, life: 1.00, lifeVar: 0.30,
                size: 0.26, sizeVar: 0.08,
                sizeCurve: [0.16, 0.38, 0.60, 0.68],
                opacityCurve: [0, 0.34, 0.26, 0], opacityTimes: [0, 0.25, 0.65, 1],
                velocity: 1.5, velocityVar: 0.5, spread: 22,
                direction: v3(1, 0.02, 0), acceleration: v3(0.1, -0.5, 0), damping: 1.1,
                stretch: 1, blend: .alpha, angleVar: 180, spin: 12, spinVar: 12,
                color: rgb(0.78, 0.92, 1.0), sorting: .distance)
        // ------------------------------------------------------------------ PETALS (index 5)
        case (5, "petals"):
            // ① Petals: pink petals tumbling out in a swirl, folding as they turn.
            return ARMagicLayerSpec(
                image: ARMagicTextures.petal, life: 1.15, lifeVar: 0.40,
                size: 0.13, sizeVar: 0.05,
                sizeCurve: [0.10, 0.15, 0.18, 0.12],
                opacityCurve: [0, 1, 1, 0], opacityTimes: [0, 0.08, 0.72, 1],
                velocity: 1.7, velocityVar: 0.9, spread: 32,
                direction: v3(1, 0.10, 0), acceleration: v3(0.15, -0.28, 0), damping: 0.55,
                stretch: 1, blend: .alpha, angleVar: 360, spin: 220, spinVar: 240,
                color: rgb(1, 1, 1), colorVar: v4(0.12, 0.16, 0.08, 0),
                sorting: .distance)
        case (5, "ribbons"):
            // ② Pink scent ribbons: long stretched streaks curling through the petal cloud.
            return ARMagicLayerSpec(
                image: ARMagicTextures.ribbon, life: 0.70, lifeVar: 0.28,
                size: 0.14, sizeVar: 0.05,
                sizeCurve: [0.09, 0.16, 0.20, 0.11],
                opacityCurve: [0, 0.85, 0.55, 0], opacityTimes: [0, 0.18, 0.6, 1],
                velocity: 2.2, velocityVar: 0.9, spread: 16,
                direction: v3(1, 0.05, 0), acceleration: v3(0.35, 0.05, 0), damping: 0.2,
                stretch: 3.6, blend: .alpha, angleVar: 10,
                color: rgb(1.0, 0.88, 0.94),
                colorRamp: [rgb(1.0, 0.96, 0.98), rgb(1.0, 0.70, 0.84), rgb(0.96, 0.42, 0.66), rgb(0.86, 0.30, 0.56)],
                colorTimes: [0, 0.3, 0.7, 1],
                sorting: .distance)
        case (5, "sparkles"):
            // ③ Pink-gold sparkles: additive stars glittering through the swirl.
            return ARMagicLayerSpec(
                image: ARMagicTextures.glint, life: 0.65, lifeVar: 0.28,
                size: 0.055, sizeVar: 0.028,
                sizeCurve: [0.03, 0.075, 0.05, 0.015],
                opacityCurve: [0, 1, 0.85, 0], opacityTimes: [0, 0.15, 0.6, 1],
                velocity: 1.9, velocityVar: 0.9, spread: 30,
                direction: v3(1, 0.12, 0), acceleration: v3(0.15, -0.1, 0), damping: 0.55,
                stretch: 1, blend: .additive, angleVar: 180, spin: 90, spinVar: 120,
                color: rgb(1, 1, 1),
                colorRamp: [rgb(1.0, 1.0, 0.92), rgb(1.0, 0.78, 0.88), rgb(1.0, 0.52, 0.74)],
                colorTimes: [0, 0.5, 1])
        case (5, "mist"):
            // ④ Soft rose haze.
            return ARMagicLayerSpec(
                image: ARMagicTextures.mist, life: 1.10, lifeVar: 0.35,
                size: 0.28, sizeVar: 0.08,
                sizeCurve: [0.16, 0.38, 0.60, 0.68],
                opacityCurve: [0, 0.38, 0.26, 0], opacityTimes: [0, 0.25, 0.65, 1],
                velocity: 1.35, velocityVar: 0.5, spread: 24,
                direction: v3(1, 0.06, 0), acceleration: v3(0.12, 0.3, 0), damping: 0.95,
                stretch: 1, blend: .alpha, angleVar: 180, spin: 14, spinVar: 14,
                color: rgb(1.0, 0.82, 0.90), sorting: .distance)
        default:
            return nil
        }
    }
}

// MARK: - Procedural textures

/// Per-pixel procedural sprites for the AR VFX (same value-noise maths as `MagicSprites`, and
/// the Python preview `tools/lab/ar_vfx_preview.py` mirrors these functions). Each one is built
/// once per launch and cached; `warm()` fills the cache off the main thread.
enum ARMagicTextures {
    private static let tile = 128
    private static let smallTile = 64
    private static let ringTile = 256

    static let flame: CGImage? = MagicSprites.firePuff(3.1) ?? makeFlame(seed: 2.7)
    static let coreJet: CGImage? = makeCoreJet()
    static let smoke: CGImage? = MagicSprites.smoke ?? makeSmoke(seed: 1.3)
    static let ember: CGImage? = makeEmber()
    static let ribbon: CGImage? = makeRibbon(seed: 1.7)
    static let ring: CGImage? = makeRing(seed: 2.3)
    static let mist: CGImage? = makeMist(seed: 0.9)
    static let foam: CGImage? = makeFoam(seed: 1.1)
    static let waterJet: CGImage? = makeWaterJet()
    static let droplet: CGImage? = makeDroplet()
    static let leaf: CGImage? = makeLeaf()
    // No.038: bubble / ice / petals textures.
    static let bubble: CGImage? = makeBubble(seed: 1.9)
    static let glint: CGImage? = makeGlint()
    static let iceShard: CGImage? = makeIceShard()
    static let petal: CGImage? = makePetal(seed: 0.7)
    // No.039: the fire halo glow — the same radial falloff as the LIVE glow sprite.
    static let fireGlow: CGImage? = MagicSprites.glow(.fire) ?? makeFireGlow()

    /// Touch every sprite so the pixel loops run on a background queue before the first cast.
    static func warm() {
        _ = flame; _ = coreJet; _ = smoke; _ = ember; _ = ribbon; _ = ring
        _ = mist; _ = foam; _ = waterJet; _ = droplet; _ = leaf
        _ = bubble; _ = glint; _ = iceShard; _ = petal; _ = fireGlow
    }

    // ------------------------------------------------------------------ noise

    private static func hash(_ x: Double, _ y: Double) -> Double {
        let v = sin(x * 127.1 + y * 311.7) * 43758.5453
        return v - floor(v)
    }

    private static func noise(_ x: Double, _ y: Double) -> Double {
        let ix = floor(x), iy = floor(y), fx = x - ix, fy = y - iy
        let ux = fx * fx * (3 - 2 * fx), uy = fy * fy * (3 - 2 * fy)
        let a = hash(ix, iy), b = hash(ix + 1, iy), c = hash(ix, iy + 1), d = hash(ix + 1, iy + 1)
        return (a * (1 - ux) + b * ux) * (1 - uy) + (c * (1 - ux) + d * ux) * uy
    }

    private static func fbm(_ x: Double, _ y: Double) -> Double {
        0.56 * noise(x, y) + 0.28 * noise(x * 2.03 + 5.1, y * 2.03 + 1.7) + 0.16 * noise(x * 4.11 + 2.3, y * 4.11 + 9.2)
    }

    private static func clamp01(_ v: Double) -> Double { min(1, max(0, v)) }

    private static func smooth(_ a: Double, _ b: Double, _ x: Double) -> Double {
        let t = clamp01((x - a) / max(1e-9, b - a))
        return t * t * (3 - 2 * t)
    }

    private static func mix(_ a: (Double, Double, Double), _ b: (Double, Double, Double), _ t: Double) -> (Double, Double, Double) {
        (a.0 + (b.0 - a.0) * t, a.1 + (b.1 - a.1) * t, a.2 + (b.2 - a.2) * t)
    }

    private static func ramp(_ v: Double, _ stops: [(Double, (Double, Double, Double))]) -> (Double, Double, Double) {
        if v <= stops[0].0 { return stops[0].1 }
        for i in 0..<(stops.count - 1) {
            let a = stops[i], b = stops[i + 1]
            if v <= b.0 { return mix(a.1, b.1, clamp01((v - a.0) / max(1e-9, b.0 - a.0))) }
        }
        return stops[stops.count - 1].1
    }

    // ------------------------------------------------------------------ pixels

    private static func makeImage(_ n: Int = 128, _ pixel: (Double, Double) -> (Double, Double, Double, Double)) -> CGImage? {
        var bytes = [UInt8](repeating: 0, count: n * n * 4)
        for y in 0..<n {
            for x in 0..<n {
                let px = (Double(x) + 0.5 - Double(n) / 2) / Double(n)
                let py = (Double(n) / 2 - Double(y) - 0.5) / Double(n)
                let (r, g, b, a) = pixel(px, py)
                let alpha = clamp01(a)
                let i = (y * n + x) * 4
                bytes[i] = UInt8((clamp01(r) * alpha * 255).rounded())
                bytes[i + 1] = UInt8((clamp01(g) * alpha * 255).rounded())
                bytes[i + 2] = UInt8((clamp01(b) * alpha * 255).rounded())
                bytes[i + 3] = UInt8((alpha * 255).rounded())
            }
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: n, height: n, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: n * 4,
                       space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    /// ② Flame tongue: a swaying, noise-torn teardrop — white-hot base, yellow/orange body and a
    /// deep red tip. Alpha is additive intensity, so overlapping tongues merge into one plume.
    private static func makeFlame(seed: Double) -> CGImage? {
        makeImage(tile) { px, py in
            let v = clamp01((py + 0.42) / 0.88)
            let bulge = sin(Double.pi * clamp01(0.22 + 0.78 * v))
            let taper = pow(max(0, 1 - v), 0.55)
            let halfW = max(0.02, 0.30 * (max(0.05, bulge * taper) + 0.02))
            let sway = 0.09 * sin(v * 5.0 + seed * 2.1) * v + 0.05 * (fbm(v * 4.0 + seed, seed * 1.3) - 0.5) * v
            let u = abs(px - sway) / halfW
            let edge = pow(clamp01(1 - u), 1.35)
            let torn = 0.55 + 0.45 * fbm(px * 6.0 + seed * 3.0, py * 5.0 + seed * 1.9)
            let fade = smooth(0.0, 0.08, v) * (1 - smooth(0.82, 1.0, v) * 0.55)
            let alpha = clamp01(edge * torn * fade) * 0.95
            let heat = ramp(v, [(0.0, (1.0, 0.98, 0.90)), (0.25, (1.0, 0.86, 0.36)), (0.55, (1.0, 0.47, 0.09)),
                                (0.85, (0.72, 0.16, 0.04)), (1.0, (0.45, 0.08, 0.03))])
            let coreR = sqrt((px * 1.5) * (px * 1.5) + (py + 0.26) * (py + 0.26))
            let core = pow(clamp01(1 - coreR / 0.30), 2.0)
            let rgb = mix(heat, (1.0, 0.96, 0.84), core)
            return (rgb.0, rgb.1, rgb.2, alpha)
        }
    }

    /// ① Core jet nib: a narrow white-yellow spear.
    private static func makeCoreJet() -> CGImage? {
        makeImage(tile) { px, py in
            let v = clamp01((py + 0.45) / 0.90)
            let w = 0.085 * (0.5 + 0.5 * sin(Double.pi * (0.15 + 0.85 * v)))
            let u = abs(px) / max(0.01, w)
            let core = clamp01(1 - u)
            let alpha = pow(core, 1.5) * smooth(0.0, 0.06, v) * (1 - smooth(0.8, 1.0, v)) * (0.85 + 0.15 * fbm(px * 7 + 1.3, py * 6))
            let rgb = mix((1.0, 0.80, 0.32), (1.0, 0.99, 0.92), pow(core, 1.2))
            return (rgb.0, rgb.1, rgb.2, clamp01(alpha) * 0.95)
        }
    }

    /// ③ Smoke curl: billowing dark soot, alpha blended (density = alpha, grey from the noise).
    private static func makeSmoke(seed: Double) -> CGImage? {
        makeImage(tile) { px, py in
            let r = sqrt(px * px + py * py)
            let warp = fbm(px * 2.2 + seed * 3.7, py * 2.2 + seed * 1.3) - 0.5
            let dens = fbm(px * 3.1 + warp * 1.8 + seed * 1.7, py * 3.1 - warp * 1.1 + seed * 2.9)
            let body = pow(clamp01(1 - r / 0.47), 1.15)
            let billow = smooth(0.30, 0.82, dens)
            let alpha = clamp01(body * (0.30 + 0.85 * billow)) * 0.86
            let grey = 0.07 + 0.30 * dens * (0.35 + 0.65 * body)
            return (grey, grey * 0.97, grey * 0.95, alpha)
        }
    }

    /// ④ Ember: tiny white-hot dot with an orange halo.
    private static func makeEmber() -> CGImage? {
        makeImage(smallTile) { px, py in
            let r = sqrt(px * px + py * py)
            let alpha = pow(clamp01(1 - r / 0.30), 2.2)
            let rgb = mix((1.0, 0.52, 0.12), (1.0, 0.98, 0.86), clamp01(1 - r / 0.10))
            return (rgb.0, rgb.1, rgb.2, alpha)
        }
    }

    /// ① Wind ribbon: soft, slightly bent translucent strand (stretched further by stretchFactor).
    private static func makeRibbon(seed: Double) -> CGImage? {
        makeImage(tile) { px, py in
            let v = clamp01(py + 0.5)
            let bend = 0.035 * sin(v * 5.2 + seed) - 0.03 * sin(v * 3.0)
            let x = abs(px - bend) / 0.095
            let core = pow(clamp01(1 - x), 1.3)
            let ends = smooth(0.0, 0.10, v) * (1 - smooth(0.80, 1.0, v))
            let ragged = 0.62 + 0.38 * fbm(px * 8.0 + seed, py * 5.0 + seed * 2.0)
            let alpha = clamp01(core * ends * ragged) * 0.72
            let rgb = mix((0.55, 0.86, 1.0), (0.95, 0.99, 1.0), pow(core, 1.5))
            return (rgb.0, rgb.1, rgb.2, alpha)
        }
    }

    /// ② Vortex ring: a twisted spiral band plus a thinner inner shock ring.
    private static func makeRing(seed: Double) -> CGImage? {
        makeImage(ringTile) { px, py in
            let r = sqrt(px * px + py * py)
            let ang = atan2(py, px)
            let band = exp(-pow((r - 0.36) / 0.085, 2))
            let band2 = exp(-pow((r - 0.24) / 0.045, 2)) * 0.60
            let spiral = 0.55 + 0.45 * sin(3.0 * ang + 15.0 * r + seed)
            let grain = 0.68 + 0.32 * fbm(px * 5.0 + seed, py * 5.0 + seed * 1.7)
            let alpha = clamp01((band + band2) * spiral * grain) * 0.90
            let rgb = mix((0.95, 0.99, 1.0), (0.55, 0.82, 1.0), clamp01(r / 0.5))
            return (rgb.0, rgb.1, rgb.2, alpha)
        }
    }

    /// ③ Mist puff: a soft, translucent cloud.
    private static func makeMist(seed: Double) -> CGImage? {
        makeImage(tile) { px, py in
            let r = sqrt(px * px + py * py)
            let body = pow(clamp01(1 - r / 0.47), 1.45)
            let n = fbm(px * 3.5 + seed, py * 3.5 + seed * 2.3)
            let cloud = 0.45 + 0.55 * n
            let wisp = 0.75 + 0.25 * sin((px + py) * 9.0 + seed)
            let alpha = clamp01(body * cloud * wisp) * 0.55
            let rgb = mix((0.72, 0.88, 1.0), (0.92, 0.97, 1.0), clamp01(n))
            return (rgb.0, rgb.1, rgb.2, alpha)
        }
    }

    /// ② Foam crest: irregular white bubble-noise crest with small voids.
    private static func makeFoam(seed: Double) -> CGImage? {
        makeImage(tile) { px, py in
            let r = sqrt(px * px + py * py)
            let body = pow(clamp01(1 - r / 0.46), 0.9)
            let n = fbm(px * 7.0 + seed, py * 7.0 + seed * 1.7)
            let bubbles = smooth(0.42, 0.72, n)
            let holes = smooth(0.62, 0.80, fbm(px * 13.0 + 4.0, py * 13.0 + seed))
            let alpha = clamp01(body * (0.20 + 0.85 * bubbles) * (1 - 0.45 * holes)) * 0.92
            let rgb = mix((0.86, 0.95, 1.0), (1.0, 1.0, 1.0), bubbles)
            return (rgb.0, rgb.1, rgb.2, alpha)
        }
    }

    /// ① Water jet core: a brighter, wider white-blue strand.
    private static func makeWaterJet() -> CGImage? {
        makeImage(tile) { px, py in
            let v = clamp01((py + 0.47) / 0.94)
            let w = 0.10 * (0.45 + 0.55 * sin(Double.pi * (0.12 + 0.88 * v)))
            let core = pow(clamp01(1 - abs(px) / max(0.01, w)), 1.25)
            let ends = smooth(0.0, 0.05, v) * (1 - smooth(0.86, 1.0, v))
            let ragged = 0.72 + 0.28 * fbm(px * 8.0, py * 6.0 + 2.0)
            let alpha = clamp01(core * ends * ragged) * 0.92
            let rgb = mix((0.30, 0.72, 1.0), (0.95, 0.99, 1.0), pow(core, 1.3))
            return (rgb.0, rgb.1, rgb.2, alpha)
        }
    }

    /// ③ Droplet: a bright bead with a rim and one specular glint.
    private static func makeDroplet() -> CGImage? {
        makeImage(smallTile) { px, py in
            let r = sqrt((px * 1.15) * (px * 1.15) + py * py)
            let bead = pow(clamp01(1 - r / 0.34), 1.6)
            let rim = exp(-pow((r - 0.28) / 0.055, 2)) * 0.45
            let spec = exp(-((px + 0.075) * (px + 0.075) + (py - 0.10) * (py - 0.10)) / 0.0032)
            let alpha = clamp01(bead + rim * 0.5 + spec * 0.9)
            let rgb = mix((0.25, 0.62, 1.0), (0.95, 0.99, 1.0), pow(clamp01(1 - r / 0.34), 1.25))
            return (rgb.0, rgb.1, rgb.2, alpha)
        }
    }

    /// Bubble (No.038): a soap-film sphere — bright rim, thin iridescent film, one soft specular
    /// spot. Alpha stays low through the centre so the camera image shows through it.
    private static func makeBubble(seed: Double) -> CGImage? {
        makeImage(tile) { px, py in
            let r = sqrt(px * px + py * py)
            let rim = exp(-pow((r - 0.40) / 0.055, 2))
            let film = 0.06 + 0.10 * clamp01(1 - r / 0.42)
            let n = fbm(px * 4.0 + seed, py * 4.0 + seed * 1.7)
            let ang = atan2(py, px)
            let swirl = 0.55 + 0.45 * sin(ang * 2.0 + r * 14.0 + seed + n * 4.0)
            let edgeFade = clamp01((0.46 - r) / 0.05)
            let alpha = clamp01(rim * 0.95 + film * (0.5 + 0.5 * swirl) + 0.05 * clamp01(1 - r / 0.42)) * edgeFade
            let irid = ramp(clamp01(r / 0.42 + 0.14 * sin(ang * 3.0 + seed)), [
                (0.0, (0.78, 0.95, 1.0)), (0.45, (0.72, 1.0, 0.92)),
                (0.72, (0.92, 0.78, 1.0)), (1.0, (1.0, 0.80, 0.92))])
            let spec = exp(-((px + 0.15) * (px + 0.15) + (py - 0.17) * (py - 0.17)) / 0.006)
            let rimHot = exp(-pow((r - 0.38) / 0.035, 2)) * 0.45
            let rgb = mix(irid, (1.0, 1.0, 1.0), clamp01(spec + rimHot * clamp01(0.5 - px * 1.2)))
            return (rgb.0, rgb.1, rgb.2, clamp01(alpha) * 0.92)
        }
    }

    /// Fire halo glow (No.039): the LIVE `renderGlow(1.00, 0.56, 0.16, 0.50)` radial falloff
    /// — alpha = core · (1 − t)^2.2 over the tile radius — so the AR fire spills the same warm
    /// light around the plume as the LIVE canvas flame.
    private static func makeFireGlow() -> CGImage? {
        let tint = MagicVfxCore.fireGlowRGB
        let core = MagicVfxCore.fireGlowCore
        return makeImage(tile) { px, py in
            let t = min(1, sqrt(px * px + py * py) / 0.5)
            return (tint.r, tint.g, tint.b, core * pow(1 - t, 2.2))
        }
    }

    /// Glint (No.038): a four-point sparkle star with a hot core (bubble glints, snow, sparkles).
    private static func makeGlint() -> CGImage? {
        makeImage(smallTile) { px, py in
            let r = sqrt(px * px + py * py)
            let rayX = exp(-pow(py / 0.045, 2)) * pow(clamp01(1 - abs(px) / 0.46), 1.6)
            let rayY = exp(-pow(px / 0.045, 2)) * pow(clamp01(1 - abs(py) / 0.46), 1.6)
            let diag = (exp(-pow((px - py) / 0.05, 2)) + exp(-pow((px + py) / 0.05, 2))) * pow(clamp01(1 - r / 0.30), 2.0) * 0.35
            let core = pow(clamp01(1 - r / 0.11), 2.2)
            let alpha = clamp01(max(rayX, rayY) + diag + core)
            let rgb = mix((1.0, 0.98, 0.9), (1.0, 1.0, 1.0), clamp01(core + max(rayX, rayY)))
            return (rgb.0, rgb.1, rgb.2, alpha)
        }
    }

    /// Ice shard (No.038): a long faceted crystal with a bright ridge and a white-hot tip.
    private static func makeIceShard() -> CGImage? {
        makeImage(tile) { px, py in
            let v = clamp01((py + 0.46) / 0.92)
            let w = 0.15 * sin(Double.pi * clamp01(0.10 + 0.90 * v))
            let sway = 0.04 * sin(v * 6.0 + 1.2)
            let u = abs(px - sway) / max(0.012, w)
            let body = pow(clamp01(1 - u), 0.9) * smooth(0.0, 0.10, v) * (1 - smooth(0.86, 1.0, v))
            let facet = 0.62 + 0.38 * (u < 0.5 ? 1.0 : 0.72) + 0.08 * sin(v * 18.0)
            let ridge = exp(-pow(u / 0.12, 2)) * 0.35
            let alpha = clamp01(body * facet + body * ridge) * 0.95
            let rgb = mix((0.40, 0.78, 1.0), (0.97, 0.995, 1.0), clamp01(body * ridge * 1.6 + pow(clamp01(1 - u), 3) * 0.55))
            return (rgb.0, rgb.1, rgb.2, alpha)
        }
    }

    /// Petal (No.038): a teardrop rose petal with a darker base, a pale rim and a tip notch.
    private static func makePetal(seed: Double) -> CGImage? {
        makeImage(tile) { px, py in
            let v = clamp01((py + 0.44) / 0.88)
            let bulge = sin(Double.pi * clamp01(0.18 + 0.82 * v))
            let taper = pow(max(0, 1 - v), 0.5)
            let halfW = max(0.02, 0.26 * (max(0.05, bulge * taper) + 0.02))
            let sway = 0.04 * sin(v * 4.2 + seed)
            let u = abs(px - sway) / halfW
            let edge = pow(clamp01(1 - u), 1.1)
            let torn = 0.80 + 0.20 * fbm(px * 5.0 + seed, py * 5.0 + seed * 1.3)
            let notch = 1 - 0.45 * exp(-pow(px / 0.045, 2)) * smooth(0.72, 1.0, v)
            let alpha = clamp01(edge * torn * notch) * smooth(0.0, 0.08, v) * 0.95
            let shade = 0.78 + 0.22 * sin(v * 6.5 + seed * 2.0)
            let base = mix((0.86, 0.16, 0.42), (1.0, 0.86, 0.93), clamp01(pow(edge, 1.4) * 0.55 + (1 - v) * 0.35))
            return (base.0 * shade, base.1 * shade, base.2 * shade, clamp01(alpha))
        }
    }

    /// ④ Debris fleck: a small tumbling leaf (tinted per particle by particleColorVariation).
    private static func makeLeaf() -> CGImage? {
        makeImage(smallTile) { px, py in
            let u = px * 0.70710678 + py * 0.70710678
            let v = -px * 0.70710678 + py * 0.70710678
            let q = (u / 0.32) * (u / 0.32) + (v / 0.15) * (v / 0.15)
            let blade = clamp01((1 - q) * 2.4)
            let vein = exp(-pow(v / 0.022, 2)) * 0.35
            let shade = 0.55 + 0.45 * clamp01(0.5 - v * 2.2)
            let base = (0.46 * shade, 0.55 * shade, 0.22 * shade)
            let rgb = mix(base, (0.20, 0.26, 0.10), vein)
            return (rgb.0, rgb.1, rgb.2, clamp01(blade * 0.95))
        }
    }
}
