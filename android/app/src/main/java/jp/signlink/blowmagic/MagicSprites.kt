package jp.signlink.blowmagic

import android.graphics.Bitmap
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * No.024: cached particle sprites, the Android half of `MagicSprites` in MagicScreen.swift.
 *
 * The shipping canvas used to allocate four gradients per flame particle per frame and fill them
 * with seven gradient ellipses, which is why the release flame read as a column of separate orange
 * blobs and why a cast was expensive on the CPU. These bitmaps are built once from deterministic
 * value noise (nothing to ship, nothing to download) and drawn as textured quads with an additive
 * blend, so a puff keeps a torn organic silhouette at one draw call.
 *
 * The pixels are computed here rather than drawn with Canvas gradients so the three platforms run
 * the same maths.
 */
internal object MagicSprites {
    private const val TILE = 128

    private val puffs: Array<Bitmap> by lazy { Array(3) { firePuff(it * 3.7 + 0.4) } }

    private val glows: Array<Bitmap> by lazy {
        arrayOf(
            glow(0.55, 0.88, 1.00, 0.42), glow(0.70, 0.92, 1.00, 0.40), glow(1.00, 0.56, 0.16, 0.50),
            glow(0.42, 0.84, 1.00, 0.46), glow(0.22, 0.62, 1.00, 0.46), glow(1.00, 0.46, 0.70, 0.42)
        )
    }

    val smoke: Bitmap by lazy { smokePuff() }

    fun puff(seed: Float): Bitmap = puffs[abs((seed * 97f).toInt()) % puffs.size]

    fun glow(kind: Int): Bitmap = glows[kind.coerceIn(0, glows.size - 1)]

    // ------------------------------------------------------------------ noise

    private fun hash(x: Double, y: Double): Double {
        val v = sin(x * 127.1 + y * 311.7) * 43758.5453
        return v - floor(v)
    }

    private fun noise(x: Double, y: Double): Double {
        val ix = floor(x); val iy = floor(y); val fx = x - ix; val fy = y - iy
        val ux = fx * fx * (3 - 2 * fx); val uy = fy * fy * (3 - 2 * fy)
        val a = hash(ix, iy); val b = hash(ix + 1, iy); val c = hash(ix, iy + 1); val d = hash(ix + 1, iy + 1)
        return (a * (1 - ux) + b * ux) * (1 - uy) + (c * (1 - ux) + d * ux) * uy
    }

    private fun fbm(x: Double, y: Double): Double =
        0.56 * noise(x, y) + 0.28 * noise(x * 2.03 + 5.1, y * 2.03 + 1.7) + 0.16 * noise(x * 4.11 + 2.3, y * 4.11 + 9.2)

    // ------------------------------------------------------------------ pixels

    /** One 128 px bitmap from a per-pixel function, px/py in -0.5..0.5 with y pointing up. */
    private fun makeBitmap(pixel: (Double, Double) -> DoubleArray): Bitmap {
        val n = TILE
        val pixels = IntArray(n * n)
        for (y in 0 until n) {
            for (x in 0 until n) {
                val px = (x + 0.5 - n / 2.0) / n
                val py = (n / 2.0 - y - 0.5) / n
                val c = pixel(px, py)
                val a = max(0.0, min(1.0, c[3]))
                val r = max(0.0, min(1.0, c[0] * a))
                val g = max(0.0, min(1.0, c[1] * a))
                val b = max(0.0, min(1.0, c[2] * a))
                pixels[y * n + x] = (Math.round(a * 255).toInt() shl 24) or
                    (Math.round(r * 255).toInt() shl 16) or
                    (Math.round(g * 255).toInt() shl 8) or
                    Math.round(b * 255).toInt()
            }
        }
        return Bitmap.createBitmap(pixels, n, n, Bitmap.Config.ARGB_8888)
    }

