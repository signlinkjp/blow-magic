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
        public var offsetX: Double = 0
        public var offsetY: Double = 0
        public var offsetZ: Double = 0
        public var facingYawDegrees: Double = 22
        public init() {}
    }

    public static let camera = Camera()
    public static let frame = Frame()

    /// Model-space bounds before normalisation (min/max on every axis).
    public struct Bounds {
        public var minX: Double
        public var minY: Double
        public var minZ: Double
        public var maxX: Double
        public var maxY: Double
        public var maxZ: Double
        public init(minX: Double, minY: Double, minZ: Double, maxX: Double, maxY: Double, maxZ: Double) {
            self.minX = minX; self.minY = minY; self.minZ = minZ
            self.maxX = maxX; self.maxY = maxY; self.maxZ = maxZ
        }
        /// Builds bounds from a centre and half extents, the shape Filament reports.
        public static func centred(centerX: Double, centerY: Double, centerZ: Double,
                                   halfX: Double, halfY: Double, halfZ: Double) -> Bounds {
            Bounds(minX: centerX - abs(halfX), minY: centerY - abs(halfY), minZ: centerZ - abs(halfZ),
                   maxX: centerX + abs(halfX), maxY: centerY + abs(halfY), maxZ: centerZ + abs(halfZ))
        }
        public static func of(_ minV: Vec3, _ maxV: Vec3) -> Bounds {
            Bounds(minX: minV.x, minY: minV.y, minZ: minV.z, maxX: maxV.x, maxY: maxV.y, maxZ: maxV.z)
        }
    }

    /// The camera and placement resolved for one viewport (same numbers as the Kotlin `Framing`).
    /// `left…heightFraction` describe the box the fit was measured on; `full…` describe the whole
    /// silhouette, which No.028-B lets run past the sides for the dragon.
    public struct Framing {
        public var camera: Camera
        public var frame: Frame
        public var left: Double
        public var right: Double
        public var top: Double
        public var bottom: Double
        public var widthFraction: Double
        public var heightFraction: Double
        public var fullLeft: Double
        public var fullTop: Double
        public var fullWidthFraction: Double
        public var fullHeightFraction: Double
        public var fits: Bool
    }

    /// No.028-B: which box a creature is framed on and how much of the screen it may take.
    ///
    /// `focus` is in the same model units as `Bounds`. With it nil the whole silhouette is
    /// framed, which is the T. rex behaviour and the numbers every build up to No.028 shipped.
    /// The dragon is framed on its body and head instead: the spread wings are more than twice
    /// the height of the animal, so measuring them left the body at about a fifth of the screen
    /// and the dragon without presence next to the T. rex. Wing tips leaving the sides is the
    /// intended look; the head, chest and the mouth the flame leaves from stay in frame.
    public struct FramingGuide {
        public var focus: Bounds?
        public var maxWidthFraction: Double
        public var maxHeightFraction: Double
        public var centerYFraction: Double
        public var bottomMaxFraction: Double
        public init(focus: Bounds? = nil,
                    maxWidthFraction: Double = CreatureStageCore.maxWidthFraction,
                    maxHeightFraction: Double = CreatureStageCore.maxHeightFraction,
                    centerYFraction: Double = CreatureStageCore.centerYFraction,
                    bottomMaxFraction: Double = CreatureStageCore.bottomMaxFraction) {
            self.focus = focus
            self.maxWidthFraction = maxWidthFraction
            self.maxHeightFraction = maxHeightFraction
            self.centerYFraction = centerYFraction
            self.bottomMaxFraction = bottomMaxFraction
        }
        /// The whole silhouette inside the frame (T. rex, imported characters, every older build).
        public static let whole = FramingGuide()
        /// The dragon: body, neck and head, wings allowed past the sides.
        public static let dragon = FramingGuide(
            focus: Bounds(minX: dragonFocusMinX, minY: dragonFocusMinY, minZ: dragonFocusMinZ,
                          maxX: dragonFocusMaxX, maxY: dragonFocusMaxY, maxZ: dragonFocusMaxZ),
            maxWidthFraction: dragonMaxWidthFraction,
            maxHeightFraction: dragonMaxHeightFraction,
            centerYFraction: dragonCenterYFraction)
        public static func forCreature(_ key: String) -> FramingGuide {
            key == "fire-dragon" ? .dragon : .whole
        }
    }

    /// Widest the creature may appear: 15% of the width stays free on both sides together.
    public static let maxWidthFraction = 0.85
    /// Tallest the creature may appear, leaving room for the top and bottom panels.
    public static let maxHeightFraction = 0.72
    /// Screen fraction of the creature box centre (0 = top, 1 = bottom).
    public static let centerYFraction = 0.55
    public static let topMinFraction = 0.06
    public static let bottomMaxFraction = 0.88
    public static let minCameraDistance = 1.6
    public static let maxCameraDistance = 20.0
    private static let fitTolerance = 1e-4

    // No.028-B: the dragon's body-and-head box, measured from `fire-dragon.glb` (the scales, the
    // belly plates and the head parts; wings beyond |x| = 1 and the tail behind z = -2 are left
    // out). It is 3.49 units tall against the whole silhouette's 3.7975, so framing it is what
    // lets the animal fill the screen while the wings run off the sides.
    public static let dragonFocusMinX = -1.0
    public static let dragonFocusMinY = 0.0
    public static let dragonFocusMinZ = -2.0
    public static let dragonFocusMaxX = 1.0
    public static let dragonFocusMaxY = 3.49
    public static let dragonFocusMaxZ = 2.5628
    /// Wider than the screen on purpose: only the wing tips are allowed out.
    public static let dragonMaxWidthFraction = 0.92
    /// The body-and-head box takes this much of the height: 33.5% (No.028-D, pulled back from
    /// the 40% of No.028-B so the wing roots and mid-wing stay in; about 1.8x the No.028 body).
    public static let dragonMaxHeightFraction = 0.335
    public static let dragonCenterYFraction = 0.52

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
        // No.026-C: protect the bone solver from invalid sensor or frame timing values.
        let dt = input.dt.isFinite ? min(0.1, max(0, input.dt)) : 0
        let raw = input.rawPower.isFinite ? min(1, max(0, input.rawPower)) : 0
        let seconds = input.seconds.isFinite ? input.seconds : 0
        let power = smoothPower(previous: previous.power, raw: raw, dt: dt)

        var settle = previous.settle
        if raw > 0.08 { settle = 1 }
        else if settle > 0 { settle = min(1, max(0, settle - dt / settleSeconds)) }

        let jaw = CreatureLabPose.jawDegrees(spec: spec, breathPower: power, seconds: seconds)

        let aim: Aim
        if input.targeting && [input.targetX,input.targetY,input.anchorX,input.anchorY,input.width,input.height].allSatisfy({$0.isFinite}) {
            aim = aimDegrees(targetX: input.targetX, targetY: input.targetY,
                             anchorX: input.anchorX, anchorY: input.anchorY,
                             width: input.width, height: input.height)
        } else {
            aim = Aim(
                yaw: sin(2 * Double.pi * seconds / 7.3) * idleGazeYaw,
                pitch: sin(2 * Double.pi * seconds / 9.1 + 0.8) * idleGazePitch
            )
        }
        let follow = 1 - exp(-dt * 7.5)
        let headYaw = previous.headYaw + (aim.yaw - previous.headYaw) * follow
        let headPitch = previous.headPitch + (aim.pitch - previous.headPitch) * follow

        let blinkCue = blink(seconds: seconds, breathPower: power)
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
        next.tailKick = blinkCue.amount * 1.1 + sin(2 * Double.pi * seconds / 6.8) * 1.6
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

    /// World-space mouth point: the mouth tip (口先) at the front lip edge — the upper lip's
    /// front tip leads (0.75) and the moving lower lip adds 0.25, so the magic starts at the
    /// front of the mouth and still follows the jaw opening (No.043). Same formula as
    /// `CreatureLabPose.mouthWorld` and Android's `CreatureLabRig.mouthWorld`.
    public static func mouthWorld(spec: CreatureLabSpec, headWorld: Mat4, jawWorld: Mat4) -> Vec3 {
        let upper = headWorld.transform(spec.upperLipLocalInHead)
        let lower = jawWorld.transform(spec.lowerLipLocalInJaw)
        return CreatureLabPose.mouthTip(upper: upper, lower: lower)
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

    // ---------------------------------------------------------------- framing

    /// The projected box of the creature, in view fractions (0..1, y down).
    public struct Silhouette {
        public var x: Double
        public var y: Double
        public var width: Double
        public var height: Double
        public init(x: Double, y: Double, width: Double, height: Double) {
            self.x = x; self.y = y; self.width = width; self.height = height
        }
    }

    ///
    /// Resolves the camera distance and the creature's placement for a viewport so the box the
    /// guide frames fits with margin: at most its width fraction and height fraction, centred
    /// horizontally and about its centre-y down the screen. A tall phone is width-limited and a
    /// wide screen is height-limited, so one set of numbers fits every screen without a
    /// per-device table. Pure arithmetic: the renderer only applies the result and the desktop
    /// test checks it.
    ///
    /// No.028-B: with a guide that names a focus box (the dragon's body and head) the creature is
    /// never made smaller than the plain whole-silhouette fit would have made it, so an iPad or a
    /// landscape window that already filled the frame keeps its old framing.
    public static func framing(bounds: Bounds, camera: Camera = CreatureStageCore.camera,
                               frame: Frame = CreatureStageCore.frame,
                               width: Double, height: Double,
                               guide: FramingGuide = FramingGuide.whole) -> Framing {
        let focused = solve(bounds: bounds, camera: camera, frame: frame,
                            width: width, height: height, guide: guide)
        guard let body = guide.focus else { return focused }
        // The same body box measured through both answers: the focused fit must actually make it
        // bigger, otherwise the shipped whole-silhouette framing is kept (iPad, landscape).
        let whole = solve(bounds: bounds, camera: camera, frame: frame,
                          width: width, height: height, guide: FramingGuide.whole)
        let focusedBody = silhouette(bounds: bounds, focus: body, camera: focused.camera,
                                     frame: focused.frame, width: width, height: height).height
        let wholeBody = silhouette(bounds: bounds, focus: body, camera: whole.camera,
                                   frame: whole.frame, width: width, height: height).height
        return focusedBody > wholeBody ? focused : whole
    }

    /// Projected box of `focus` (model units) for a resolved camera and placement.
    private static func silhouette(bounds: Bounds, focus: Bounds, camera: Camera, frame: Frame,
                                   width: Double, height: Double) -> Silhouette {
        let scale = 1 / max(1e-4, bounds.maxY - bounds.minY)
        let centreX = (bounds.minX + bounds.maxX) * 0.5
        let centreZ = (bounds.minZ + bounds.maxZ) * 0.5
        let yaw = frame.facingYawDegrees * Double.pi / 180
        let cosYaw = cos(yaw)
        let sinYaw = sin(yaw)
        let vp = viewProjection(camera, width: max(1, width), height: max(1, height))
        let root = rootMatrix(frame)
        var left = Double.greatestFiniteMagnitude
        var right = -Double.greatestFiniteMagnitude
        var top = Double.greatestFiniteMagnitude
        var bottom = -Double.greatestFiniteMagnitude
        for x in [focus.minX, focus.maxX] {
            for y in [focus.minY, focus.maxY] {
                for z in [focus.minZ, focus.maxZ] {
                    let local = Vec3((x - centreX) * scale, (y - bounds.minY) * scale, (z - centreZ) * scale)
                    let p = project(root.transform(local), vp, width: max(1, width), height: max(1, height))
                    left = min(left, p.x / max(1, width))
                    right = max(right, p.x / max(1, width))
                    top = min(top, p.y / max(1, height))
                    bottom = max(bottom, p.y / max(1, height))
                }
            }
        }
        return Silhouette(x: left, y: top, width: right - left, height: bottom - top)
    }

    private static func solve(bounds: Bounds, camera: Camera, frame: Frame,
                              width: Double, height: Double,
                              guide: FramingGuide) -> Framing {
        let viewWidth = max(1, width)
        let viewHeight = max(1, height)
        let aspect = viewWidth / viewHeight
        let modelHeight = max(1e-4, bounds.maxY - bounds.minY)
        let scale = 1 / modelHeight
        let centreX = (bounds.minX + bounds.maxX) * 0.5
        let centreZ = (bounds.minZ + bounds.maxZ) * 0.5
        let focus = guide.focus ?? bounds
        let halfW = (bounds.maxX - bounds.minX) * 0.5 * scale
        let halfD = (bounds.maxZ - bounds.minZ) * 0.5 * scale
        let focusMinX = (focus.minX - centreX) * scale
        let focusMaxX = (focus.maxX - centreX) * scale
        let focusMinY = (focus.minY - bounds.minY) * scale
        let focusMaxY = (focus.maxY - bounds.minY) * scale
        let focusMinZ = (focus.minZ - centreZ) * scale
        let focusMaxZ = (focus.maxZ - centreZ) * scale
        let yaw = frame.facingYawDegrees * Double.pi / 180
        let cosYaw = cos(yaw)
        let sinYaw = sin(yaw)
        let tanHalfFov = tan(camera.fovDegrees * Double.pi / 180 / 2)

        var distance = min(maxCameraDistance, max(minCameraDistance, camera.distance))
        var offsetX = frame.offsetX
        var offsetY = frame.offsetY

        func corners(minX: Double, maxX: Double, minY: Double, maxY: Double,
                     minZ: Double, maxZ: Double) -> [Vec3] {
            var out: [Vec3] = []
            out.reserveCapacity(8)
            for x in [minX, maxX] {
                for y in [minY, maxY] {
                    for z in [minZ, maxZ] {
                        out.append(Vec3(x * cosYaw + z * sinYaw, y, -x * sinYaw + z * cosYaw))
                    }
                }
            }
            return out
        }

        // The box the fit is measured on, and the whole silhouette for the report.
        let fitCorners = corners(minX: focusMinX, maxX: focusMaxX, minY: focusMinY, maxY: focusMaxY,
                                 minZ: focusMinZ, maxZ: focusMaxZ)
        let fullCorners = corners(minX: -halfW, maxX: halfW, minY: 0, maxY: 1,
                                  minZ: -halfD, maxZ: halfD)

        func box(_ points: [Vec3], atDistance d: Double) -> Silhouette {
            var cam = camera
            cam.distance = d
            let vp = viewProjection(cam, width: viewWidth, height: viewHeight)
            var left = Double.greatestFiniteMagnitude
            var right = -Double.greatestFiniteMagnitude
            var top = Double.greatestFiniteMagnitude
            var bottom = -Double.greatestFiniteMagnitude
            for corner in points {
                let world = Vec3(corner.x * frame.sizeScale + offsetX,
                                 corner.y * frame.sizeScale + offsetY,
                                 corner.z * frame.sizeScale + frame.offsetZ)
                let p = project(world, vp, width: viewWidth, height: viewHeight)
                left = min(left, p.x / viewWidth)
                right = max(right, p.x / viewWidth)
                top = min(top, p.y / viewHeight)
                bottom = max(bottom, p.y / viewHeight)
            }
            return Silhouette(x: left, y: top, width: right - left, height: bottom - top)
        }

        func rect(atDistance d: Double) -> Silhouette {
            box(fitCorners, atDistance: d)
        }

        func visibleWidth(_ d: Double) -> Double { 2 * d * tanHalfFov * aspect }
        func visibleHeight(_ d: Double) -> Double { 2 * d * tanHalfFov }

        let maxWidth = guide.maxWidthFraction
        let maxHeight = guide.maxHeightFraction
        let centerY = guide.centerYFraction
        let bottomMax = guide.bottomMaxFraction

        // Two rounds: fit, then recentre and re-anchor, then confirm the fit still holds after
        // the placement moved the box slightly nearer or further from the camera.
        for _ in 0..<2 {
            var i = 0
            while i < 10 {
                let r = rect(atDistance: distance)
                let need = max(r.width / maxWidth, r.height / maxHeight)
                if abs(need - 1) <= fitTolerance { break }
                distance = min(maxCameraDistance, max(minCameraDistance, distance * need))
                i += 1
            }
            i = 0
            while i < 4 {
                let r = rect(atDistance: distance)
                let delta = (0.5 - (r.x + r.width * 0.5)) * visibleWidth(distance)
                if abs(delta) <= 1e-4 { break }
                offsetX += delta
                i += 1
            }
            i = 0
            while i < 4 {
                let r = rect(atDistance: distance)
                let desired = min(max(centerY, topMinFraction + r.height * 0.5),
                                  bottomMax - r.height * 0.5)
                let delta = (r.y + r.height * 0.5 - desired) * visibleHeight(distance)
                if abs(delta) <= 1e-4 { break }
                offsetY += delta
                i += 1
            }
        }

        let r = rect(atDistance: distance)
        let full = box(fullCorners, atDistance: distance)
        let fits = r.width <= maxWidth + 1e-3 && r.height <= maxHeight + 1e-3 &&
            r.x >= -1e-3 && r.y >= -1e-3 && r.x + r.width <= 1 + 1e-3 && r.y + r.height <= 1 + 1e-3
        var resolvedCamera = camera
        resolvedCamera.distance = distance
        var resolvedFrame = frame
        resolvedFrame.offsetX = offsetX
        resolvedFrame.offsetY = offsetY
        return Framing(camera: resolvedCamera, frame: resolvedFrame,
                       left: r.x, right: r.x + r.width, top: r.y, bottom: r.y + r.height,
                       widthFraction: r.width, heightFraction: r.height,
                       fullLeft: full.x, fullTop: full.y,
                       fullWidthFraction: full.width, fullHeightFraction: full.height,
                       fits: fits)
    }

    public static func lookAt(eye: Vec3, center: Vec3) -> Mat4 {        var f = center - eye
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
