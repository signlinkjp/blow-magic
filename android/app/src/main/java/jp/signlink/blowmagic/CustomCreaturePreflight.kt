package jp.signlink.blowmagic

import java.util.UUID

/**
 * No.023-B / No.025-B / No.026-E. The container check the No.023-B tests were written against,
 * plus the user-facing reason table. `diagnose` answers "why can't this file be imported?" with
 * the same code and the same order as the iOS `CustomCreaturePreflight.diagnose`; the fixtures in
 * tests/fixtures/custom are the contract between the two.
 *
 * No.026-E widened the profile to a node tree, several primitives/materials, a skinned mesh and
 * animation clips, so `rigged`, `animated`, `multipleNodes`, `multipleMeshes` and
 * `multiplePrimitives` no longer exist as reasons. An animated model is drawn at the first frame
 * of its first clip (see [CustomStaticMesh]) and saved as the original file.
 */
internal enum class CustomCreatureIssue(val code: String, val message: String) {
    emptyFile("emptyFile", "ファイルが空です"),
    tooLarge("tooLarge", "30MBを超えています。30MB以下のGLBを選んでください"),
    notGLB("notGLB", "GLBファイルではありません。拡張子.glbのファイルを選んでください"),
    corruptContainer("corruptContainer", "ファイルが壊れています。書き出し直してください"),
    badJSON("badJSON", "GLBの中身を読み取れません。壊れているか、別の形式です"),
    versionUnsupported("versionUnsupported", "glTF 2.0のGLBだけに対応しています"),
    malformed("malformed", "3Dデータの構成が対応していません。書き出し直してください"),
    compressed("compressed", "圧縮（Dracoなど）されたGLBは未対応です。非圧縮で書き出してください"),
    externalResource("externalResource", "外部ファイルを参照するGLBは未対応です。テクスチャを埋め込んで書き出してください"),
    textureTooLarge("textureTooLarge", "テクスチャが大きすぎます。2048px以下のPNGにしてください"),
    textureUnsupported("textureUnsupported", "テクスチャはPNGに対応しています。JPEGなどはPNGに変換してください"),
    imageUnsupported("imageUnsupported", "画像を読み込めません。PNGかJPEGを選んでください"),
    modelTooComplex("modelTooComplex", "データが大きすぎます。頂点30万・三角形40万・ボーン128本以下にしてください"),
}

internal class CustomImportException(val issue: CustomCreatureIssue) : Exception(issue.code)

internal object CustomCreaturePreflight {
    const val MAX_BYTES = 30 * 1024 * 1024
    const val MAX_JSON = 4 * 1024 * 1024
    const val MAX_VERTICES = 300_000
    const val MAX_INDICES = 1_200_000
    const val MAX_IMAGE_BYTES = 8 * 1024 * 1024
    const val MAX_NODES = 256
    const val MAX_JOINTS = 128
    const val MAX_PARTS = 64

    fun checkGLB(b: ByteArray): Boolean {
        if (b.size !in 24..MAX_BYTES) return false
        fun u32(i: Int): Long = (b[i].toLong() and 255) or ((b[i + 1].toLong() and 255) shl 8) or
            ((b[i + 2].toLong() and 255) shl 16) or ((b[i + 3].toLong() and 255) shl 24)
        if (u32(0) != 0x46546c67L || u32(4) != 2L || u32(8) != b.size.toLong()) return false
        var offset = 12; var chunks = 0
        while (offset < b.size) {
            if (b.size - offset < 8) return false
            val length = u32(offset); val kind = u32(offset + 4); offset += 8
            if (length <= 0 || length % 4 != 0L || length > b.size - offset) return false
            if (chunks == 0) {
                if (kind != 0x4e4f534aL || length > MAX_JSON) return false
                var first = offset
                while (first < offset + length && b[first].toInt() in listOf(9, 10, 13, 32)) first++
                if (first >= offset + length || b[first].toInt() != 123) return false
            } else if (chunks != 1 || kind != 0x004e4942L) return false
            chunks++; offset += length.toInt()
        }
        return chunks > 0 && offset == b.size
    }

