package jp.signlink.blowmagic

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Desktop checks for the No.022 creature-lab rig math. These run on the JVM in CI
 * (`testDebugUnitTest`) and need no GPU, so the mouth position, jaw direction and magic
 * flight can be verified even where no device is available.
 */
class CreatureLabRigTest {

    // Rest-pose world matrices measured from the distributed GLB files (column-major).
    private val trexHead = floatArrayOf(
        -0.917842f, 0.000002f, -0.396946f, 0f,
        -0.394976f, 0.099504f, 0.913286f, 0f,
        0.039499f, 0.995048f, -0.091332f, 0f,
        -0.013030f, 0.339601f, 0.322760f, 1f
    )
    private val trexJaw = floatArrayOf(
        -0.917863f, 0.000003f, -0.396897f, 0f,
        -0.367026f, -0.380618f, 0.848780f, 0f,
        -0.151062f, 0.924744f, 0.349347f, 0f,
        -0.024900f, 0.284601f, 0.350300f, 1f
    )
    private val dragonHead = floatArrayOf(
        1f, 0f, 0f, 0f,
        0f, 1f, 0f, 0f,
        0f, 0f, 1f, 0f,
        0f, 3.058043f, 1.94f, 1f
    )
    private val dragonJaw = floatArrayOf(
        1f, 0f, 0f, 0f,
        0f, 1f, 0f, 0f,
        0f, 0f, 1f, 0f,
        0f, 2.994967f, 2.028009f, 1f
    )

    private fun assertVec(expected: FloatArray, actual: FloatArray, tol: Float, label: String) {
        for (i in 0 until 3) {
            assertEquals("$label[$i]", expected[i].toDouble(), actual[i].toDouble(), tol.toDouble())
        }
    }

    private fun openJaw(spec: CreatureLabRig.CreatureSpec, jawWorld: FloatArray, degrees: Float): FloatArray =
        CreatureLabRig.multiply(
            jawWorld,
            CreatureLabRig.rotation(spec.jawAxis, spec.jawOpenSign * degrees)
        )

    @Test
    fun trexRestMouthMatchesMeasuredGeometry() {
        val mouth = CreatureLabRig.mouthWorld(CreatureLabRig.TREX, trexHead, trexJaw)
        assertVec(CreatureLabRig.TREX.restMouthWorld, mouth, 1e-3f, "trex mouth")
    }

    @Test
    fun fireDragonRestMouthMatchesMeasuredGeometry() {
        val mouth = CreatureLabRig.mouthWorld(CreatureLabRig.FIRE_DRAGON, dragonHead, dragonJaw)
        assertVec(CreatureLabRig.FIRE_DRAGON.restMouthWorld, mouth, 1e-3f, "dragon mouth")
    }

    @Test
    fun jawOpenMovesTheMouthDownOnBothCreatures() {
        val trexRest = CreatureLabRig.mouthWorld(CreatureLabRig.TREX, trexHead, trexJaw)
        val trexOpen = CreatureLabRig.mouthWorld(
            CreatureLabRig.TREX, trexHead, openJaw(CreatureLabRig.TREX, trexJaw, 35f)
        )
        assertTrue("T. rex lower lip should drop", trexOpen[1] < trexRest[1] - 0.01f)

        val dragonRest = CreatureLabRig.mouthWorld(CreatureLabRig.FIRE_DRAGON, dragonHead, dragonJaw)
        val dragonOpen = CreatureLabRig.mouthWorld(
            CreatureLabRig.FIRE_DRAGON, dragonHead, openJaw(CreatureLabRig.FIRE_DRAGON, dragonJaw, 30f)
        )
        assertTrue("dragon lower lip should drop", dragonOpen[1] < dragonRest[1] - 0.02f)
    }

