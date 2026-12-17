package jp.signlink.blowmagic

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.sin
import kotlin.math.sqrt
import kotlin.math.tan

/**
 * No.022-B: the performance layer that puts the real creature in the shipping AR screen.
 *
 * The renderers (Filament on Android, SceneKit on iOS) only draw; every decision that makes the
 * creature *act* lives here so both platforms run identical numbers and the desktop unit tests
 * can check them without a GPU:
 *
 *  - real microphone breath -> smoothed power -> jaw opening (independent of the authored clip)
 *  - a mouth socket computed from the upper and lower lip bones -> 2D magic origin
 *  - head/neck turning toward the detected face, eyes and a natural blink with head/wing/tail
 *    follow-through
 *  - the settle back into breathing after a cast
 *
 * Matrices are 4x4 column-major (m[12..14] = translation), the layout Filament uses.
 */
object CreatureStageCore {

    // ---------------------------------------------------------------- framing

    /**
     * Fixed camera used by both renderers. The creature stands at the origin facing the viewer;
     * the small yaw keeps the head readable from a three-quarter angle.
     */
    data class Camera(
        val yawDegrees: Float = 22f,
        val pitchDegrees: Float = 8f,
        val distance: Float = 4.2f,
        val targetY: Float = 0.54f,
        val fovDegrees: Float = 42f,
        val near: Float = 0.05f,
        val far: Float = 40f
    )

    /**
     * Placement of the creature in world units: scale, translation and the model yaw that turns
     * its own forward (+Z) toward the camera. The defaults are what a viewport that has not been
     * measured yet uses; [framing] resolves the real offset and distance for the screen it is on.
     */
    data class Frame(
        val sizeScale: Float = 1f,
        val offsetX: Float = 0f,
        val offsetY: Float = 0f,
        val offsetZ: Float = 0f,
        /** Model yaw so the creature faces the camera (its own forward is +Z). */
        val facingYawDegrees: Float = 22f
    )

    val CAMERA = Camera()
    val FRAME = Frame()

    /** Model-space bounds before normalisation (min/max on every axis). */
    data class Bounds(
        val minX: Float,
        val minY: Float,
        val minZ: Float,
        val maxX: Float,
        val maxY: Float,
        val maxZ: Float
    ) {
        companion object {
            /** Builds bounds from a centre and half extents, the shape Filament reports. */
            fun centred(
                centerX: Float, centerY: Float, centerZ: Float,
                halfX: Float, halfY: Float, halfZ: Float
            ) = Bounds(
                centerX - abs(halfX), centerY - abs(halfY), centerZ - abs(halfZ),
                centerX + abs(halfX), centerY + abs(halfY), centerZ + abs(halfZ)
            )
        }
    }

    /**
     * The camera and placement resolved for one viewport. [left]…[heightFraction] describe the
     * box the fit was measured on; [fullLeft]…[fullHeightFraction] describe the whole silhouette,
     * which No.028-B lets run past the sides for the dragon.
     */
    data class Framing(
        val camera: Camera,
        val frame: Frame,
        val left: Float,
        val right: Float,
        val top: Float,
        val bottom: Float,
        val widthFraction: Float,
        val heightFraction: Float,
        val fullLeft: Float,
        val fullTop: Float,
        val fullWidthFraction: Float,
        val fullHeightFraction: Float,
        val fits: Boolean
    )

