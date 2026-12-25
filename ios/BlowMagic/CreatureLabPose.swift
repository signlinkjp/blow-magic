import Foundation

/// Evaluates the creature's skeleton for a point in time: the authored clip, the
/// breath-driven jaw, light secondary motion, and the mouth/aim sockets.
///
/// The maths mirrors the Kotlin `CreatureLabRig` so both platforms agree; the desktop test
/// (`tests/lab/main.swift`) checks the measured mouth position against the real model.
public final class CreatureLabPose {

    public let model: CreatureModel
    public let spec: CreatureLabSpec
    public let animation: CreatureModel.Animation?
    public let jawNode: Int?
    public let headNode: Int?
    public let eyeNodes: [Int]
    public let secondaryNodes: [Int]

    public private(set) var localMatrices: [Mat4]
    public private(set) var worldMatrices: [Mat4]
    public private(set) var mouthWorld: Vec3 = Vec3()
    public private(set) var aimWorld: Vec3 = Vec3(0, 0, 1)
    public private(set) var jawDegrees: Double = 0
    public private(set) var breathPower: Double = 0
    /// Rest-pose bounds (min, max) in model space, used for normalisation and framing.
    public private(set) var boundsMin: Vec3 = Vec3()
    public private(set) var boundsMax: Vec3 = Vec3()

    /// Performance inputs from the stage: head/neck turn, blink and follow-through.
    public struct StageCue {
        public var headYaw: Double = 0
        public var headPitch: Double = 0
        public var neckYaw: Double = 0
        public var neckPitch: Double = 0
        public var blinkDip: Double = 0
        public var blink: Double = 0
        public var wingKick: Double = 0
        public var tailKick: Double = 0
        public init() {}
    }

    /// Bone-local axes that match the model's up and right, measured once on the rest pose.
    private var upAxes: [Vec3?] = []
    private var rightAxes: [Vec3?] = []

    private var restLocal: [Mat4]
    private var translation: [Vec3]
    private var rotation: [Quat]
    private var scale: [Vec3]

    public init(model: CreatureModel, spec: CreatureLabSpec) {
        self.model = model
        self.spec = spec
        let count = model.nodes.count
        restLocal = model.nodes.map { $0.restMatrix }
        translation = model.nodes.map { $0.translation }
        rotation = model.nodes.map { $0.rotation }
        scale = model.nodes.map { $0.scale }
        localMatrices = restLocal
        worldMatrices = restLocal
        jawNode = model.nodeIndex(spec.jawBone)
        headNode = model.nodeIndex(spec.headBone)
        eyeNodes = spec.eyeBones.compactMap { model.nodeIndex($0) }
        let secondary = spec.neckBones + spec.tailBones + spec.wingBones
        secondaryNodes = secondary.compactMap { model.nodeIndex($0) }
        animation = model.animation(named: spec.preferredAnimation)
        recomputeWorld()
        upAxes = worldMatrices.map { $0.inverseDirection(Vec3(0, 1, 0)) }
        rightAxes = worldMatrices.map { $0.inverseDirection(Vec3(1, 0, 0)) }
        let box = computeBounds()
        boundsMin = box.0
        boundsMax = box.1
        updateMouth()
    }

    // ------------------------------------------------------------------ sampling