    fun diagnose(b: ByteArray): CustomCreatureIssue? {
        if (b.isEmpty()) return CustomCreatureIssue.emptyFile
        if (b.size > MAX_BYTES) return CustomCreatureIssue.tooLarge
        if (b.size < 12) return CustomCreatureIssue.notGLB
        fun u32(i: Int): Int = (b[i].toInt() and 255) or ((b[i + 1].toInt() and 255) shl 8) or
            ((b[i + 2].toInt() and 255) shl 16) or ((b[i + 3].toInt() and 255) shl 24)
        if (u32(0) != 0x46546c67) return CustomCreatureIssue.notGLB
        if (u32(4) != 2) return CustomCreatureIssue.versionUnsupported
        if (u32(8) != b.size) return CustomCreatureIssue.corruptContainer
        if (b.size < 20) return CustomCreatureIssue.corruptContainer
        val jsonLength = u32(12)
        if (jsonLength <= 0 || jsonLength > MAX_JSON || 20 + jsonLength > b.size || u32(16) != 0x4e4f534a) {
            return CustomCreatureIssue.corruptContainer
        }
        val afterJSON = 20 + jsonLength
        if (b.size - afterJSON != 0 && b.size - afterJSON < 8) return CustomCreatureIssue.corruptContainer
        if (b.size - afterJSON >= 8) {
            val length = u32(afterJSON); val kind = u32(afterJSON + 4)
            if (kind != 0x004e4942 || length <= 0 || length % 4 != 0 || afterJSON + 8 + length != b.size) {
                return CustomCreatureIssue.corruptContainer
            }
        }
        val root = jsonObject(b) ?: return CustomCreatureIssue.badJSON
        if ((assetVersion(root)) != "2.0") return CustomCreatureIssue.versionUnsupported
        if ((root["extensionsRequired"] as? List<*>)?.isNotEmpty() == true) return CustomCreatureIssue.compressed
        if ((root["extensionsUsed"] as? List<*>)?.isNotEmpty() == true) return CustomCreatureIssue.compressed
        val buffers = root["buffers"] as? List<*>
        if (buffers == null || buffers.size != 1) return CustomCreatureIssue.malformed
        if ((buffers[0] as? Map<*, *>)?.get("uri") != null) return CustomCreatureIssue.externalResource
        return try {
            CustomStaticMesh.decodeOrThrow(b)
            null
        } catch (error: CustomImportException) {
            error.issue
        } catch (error: Exception) {
            CustomCreatureIssue.malformed
        }
    }

    // ------------------------------------------------------------------ helpers

    private fun assetVersion(root: Map<String, Any?>): String? =
        (root["asset"] as? Map<*, *>)?.get("version") as? String

    fun jsonObject(b: ByteArray): Map<String, Any?>? {
        if (b.size < 20) return null
        fun u32(i: Int): Int = (b[i].toInt() and 255) or ((b[i + 1].toInt() and 255) shl 8) or
            ((b[i + 2].toInt() and 255) shl 16) or ((b[i + 3].toInt() and 255) shl 24)
        val length = u32(12)
        if (length <= 0 || length > MAX_JSON || 20 + length > b.size) return null
        val text = runCatching { String(b, 20, length, Charsets.UTF_8) }.getOrNull() ?: return null
        return CustomJson.parseObject(text)
    }

    fun pngSize(bytes: ByteArray): Pair<Int, Int>? {
        if (bytes.size < 24) return null
        val signature = intArrayOf(137, 80, 78, 71, 13, 10, 26, 10)
        for (i in signature.indices) if ((bytes[i].toInt() and 255) != signature[i]) return null
        fun be32(i: Int): Int = ((bytes[i].toInt() and 255) shl 24) or ((bytes[i + 1].toInt() and 255) shl 16) or
            ((bytes[i + 2].toInt() and 255) shl 8) or (bytes[i + 3].toInt() and 255)
        if (be32(8) != 13) return null
        if (intArrayOf(73, 72, 68, 82).indices.any { (bytes[12 + it].toInt() and 255) != intArrayOf(73, 72, 68, 82)[it] }) return null
        return Pair(be32(16), be32(20))
    }

    /** The bytes of one bufferView, resolved inside the file's BIN chunk. */
    fun binarySlice(b: ByteArray, viewIndex: Int): ByteArray? {
        val root = jsonObject(b) ?: return null
        val views = root["bufferViews"] as? List<*> ?: return null
        if (viewIndex < 0 || viewIndex >= views.size) return null
        val view = views[viewIndex] as? Map<*, *> ?: return null
        val offset = (view["byteOffset"] as? Double)?.toInt() ?: 0
        val length = (view["byteLength"] as? Double)?.toInt() ?: return null
        fun u32(i: Int): Int = (b[i].toInt() and 255) or ((b[i + 1].toInt() and 255) shl 8) or
            ((b[i + 2].toInt() and 255) shl 16) or ((b[i + 3].toInt() and 255) shl 24)
        val binStart = 20 + u32(12) + 8
        if (binStart > b.size || offset < 0 || length <= 0 || binStart + offset + length > b.size) return null
        return b.copyOfRange(binStart + offset, binStart + offset + length)
    }
}

internal data class CustomCreatureDescriptor(
    val id: UUID, val kind: Kind, val scale: Double, val anchor: List<Double>,
    val direction: List<Double>, val jawNode: String? = null
) {
    enum class Kind { static3D, rigged3D, image2D }
    fun isValid(): Boolean {
        if (!scale.isFinite() || scale !in .05..10.0 || anchor.size != 3 || direction.size != 3 ||
            anchor.any { !it.isFinite() || kotlin.math.abs(it) > 10000 } ||
            direction.any { !it.isFinite() || kotlin.math.abs(it) > 1 } ||
            direction.sumOf { it * it } <= .000001
        ) return false
        return when (kind) {
            Kind.image2D -> anchor[0] in 0.0..1.0 && anchor[1] in 0.0..1.0 && anchor[2] == 0.0 && jawNode == null
            Kind.static3D -> jawNode == null
            Kind.rigged3D -> jawNode == null || (jawNode.isNotEmpty() && jawNode.toByteArray(Charsets.UTF_8).size <= 256)
        }
    }
}
