package jp.signlink.blowmagic

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs
import kotlin.math.max

/**
 * No.022-B: the performance layer that drives the real creature inside the LIVE MAGIC screen.
 * These are the checks `gradle testDebugUnitTest` runs on every build.
 */
class CreatureStageCoreTest {

    private fun feed(
        spec: CreatureLabRig.CreatureSpec,
        frames: Int,
        raw: (Int) -> Float,
        targeting: Boolean = false,
        targetX: Float = 0f,
        targetY: Float = 0f,
        anchorX: Float = 0f,
        anchorY: Float = 0f
    ): CreatureStageCore.State {
        var state = CreatureStageCore.State()
        var t = 0f
        for (i in 0 until frames) {
            t += 1f / 60f
            state = CreatureStageCore.step(
                state,
                CreatureStageCore.Input(
                    rawPower = raw(i), seconds = t, dt = 1f / 60f,
                    targeting = targeting, targetX = targetX, targetY = targetY,
                    anchorX = anchorX, anchorY = anchorY, width = 390f, height = 844f
                ),
                spec
            )
        }
        return state
    }

    @Test
    fun breathDrivesTheJawOnBothCreatures() {
        for (spec in CreatureLabRig.ALL) {
            val idle = CreatureLabRig.jawDegrees(spec, 0f, 0.4f)
            val full = CreatureLabRig.jawDegrees(spec, 1f, 0.4f)
            assertTrue(spec.key, full > idle + 5f)
            assertTrue(spec.key, full <= spec.maxExtraJawDegrees + 1e-3f)
        }
    }

    @Test
    fun aCastOpensTheJawAndSettlesBackToBreathing() {
        val trex = CreatureLabRig.TREX
        val casting = feed(trex, 60, { 1f })
        assertTrue("jaw", casting.jawDegrees > 30f)
        var state = casting
        var t = 1f
        for (i in 0 until 120) {
            t += 1f / 60f
            state = CreatureStageCore.step(
                state,
                CreatureStageCore.Input(rawPower = 0f, seconds = t, dt = 1f / 60f, width = 390f, height = 844f),
                trex
            )
        }
        assertEquals(0f, state.settle, 1e-4f)
        assertTrue("jaw back to idle", state.jawDegrees < 4f)
        assertEquals(0f, state.power, 1e-4f)
    }

    @Test
    fun powerIsSmoothedAndClamped() {
        var p = 0f
        for (i in 0 until 30) p = CreatureStageCore.smoothPower(p, 1f, 1f / 60f)
        assertTrue(p > 0.95f)
        assertTrue(CreatureStageCore.smoothPower(1f, 4f, 1f / 60f) <= 1f)
        var d = p
        for (i in 0 until 90) d = CreatureStageCore.smoothPower(d, 0f, 1f / 60f)
        assertEquals(0f, d, 0f)
    }

    @Test
    fun headTurnsTowardTheFaceAndIsClampedAndDamped() {
        val right = CreatureStageCore.aimDegrees(300f, 420f, 120f, 420f, 390f, 844f)
        assertTrue(right.yaw > 5f)
        assertEquals(
            CreatureStageCore.MAX_HEAD_YAW,
            CreatureStageCore.aimDegrees(390f, 0f, 0f, 844f, 390f, 844f).yaw,
            1e-3f
        )
        val still = CreatureStageCore.aimDegrees(122f, 421f, 120f, 420f, 390f, 844f)
        assertEquals(0f, still.yaw, 0f)
        val turned = feed(CreatureLabRig.TREX, 45, { 0f }, targeting = true, targetX = 340f, targetY = 640f, anchorX = 90f, anchorY = 520f)
        assertTrue(turned.headYaw > 15f)
        assertTrue(turned.neckYaw > 0f && turned.neckYaw < turned.headYaw)
        assertTrue(turned.headPitch > 0f)
    }

