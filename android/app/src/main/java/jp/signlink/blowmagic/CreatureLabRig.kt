package jp.signlink.blowmagic

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * Platform-neutral rig math for the No.022 creature lab.
 *
 * Everything that decides where the mouth is, how far the jaw opens and where the magic
 * flies lives here, so Android and iOS run exactly the same numbers and the desktop unit
 * tests can check them without a GPU.
 *
 * Matrices are 4x4, column-major (m[12..14] = translation, the layout Filament uses).
 * Points are transformed as p' = M * p.
 */
object CreatureLabRig {

    /** Measured from the distributed GLB files (see tools/lab/measure_creature.py). */
    data class CreatureSpec(
        val key: String,
        val displayName: String,
        val assetName: String,
        val jawBone: String,
        val headBone: String,
        /** Sign applied around the jaw bone's local X axis to open the mouth. */
        val jawOpenSign: Float,
        /** Maximum extra opening applied on top of the authored idle pose. */
        val maxExtraJawDegrees: Float,
        /** Rotational axis of the jaw in its own local space (unit length). */
        val jawAxis: FloatArray,
        /** Mouth-side point (front edge of the upper lip = mouth tip) in head-bone space. No.043. */
        val upperLipLocalInHead: FloatArray,
        /** Front edge of the lower lip in jaw-bone space. No.043. */
        val lowerLipLocalInJaw: FloatArray,
        /** Direction the magic leaves the mouth, in head-bone space. */
        val forwardLocalInHead: FloatArray,
        /** Rest-pose world mouth position, used by the unit tests as a measured reference. */
        val restMouthWorld: FloatArray,
        val neckBones: List<String>,
        val tailBones: List<String>,
        val wingBones: List<String>,
        val eyeBones: List<String>,
        val preferredAnimation: String
    )

    val TREX = CreatureSpec(
        key = "trex",
        displayName = "T. rex",
        assetName = "models/trex.glb",
        jawBone = "DEF-jaw",
        headBone = "DEF-head",
        jawOpenSign = -1f,
        maxExtraJawDegrees = 40f,
        jawAxis = floatArrayOf(1f, 0f, 0f),
        upperLipLocalInHead = floatArrayOf(-0.01011f, 0.18516f, -0.02010f),
        lowerLipLocalInJaw = floatArrayOf(-0.00760f, 0.13157f, -0.00115f),
        forwardLocalInHead = floatArrayOf(-0.05449f, 0.99797f, -0.03283f),
        restMouthWorld = floatArrayOf(-0.07477f, 0.31188f, 0.48943f),
        neckBones = listOf("DEF-neck.01", "DEF-neck.02", "DEF-neck.03", "DEF-neck.04"),
        tailBones = (1..12).map { "DEF-tail." + it.toString().padStart(2, '0') },
        wingBones = emptyList(),
        eyeBones = listOf("DEF-eye.L", "DEF-eye.R"),
        preferredAnimation = "01_Idle"
    )

    val FIRE_DRAGON = CreatureSpec(
        key = "fire-dragon",
        displayName = "Fire Dragon",
        assetName = "models/fire-dragon.glb",
        jawBone = "Jaw",
        headBone = "Head",
        jawOpenSign = 1f,
        maxExtraJawDegrees = 32f,
        jawAxis = floatArrayOf(1f, 0f, 0f),
        upperLipLocalInHead = floatArrayOf(-0.00241f, -0.16402f, 0.60338f),
        lowerLipLocalInJaw = floatArrayOf(-0.00435f, -0.23364f, 0.42262f),
        forwardLocalInHead = floatArrayOf(-0.00238f, -0.16217f, 0.98676f),
        restMouthWorld = floatArrayOf(-0.00289f, 2.86085f, 2.52020f),
        neckBones = listOf("Neck1", "Neck2", "Neck3", "Neck4"),
        tailBones = (1..7).map { "Tail$it" },
        wingBones = listOf(
            "Wing_Arm_L", "Wing_Fore_L", "Wing_Hand_L",
            "Wing_Arm_R", "Wing_Fore_R", "Wing_Hand_R"
        ),
        eyeBones = emptyList(),
        preferredAnimation = "Idle"
    )