    private func sample(_ channel: CreatureModel.Channel, at time: Double) -> (Int, Double) {
        let times = channel.times
        if times.isEmpty { return (0, 0) }
        if time <= Double(times[0]) { return (0, 0) }
        if time >= Double(times[times.count - 1]) { return (times.count - 1, 0) }
        var lo = 0
        var hi = times.count - 1
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if Double(times[mid]) <= time { lo = mid } else { hi = mid }
        }
        let t0 = Double(times[lo])
        let t1 = Double(times[hi])
        let span = t1 - t0
        let alpha = span > 1e-9 ? (time - t0) / span : 0
        return (lo, alpha)
    }

    // ------------------------------------------------------------------ update

    /// Advances the pose. `time` is the clip time in seconds; `power` is breath 0..1.
    public func update(time: Double, breathPower power: Double,
                       jawDegreesOverride: Double? = nil, stage: StageCue? = nil) {
        let p = min(1, max(0, power))
        breathPower = p
        var t = translation
        var r = rotation
        var s = scale

        if let animation, !animation.channels.isEmpty {
            let duration = max(0.0001, animation.duration)
            let clip = time.truncatingRemainder(dividingBy: duration)
            for channel in animation.channels {
                guard channel.node >= 0, channel.node < model.nodes.count else { continue }
                let (index, alpha) = sample(channel, at: clip)
                let components = channel.components
                let base = index * components
                let values = channel.values
                guard base + components <= values.count else { continue }
                switch channel.path {
                case 0:
                    let a = Vec3(Double(values[base]), Double(values[base + 1]), Double(values[base + 2]))
                    if alpha <= 0 {
                        t[channel.node] = a
                    } else {
                        let next = min(base + components, values.count - 3)
                        let b = Vec3(Double(values[next]), Double(values[next + 1]), Double(values[next + 2]))
                        t[channel.node] = a + (b - a) * alpha
                    }
                case 1:
                    let a = Quat(Double(values[base]), Double(values[base + 1]), Double(values[base + 2]), Double(values[base + 3]))
                    if alpha <= 0 {
                        r[channel.node] = a
                    } else {
                        let next = min(base + components, values.count - 4)
                        let b = Quat(Double(values[next]), Double(values[next + 1]), Double(values[next + 2]), Double(values[next + 3]))
                        r[channel.node] = Quat.slerp(a, b, alpha)
                    }
                case 2:
                    let a = Vec3(Double(values[base]), Double(values[base + 1]), Double(values[base + 2]))
                    if alpha <= 0 {
                        s[channel.node] = a
                    } else {
                        let next = min(base + components, values.count - 3)
                        let b = Vec3(Double(values[next]), Double(values[next + 1]), Double(values[next + 2]))
                        s[channel.node] = a + (b - a) * alpha
                    }
                default:
                    break
                }
            }
        }

        var locals = [Mat4](repeating: Mat4(), count: model.nodes.count)
        for i in 0..<model.nodes.count {
            locals[i] = Mat4(translation: t[i], rotation: r[i], scale: s[i])
        }

        // jaw opened by the breath
        let degrees = CreatureLabPose.jawDegrees(spec: spec, breathPower: p, seconds: time)
        jawDegrees = jawDegreesOverride ?? degrees
        if let jawNode {
            locals[jawNode] = locals[jawNode] * Mat4.rotation(axis: spec.jawAxis, degrees: spec.jawOpenSign * jawDegrees)
        }
        // secondary motion on neck, tail and wings
        for node in secondaryNodes {
            let name = model.nodes[node].name
            let deg = CreatureLabPose.secondaryDegrees(spec: spec, bone: name, seconds: time, breathPower: p)
            if abs(deg) < 1e-6 { continue }
            let axis = spec.tailBones.contains(name) ? Vec3(0, 1, 0) : Vec3(1, 0, 0)
            locals[node] = locals[node] * Mat4.rotation(axis: axis, degrees: deg)
        }

        if let stage {
            // head and neck turn toward the target; the head carries the blink dip
            if let headNode, headNode < locals.count {
                let up = upAxes.indices.contains(headNode) ? (upAxes[headNode] ?? Vec3(0, 1, 0)) : Vec3(0, 1, 0)
                let right = rightAxes.indices.contains(headNode) ? (rightAxes[headNode] ?? Vec3(1, 0, 0)) : Vec3(1, 0, 0)
                locals[headNode] = locals[headNode]
                    * Mat4.rotation(axis: up, degrees: stage.headYaw)
                    * Mat4.rotation(axis: right, degrees: stage.headPitch + stage.blinkDip)
            }
            if let neck = spec.neckBones.last, let node = model.nodeIndex(neck), node < locals.count {
                let up = upAxes.indices.contains(node) ? (upAxes[node] ?? Vec3(0, 1, 0)) : Vec3(0, 1, 0)
                let right = rightAxes.indices.contains(node) ? (rightAxes[node] ?? Vec3(1, 0, 0)) : Vec3(1, 0, 0)
                locals[node] = locals[node]
                    * Mat4.rotation(axis: up, degrees: stage.neckYaw)
                    * Mat4.rotation(axis: right, degrees: stage.neckPitch + stage.blinkDip * 0.5)
            }
            for name in spec.wingBones {
                guard let node = model.nodeIndex(name), node < locals.count else { continue }
                let right = rightAxes.indices.contains(node) ? (rightAxes[node] ?? Vec3(1, 0, 0)) : Vec3(1, 0, 0)
                locals[node] = locals[node] * Mat4.rotation(axis: right, degrees: stage.wingKick)
            }
            let tailCount = Double(spec.tailBones.count)
            for (index, name) in spec.tailBones.enumerated() {
                guard let node = model.nodeIndex(name), node < locals.count else { continue }
                let up = upAxes.indices.contains(node) ? (upAxes[node] ?? Vec3(0, 1, 0)) : Vec3(0, 1, 0)
                let falloff = 1 - Double(index) / (tailCount + 1)
                locals[node] = locals[node] * Mat4.rotation(axis: up, degrees: stage.tailKick * falloff)
            }
            // no eyelids in these assets: squash the eye meshes; the head dip above sells it
            if stage.blink > 0.01 {
                for node in eyeNodes where node < locals.count {
                    locals[node] = locals[node] * Mat4.scale(1, 1 - 0.8 * stage.blink, 1)
                }
            }
        }

        localMatrices = locals
        recomputeWorld()
        updateMouth()
    }

    private func recomputeWorld() {
        // Node indices are not topologically sorted (a parent may come after its child in
        // the glTF node list), so resolve parents recursively and memoise.
        var world = [Mat4](repeating: Mat4(), count: model.nodes.count)
        var resolved = [Bool](repeating: false, count: model.nodes.count)

        func resolve(_ index: Int) -> Mat4 {
            if resolved[index] { return world[index] }
            resolved[index] = true
            let parent = model.nodes[index].parent
            if parent >= 0 && parent < model.nodes.count && parent != index {
                let matrix = resolve(parent) * localMatrices[index]
                world[index] = matrix
                return matrix
            }
            world[index] = localMatrices[index]
            return world[index]
        }

        for i in 0..<model.nodes.count { _ = resolve(i) }
        worldMatrices = world
    }

    /// No.043: how much the moving lower lip still pulls the socket. The upper lip's front tip
    /// (the mouth tip, 口先) leads, because a breath opens the jaw wide and the old 50/50 midpoint
    /// slid back into the mouth cavity; the lower lip adds a quarter so the socket still follows
    /// the jaw opening. Same constant as the Kotlin `CreatureLabRig.MOUTH_TIP_LOWER_SHARE`.
    public static let mouthTipLowerShare: Double = 0.25

    /// No.043: the mouth tip between the front lip edges — upper-lip tip `(1 − share)` plus the
    /// front of the lower lip `share`.
    public static func mouthTip(upper: Vec3, lower: Vec3) -> Vec3 {
        let k = mouthTipLowerShare
        return Vec3(upper.x * (1 - k) + lower.x * k,
                    upper.y * (1 - k) + lower.y * k,
                    upper.z * (1 - k) + lower.z * k)
    }

    private func updateMouth() {
        guard let headNode, let jawNode else { return }
        let upper = worldMatrices[headNode].transform(spec.upperLipLocalInHead)
        let lower = worldMatrices[jawNode].transform(spec.lowerLipLocalInJaw)
        // No.043: the magic leaves from the mouth tip (front lip edge), not the middle of the mouth.
        mouthWorld = CreatureLabPose.mouthTip(upper: upper, lower: lower)
        aimWorld = worldMatrices[headNode].transformDirection(spec.forwardLocalInHead).normalized
    }

    /// World matrix of a bone by name, for callers that want to hang effects off it.
    public func worldMatrix(named name: String) -> Mat4? {
        guard let index = model.nodeIndex(name) else { return nil }
        return worldMatrices[index]
    }

    /// Rest-pose bounds (min, max) in asset space, used for normalisation and framing.
    ///
    /// Vertices are transformed by their mesh node's world matrix first, the way Filament's
    /// `asset.boundingBox` reports them on Android. Reading the raw local positions instead made
    /// iOS normalise against a slightly different box (the eye meshes carry their own scale and
    /// offset), which left the two platforms ~2% apart in both size and ground line.
    public func computeBounds() -> (Vec3, Vec3) {
        var nodeWorld: [Mat4] = []
        nodeWorld.reserveCapacity(model.nodes.count)
        for index in model.nodes.indices {
            var matrix = model.nodes[index].restMatrix
            var parent = model.nodes[index].parent
            var guardCount = 0
            while parent >= 0 && parent < model.nodes.count && guardCount < 64 {
                matrix = model.nodes[parent].restMatrix * matrix
                parent = model.nodes[parent].parent
                guardCount += 1
            }
            nodeWorld.append(matrix)
        }
        var minV = Vec3(Double.greatestFiniteMagnitude, Double.greatestFiniteMagnitude, Double.greatestFiniteMagnitude)
        var maxV = Vec3(-Double.greatestFiniteMagnitude, -Double.greatestFiniteMagnitude, -Double.greatestFiniteMagnitude)
        for mesh in model.meshes {
            let nodeMatrix = (mesh.node >= 0 && mesh.node < nodeWorld.count) ? nodeWorld[mesh.node] : Mat4()
            for primitive in mesh.primitives {
                let positions = primitive.positions
                var i = 0
                while i + 2 < positions.count {
                    let p = nodeMatrix.transform(Vec3(Double(positions[i]), Double(positions[i + 1]), Double(positions[i + 2])))
                    minV = Vec3(Swift.min(minV.x, p.x), Swift.min(minV.y, p.y), Swift.min(minV.z, p.z))
                    maxV = Vec3(Swift.max(maxV.x, p.x), Swift.max(maxV.y, p.y), Swift.max(maxV.z, p.z))
                    i += 3
                }
            }
        }
        return (minV, maxV)
    }

    // ------------------------------------------------------------------ shared curves

    public static func jawDegrees(spec: CreatureLabSpec, breathPower: Double, seconds: Double) -> Double {
        let p = min(1, max(0, breathPower))
        let idle = 1.5 + 1.5 * sin(2 * Double.pi * seconds / 5.5)
        let curve = p * p * (3 - 2 * p)
        return idle * (1 - p) + spec.maxExtraJawDegrees * curve
    }

    public static func breathEnvelope(_ seconds: Double, duration: Double = 2.6) -> Double {
        if seconds <= 0 || seconds >= duration { return 0 }
        let attack = 0.18
        let release = duration - 0.9
        if seconds < attack { return seconds / attack }
        if seconds < release { return 1 }
        return min(1, max(0, (duration - seconds) / (duration - release)))
    }

    public static func secondaryDegrees(spec: CreatureLabSpec, bone: String, seconds: Double, breathPower: Double) -> Double {
        let breathe = sin(2 * Double.pi * seconds / 4.2) * 1.4 * (0.4 + 0.6 * breathPower)
        let sway = sin(2 * Double.pi * seconds / 6.8)
        if let index = spec.tailBones.firstIndex(of: bone) {
            let falloff = 1 - Double(index) / (Double(spec.tailBones.count) + 1)
            return sway * 2.6 * falloff
        }
        if spec.neckBones.contains(bone) { return breathe * 0.8 }
        if spec.wingBones.contains(bone) { return sin(2 * Double.pi * seconds / 5.1) * 1.8 }
        return 0
    }

    /// Magic sparks, deterministic and identical to the Android implementation.
    public struct Spark {
        public var x: Double
        public var y: Double
        public var z: Double
        public var vx: Double
        public var vy: Double
        public var vz: Double
        public var age: Double
        public var life: Double
        public var size: Double
        public var alive: Bool { age < life }
        public var fade: Double { min(1, max(0, 1 - age / life)) }
    }

    public static func burst(origin: Vec3, direction: Vec3, power: Double, seed: Int = 0, count: Int = 14) -> [Spark] {
        let p = min(1, max(0, power))
        let dir = direction.normalized
        let upRef = abs(dir.y) > 0.9 ? Vec3(0, 0, 1) : Vec3(0, 1, 0)
        let right = Vec3.cross(upRef, dir).normalized
        let up = Vec3.cross(dir, right).normalized
        let speed = 0.55 + 1.65 * p
        return (0..<count).map { i in
            let a = Double(i + seed * 7) * 2.399963
            let spread = 0.16 + 0.12 * p
            let r = spread * (0.35 + 0.65 * Double(i * 37 % count) / Double(count))
            let jitter = 1 + 0.25 * sin(Double(i) * 1.7 + Double(seed))
            let d = Vec3(
                dir.x + right.x * cos(a) * r + up.x * sin(a) * r,
                dir.y + right.y * cos(a) * r + up.y * sin(a) * r,
                dir.z + right.z * cos(a) * r + up.z * sin(a) * r
            )
            return Spark(
                x: origin.x + dir.x * 0.01,
                y: origin.y + dir.y * 0.01,
                z: origin.z + dir.z * 0.01,
                vx: d.x * speed * jitter,
                vy: d.y * speed * jitter,
                vz: d.z * speed * jitter,
                age: 0,
                life: 0.9 + 0.5 * Double(i * 13 % 7) / 7.0,
                size: 0.012 + 0.02 * p + 0.006 * Double(i * 5 % 3)
            )
        }
    }

    public static func step(_ sparks: [Spark], dt: Double, gravity: Double = -0.9) -> [Spark] {
        sparks.filter { $0.alive }.map { spark in
            var s = spark
            s.x += s.vx * dt
            s.y += s.vy * dt + 0.5 * gravity * dt * dt
            s.z += s.vz * dt
            s.vy += gravity * dt
            s.age += dt
            return s
        }
    }
}
