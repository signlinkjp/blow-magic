import Foundation

/// No.022-B: the performance layer that puts the real creature in the shipping AR screen.
///
/// Mirrors `CreatureStageCore.kt` line for line so Android and iOS run the same numbers:
/// real microphone breath -> smoothed power -> independent jaw opening, a mouth socket for the
/// magic origin, head/neck turning toward the detected face, a natural blink with head/wing/tail
/// follow-through, and the settle back into breathing after a cast.
///
/// Matrices are 4x4 column-major (m[12..14] = translation).
public enum CreatureStageCore {

    public struct Camera {
        public var yawDegrees: Double = 22
        public var pitchDegrees: Double = 8
        public var distance: Double = 4.2
        public var targetY: Double = 0.54
        public var fovDegrees: Double = 42
        public var near: Double = 0.05
        public var far: Double = 40
        public init() {}
    }

    public struct Frame {
        public var sizeScale: Double = 1
        public var offsetX: Double = -0.45
        public var offsetY: Double = 0
        public var offsetZ: Double = 0
        public var facingYawDegrees: Double = 22
        public init() {}
    }

    public static let camera = Camera()
    public static let frame = Frame()

    public static let maxHeadYaw = 26.0
    public static let maxHeadPitch = 12.0
    public static let neckShare = 0.38
    public static let powerAttack = 9.0
    public static let powerRelease = 5.5
    public static let settleSeconds = 1.35
    public static let blinkPeriodSeconds = 4.3
    public static let blinkOpenSeconds = 0.15
    public static let idleGazeYaw = 4.5
    public static let idleGazePitch = 2.0

    public struct Projected {
        public var x: Double
        public var y: Double
        public var depth: Double
        public var visible: Bool
    }

    public struct State {
        public var power: Double = 0
        public var settle: Double = 0
        public var jawDegrees: Double = 0
        public var headYaw: Double = 0
        public var headPitch: Double = 0
        public var neckYaw: Double = 0
        public var neckPitch: Double = 0
        public var blink: Double = 0
        public var blinkDip: Double = 0
        public var wingKick: Double = 0
        public var tailKick: Double = 0
        public var eyesClosed: Double = 0
        public init() {}
    }

    public struct Input {
        public var rawPower: Double
        public var seconds: Double
        public var dt: Double
        public var targeting: Bool = false
        public var targetX: Double = 0
        public var targetY: Double = 0
        public var anchorX: Double = 0
        public var anchorY: Double = 0
        public var width: Double = 1
        public var height: Double = 1
        public init(rawPower: Double, seconds: Double, dt: Double) {
            self.rawPower = rawPower
            self.seconds = seconds
            self.dt = dt
        }
    }

    public struct Aim { public var yaw: Double; public var pitch: Double }
    public struct Blink { public var amount: Double }

    // ---------------------------------------------------------------- state

    public static func step(previous: State, input: Input, spec: CreatureLabSpec) -> State {
        let dt = min(0.1, max(0, input.dt))
        let raw = min(1, max(0, input.rawPower))
        let power = smoothPower(previous: previous.power, raw: raw, dt: dt)

        var settle = previous.settle
        if raw > 0.08 { settle = 1 }
        else if settle > 0 { settle = min(1, max(0, settle - dt / settleSeconds)) }

        let jaw = CreatureLabPose.jawDegrees(spec: spec, breathPower: power, seconds: input.seconds)

        let aim: Aim
        if input.targeting {
            aim = aimDegrees(targetX: input.targetX, targetY: input.targetY,
                             anchorX: input.anchorX, anchorY: input.anchorY,
                             width: input.width, height: input.height)
        } else {
            aim = Aim(
                yaw: sin(2 * Double.pi * input.seconds / 7.3) * idleGazeYaw,
                pitch: sin(2 * Double.pi * input.seconds / 9.1 + 0.8) * idleGazePitch
            )
        }
        let follow = 1 - exp(-dt * 7.5)
        let headYaw = previous.headYaw + (aim.yaw - previous.headYaw) * follow
        let headPitch = previous.headPitch + (aim.pitch - previous.headPitch) * follow

        let blinkCue = blink(seconds: input.seconds, breathPower: power)
        var next = State()
        next.power = power
        next.settle = settle
        next.jawDegrees = jaw
        next.headYaw = headYaw
        next.headPitch = headPitch
        next.neckYaw = headYaw * neckShare
        next.neckPitch = headPitch * neckShare
        next.blink = blinkCue.amount
        next.blinkDip = blinkCue.amount * 2.4
        next.wingKick = blinkCue.amount * 1.7 + power * 2.2
        next.tailKick = blinkCue.amount * 1.1 + sin(2 * Double.pi * input.seconds / 6.8) * 1.6
        next.eyesClosed = blinkCue.amount
        return next
    }