    /**
     * No.028-B: which box a creature is framed on and how much of the screen it may take.
     *
     * [focus] is in the same model units as [Bounds]. With it null the whole silhouette is
     * framed, which is the T. rex behaviour and the numbers every build up to No.028 shipped.
     * The dragon is framed on its body and head instead: the spread wings are more than twice
     * the height of the animal, so measuring them left the body at about a fifth of the screen
     * and the dragon without presence next to the T. rex. Wing tips leaving the sides is the
     * intended look; the head, chest and the mouth the flame leaves from stay in frame.
     */
    data class FramingGuide(
        val focus: Bounds? = null,
        val maxWidthFraction: Float = MAX_WIDTH_FRACTION,
        val maxHeightFraction: Float = MAX_HEIGHT_FRACTION,
        val centerYFraction: Float = CENTER_Y_FRACTION,
        val bottomMaxFraction: Float = BOTTOM_MAX_FRACTION
    ) {
        companion object {
            /** The whole silhouette inside the frame (T. rex, imported characters, older builds). */
            val WHOLE = FramingGuide()
            /** The dragon: body, neck and head, wings allowed past the sides. */
            val DRAGON = FramingGuide(
                focus = Bounds(
                    DRAGON_FOCUS_MIN_X, DRAGON_FOCUS_MIN_Y, DRAGON_FOCUS_MIN_Z,
                    DRAGON_FOCUS_MAX_X, DRAGON_FOCUS_MAX_Y, DRAGON_FOCUS_MAX_Z
                ),
                maxWidthFraction = DRAGON_MAX_WIDTH_FRACTION,
                maxHeightFraction = DRAGON_MAX_HEIGHT_FRACTION,
                centerYFraction = DRAGON_CENTER_Y_FRACTION
            )
            fun forCreature(key: String) = if (key == "fire-dragon" || key == "dragon") DRAGON else WHOLE
        }
    }

    /** Widest the creature may appear: 15% of the width stays free on both sides together. */
    const val MAX_WIDTH_FRACTION = 0.85f
    /** Tallest the creature may appear, leaving room for the top and bottom panels. */
    const val MAX_HEIGHT_FRACTION = 0.72f
    /** Screen fraction of the creature box centre (0 = top, 1 = bottom). */
    const val CENTER_Y_FRACTION = 0.55f
    const val TOP_MIN_FRACTION = 0.06f
    const val BOTTOM_MAX_FRACTION = 0.88f
    const val MIN_CAMERA_DISTANCE = 1.6f
    const val MAX_CAMERA_DISTANCE = 20f
    private const val FIT_TOLERANCE = 1e-4f

    // No.028-B: the dragon's body-and-head box, measured from `fire-dragon.glb` (the scales, the
    // belly plates and the head parts; wings beyond |x| = 1 and the tail behind z = -2 are left
    // out). It is 3.49 units tall against the whole silhouette's 3.7975, so framing it is what
    // lets the animal fill the screen while the wings run off the sides.
    const val DRAGON_FOCUS_MIN_X = -1.0f
    const val DRAGON_FOCUS_MIN_Y = 0.0f
    const val DRAGON_FOCUS_MIN_Z = -2.0f
    const val DRAGON_FOCUS_MAX_X = 1.0f
    const val DRAGON_FOCUS_MAX_Y = 3.49f
    const val DRAGON_FOCUS_MAX_Z = 2.5628f
    /** Wider than the screen on purpose: only the wing tips are allowed out. */
    const val DRAGON_MAX_WIDTH_FRACTION = 0.92f
    /**
     * The body-and-head box takes this much of the height: 33.5% (No.028-D, pulled back from the
     * 40% of No.028-B so the wing roots and mid-wing stay in; about 1.8x the No.028 body).
     */
    const val DRAGON_MAX_HEIGHT_FRACTION = 0.335f
    const val DRAGON_CENTER_Y_FRACTION = 0.52f

    /**
     * Resolves the camera distance and the creature's placement for a viewport so the whole
     * silhouette fits with margin. Pure arithmetic: the renderers only apply the result, and the
     * desktop tests check it without a GPU.
     */
    fun framing(
        bounds: Bounds,
        camera: Camera = CAMERA,
        frame: Frame = FRAME,
        width: Float,
        height: Float,
        guide: FramingGuide = FramingGuide.WHOLE
    ): Framing {
        val focused = solve(bounds, camera, frame, width, height, guide)
        val body = guide.focus ?: return focused
        // The same body box measured through both answers: the focused fit must actually make it
        // bigger, otherwise the shipped whole-silhouette framing is kept (iPad, landscape).
        val whole = solve(bounds, camera, frame, width, height, FramingGuide.WHOLE)
        val focusedBody = silhouette(bounds, body, focused.camera, focused.frame, width, height).height
        val wholeBody = silhouette(bounds, body, whole.camera, whole.frame, width, height).height
        return if (focusedBody > wholeBody) focused else whole
    }