    val ALL = listOf(TREX, FIRE_DRAGON)

    fun spec(key: String?): CreatureSpec = ALL.firstOrNull { it.key == key } ?: TREX

    // ---------------------------------------------------------------- breathing

    /**
     * Jaw opening in degrees for a breath power (0..1) and time in seconds.
     * A small idle breathing motion keeps the mouth alive at rest; breath opens it further
     * with a smoothstep curve that reaches the spec maximum at power = 1.
     */
    fun jawDegrees(spec: CreatureSpec, breathPower: Float, seconds: Float): Float {
        val p = breathPower.coerceIn(0f, 1f)
        val idle = 1.5f + 1.5f * sin((2.0 * PI * seconds / 5.5).toFloat())
        val curve = p * p * (3f - 2f * p)
        return idle * (1f - p) + spec.maxExtraJawDegrees * curve
    }

    /** 0..1 envelope for a single breath burst; usable for audio and particle drive. */
    fun breathEnvelope(seconds: Float, duration: Float = 2.6f): Float {
        if (seconds <= 0f || seconds >= duration) return 0f
        val attack = 0.18f
        val release = duration - 0.9f
        return when {
            seconds < attack -> seconds / attack
            seconds < release -> 1f
            else -> ((duration - seconds) / (duration - release)).coerceIn(0f, 1f)
        }
    }

    // ---------------------------------------------------------------- matrices

    fun identity(): FloatArray = floatArrayOf(
        1f, 0f, 0f, 0f,
        0f, 1f, 0f, 0f,
        0f, 0f, 1f, 0f,
        0f, 0f, 0f, 1f
    )

    fun multiply(a: FloatArray, b: FloatArray): FloatArray {
        val o = FloatArray(16)
        for (c in 0 until 4) {
            for (r in 0 until 4) {
                var s = 0f
                for (k in 0 until 4) s += a[k * 4 + r] * b[c * 4 + k]
                o[c * 4 + r] = s
            }
        }
        return o
    }

    /** Column-major matrix from translation, rotation quaternion (x,y,z,w) and scale. */
    fun compose(t: FloatArray, q: FloatArray, s: FloatArray): FloatArray {
        val x = q[0]; val y = q[1]; val z = q[2]; val w = q[3]
        val xx = x * x; val yy = y * y; val zz = z * z
        val xy = x * y; val xz = x * z; val yz = y * z
        val wx = w * x; val wy = w * y; val wz = w * z
        val m = FloatArray(16)
        m[0] = (1f - 2f * (yy + zz)) * s[0]
        m[1] = (2f * (xy + wz)) * s[0]
        m[2] = (2f * (xz - wy)) * s[0]
        m[4] = (2f * (xy - wz)) * s[1]
        m[5] = (1f - 2f * (xx + zz)) * s[1]
        m[6] = (2f * (yz + wx)) * s[1]
        m[8] = (2f * (xz + wy)) * s[2]
        m[9] = (2f * (yz - wx)) * s[2]
        m[10] = (1f - 2f * (xx + yy)) * s[2]
        m[12] = t[0]; m[13] = t[1]; m[14] = t[2]; m[15] = 1f
        return m
    }

    fun transformPoint(m: FloatArray, p: FloatArray): FloatArray = floatArrayOf(
        m[0] * p[0] + m[4] * p[1] + m[8] * p[2] + m[12],
        m[1] * p[0] + m[5] * p[1] + m[9] * p[2] + m[13],
        m[2] * p[0] + m[6] * p[1] + m[10] * p[2] + m[14]
    )

    fun transformVector(m: FloatArray, v: FloatArray): FloatArray = floatArrayOf(
        m[0] * v[0] + m[4] * v[1] + m[8] * v[2],
        m[1] * v[0] + m[5] * v[1] + m[9] * v[2],
        m[2] * v[0] + m[6] * v[1] + m[10] * v[2]
    )