    public static func smoothPower(previous: Double, raw: Double, dt: Double) -> Double {
        let rate = raw > previous ? powerAttack : powerRelease
        let alpha = 1 - exp(-rate * min(0.1, max(0, dt)))
        let next = previous + (raw - previous) * alpha
        return next < 0.02 ? 0 : min(1, max(0, next))
    }

    // ---------------------------------------------------------------- gaze

    public static func aimDegrees(targetX: Double, targetY: Double,
                                  anchorX: Double, anchorY: Double,
                                  width: Double, height: Double) -> Aim {
        guard width > 1, height > 1 else { return Aim(yaw: 0, pitch: 0) }
        let dx = (targetX - anchorX) / width
        let dy = (targetY - anchorY) / height
        let deadX = max(0, abs(dx) - 0.03) * (dx < 0 ? -1 : 1)
        let deadY = max(0, abs(dy) - 0.03) * (dy < 0 ? -1 : 1)
        return Aim(
            yaw: min(maxHeadYaw, max(-maxHeadYaw, deadX / 0.20 * maxHeadYaw)),
            pitch: min(maxHeadPitch, max(-maxHeadPitch, deadY / 0.26 * maxHeadPitch))
        )
    }

    // ---------------------------------------------------------------- blinking

    public static func blink(seconds: Double, breathPower: Double) -> Blink {
        if breathPower > 0.55 { return Blink(amount: 0) }
        let period = blinkPeriodSeconds
        let cycles = floor(seconds / period)
        let phase = seconds - cycles * period
        var amount = pulse(phase, start: 0, duration: blinkOpenSeconds)
        if Int(cycles) & 1 == 0 {
            amount = max(amount, 0.72 * pulse(phase, start: 0.30, duration: blinkOpenSeconds * 0.85))
        }
        return Blink(amount: min(1, max(0, amount)))
    }

    private static func pulse(_ x: Double, start: Double, duration: Double) -> Double {
        if duration <= 0 { return 0 }
        let u = (x - start) / duration
        if u <= 0 || u >= 1 { return 0 }
        return pow(sin(Double.pi * u), 1.15)
    }

    // ---------------------------------------------------------------- mouth socket

    /// World-space mouth point: halfway between the upper lip (head bone) and the moving lower
    /// lip (jaw bone). Same formula as `CreatureLabRig.mouthWorld` on Android.
    public static func mouthWorld(spec: CreatureLabSpec, headWorld: Mat4, jawWorld: Mat4) -> Vec3 {
        let upper = headWorld.transform(spec.upperLipLocalInHead)
        let lower = jawWorld.transform(spec.lowerLipLocalInJaw)
        return (upper + lower) * 0.5
    }

    /// World-space unit direction the magic leaves the mouth.
    public static func aimWorld(spec: CreatureLabSpec, headWorld: Mat4) -> Vec3 {
        headWorld.transformDirection(spec.forwardLocalInHead).normalized
    }

    // ---------------------------------------------------------------- matrices

