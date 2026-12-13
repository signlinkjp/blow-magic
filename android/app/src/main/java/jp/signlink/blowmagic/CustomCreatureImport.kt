package jp.signlink.blowmagic

import android.content.ContentResolver
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.media.ExifInterface
import android.net.Uri
import java.io.ByteArrayOutputStream
import java.io.File

/**
 * No.025-B: the shipped importer's local half. A bounded stream read (never the whole file
 * blindly), one image decode with an EXIF-correct orientation, and one local slot that is
 * re-validated when it is loaded again. No network call and no retained provider URI.
 */
internal object CustomImportFile {
    fun read(resolver: ContentResolver, uri: Uri, limit: Int = 30 * 1024 * 1024): ByteArray {
        return resolver.openInputStream(uri)?.use { input -> bounded(input, limit) } ?: error("file unavailable")
    }

    fun read(file: File, limit: Int = 30 * 1024 * 1024): ByteArray {
        require(file.isFile) { "file unavailable" }
        require(file.length() in 1..limit.toLong()) { CustomCreatureIssue.tooLarge.code }
        return file.inputStream().use { input -> bounded(input, limit) }
    }

    private fun bounded(input: java.io.InputStream, limit: Int): ByteArray {
        val buffer = ByteArray(65536)
        val out = ByteArrayOutputStream()
        while (true) {
            val n = input.read(buffer)
            if (n < 0) break
            if (n == 0) continue
            require(n <= limit - out.size()) { CustomCreatureIssue.tooLarge.code }
            out.write(buffer, 0, n)
        }
        require(out.size() > 0) { "file unavailable" }
        return out.toByteArray()
    }

    fun isGLB(bytes: ByteArray) =
        bytes.size >= 4 && bytes[0] == 0x67.toByte() && bytes[1] == 0x6c.toByte() && bytes[2] == 0x54.toByte() && bytes[3] == 0x46.toByte()

    fun image(bytes: ByteArray): Bitmap? = runCatching {
        require(bytes.size in 1..15 * 1024 * 1024)
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        require(bounds.outWidth in 1..4096 && bounds.outHeight in 1..4096 && bounds.outMimeType in listOf("image/png", "image/jpeg"))
        val options = BitmapFactory.Options().apply {
            inSampleSize = if (maxOf(bounds.outWidth, bounds.outHeight) > 2048) 2 else 1
            inPreferredConfig = Bitmap.Config.ARGB_8888
            inScaled = false
        }
        val bitmap = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options) ?: error("decode")
        if (bitmap.width !in 1..2048 || bitmap.height !in 1..2048 || bitmap.allocationByteCount > 20 * 1024 * 1024) {
            bitmap.recycle(); error("decoded size")
        }
        val orientation = if (bounds.outMimeType == "image/jpeg")
            runCatching { ExifInterface(bytes.inputStream()).getAttributeInt(ExifInterface.TAG_ORIENTATION, 1) }.getOrDefault(1)
        else 1
        val matrix = Matrix()
        when (orientation) {
            2 -> matrix.setScale(-1f, 1f); 3 -> matrix.setRotate(180f); 4 -> matrix.setScale(1f, -1f)
            5 -> { matrix.setRotate(90f); matrix.postScale(-1f, 1f) }
            6 -> matrix.setRotate(90f)
            7 -> { matrix.setRotate(-90f); matrix.postScale(-1f, 1f) }
            8 -> matrix.setRotate(-90f)
        }
        if (matrix.isIdentity) bitmap else try {
            Bitmap.createBitmap(bitmap, 0, 0, bitmap.width, bitmap.height, matrix, true).also { if (it !== bitmap) bitmap.recycle() }
        } catch (e: Exception) { bitmap.recycle(); throw e }
    }.getOrNull()
}

/** One local slot, atomic replace; original source bytes are revalidated on restore. */
internal data class CustomSavedAsset(
    val bytes: ByteArray, val glb: Boolean, val anchor: DoubleArray, val scale: Double,
    /** No.026-E: the rotation chosen for an imported 3D character; old slots read back as 0. */
    val yaw: Double = 0.0,
) {
    fun valid() = bytes.size in 1..((if (glb) 30 else 15) * 1024 * 1024) &&
        anchor.size == 3 && anchor.all { it.isFinite() && it in 0.0..1.0 } &&
        scale.isFinite() && scale in 0.2..0.85 &&
        yaw.isFinite() && yaw in -180.0..180.0

    companion object {
        private fun file(context: android.content.Context) =
            android.util.AtomicFile(File(context.noBackupFilesDir, "custom-character-v1.bin"))

        fun save(context: android.content.Context, item: CustomSavedAsset) {
            require(item.valid())
            val atomic = file(context); val stream = atomic.startWrite()
            try {
                val d = java.io.DataOutputStream(stream)
                // 0x424d4332 adds the yaw; 0x424d4331 slots from before No.026-E still read.
                d.writeInt(0x424d4332); d.writeBoolean(item.glb); item.anchor.forEach { d.writeDouble(it) }
                d.writeDouble(item.scale); d.writeDouble(item.yaw)
                d.writeInt(item.bytes.size); d.write(item.bytes); d.flush()
                atomic.finishWrite(stream)
            } catch (e: Exception) { atomic.failWrite(stream); throw e }
        }

        fun load(context: android.content.Context): CustomSavedAsset {
            return java.io.DataInputStream(file(context).openRead()).use { d ->
                val magic = d.readInt()
                require(magic == 0x424d4331 || magic == 0x424d4332)
                val glb = d.readBoolean()
                val anchor = DoubleArray(3) { d.readDouble() }
                val scale = d.readDouble()
                val yaw = if (magic == 0x424d4332) d.readDouble() else 0.0
                val n = d.readInt(); require(n in 1..((if (glb) 30 else 15) * 1024 * 1024))
                val b = ByteArray(n); d.readFully(b); require(d.read() == -1)
                CustomSavedAsset(b, glb, anchor, scale, yaw).also { require(it.valid()) }
            }
        }

        fun delete(context: android.content.Context) { file(context).delete() }
    }
}