    /** A single flame puff: torn, soft-bodied, white-hot base, amber body, smoke-dark tip. */
    private fun firePuff(seed: Double): Bitmap = makeBitmap { px, py ->
        val angle = atan2(py, px)
        val ca = cos(angle); val sa = sin(angle)
        val taper = 1.0 - 0.34 * max(0.0, sa)
        val lump = 0.78 + 0.44 * fbm(ca * 2.3 + seed * 3.1, sa * 2.3 + seed * 1.7)
        val tear = 1.0 + 0.34 * max(0.0, sa) * fbm(ca * 5.1 + seed * 7.3, sa * 5.1 + seed * 2.9)
        val rx = 0.26 * taper * lump * tear
        val ry = 0.41 * lump * (1.0 + 0.12 * max(0.0, sa))
        val dx = px / max(rx, 0.0001); val dy = py / max(ry, 0.0001)
        val norm = sqrt(dx * dx + dy * dy)
        val v = max(0.0, min(1.0, (py + 0.41) / 0.82))
        val edge = (max(0.0, min(1.0, (1.02 - norm) / 0.62))).pow(1.25)
        val mottle = 0.55 + 0.45 * fbm(px * 5.5 + seed * 2.3, py * 5.5 + seed * 1.9)
        val fade = max(0.0, min(1.0, (1.02 - v) / 0.42))
        val alpha = edge * mottle * fade * 0.92
        val heat: DoubleArray
        if (v < 0.30) {
            val t = v / 0.30
            heat = doubleArrayOf(1.0, 0.99 + (0.86 - 0.99) * t, 0.94 + (0.46 - 0.94) * t)
        } else if (v < 0.62) {
            val t = (v - 0.30) / 0.32
            heat = doubleArrayOf(1.0, 0.86 + (0.48 - 0.86) * t, 0.46 + (0.09 - 0.46) * t)
        } else {
            val t = (v - 0.62) / 0.38
            heat = doubleArrayOf(1.0 + (0.62 - 1.0) * t, 0.48 + (0.16 - 0.48) * t, 0.09 + (0.04 - 0.09) * t)
        }
        val coreR = sqrt((px * 1.35) * (px * 1.35) + (py + 0.17) * (py + 0.17))
        val core = (max(0.0, min(1.0, 1.0 - coreR / 0.24))).pow(2.2)
        doubleArrayOf(
            heat[0] * (1 - core) + core,
            heat[1] * (1 - core) + 0.90 * core,
            heat[2] * (1 - core) + 0.58 * core,
            alpha
        )
    }

    private fun glow(r: Double, g: Double, b: Double, core: Double): Bitmap = makeBitmap { px, py ->
        val t = min(1.0, sqrt(px * px + py * py) / 0.5)
        doubleArrayOf(r, g, b, core * (1 - t).pow(2.2))
    }

    /** Lumpy soot: seven offset soft discs, no opaque core. Drawn without the additive blend. */
    private fun smokePuff(): Bitmap = makeBitmap { px, py ->
        var a = 0.0
        for (k in 0 until 7) {
            val angle = k.toDouble() * 0.9
            val cx = cos(angle) * (0.10 + 0.06 * (k % 3))
            val cy = sin(angle) * (0.10 + 0.05 * (k % 2))
            val radius = 0.16 + 0.03 * (k % 3)
            val dx = px - cx; val dy = py - cy
            val d = sqrt(dx * dx + dy * dy) / radius
            a += 0.16 * max(0.0, min(1.0, 1 - d))
        }
        doubleArrayOf(0.40, 0.40, 0.40, min(1.0, a))
    }
}

/**
 * No.025: the flame's size, the Android half of `FlameStyle` in MagicScreen.swift.
 *
 * Same table on both platforms: the dragon keeps the No.024 plume at 標準 (the thickness the user
 * asked to keep) and the T-Rex carries a 1.80 base, so even 小 is wider than the dragon's
 * 標準 and 標準 is the big, thick flame asked for on the device. `tests/no025_contract.py` fails if
 * either side drifts.
 */
internal object FlameStyle {
    /** Stored value for "no explicit choice": the default for the creature in play. */
    const val AUTO = -1
    val steps = doubleArrayOf(0.80, 1.00, 1.30)                 // 小・標準・大
    val bases = doubleArrayOf(1.00, 1.00, 1.80)                 // none, dragon, T-Rex

    fun enabled(level: Int): Int = if (level == 0 || level == 2) level else 1

    /** The level actually in force: automatic means 標準 for both, the T-Rex is larger by its base. */
    fun shown(level: Int): Int = if (level == AUTO) 1 else enabled(level)

    fun scale(level: Int, creature: Int): Float {
        val base = if (creature in bases.indices) bases[creature] else 1.0
        return (steps[shown(level)] * base).toFloat()
    }
}