    public static func rootMatrix(_ frame: Frame = CreatureStageCore.frame) -> Mat4 {
        let yaw = Mat4.rotation(axis: Vec3(0, 1, 0), degrees: frame.facingYawDegrees)
        var place = Mat4()
        place.m[0] = frame.sizeScale
        place.m[5] = frame.sizeScale
        place.m[10] = frame.sizeScale
        place.m[12] = frame.offsetX
        place.m[13] = frame.offsetY
        place.m[14] = frame.offsetZ
        return place * yaw
    }

    public static func viewMatrix(_ camera: Camera = CreatureStageCore.camera) -> Mat4 {
        let yr = camera.yawDegrees * Double.pi / 180
        let pr = camera.pitchDegrees * Double.pi / 180
        let ex = camera.distance * cos(pr) * sin(yr)
        let ey = camera.targetY + camera.distance * sin(pr)
        let ez = camera.distance * cos(pr) * cos(yr)
        return lookAt(eye: Vec3(ex, ey, ez), center: Vec3(0, camera.targetY, 0))
    }

    public static func projectionMatrix(_ camera: Camera = CreatureStageCore.camera, aspect: Double) -> Mat4 {
        let f = 1 / tan(camera.fovDegrees * Double.pi / 180 / 2)
        let a = aspect > 0 ? aspect : 1
        let near = camera.near
        let far = camera.far
        var m = Mat4()
        m.m[0] = f / a
        m.m[5] = f
        m.m[10] = (far + near) / (near - far)
        m.m[11] = -1
        m.m[14] = (2 * far * near) / (near - far)
        return m
    }

    public static func viewProjection(_ camera: Camera = CreatureStageCore.camera, width: Double, height: Double) -> Mat4 {
        projectionMatrix(camera, aspect: width / max(1, height)) * viewMatrix(camera)
    }

    public static func project(_ world: Vec3, _ viewProjection: Mat4, width: Double, height: Double) -> Projected {
        let m = viewProjection.m
        let x = m[0] * world.x + m[4] * world.y + m[8] * world.z + m[12]
        let y = m[1] * world.x + m[5] * world.y + m[9] * world.z + m[13]
        let z = m[2] * world.x + m[6] * world.y + m[10] * world.z + m[14]
        let w = m[3] * world.x + m[7] * world.y + m[11] * world.z + m[15]
        if w <= 1e-5 { return Projected(x: 0, y: 0, depth: 1, visible: false) }
        let ndcX = x / w
        let ndcY = y / w
        let ndcZ = z / w
        let visible = abs(ndcX) <= 1.15 && abs(ndcY) <= 1.15 && ndcZ >= -1.2 && ndcZ <= 1.2
        return Projected(
            x: (ndcX * 0.5 + 0.5) * width,
            y: (0.5 - ndcY * 0.5) * height,
            depth: ndcZ,
            visible: visible
        )
    }

    public static func lookAt(eye: Vec3, center: Vec3) -> Mat4 {
        var f = center - eye
        let fl = max(1e-9, f.length)
        f = Vec3(f.x / fl, f.y / fl, f.z / fl)
        // up = +Y, so s = normalize(cross(f, up)) = normalize((-fz, 0, fx))
        var s = Vec3(-f.z, 0, f.x)
        let sl = max(1e-9, s.length)
        s = Vec3(s.x / sl, s.y / sl, s.z / sl)
        let u = Vec3.cross(s, f)
        var m = Mat4()
        m.m[0] = s.x; m.m[4] = s.y; m.m[8] = s.z; m.m[12] = -(s.x * eye.x + s.y * eye.y + s.z * eye.z)
        m.m[1] = u.x; m.m[5] = u.y; m.m[9] = u.z; m.m[13] = -(u.x * eye.x + u.y * eye.y + u.z * eye.z)
        m.m[2] = -f.x; m.m[6] = -f.y; m.m[10] = -f.z; m.m[14] = (f.x * eye.x + f.y * eye.y + f.z * eye.z)
        m.m[15] = 1
        return m
    }
}