    /**
     * Maps a direction from the matrix's space back into its parent space (M^-1 * v), using the
     * upper 3x3. Needed to find the bone-local axis that corresponds to a model-space axis, so the
     * head turns around "up" whatever the exporter chose for the bone's orientation.
     */
    fun inverseDirection(m: FloatArray, v: FloatArray): FloatArray? {
        val a = m[0]; val b = m[4]; val c = m[8]
        val d = m[1]; val e = m[5]; val f = m[9]
        val g = m[2]; val h = m[6]; val i = m[10]
        val det = a * (e * i - f * h) - b * (d * i - f * g) + c * (d * h - e * g)
        if (abs(det) < 1e-9f) return null
        val inv = 1f / det
        // rows of the inverse
        val r0 = floatArrayOf((e * i - f * h) * inv, (c * h - b * i) * inv, (b * f - c * e) * inv)
        val r1 = floatArrayOf((f * g - d * i) * inv, (a * i - c * g) * inv, (c * d - a * f) * inv)
        val r2 = floatArrayOf((d * h - e * g) * inv, (b * g - a * h) * inv, (a * e - b * d) * inv)
        return normalize(floatArrayOf(
            r0[0] * v[0] + r0[1] * v[1] + r0[2] * v[2],
            r1[0] * v[0] + r1[1] * v[1] + r1[2] * v[2],
            r2[0] * v[0] + r2[1] * v[1] + r2[2] * v[2]
        ))
    }

    fun normalize(v: FloatArray): FloatArray {
        val l = sqrt(v[0] * v[0] + v[1] * v[1] + v[2] * v[2])
        if (l < 1e-6f) return floatArrayOf(0f, 0f, 1f)
        return floatArrayOf(v[0] / l, v[1] / l, v[2] / l)
    }

    /** Rotation around [axis] by [degrees], as a column-major matrix. */
    fun rotation(axis: FloatArray, degrees: Float): FloatArray {
        val a = normalize(axis)
        val th = (degrees * PI / 180.0).toFloat()
        val c = cos(th); val s = sin(th); val t = 1f - c
        val m = FloatArray(16)
        m[0] = t * a[0] * a[0] + c
        m[1] = t * a[0] * a[1] + s * a[2]
        m[2] = t * a[0] * a[2] - s * a[1]
        m[4] = t * a[0] * a[1] - s * a[2]
        m[5] = t * a[1] * a[1] + c
        m[6] = t * a[1] * a[2] + s * a[0]
        m[8] = t * a[0] * a[2] + s * a[1]
        m[9] = t * a[1] * a[2] - s * a[0]
        m[10] = t * a[2] * a[2] + c
        m[15] = 1f
        return m
    }

    // ---------------------------------------------------------------- mouth

    /** No.043: weight of the moving lower lip in the mouth tip. The upper lip's front tip leads. */
    const val MOUTH_TIP_LOWER_SHARE = 0.25f

    /**
     * World-space mouth point: the mouth tip (口先) at the front lip edge — the upper lip's front
     * tip leads (0.75) and the moving lower lip adds 0.25, so the magic starts at the front of the
     * mouth and still follows the jaw opening (No.043). Same formula as Swift `CreatureLabPose`.
     */
    fun mouthWorld(spec: CreatureSpec, headWorld: FloatArray, jawWorld: FloatArray): FloatArray {
        val upper = transformPoint(headWorld, spec.upperLipLocalInHead)
        val lower = transformPoint(jawWorld, spec.lowerLipLocalInJaw)
        val k = MOUTH_TIP_LOWER_SHARE
        return floatArrayOf(
            upper[0] * (1f - k) + lower[0] * k,
            upper[1] * (1f - k) + lower[1] * k,
            upper[2] * (1f - k) + lower[2] * k
        )
    }