    /** Projected box of [focus] (model units) for a resolved camera and placement. */
    private fun silhouette(
        bounds: Bounds, focus: Bounds, camera: Camera, frame: Frame, width: Float, height: Float
    ): Rect {
        val w = width.coerceAtLeast(1f)
        val h = height.coerceAtLeast(1f)
        val scale = 1f / (bounds.maxY - bounds.minY).coerceAtLeast(1e-4f)
        val centreX = (bounds.minX + bounds.maxX) * 0.5f
        val centreZ = (bounds.minZ + bounds.maxZ) * 0.5f
        val vp = viewProjection(camera, w, h)
        val root = rootMatrix(frame)
        var left = Float.MAX_VALUE
        var right = -Float.MAX_VALUE
        var top = Float.MAX_VALUE
        var bottom = -Float.MAX_VALUE
        for (x in floatArrayOf(focus.minX, focus.maxX)) {
            for (y in floatArrayOf(focus.minY, focus.maxY)) {
                for (z in floatArrayOf(focus.minZ, focus.maxZ)) {
                    val local = floatArrayOf((x - centreX) * scale, (y - bounds.minY) * scale, (z - centreZ) * scale)
                    val p = project(CreatureLabRig.transformPoint(root, local), vp, w, h)
                    left = minOf(left, p.x / w)
                    right = maxOf(right, p.x / w)
                    top = minOf(top, p.y / h)
                    bottom = maxOf(bottom, p.y / h)
                }
            }
        }
        return Rect(left, top, right - left, bottom - top)
    }