    @Test
    fun blinkIsShortNaturalAndSuppressedMidCast() {
        var maxBlink = 0f
        var closedFrames = 0
        for (i in 0 until 60 * 9) {
            val cue = CreatureStageCore.blinkCue(i / 60f, 0f)
            if (cue.amount > 0.5f) closedFrames++
            maxBlink = max(maxBlink, cue.amount)
        }
        assertTrue(maxBlink > 0.95f)
        assertTrue(closedFrames in 6..40)
        assertEquals(0f, CreatureStageCore.blinkCue(1f, 0.9f).amount, 0f)
    }

    @Test
    fun mouthSocketProjectsOnScreenAndFollowsTheJaw() {
        val trex = CreatureLabRig.TREX
        val vp = CreatureStageCore.viewProjection(CreatureStageCore.CAMERA, 390f, 844f)
        val head = CreatureLabRig.identity().also { it[13] = 0.95f; it[14] = 0.18f }
        val closed = CreatureLabRig.multiply(head, CreatureLabRig.rotation(trex.jawAxis, 0f))
        val open = CreatureLabRig.multiply(head, CreatureLabRig.rotation(trex.jawAxis, trex.jawOpenSign * 40f))
        val a = CreatureStageCore.project(CreatureLabRig.mouthWorld(trex, head, closed), vp, 390f, 844f)
        val b = CreatureStageCore.project(CreatureLabRig.mouthWorld(trex, head, open), vp, 390f, 844f)
        assertTrue(a.visible)
        assertTrue(abs(b.y - a.y) > 0.5f)
        assertTrue(abs(b.x - a.x) < 40f)
    }

    @Test
    fun cameraProjectsUpwardAsUpAndRejectsPointsBehind() {
        val vp = CreatureStageCore.viewProjection(CreatureStageCore.CAMERA, 390f, 844f)
        val centre = CreatureStageCore.project(floatArrayOf(0f, CreatureStageCore.CAMERA.targetY, 0f), vp, 390f, 844f)
        assertTrue(abs(centre.x - 195f) < 2f && abs(centre.y - 422f) < 2f)
        val up = CreatureStageCore.project(floatArrayOf(0f, CreatureStageCore.CAMERA.targetY + 0.4f, 0f), vp, 390f, 844f)
        assertTrue(up.y < centre.y)
        assertFalse(CreatureStageCore.project(floatArrayOf(0f, 0f, -40f), vp, 390f, 844f).visible)
    }

    @Test
    fun theWholeCreatureFitsTheFrameOnEveryScreenShape() {
        // bounds measured from the shipped GLBs with the node transforms applied
        val trexBounds = CreatureStageCore.Bounds(-0.1436f, 0f, -0.499f, 0.1436f, 0.4158f, 0.4996f)
        val dragonBounds = CreatureStageCore.Bounds(-3.9923f, 0f, -5.6166f, 3.9923f, 3.7975f, 2.5628f)
        val screens = arrayOf(
            floatArrayOf(390f, 844f),   // iPhone portrait
            floatArrayOf(1080f, 2400f), // tall Android portrait (9:20)
            floatArrayOf(2400f, 1080f)  // landscape
        )
        for ((name, bounds) in listOf("trex" to trexBounds, "dragon" to dragonBounds)) {
            val guide = CreatureStageCore.FramingGuide.forCreature(name)
            for (screen in screens) {
                val w = screen[0]
                val h = screen[1]
                val framing = CreatureStageCore.framing(
                    bounds, CreatureStageCore.CAMERA, CreatureStageCore.FRAME, w, h, guide
                )
                val tag = "$name ${w.toInt()}x${h.toInt()}"
                assertTrue("$tag fits", framing.fits)
                // the guide's gates decide the fit, or the shipped whole-silhouette framing does
                val shipped = CreatureStageCore.framing(
                    bounds, CreatureStageCore.CAMERA, CreatureStageCore.FRAME, w, h
                )
                val byGuide = framing.widthFraction <= guide.maxWidthFraction + 0.01f &&
                    framing.heightFraction <= guide.maxHeightFraction + 0.01f
                assertTrue(
                    "$tag width ${framing.widthFraction} height ${framing.heightFraction}",
                    byGuide || (
                        abs(framing.widthFraction - shipped.widthFraction) < 1e-6f &&
                            abs(framing.heightFraction - shipped.heightFraction) < 1e-6f
                        )
                )
                assertTrue(
                    "$tag inside x=[${framing.left},${framing.right}] y=[${framing.top},${framing.bottom}]",
                    framing.left >= -0.01f && framing.right <= 1.01f &&
                        framing.top >= -0.01f && framing.bottom <= 1.01f
                )
            }
        }
        // No.028-B: the dragon's body reads about twice as large on a phone and its wing tips
        // leave the sides; the T. rex keeps the numbers it shipped with.
        val dragonGuide = CreatureStageCore.FramingGuide.DRAGON
        val framed = CreatureStageCore.framing(
            dragonBounds, CreatureStageCore.CAMERA, CreatureStageCore.FRAME, 1080f, 2400f, dragonGuide
        )
        // No.028-D: pulled back from the 40% of No.028-B to 33.5% so the wing roots show too.
        assertTrue("dragon body height ${framed.heightFraction}", framed.heightFraction >= 0.33f && framed.heightFraction <= 0.34f)
        assertTrue("dragon wings out ${framed.fullWidthFraction}", framed.fullWidthFraction > 1.05f)
        val trex = CreatureStageCore.framing(trexBounds, CreatureStageCore.CAMERA, CreatureStageCore.FRAME, 1080f, 2400f)
        assertTrue("trex keeps 85% x 53%", abs(trex.widthFraction - 0.85f) < 0.01f && abs(trex.heightFraction - 0.53f) < 0.01f)
    }