    /** World-space unit direction the magic should travel. */
    fun aimWorld(spec: CreatureSpec, headWorld: FloatArray): FloatArray =
        normalize(transformVector(headWorld, spec.forwardLocalInHead))

    // ---------------------------------------------------------------- magic

    data class Spark(
        val x: Float, val y: Float, val z: Float,
        val vx: Float, val vy: Float, val vz: Float,
        val age: Float, val life: Float, val size: Float
    ) {
        val alive: Boolean get() = age < life
        val fade: Float get() = (1f - age / life).coerceIn(0f, 1f)
    }

    /**
     * Launch a burst of sparks from [origin] along [direction]. Deterministic (no RNG state),
     * so the desktop tests and both platforms produce identical flights.
     */
    fun burst(
        origin: FloatArray,
        direction: FloatArray,
        power: Float,
        seed: Int = 0,
        count: Int = 14
    ): List<Spark> {
        val p = power.coerceIn(0f, 1f)
        val dir = normalize(direction)
        val upRef = if (abs(dir[1]) > 0.9f) floatArrayOf(0f, 0f, 1f) else floatArrayOf(0f, 1f, 0f)
        val right = normalize(cross(upRef, dir))
        val up = normalize(cross(dir, right))
        val speed = 0.55f + 1.65f * p
        return (0 until count).map { i ->
            val a = (i + seed * 7) * 2.399963f
            val spread = 0.16f + 0.12f * p
            val r = spread * (0.35f + 0.65f * ((i * 37 % count) / count.toFloat()))
            val jitter = 1f + 0.25f * sin((i * 1.7f + seed).toDouble()).toFloat()
            val dx = dir[0] + right[0] * cos(a) * r + up[0] * sin(a) * r
            val dy = dir[1] + right[1] * cos(a) * r + up[1] * sin(a) * r
            val dz = dir[2] + right[2] * cos(a) * r + up[2] * sin(a) * r
            Spark(
                x = origin[0] + dir[0] * 0.01f,
                y = origin[1] + dir[1] * 0.01f,
                z = origin[2] + dir[2] * 0.01f,
                vx = dx * speed * jitter,
                vy = dy * speed * jitter,
                vz = dz * speed * jitter,
                age = 0f,
                life = 0.9f + 0.5f * ((i * 13 % 7) / 7f),
                size = 0.012f + 0.02f * p + 0.006f * ((i * 5 % 3))
            )
        }
    }

    fun step(sparks: List<Spark>, dt: Float, gravity: Float = -0.9f): List<Spark> =
        sparks.filter { it.alive }.map {
            it.copy(
                x = it.x + it.vx * dt,
                y = it.y + it.vy * dt + 0.5f * gravity * dt * dt,
                z = it.z + it.vz * dt,
                vy = it.vy + gravity * dt,
                age = it.age + dt
            )
        }

    private fun cross(a: FloatArray, b: FloatArray) = floatArrayOf(
        a[1] * b[2] - a[2] * b[1],
        a[2] * b[0] - a[0] * b[2],
        a[0] * b[1] - a[1] * b[0]
    )

    // ---------------------------------------------------------------- idle life

    /**
     * Small secondary motions layered on top of the authored idle clip: breathing in the
     * neck, a slow tail sway, a wing settle. Returns a rotation in degrees for a bone name.
     */
    fun secondaryDegrees(spec: CreatureSpec, bone: String, seconds: Float, breathPower: Float): Float {
        val breathe = sin((2.0 * PI * seconds / 4.2).toFloat()) * 1.4f * (0.4f + 0.6f * breathPower)
        val sway = sin((2.0 * PI * seconds / 6.8).toFloat())
        val idx = spec.tailBones.indexOf(bone)
        if (idx >= 0) {
            val falloff = 1f - idx / (spec.tailBones.size.toFloat() + 1f)
            return sway * 2.6f * falloff
        }
        if (bone in spec.neckBones) return breathe * 0.8f
        if (bone in spec.wingBones) return sin((2.0 * PI * seconds / 5.1).toFloat()) * 1.8f
        return 0f
    }
}