    private fun solve(
        bounds: Bounds,
        camera: Camera,
        frame: Frame,
        width: Float,
        height: Float,
        guide: FramingGuide
    ): Framing {
        val viewWidth = width.coerceAtLeast(1f)
        val viewHeight = height.coerceAtLeast(1f)
        val aspect = viewWidth / viewHeight
        val modelHeight = (bounds.maxY - bounds.minY).coerceAtLeast(1e-4f)
        val scale = 1f / modelHeight
        val centreX = (bounds.minX + bounds.maxX) * 0.5f
        val centreZ = (bounds.minZ + bounds.maxZ) * 0.5f
        val focus = guide.focus ?: bounds
        val halfW = (bounds.maxX - bounds.minX) * 0.5f * scale
        val halfD = (bounds.maxZ - bounds.minZ) * 0.5f * scale
        val focusMinX = (focus.minX - centreX) * scale
        val focusMaxX = (focus.maxX - centreX) * scale
        val focusMinY = (focus.minY - bounds.minY) * scale
        val focusMaxY = (focus.maxY - bounds.minY) * scale
        val focusMinZ = (focus.minZ - centreZ) * scale
        val focusMaxZ = (focus.maxZ - centreZ) * scale
        val yaw = Math.toRadians(frame.facingYawDegrees.toDouble())
        val cosYaw = kotlin.math.cos(yaw).toFloat()
        val sinYaw = kotlin.math.sin(yaw).toFloat()
        val tanHalfFov = kotlin.math.tan(Math.toRadians(camera.fovDegrees.toDouble()) / 2.0).toFloat()

        var distance = camera.distance.coerceIn(MIN_CAMERA_DISTANCE, MAX_CAMERA_DISTANCE)
        var offsetX = frame.offsetX
        var offsetY = frame.offsetY

        fun corners(
            minX: Float, maxX: Float, minY: Float, maxY: Float, minZ: Float, maxZ: Float
        ): Array<FloatArray> {
            val out = ArrayList<FloatArray>(8)
            for (x in floatArrayOf(minX, maxX)) {
                for (y in floatArrayOf(minY, maxY)) {
                    for (z in floatArrayOf(minZ, maxZ)) {
                        out.add(floatArrayOf(
                            x * cosYaw + z * sinYaw,
                            y,
                            -x * sinYaw + z * cosYaw
                        ))
                    }
                }
            }
            return out.toTypedArray()
        }

        // The box the fit is measured on, and the whole silhouette for the report.
        val fitCorners = corners(focusMinX, focusMaxX, focusMinY, focusMaxY, focusMinZ, focusMaxZ)
        val fullCorners = corners(-halfW, halfW, 0f, 1f, -halfD, halfD)

        fun box(points: Array<FloatArray>, atDistance: Float): Rect {
            val cam = camera.copy(distance = atDistance)
            val vp = viewProjection(cam, viewWidth, viewHeight)
            var left = Float.MAX_VALUE
            var right = -Float.MAX_VALUE
            var top = Float.MAX_VALUE
            var bottom = -Float.MAX_VALUE
            for (corner in points) {
                val world = floatArrayOf(
                    corner[0] * frame.sizeScale + offsetX,
                    corner[1] * frame.sizeScale + offsetY,
                    corner[2] * frame.sizeScale + frame.offsetZ
                )
                val p = project(world, vp, viewWidth, viewHeight)
                left = minOf(left, p.x / viewWidth)
                right = maxOf(right, p.x / viewWidth)
                top = minOf(top, p.y / viewHeight)
                bottom = maxOf(bottom, p.y / viewHeight)
            }
            return Rect(left, top, right - left, bottom - top)
        }

        fun rect(atDistance: Float) = box(fitCorners, atDistance)

        val visibleWidth = { d: Float -> 2f * d * tanHalfFov * aspect }
        val visibleHeight = { d: Float -> 2f * d * tanHalfFov }
        val maxWidth = guide.maxWidthFraction
        val maxHeight = guide.maxHeightFraction
        val centerY = guide.centerYFraction
        val bottomMax = guide.bottomMaxFraction

        // Two rounds: fit, then recentre and re-anchor, then confirm the fit still holds after
        // the placement moved the box slightly nearer or further from the camera.
        repeat(2) {
            var i = 0
            while (i < 10) {
                val r = rect(distance)
                val need = maxOf(r.width / maxWidth, r.height / maxHeight)
                if (abs(need - 1f) <= FIT_TOLERANCE) break
                distance = (distance * need).coerceIn(MIN_CAMERA_DISTANCE, MAX_CAMERA_DISTANCE)
                i++
            }
            i = 0
            while (i < 4) {
                val r = rect(distance)
                val delta = (0.5f - (r.x + r.width * 0.5f)) * visibleWidth(distance)
                if (abs(delta) <= 1e-4f) break
                offsetX += delta
                i++
            }
            i = 0
            while (i < 4) {
                val r = rect(distance)
                val desired = minOf(
                    maxOf(centerY, TOP_MIN_FRACTION + r.height * 0.5f),
                    bottomMax - r.height * 0.5f
                )
                val delta = (r.y + r.height * 0.5f - desired) * visibleHeight(distance)
                if (abs(delta) <= 1e-4f) break
                offsetY += delta
                i++
            }
        }

        val r = rect(distance)
        val full = box(fullCorners, distance)
        val fits = r.width <= maxWidth + 1e-3f && r.height <= maxHeight + 1e-3f &&
            r.x >= -1e-3f && r.y >= -1e-3f && r.x + r.width <= 1f + 1e-3f && r.y + r.height <= 1f + 1e-3f
        return Framing(
            camera = camera.copy(distance = distance),
            frame = frame.copy(offsetX = offsetX, offsetY = offsetY),
            left = r.x,
            right = r.x + r.width,
            top = r.y,
            bottom = r.y + r.height,
            widthFraction = r.width,
            heightFraction = r.height,
            fullLeft = full.x,
            fullTop = full.y,
            fullWidthFraction = full.width,
            fullHeightFraction = full.height,
            fits = fits
        )
    }

    /** Screen-space result of projecting a world point. */
    data class Projected(val x: Float, val y: Float, val depth: Float, val visible: Boolean)

    // ---------------------------------------------------------------- state

    /**
     * Everything the renderer needs for one frame. Pure data: `step` produces the next one from
     * the previous one, the raw microphone power and the detected target.
     */
    data class State(
        val power: Float = 0f,
        val settle: Float = 0f,
        val jawDegrees: Float = 0f,
        val headYaw: Float = 0f,
        val headPitch: Float = 0f,
        val neckYaw: Float = 0f,
        val neckPitch: Float = 0f,
        val blink: Float = 0f,
        val blinkDip: Float = 0f,
        val wingKick: Float = 0f,
        val tailKick: Float = 0f,
        val eyesClosed: Float = 0f
    )