    @Test
    fun theDefaultPlacementIsCentredOnScreen() {
        val vp = CreatureStageCore.viewProjection(CreatureStageCore.CAMERA, 390f, 844f)
        val root = CreatureStageCore.rootMatrix()
        val feet = CreatureStageCore.project(CreatureLabRig.transformPoint(root, floatArrayOf(0f, 0f, 0f)), vp, 390f, 844f)
        assertTrue("centred x=${feet.x}", abs(feet.x - 195f) < 2f)
        assertTrue("on screen y=${feet.y}", feet.y > 0f && feet.y < 844f)
    }

    @Test
    fun theCompositedLayerFollowsTheCameraFill() {
        val same = CreatureStageCore.fillRect(390f, 844f, 390f, 844f)
        assertEquals(0f, same.x, 1e-3f)
        assertEquals(390f, same.width, 1e-3f)
        // the video capture is 480x960 for a 390x844 view: the layer is cropped, never stretched
        val video = CreatureStageCore.fillRect(390f, 844f, 480f, 960f)
        assertEquals(480f, video.width, 1e-3f)
        assertTrue(video.height >= 960f - 1e-3f)
        assertEquals((960f - video.height) / 2f, video.y, 1e-3f)
        val (captureW, captureH) = MediaMath.dimensions(390, 844, true)!!
        assertEquals(0, captureW % 2)
        assertEquals(0, captureH % 2)
        val rect = CreatureStageCore.fillRect(390f, 844f, captureW.toFloat(), captureH.toFloat())
        assertTrue(rect.width >= captureW - 1f)
        assertTrue(rect.height >= captureH - 1f)
    }

    @Test
    fun boneAxesResolveForAnyBoneOrientation() {
        // a bone whose local space is rotated 90 degrees around Y: model up must come back as a
        // bone-local axis, not as the bone's own Y
        val world = CreatureLabRig.rotation(floatArrayOf(0f, 1f, 0f), 90f)
        val up = CreatureLabRig.inverseDirection(world, floatArrayOf(0f, 1f, 0f))
        assertTrue(up != null && abs(up!![1] - 1f) < 1e-3f)
        val right = CreatureLabRig.inverseDirection(world, floatArrayOf(1f, 0f, 0f))
        assertTrue(right != null && abs(right!![0]) < 1e-3f && abs(right!![2] - 1f) < 1e-3f)
    }
}