    @Test
    fun aimPointsAlongTheSnoutAtRest() {
        val trexAim = CreatureLabRig.aimWorld(CreatureLabRig.TREX, trexHead)
        assertVec(floatArrayOf(-0.3455f, 0.0666f, 0.9361f), trexAim, 2e-3f, "trex aim")

        val dragonAim = CreatureLabRig.aimWorld(CreatureLabRig.FIRE_DRAGON, dragonHead)
        assertVec(floatArrayOf(-0.0024f, -0.1622f, 0.9868f), dragonAim, 2e-3f, "dragon aim")
    }

    @Test
    fun jawAngleRisesWithBreathAndStaysInRange() {
        val spec = CreatureLabRig.TREX
        val quiet = CreatureLabRig.jawDegrees(spec, 0f, 0f)
        val half = CreatureLabRig.jawDegrees(spec, 0.5f, 0f)
        val full = CreatureLabRig.jawDegrees(spec, 1f, 0f)
        assertTrue("quiet mouth is nearly closed", quiet < 3f)
        assertTrue("half breath opens further", half > quiet + 5f)
        assertTrue("full breath is the widest", full > half + 5f)
        assertTrue("never beyond the spec maximum", full <= spec.maxExtraJawDegrees + 0.001f)
        assertEquals(
            CreatureLabRig.jawDegrees(spec, 0f, 0.4f).toDouble(),
            CreatureLabRig.jawDegrees(spec, -3f, 0.4f).toDouble(),
            1e-6
        )
    }

    @Test
    fun breathEnvelopeIsZeroAtBothEnds() {
        assertEquals(0f, CreatureLabRig.breathEnvelope(0f), 1e-6f)
        assertEquals(0f, CreatureLabRig.breathEnvelope(2.6f), 1e-6f)
        assertTrue(CreatureLabRig.breathEnvelope(1.0f) > 0.99f)
        assertTrue(CreatureLabRig.breathEnvelope(2.5f) < 0.2f)
    }

    @Test
    fun sparksLeaveTheMouthAlongTheAimAndDieOut() {
        val origin = floatArrayOf(-0.06f, 0.28f, 0.48f)
        val aim = CreatureLabRig.normalize(floatArrayOf(0f, 0.1f, 1f))
        val sparks = CreatureLabRig.burst(origin, aim, 1f, seed = 3)
        assertEquals(14, sparks.size)
        var list = sparks
        repeat(60) { list = CreatureLabRig.step(list, 1f / 60f) }
        assertTrue("all sparks have a finite life", list.isEmpty() || list.all { it.age < 1.6f })
        val firstStep = CreatureLabRig.step(sparks, 1f / 60f)
        val forwardProgress = firstStep.map { it.z - origin[2] }.average()
        assertTrue("sparks travel forward", forwardProgress > 0.003)
        val again = CreatureLabRig.burst(origin, aim, 1f, seed = 3)
        assertEquals(sparks[7].vx, again[7].vx, 1e-9f)
    }

    @Test
    fun tailAndNeckSecondaryMotionIsSmallAndBounded() {
        val spec = CreatureLabRig.TREX
        val tailRoot = CreatureLabRig.secondaryDegrees(spec, "DEF-tail.01", 1.2f, 0.5f)
        val tailTip = CreatureLabRig.secondaryDegrees(spec, "DEF-tail.12", 1.2f, 0.5f)
        assertTrue("tail motion is subtle", kotlin.math.abs(tailRoot) < 3.5f)
        assertTrue("tail falls off toward the tip", kotlin.math.abs(tailTip) <= kotlin.math.abs(tailRoot) + 1e-4f)
        assertEquals(0f, CreatureLabRig.secondaryDegrees(spec, "DEF-hand.L", 1.2f, 0.5f), 1e-6f)
    }

    @Test
    fun specsNameTheBonesThatExistInTheModels() {
        assertEquals("DEF-jaw", CreatureLabRig.TREX.jawBone)
        assertEquals("Jaw", CreatureLabRig.FIRE_DRAGON.jawBone)
        assertEquals(12, CreatureLabRig.TREX.tailBones.size)
        assertEquals(7, CreatureLabRig.FIRE_DRAGON.tailBones.size)
        assertTrue(CreatureLabRig.FIRE_DRAGON.wingBones.isNotEmpty())
    }
}