    /** Raw inputs for one frame: 0..1 breath from the microphone, optional aim, clock, dt. */
    data class Input(
        val rawPower: Float,
        val seconds: Float,
        val dt: Float,
        val targeting: Boolean = false,
        val targetX: Float = 0f,
        val targetY: Float = 0f,
        val anchorX: Float = 0f,
        val anchorY: Float = 0f,
        val width: Float = 1f,
        val height: Float = 1f
    )

    const val MAX_HEAD_YAW = 26f
    const val MAX_HEAD_PITCH = 12f
    const val NECK_SHARE = 0.38f
    const val POWER_ATTACK = 9f
    const val POWER_RELEASE = 5.5f
    const val SETTLE_SECONDS = 1.35f
    const val BLINK_PERIOD_SECONDS = 4.3f
    const val BLINK_OPEN_SECONDS = 0.15f
    const val IDLE_GAZE_YAW = 4.5f
    const val IDLE_GAZE_PITCH = 2.0f

    /** One simulation step. Deterministic for a given input sequence. */
    fun step(previous: State, input: Input, spec: CreatureLabRig.CreatureSpec): State {
        // No.026-C: protect the bone solver from invalid sensor or frame timing values.
        val dt = if(input.dt.isFinite()) input.dt.coerceIn(0f, 0.1f) else 0f
        val raw = if(input.rawPower.isFinite()) input.rawPower.coerceIn(0f, 1f) else 0f
        val seconds = if(input.seconds.isFinite()) input.seconds else 0f
        val power = smoothPower(previous.power, raw, dt)

        // A cast ends when the breath falls away; the creature then breathes back out.
        var settle = previous.settle
        if (raw > 0.08f) settle = 1f
        else if (settle > 0f) settle = (settle - dt / SETTLE_SECONDS).coerceIn(0f, 1f)

        val jaw = CreatureLabRig.jawDegrees(spec, power, seconds)

        val aim = if (input.targeting && input.targetX.isFinite() && input.targetY.isFinite() && input.anchorX.isFinite() && input.anchorY.isFinite() && input.width.isFinite() && input.height.isFinite()) {
            aimDegrees(input.targetX, input.targetY, input.anchorX, input.anchorY, input.width, input.height)
        } else {
            // Idle life: a slow gaze drift keeps the creature from looking frozen.
            Aim(
                yaw = sin((2.0 * PI * seconds / 7.3).toFloat()) * IDLE_GAZE_YAW,
                pitch = sin((2.0 * PI * seconds / 9.1).toFloat() + 0.8f) * IDLE_GAZE_PITCH
            )
        }
        // Turning is damped so a moving face does not snap the neck around.
        val follow = 1f - kotlin.math.exp(-dt * 7.5f)
        val headYaw = previous.headYaw + (aim.yaw - previous.headYaw) * follow
        val headPitch = previous.headPitch + (aim.pitch - previous.headPitch) * follow

        val blinkCue = blinkCue(seconds, power)
        return State(
            power = power,
            settle = settle,
            jawDegrees = jaw,
            headYaw = headYaw,
            headPitch = headPitch,
            neckYaw = headYaw * NECK_SHARE,
            neckPitch = headPitch * NECK_SHARE,
            blink = blinkCue.amount,
            blinkDip = blinkCue.amount * 2.4f,
            wingKick = blinkCue.amount * 1.7f + power * 2.2f,
            tailKick = blinkCue.amount * 1.1f + sin((2.0 * PI * seconds / 6.8).toFloat()) * 1.6f,
            eyesClosed = blinkCue.amount
        )
    }

    /** Attack/release smoothing; stops the detector's frame-to-frame jitter reaching the jaw. */
    fun smoothPower(previous: Float, raw: Float, dt: Float): Float {
        val rate = if (raw > previous) POWER_ATTACK else POWER_RELEASE
        val alpha = 1f - kotlin.math.exp(-rate * dt.coerceIn(0f, 0.1f))
        val next = previous + (raw - previous) * alpha
        return if (next < 0.02f) 0f else next.coerceIn(0f, 1f)
    }

    // ---------------------------------------------------------------- gaze

    data class Aim(val yaw: Float, val pitch: Float)

    /**
     * Turns a screen-space target (the other person's mouth) into head angles.
     * A small dead zone keeps micro-jitter of the face tracker out, and the result is clamped so
     * the neck never breaks. The anchor is the creature's own mouth on screen.
     */
    fun aimDegrees(
        targetX: Float,
        targetY: Float,
        anchorX: Float,
        anchorY: Float,
        width: Float,
        height: Float
    ): Aim {
        if (width <= 1f || height <= 1f) return Aim(0f, 0f)
        val dx = (targetX - anchorX) / width
        val dy = (targetY - anchorY) / height
        val deadX = (abs(dx) - 0.03f).coerceAtLeast(0f) * (if (dx < 0f) -1f else 1f)
        val deadY = (abs(dy) - 0.03f).coerceAtLeast(0f) * (if (dy < 0f) -1f else 1f)
        // 0.20 of the screen width = the full turn, so a face beside the creature gets a full look.
        val yaw = (deadX / 0.20f * MAX_HEAD_YAW).coerceIn(-MAX_HEAD_YAW, MAX_HEAD_YAW)
        val pitch = (deadY / 0.26f * MAX_HEAD_PITCH).coerceIn(-MAX_HEAD_PITCH, MAX_HEAD_PITCH)
        return Aim(yaw, pitch)
    }

    // ---------------------------------------------------------------- blinking

    data class Blink(val amount: Float)

    /**
     * A natural blink: a fast close/open plus a smaller follow-up blink every other cycle, which
     * is what a real blink pattern looks like. Suppressed while the creature is blowing hard so it
     * does not blink mid-roar.
     */
    fun blinkCue(seconds: Float, breathPower: Float): Blink {
        if (breathPower > 0.55f) return Blink(0f)
        val period = BLINK_PERIOD_SECONDS
        val cycles = floor(seconds / period)
        val phase = seconds - cycles * period
        var amount = pulse(phase, 0f, BLINK_OPEN_SECONDS)
        if ((cycles.toInt() and 1) == 0) {
            amount = maxOf(amount, 0.72f * pulse(phase, 0.30f, BLINK_OPEN_SECONDS * 0.85f))
        }
        return Blink(amount.coerceIn(0f, 1f))
    }

    private fun pulse(x: Float, start: Float, duration: Float): Float {
        if (duration <= 0f) return 0f
        val u = (x - start) / duration
        if (u <= 0f || u >= 1f) return 0f
        // cos-shaped: eases in and out, no linear snap at either end
        return Math.pow(sin(PI * u).toDouble(), 1.15).toFloat()
    }

    // ---------------------------------------------------------------- compositing

    /**
     * Where a rendered layer goes when it is drawn into a capture of a different aspect.
     * Aspect-fill (centre crop) is what the camera preview uses, so the 3D layer must follow the
     * same rule or the creature slides away from the real floor line in photos.
     */
    data class Rect(val x: Float, val y: Float, val width: Float, val height: Float)

    fun fillRect(contentWidth: Float, contentHeight: Float, intoWidth: Float, intoHeight: Float): Rect {
        if (contentWidth <= 0f || contentHeight <= 0f || intoWidth <= 0f || intoHeight <= 0f) {
            return Rect(0f, 0f, intoWidth, intoHeight)
        }
        val scale = maxOf(intoWidth / contentWidth, intoHeight / contentHeight)
        val w = contentWidth * scale
        val h = contentHeight * scale
        return Rect((intoWidth - w) * 0.5f, (intoHeight - h) * 0.5f, w, h)
    }

    // ---------------------------------------------------------------- matrices

    /** Root matrix of the creature: normalised scale, placement and facing. */
    fun rootMatrix(frame: Frame = FRAME): FloatArray {
        val yaw = CreatureLabRig.rotation(floatArrayOf(0f, 1f, 0f), frame.facingYawDegrees)
        val place = CreatureLabRig.identity().also {
            it[0] = frame.sizeScale; it[5] = frame.sizeScale; it[10] = frame.sizeScale
            it[12] = frame.offsetX; it[13] = frame.offsetY; it[14] = frame.offsetZ
        }
        return CreatureLabRig.multiply(place, yaw)
    }

    /** World -> view matrix, looking at the camera target from the configured angles. */
    fun viewMatrix(camera: Camera = CAMERA): FloatArray {
        val yr = Math.toRadians(camera.yawDegrees.toDouble())
        val pr = Math.toRadians(camera.pitchDegrees.toDouble())
        val ex = camera.distance * cos(pr) * sin(yr)
        val ey = camera.targetY + camera.distance * sin(pr)
        val ez = camera.distance * cos(pr) * cos(yr)
        return lookAt(ex, ey, ez, 0.0, camera.targetY.toDouble(), 0.0)
    }

    /** Column-major perspective projection (OpenGL/Filament clip space, -1..1). */
    fun projectionMatrix(camera: Camera = CAMERA, aspect: Float): FloatArray {
        val f = 1.0 / tan(Math.toRadians(camera.fovDegrees.toDouble()) / 2.0)
        val near = camera.near.toDouble()
        val far = camera.far.toDouble()
        val a = if (aspect > 0f) aspect.toDouble() else 1.0
        val m = FloatArray(16)
        m[0] = (f / a).toFloat()
        m[5] = f.toFloat()
        m[10] = ((far + near) / (near - far)).toFloat()
        m[11] = -1f
        m[14] = ((2f * far * near) / (near - far)).toFloat()
        return m
    }

    fun viewProjection(camera: Camera = CAMERA, width: Float, height: Float): FloatArray =
        CreatureLabRig.multiply(
            projectionMatrix(camera, width / height.coerceAtLeast(1f)),
            viewMatrix(camera)
        )

    /** World point -> pixel coordinates, same convention as the renderers use for touch. */
    fun project(world: FloatArray, viewProjection: FloatArray, width: Float, height: Float): Projected {
        val x = viewProjection[0] * world[0] + viewProjection[4] * world[1] + viewProjection[8] * world[2] + viewProjection[12]
        val y = viewProjection[1] * world[0] + viewProjection[5] * world[1] + viewProjection[9] * world[2] + viewProjection[13]
        val z = viewProjection[2] * world[0] + viewProjection[6] * world[1] + viewProjection[10] * world[2] + viewProjection[14]
        val w = viewProjection[3] * world[0] + viewProjection[7] * world[1] + viewProjection[11] * world[2] + viewProjection[15]
        if (w <= 1e-5f) return Projected(0f, 0f, 1f, false)
        val ndcX = x / w
        val ndcY = y / w
        val ndcZ = z / w
        val sx = (ndcX * 0.5f + 0.5f) * width
        val sy = (0.5f - ndcY * 0.5f) * height
        val visible = ndcX in -1.15f..1.15f && ndcY in -1.15f..1.15f && ndcZ in -1.2f..1.2f
        return Projected(sx, sy, ndcZ, visible)
    }

    /** Right-handed look-at, column-major, the same result as the lab camera. */
    fun lookAt(
        eyeX: Double, eyeY: Double, eyeZ: Double,
        centerX: Double, centerY: Double, centerZ: Double
    ): FloatArray {
        var fx = centerX - eyeX
        var fy = centerY - eyeY
        var fz = centerZ - eyeZ
        val fl = sqrt(fx * fx + fy * fy + fz * fz).coerceAtLeast(1e-9)
        fx /= fl; fy /= fl; fz /= fl
        // up = +Y, so s = normalize(cross(f, up)) = normalize((-fz, 0, fx))
        var sx = -fz
        var sy = 0.0
        var sz = fx
        val sl = sqrt(sx * sx + sy * sy + sz * sz).coerceAtLeast(1e-9)
        sx /= sl; sy /= sl; sz /= sl
        val ux = sy * fz - sz * fy
        val uy = sz * fx - sx * fz
        val uz = sx * fy - sy * fx
        val m = FloatArray(16)
        m[0] = sx.toFloat(); m[4] = sy.toFloat(); m[8] = sz.toFloat(); m[12] = (-(sx * eyeX + sy * eyeY + sz * eyeZ)).toFloat()
        m[1] = ux.toFloat(); m[5] = uy.toFloat(); m[9] = uz.toFloat(); m[13] = (-(ux * eyeX + uy * eyeY + uz * eyeZ)).toFloat()
        m[2] = (-fx).toFloat(); m[6] = (-fy).toFloat(); m[10] = (-fz).toFloat(); m[14] = ((fx * eyeX + fy * eyeY + fz * eyeZ)).toFloat()
        m[15] = 1f
        return m
    }
}
