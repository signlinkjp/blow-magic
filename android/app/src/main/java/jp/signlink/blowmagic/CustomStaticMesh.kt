package jp.signlink.blowmagic

import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.abs

/**
 * No.023-C/D, widened in No.025-B for real exports, widened again in No.026-E for the models a
 * real character export carries: a node tree, several primitives and materials, a skinned mesh
 * with a joint hierarchy, and animation clips.
 *
 * The foreign JSON is never handed to Filament. Every number the renderer uses is copied into a
 * [CustomMeshPart] here and rebuilt into a canonical GLB (see [canonicalGLB]) that contains only
 * validated data.
 *
 * The skin is baked at one pose — the first frame of the first animation when the file has one,
 * the node rest pose otherwise — so iOS and Android draw the same picture; a 200k-vertex CPU
 * skin per frame is not a shipping renderer on either platform.
 */
internal class CustomMeshPart(
    val positions: FloatArray,
    val indices: IntArray,
    val baseColor: DoubleArray,
    val metallic: Double,
    val roughness: Double,
    val uv: FloatArray?,
    val png: ByteArray?,
    /** No.026-E: the authored normal (rotated, normalised) and the material's double-sided flag. */
    val normals: FloatArray? = null,
    val doubleSided: Boolean = false,
) {
    val vertexCount get() = positions.size / 3
    val triangleCount get() = indices.size / 3
}

internal class CustomStaticMesh private constructor(val parts: List<CustomMeshPart>) {
    val positions: FloatArray get() = parts.flatMap { it.positions.asIterable() }.toFloatArray()
    val indices: IntArray get() {
        val out = ArrayList<Int>(parts.sumOf { it.indices.size })
        var base = 0
        for (part in parts) { for (index in part.indices) out.add(index + base); base += part.vertexCount }
        return out.toIntArray()
    }
    val vertexCount: Int get() = parts.sumOf { it.vertexCount }
    val triangleCount: Int get() = parts.sumOf { it.triangleCount }

    companion object {
        fun decode(bytes: ByteArray): CustomStaticMesh? = runCatching { decodeOrThrow(bytes) }.getOrNull()

        fun decodeOrThrow(bytes: ByteArray): CustomStaticMesh {
            require(CustomCreaturePreflight.checkGLB(bytes)) { CustomCreatureIssue.corruptContainer.code }
            fun fail(issue: CustomCreatureIssue): Nothing = throw CustomImportException(issue)
            fun u32(i: Int): Int = (bytes[i].toInt() and 255) or ((bytes[i + 1].toInt() and 255) shl 8) or
                ((bytes[i + 2].toInt() and 255) shl 16) or ((bytes[i + 3].toInt() and 255) shl 24)
            fun dict(value: Any?): Map<*, *> = value as? Map<*, *> ?: fail(CustomCreatureIssue.malformed)
            fun array(value: Any?): List<*> = value as? List<*> ?: fail(CustomCreatureIssue.malformed)
            fun int(value: Any?): Int {
                if (value is Int) return value
                val d = value as? Double ?: fail(CustomCreatureIssue.malformed)
                if (!d.isFinite() || d < 0 || d > 30 * 1024 * 1024 || d != kotlin.math.floor(d)) fail(CustomCreatureIssue.malformed)
                return d.toInt()
            }
            fun optInt(map: Map<*, *>, key: String, fallback: Int): Int = if (map[key] != null) int(map[key]) else fallback
            fun finite(value: Any?): Double {
                val d = value as? Double ?: fail(CustomCreatureIssue.malformed)
                if (!d.isFinite() || abs(d) > 10000) fail(CustomCreatureIssue.malformed)
                return d
            }
            fun unit(value: Any?): Double {
                val d = value as? Double ?: fail(CustomCreatureIssue.malformed)
                if (!d.isFinite() || d !in 0.0..1.0) fail(CustomCreatureIssue.malformed)
                return d
            }
            fun float(offset: Int) = Float.fromBits(u32(offset))

            // ------------------------------------------------------------ container / JSON
            val jsonLength = u32(12)
            if (jsonLength <= 0 || 20 + jsonLength > bytes.size) fail(CustomCreatureIssue.corruptContainer)
            val root = CustomJson.parseObject(String(bytes, 20, jsonLength, Charsets.UTF_8)) ?: fail(CustomCreatureIssue.badJSON)
            if ((root["asset"] as? Map<*, *>)?.get("version") as? String != "2.0") fail(CustomCreatureIssue.versionUnsupported)
            for (key in listOf("extensionsRequired", "extensionsUsed")) {
                if ((root[key] as? List<*>)?.isNotEmpty() == true) fail(CustomCreatureIssue.compressed)
            }

            val buffers = array(root["buffers"])
            if (buffers.size != 1) fail(CustomCreatureIssue.malformed)
            val buffer = dict(buffers[0])
            if (buffer["uri"] != null) fail(CustomCreatureIssue.externalResource)
            val bufferLength = int(buffer["byteLength"])
            val binStart = 20 + jsonLength + 8
            if (binStart > bytes.size || bufferLength > bytes.size - binStart || bytes.size - binStart - bufferLength > 3) {
                fail(CustomCreatureIssue.corruptContainer)
            }
            val binEnd = binStart + bufferLength
            val views = array(root["bufferViews"])
            val accessors = array(root["accessors"])

            // Keep malformed references on the same explicit failure path as iOS.
            fun checkedAccessor(index: Any?): Map<*, *> {
                val i = int(index)
                if (i !in accessors.indices) fail(CustomCreatureIssue.malformed)
                return dict(accessors[i])
            }

            class Span(val start: Int, val count: Int, val stride: Int, val component: Int)
            fun span(index: Any?, type: String, components: Int, allowed: List<Int>, normalized: Boolean = false): Span {
                val accessor = checkedAccessor(index)
                val component = int(accessor["componentType"])
                if (component !in allowed) fail(CustomCreatureIssue.malformed)
                if (accessor["type"] as? String != type) fail(CustomCreatureIssue.malformed)
                if ((accessor["normalized"] as? Boolean ?: false) != normalized) fail(CustomCreatureIssue.malformed)
                val count = int(accessor["count"])
                if (count <= 0) fail(CustomCreatureIssue.malformed)
                val viewIndex = int(accessor["bufferView"])
                if (viewIndex >= views.size) fail(CustomCreatureIssue.malformed)
                val view = dict(views[viewIndex])
                if (int(view["buffer"]) != 0) fail(CustomCreatureIssue.malformed)
                val viewOffset = optInt(view, "byteOffset", 0)
                val viewLength = int(view["byteLength"])
                if (viewOffset % 4 != 0 || viewLength <= 0 || viewOffset + viewLength > bufferLength) fail(CustomCreatureIssue.malformed)
                val componentSize = when (component) { 5121 -> 1; 5123 -> 2; else -> 4 }
                val element = componentSize * components
                val stride = optInt(view, "byteStride", element)
                if (stride < element || stride % componentSize != 0) fail(CustomCreatureIssue.malformed)
                val offset = optInt(accessor, "byteOffset", 0)
                // Division avoids Int overflow and ensures the last element stays in its own view.
                if (offset % componentSize != 0 || offset + element > viewLength ||
                    count - 1 > (viewLength - offset - element) / stride) fail(CustomCreatureIssue.malformed)
                val start = binStart + viewOffset + offset
                return Span(start, count, stride, component)
            }
            val ranges = ArrayList<Pair<Int, Int>>()
            fun note(start: Int, end: Int) {
                for (existing in ranges) {
                    val overlaps = !(end <= existing.first || start >= existing.second)
                    if (overlaps && !(start == existing.first && end == existing.second)) fail(CustomCreatureIssue.malformed)
                }
                ranges.add(Pair(start, end))
            }

            // ------------------------------------------------------------ node tree
            val scenes = array(root["scenes"])
            if (scenes.isEmpty()) fail(CustomCreatureIssue.malformed)
            if (root["scene"] != null && int(root["scene"]) != 0) fail(CustomCreatureIssue.malformed)
            val sceneNodes = array(dict(scenes[0])["nodes"])
            val nodes = array(root["nodes"])
            if (nodes.isEmpty() || nodes.size > CustomCreaturePreflight.MAX_NODES) fail(CustomCreatureIssue.modelTooComplex)

            fun identity() = floatArrayOf(1f, 0f, 0f, 0f, 0f, 1f, 0f, 0f, 0f, 0f, 1f, 0f, 0f, 0f, 0f, 1f)
            fun multiply(a: FloatArray, b: FloatArray): FloatArray {
                val out = FloatArray(16)
                for (c in 0..3) for (r in 0..3) {
                    var sum = 0f
                    for (k in 0..3) sum += a[k * 4 + r] * b[c * 4 + k]
                    out[c * 4 + r] = sum
                }
                return out
            }
            fun translation(t: FloatArray): FloatArray = identity().also { it[12] = t[0]; it[13] = t[1]; it[14] = t[2] }
            fun scaling(s: FloatArray): FloatArray = identity().also { it[0] = s[0]; it[5] = s[1]; it[10] = s[2] }
            fun rotationOf(q: FloatArray): FloatArray {
                var x = q[0]; var y = q[1]; var z = q[2]; var w = q[3]
                val length = kotlin.math.sqrt(x * x + y * y + z * z + w * w)
                if (length > 0.000001f && length.isFinite()) { x /= length; y /= length; z /= length; w /= length }
                else { x = 0f; y = 0f; z = 0f; w = 1f }
                return floatArrayOf(
                    1 - 2 * (y * y + z * z), 2 * (x * y + z * w), 2 * (x * z - y * w), 0f,
                    2 * (x * y - z * w), 1 - 2 * (x * x + z * z), 2 * (y * z + x * w), 0f,
                    2 * (x * z + y * w), 2 * (y * z - x * w), 1 - 2 * (x * x + y * y), 0f,
                    0f, 0f, 0f, 1f,
                )
            }
            fun inverse(m: FloatArray): FloatArray? {
                val a = Array(4) { r -> DoubleArray(4) { c -> m[c * 4 + r].toDouble() } }
                val inv = Array(4) { r -> DoubleArray(4) { c -> if (r == c) 1.0 else 0.0 } }
                for (c in 0..3) {
                    var pivot = c
                    for (r in c..3) if (abs(a[r][c]) > abs(a[pivot][c])) pivot = r
                    if (abs(a[pivot][c]) <= 1e-12) return null
                    if (pivot != c) { val t = a[pivot]; a[pivot] = a[c]; a[c] = t; val u = inv[pivot]; inv[pivot] = inv[c]; inv[c] = u }
                    val d = a[c][c]
                    for (k in 0..3) { a[c][k] /= d; inv[c][k] /= d }
                    for (r in 0..3) {
                        if (r == c) continue
                        val factor = a[r][c]
                        if (factor == 0.0) continue
                        for (k in 0..3) { a[r][k] -= factor * a[c][k]; inv[r][k] -= factor * inv[c][k] }
                    }
                }
                val out = FloatArray(16) { i -> inv[i % 4][i / 4].toFloat() }
                if (out.any { !it.isFinite() }) return null
                return out
            }
            fun vec3(value: Any?, fallback: FloatArray): FloatArray {
                if (value == null) return fallback
                val values = array(value)
                if (values.size != 3) fail(CustomCreatureIssue.malformed)
                return FloatArray(3) { finite(values[it]).toFloat() }
            }
            fun vec4(value: Any?): FloatArray? {
                if (value == null) return null
                val values = array(value)
                if (values.size != 4) fail(CustomCreatureIssue.malformed)
                return FloatArray(4) { finite(values[it]).toFloat() }
            }

            // ------------------------------------------------------------ first animation frame
            val overrides = HashMap<Int, HashMap<String, FloatArray>>()
            (root["animations"] as? List<*>)?.firstOrNull()?.let { firstValue ->
                val animation = dict(firstValue)
                val samplers = array(animation["samplers"])
                var frames = 0
                for (channelValue in array(animation["channels"])) {
                    frames += 1
                    if (frames > 512) fail(CustomCreatureIssue.modelTooComplex)
                    val channel = dict(channelValue)
                    val target = dict(channel["target"])
                    val path = target["path"] as? String ?: continue
                    if (path != "translation" && path != "rotation" && path != "scale") continue
                    val nodeIndex = int(target["node"])
                    if (nodeIndex >= nodes.size) continue
                    val sampler = dict(samplers[int(channel["sampler"])])
                    val outputIndex = int(sampler["output"])
                    val components = if (path == "rotation") 4 else 3
                    val kind = if (path == "rotation") "VEC4" else "VEC3"
                    val values = span(outputIndex, kind, components, listOf(5126))
                    val offset = if ((sampler["interpolation"] as? String) == "CUBICSPLINE" && values.count >= 3) 1 else 0
                    if (offset >= values.count) fail(CustomCreatureIssue.malformed)
                    val item = FloatArray(components) { k -> float(values.start + offset * values.stride + k * 4) }
                    if (item.any { !it.isFinite() }) fail(CustomCreatureIssue.malformed)
                    overrides.getOrPut(nodeIndex) { HashMap() }[path] = item
                }
            }

            // ------------------------------------------------------------ world transforms
            val world = HashMap<Int, FloatArray>()
            val onPath = HashSet<Int>()
            fun walk(index: Int, parent: FloatArray, depth: Int) {
                if (depth > 64 || index < 0 || index >= nodes.size || onPath.contains(index)) fail(CustomCreatureIssue.modelTooComplex)
                onPath.add(index)
                val node = dict(nodes[index])
                val local: FloatArray
                val matrixValue = node["matrix"]
                if (matrixValue != null) {
                    val values = array(matrixValue)
                    if (values.size != 16) fail(CustomCreatureIssue.malformed)
                    local = FloatArray(16) { finite(values[it]).toFloat() }
                } else {
                    val override = overrides[index]
                    val t = override?.get("translation") ?: vec3(node["translation"], floatArrayOf(0f, 0f, 0f))
                    val s = override?.get("scale") ?: vec3(node["scale"], floatArrayOf(1f, 1f, 1f))
                    if (s.any { abs(it) <= 0.000001f }) fail(CustomCreatureIssue.malformed)
                    val q = override?.get("rotation") ?: vec4(node["rotation"]) ?: floatArrayOf(0f, 0f, 0f, 1f)
                    local = multiply(multiply(translation(t), rotationOf(q)), scaling(s))
                }
                val matrix = multiply(parent, local)
                world[index] = matrix
                (node["children"] as? List<*>)?.forEach { walk(int(it), matrix, depth + 1) }
                onPath.remove(index)
            }
            for (sceneNode in sceneNodes) walk(int(sceneNode), identity(), 0)

            // ------------------------------------------------------------ skins
            val skins = (root["skins"] as? List<*>) ?: emptyList<Any>()
            fun skinMatrices(index: Int, meshWorld: FloatArray): List<FloatArray> {
                if (index < 0 || index >= skins.size) fail(CustomCreatureIssue.malformed)
                val skin = dict(skins[index])
                val joints = array(skin["joints"]).map { int(it) }
                if (joints.isEmpty() || joints.size > CustomCreaturePreflight.MAX_JOINTS) fail(CustomCreatureIssue.modelTooComplex)
                if (joints.any { it >= nodes.size }) fail(CustomCreatureIssue.malformed)
                var inverseBind = emptyList<FloatArray>()
                val raw = skin["inverseBindMatrices"]
                if (raw != null) {
                    val accessorIndex = int(raw)
                    val values = span(accessorIndex, "MAT4", 16, listOf(5126))
                    if (values.count != joints.size) fail(CustomCreatureIssue.malformed)
                    note(values.start, values.start + (values.count - 1) * values.stride + 64)
                    inverseBind = (0 until values.count).map { i ->
                        FloatArray(16) { k -> float(values.start + i * values.stride + k * 4) }.also {
                            if (it.any { v -> !v.isFinite() }) fail(CustomCreatureIssue.malformed)
                        }
                    }
                }
                val toMesh = inverse(meshWorld) ?: identity()
                return joints.mapIndexed { offset, joint ->
                    val jointWorld = world[joint] ?: identity()
                    val bind = inverseBind.getOrNull(offset) ?: identity()
                    multiply(toMesh, multiply(jointWorld, bind))
                }
            }

            // ------------------------------------------------------------ meshes / primitives
            val meshes = array(root["meshes"])
            if (meshes.isEmpty()) fail(CustomCreatureIssue.malformed)
            val materials = (root["materials"] as? List<*>) ?: emptyList<Any>()
            val textures = (root["textures"] as? List<*>) ?: emptyList<Any>()
            val images = (root["images"] as? List<*>) ?: emptyList<Any>()
            var totalVertices = 0
            var totalIndices = 0
            val parts = ArrayList<CustomMeshPart>()

            fun embeddedPNG(imageIndex: Int): ByteArray {
                if (imageIndex < 0 || imageIndex >= images.size) fail(CustomCreatureIssue.textureUnsupported)
                val image = dict(images[imageIndex])
                if (image["uri"] != null) fail(CustomCreatureIssue.externalResource)
                if (image["mimeType"] as? String != "image/png") fail(CustomCreatureIssue.textureUnsupported)
                val viewIndex = int(image["bufferView"])
                if (viewIndex >= views.size) fail(CustomCreatureIssue.textureUnsupported)
                val view = dict(views[viewIndex])
                if (view["byteStride"] != null || int(view["buffer"]) != 0) fail(CustomCreatureIssue.textureUnsupported)
                val viewOffset = optInt(view, "byteOffset", 0)
                val viewLength = int(view["byteLength"])
                if (viewOffset % 4 != 0 || viewOffset + viewLength > bufferLength || viewLength < 33 ||
                    viewLength > CustomCreaturePreflight.MAX_IMAGE_BYTES) fail(CustomCreatureIssue.textureTooLarge)
                note(binStart + viewOffset, binStart + viewOffset + viewLength)
                val bytesOut = bytes.copyOfRange(binStart + viewOffset, binStart + viewOffset + viewLength)
                val size = CustomCreaturePreflight.pngSize(bytesOut) ?: fail(CustomCreatureIssue.textureUnsupported)
                val colorType = bytesOut[25].toInt() and 255
                if ((bytesOut[24].toInt() and 255) != 8 || (colorType != 2 && colorType != 6) ||
                    bytesOut[26].toInt() != 0 || bytesOut[27].toInt() != 0 || bytesOut[28].toInt() != 0) {
                    fail(CustomCreatureIssue.textureUnsupported)
                }
                if (size.first !in 1..2048 || size.second !in 1..2048) fail(CustomCreatureIssue.textureTooLarge)
                return bytesOut
            }

            for (nodeIndex in nodes.indices) {
                val node = dict(nodes[nodeIndex])
                val meshValue = node["mesh"] ?: continue
                val meshIndex = int(meshValue)
                if (meshIndex >= meshes.size) fail(CustomCreatureIssue.malformed)
                val mesh = dict(meshes[meshIndex])
                val primitives = array(mesh["primitives"])
                val skinned = node["skin"] != null
                val matrices = if (skinned) skinMatrices(int(node["skin"]), world[nodeIndex] ?: identity()) else emptyList()
                val nodeWorld = world[nodeIndex] ?: identity()
                for (primitiveValue in primitives) {
                    if (parts.size >= CustomCreaturePreflight.MAX_PARTS) fail(CustomCreatureIssue.modelTooComplex)
                    val prim = dict(primitiveValue)
                    if (optInt(prim, "mode", 4) != 4) fail(CustomCreatureIssue.malformed)
                    val attrs = dict(prim["attributes"])
                    if (attrs["POSITION"] == null) fail(CustomCreatureIssue.malformed)
                    if (attrs["JOINTS_1"] != null || attrs["WEIGHTS_1"] != null) fail(CustomCreatureIssue.modelTooComplex)
                    // Checked from the accessor count before any bytes are read, so a file that
                    // merely claims a huge mesh gets the size reason, not a container error.
                    if (int(checkedAccessor(attrs["POSITION"])["count"]) > CustomCreaturePreflight.MAX_VERTICES) {
                        fail(CustomCreatureIssue.modelTooComplex)
                    }
                    prim["indices"]?.let {
                        if (int(checkedAccessor(it)["count"]) > CustomCreaturePreflight.MAX_INDICES) fail(CustomCreatureIssue.modelTooComplex)
                    }

                    val positionsSpan = span(attrs["POSITION"], "VEC3", 3, listOf(5126))
                    if (totalVertices + positionsSpan.count > CustomCreaturePreflight.MAX_VERTICES) fail(CustomCreatureIssue.modelTooComplex)
                    note(positionsSpan.start, positionsSpan.start + (positionsSpan.count - 1) * positionsSpan.stride + 12)
                    val positions = FloatArray(positionsSpan.count * 3)
                    for (i in 0 until positionsSpan.count) for (k in 0..2) {
                        val v = float(positionsSpan.start + i * positionsSpan.stride + k * 4)
                        if (!v.isFinite() || abs(v) > 10000) fail(CustomCreatureIssue.malformed)
                        positions[i * 3 + k] = v
                    }

                    // No.026-E: the authored normal, rotated with the vertices; recomputing it
                    // from winding lit a double-sided robe from the inside.
                    var sourceNormals: FloatArray? = null
                    attrs["NORMAL"]?.let { normalAccessor ->
                        val component = int(checkedAccessor(normalAccessor)["componentType"])
                        if (component == 5126 || component == 5120 || component == 5122) {
                            val normalSpan = span(normalAccessor, "VEC3", 3, listOf(5126, 5120, 5122), component != 5126)
                            if (normalSpan.count == positionsSpan.count) {
                                sourceNormals = FloatArray(normalSpan.count * 3) { index ->
                                    val i = index / 3; val k = index % 3
                                    when (component) {
                                        5126 -> float(normalSpan.start + i * normalSpan.stride + k * 4)
                                        5120 -> bytes[normalSpan.start + i * normalSpan.stride + k].toFloat() / 127f
                                        else -> {
                                            val at = normalSpan.start + i * normalSpan.stride + k * 2
                                            val raw = ((bytes[at].toInt() and 255) or ((bytes[at + 1].toInt() and 255) shl 8))
                                            raw.toShort().toFloat() / 32767f
                                        }
                                    }.also { if (!it.isFinite()) fail(CustomCreatureIssue.malformed) }
                                }
                            }
                        }
                    }
                    val outputNormals = sourceNormals?.let { FloatArray(it.size) }

                    val jointIndex = attrs["JOINTS_0"]
                    val weightIndex = attrs["WEIGHTS_0"]
                    if (skinned && jointIndex != null && weightIndex != null) {
                        val weightComponent = int(checkedAccessor(weightIndex)["componentType"])
                        val jointsSpan = span(jointIndex, "VEC4", 4, listOf(5121, 5123))
                        val weightsSpan = span(weightIndex, "VEC4", 4, listOf(5126, 5121, 5123), weightComponent != 5126)
                        if (jointsSpan.count != positionsSpan.count || weightsSpan.count != positionsSpan.count) {
                            fail(CustomCreatureIssue.malformed)
                        }
                        val weightScale = when (weightComponent) { 5121 -> 1f / 255; 5123 -> 1f / 65535; else -> 1f }
                        for (i in 0 until positionsSpan.count) {
                            val weights = FloatArray(4)
                            val jointIDs = IntArray(4)
                            for (k in 0..3) {
                                val jointAt = jointsSpan.start + i * jointsSpan.stride + k * (if (jointsSpan.component == 5121) 1 else 2)
                                jointIDs[k] = if (jointsSpan.component == 5121) (bytes[jointAt].toInt() and 255)
                                else (bytes[jointAt].toInt() and 255) or ((bytes[jointAt + 1].toInt() and 255) shl 8)
                                weights[k] = when (weightComponent) {
                                    5126 -> float(weightsSpan.start + i * weightsSpan.stride + k * 4)
                                    5121 -> (bytes[weightsSpan.start + i * weightsSpan.stride + k].toInt() and 255) * weightScale
                                    else -> {
                                        val at = weightsSpan.start + i * weightsSpan.stride + k * 2
                                        ((bytes[at].toInt() and 255) or ((bytes[at + 1].toInt() and 255) shl 8)) * weightScale
                                    }
                                }
                            }
                            val sum = weights.sum()
                            if (weights.any { !it.isFinite() || it < 0 } || !sum.isFinite()) fail(CustomCreatureIssue.malformed)
                            if (sum <= 0.000001f) continue
                            val px = positions[i * 3]; val py = positions[i * 3 + 1]; val pz = positions[i * 3 + 2]
                            val n0 = sourceNormals?.get(i * 3) ?: 0f
                            val n1 = sourceNormals?.get(i * 3 + 1) ?: 0f
                            val n2 = sourceNormals?.get(i * 3 + 2) ?: 0f
                            var x = 0f; var y = 0f; var z = 0f
                            var nx = 0f; var ny = 0f; var nz = 0f
                            for (k in 0..3) {
                                if (weights[k] <= 0f) continue
                                val j = jointIDs[k]
                                if (j >= matrices.size) fail(CustomCreatureIssue.malformed)
                                val m = matrices[j]
                                val w = weights[k] / sum
                                x += w * (m[0] * px + m[4] * py + m[8] * pz + m[12])
                                y += w * (m[1] * px + m[5] * py + m[9] * pz + m[13])
                                z += w * (m[2] * px + m[6] * py + m[10] * pz + m[14])
                                nx += w * (m[0] * n0 + m[4] * n1 + m[8] * n2)
                                ny += w * (m[1] * n0 + m[5] * n1 + m[9] * n2)
                                nz += w * (m[2] * n0 + m[6] * n1 + m[10] * n2)
                            }
                            positions[i * 3] = x; positions[i * 3 + 1] = y; positions[i * 3 + 2] = z
                            outputNormals?.let { it[i * 3] = nx; it[i * 3 + 1] = ny; it[i * 3 + 2] = nz }
                        }
                    } else {
                        for (i in 0 until positionsSpan.count) {
                            val px = positions[i * 3]; val py = positions[i * 3 + 1]; val pz = positions[i * 3 + 2]
                            positions[i * 3] = nodeWorld[0] * px + nodeWorld[4] * py + nodeWorld[8] * pz + nodeWorld[12]
                            positions[i * 3 + 1] = nodeWorld[1] * px + nodeWorld[5] * py + nodeWorld[9] * pz + nodeWorld[13]
                            positions[i * 3 + 2] = nodeWorld[2] * px + nodeWorld[6] * py + nodeWorld[10] * pz + nodeWorld[14]
                            sourceNormals?.let { n ->
                                val n0 = n[i * 3]; val n1 = n[i * 3 + 1]; val n2 = n[i * 3 + 2]
                                outputNormals?.let { o ->
                                    o[i * 3] = nodeWorld[0] * n0 + nodeWorld[4] * n1 + nodeWorld[8] * n2
                                    o[i * 3 + 1] = nodeWorld[1] * n0 + nodeWorld[5] * n1 + nodeWorld[9] * n2
                                    o[i * 3 + 2] = nodeWorld[2] * n0 + nodeWorld[6] * n1 + nodeWorld[10] * n2
                                }
                            }
                        }
                    }
                    outputNormals?.let { normals ->
                        var index = 0
                        while (index < normals.size) {
                            val length = kotlin.math.sqrt(normals[index] * normals[index] + normals[index + 1] * normals[index + 1] + normals[index + 2] * normals[index + 2])
                            if (length > 0.000001f && length.isFinite()) {
                                normals[index] /= length; normals[index + 1] /= length; normals[index + 2] /= length
                            } else {
                                normals[index] = 0f; normals[index + 1] = 1f; normals[index + 2] = 0f
                            }
                            index += 3
                        }
                    }
                    totalVertices += positionsSpan.count

                    val indices: IntArray
                    val indexAccessor = prim["indices"]
                    if (indexAccessor != null) {
                        val indexSpan = span(indexAccessor, "SCALAR", 1, listOf(5121, 5123, 5125))
                        if (indexSpan.count % 3 != 0 || totalIndices + indexSpan.count > CustomCreaturePreflight.MAX_INDICES) {
                            fail(CustomCreatureIssue.modelTooComplex)
                        }
                        note(indexSpan.start, indexSpan.start + (indexSpan.count - 1) * indexSpan.stride + indexSpan.stride)
                        indices = IntArray(indexSpan.count) { i ->
                            val at = indexSpan.start + i * indexSpan.stride
                            val value = when (indexSpan.component) {
                                5121 -> bytes[at].toInt() and 255
                                5123 -> (bytes[at].toInt() and 255) or ((bytes[at + 1].toInt() and 255) shl 8)
                                else -> u32(at)
                            }
                            if (value >= positionsSpan.count) fail(CustomCreatureIssue.malformed)
                            value
                        }
                    } else {
                        if (positionsSpan.count % 3 != 0) fail(CustomCreatureIssue.malformed)
                        indices = IntArray(positionsSpan.count) { it }
                    }
                    totalIndices += indices.size

                    var baseColor = doubleArrayOf(.04, .62, .58, 1.0)
                    var metallic = .08
                    var roughness = .58
                    var uv: FloatArray? = null
                    var png: ByteArray? = null
                    var doubleSided = false
                    val materialValue = prim["material"]
                    if (materialValue != null) {
                        val index = int(materialValue)
                        if (index >= materials.size) fail(CustomCreatureIssue.malformed)
                        val material = dict(materials[index])
                        (material["alphaMode"] as? String)?.let {
                            if (it != "OPAQUE" && it != "MASK") fail(CustomCreatureIssue.textureUnsupported)
                        }
                        doubleSided = material["doubleSided"] as? Boolean ?: false
                        val pbr = material["pbrMetallicRoughness"]?.let { dict(it) }
                        if (pbr != null) {
                            (pbr["baseColorFactor"] as? List<*>)?.let { raw ->
                                if (raw.size != 4) fail(CustomCreatureIssue.malformed)
                                baseColor = DoubleArray(4) { unit(raw[it]) }
                                baseColor[3] = 1.0
                            }
                            pbr["metallicFactor"]?.let { metallic = unit(it) }
                            pbr["roughnessFactor"]?.let { roughness = unit(it) }
                            val texture = pbr["baseColorTexture"]?.let { dict(it) }
                            if (texture != null) {
                                texture["texCoord"]?.let { if (int(it) != 0) fail(CustomCreatureIssue.textureUnsupported) }
                                val textureIndex = int(texture["index"])
                                if (textureIndex >= textures.size) fail(CustomCreatureIssue.textureUnsupported)
                                val textureItem = dict(textures[textureIndex])
                                png = embeddedPNG(int(textureItem["source"]))
                            }
                        }
                    }
                    if (png != null) {
                        val uvAccessor = attrs["TEXCOORD_0"] ?: fail(CustomCreatureIssue.textureUnsupported)
                        val uvSpan = span(uvAccessor, "VEC2", 2, listOf(5126))
                        if (uvSpan.count != positionsSpan.count) fail(CustomCreatureIssue.malformed)
                        note(uvSpan.start, uvSpan.start + (uvSpan.count - 1) * uvSpan.stride + uvSpan.stride)
                        uv = FloatArray(uvSpan.count * 2) { i ->
                            val value = float(uvSpan.start + (i / 2) * uvSpan.stride + (i % 2) * 4)
                            if (!value.isFinite() || value < -0.25f || value > 1.25f) fail(CustomCreatureIssue.malformed)
                            value.coerceIn(0f, 1f)
                        }
                    }
                    parts.add(CustomMeshPart(positions, indices, baseColor, metallic, roughness, uv, png,
                        sourceNormals?.let { outputNormals }, doubleSided))
                }
            }
            if (parts.isEmpty()) fail(CustomCreatureIssue.malformed)
            return CustomStaticMesh(parts)
        }
    }

    /**
     * A GLB rebuilt from the validated numbers only: one primitive and one material per part,
     * with each part's own base colour / PNG. Filament sees no foreign JSON, no unknown chunk and
     * no accessor it did not get from here.
     */
    fun canonicalGLB(sanitizedPNGs: List<ByteArray?>? = null): ByteBuffer {
        if (sanitizedPNGs != null) require(sanitizedPNGs.size == parts.size)
        val chunks = ByteArrayOutputStream()
        val views = ArrayList<String>()
        val accessors = ArrayList<String>()
        val primitives = ArrayList<String>()
        val materials = ArrayList<String>()
        val images = ArrayList<String>()
        val textures = ArrayList<String>()

        for ((partIndex, part) in parts.withIndex()) {
            val count = part.vertexCount
            // No.026-E: keep the authored normal when the file had one; the winding-based build
            // below is the fallback for meshes without NORMAL.
            val normals = part.normals?.takeIf { it.size == part.positions.size }?.copyOf() ?: FloatArray(part.positions.size)
            if (part.normals == null) for (i in part.indices.indices step 3) {
                val a = part.indices[i] * 3; val b = part.indices[i + 1] * 3; val c = part.indices[i + 2] * 3
                val ux = part.positions[b] - part.positions[a]; val uy = part.positions[b + 1] - part.positions[a + 1]; val uz = part.positions[b + 2] - part.positions[a + 2]
                val vx = part.positions[c] - part.positions[a]; val vy = part.positions[c + 1] - part.positions[a + 1]; val vz = part.positions[c + 2] - part.positions[a + 2]
                val x = uy * vz - uz * vy; val y = uz * vx - ux * vz; val z = ux * vy - uy * vx
                for (j in intArrayOf(a, b, c)) { normals[j] += x; normals[j + 1] += y; normals[j + 2] += z }
            }
            if (part.normals == null) for (i in normals.indices step 3) {
                val x = normals[i]; val y = normals[i + 1]; val z = normals[i + 2]
                val d = kotlin.math.sqrt(x * x + y * y + z * z)
                if (d > 1e-6f && d.isFinite()) { normals[i] = x / d; normals[i + 1] = y / d; normals[i + 2] = z / d }
                else { normals[i] = 0f; normals[i + 1] = 1f; normals[i + 2] = 0f }
            }
            val lo = floatArrayOf(Float.POSITIVE_INFINITY, Float.POSITIVE_INFINITY, Float.POSITIVE_INFINITY)
            val hi = floatArrayOf(Float.NEGATIVE_INFINITY, Float.NEGATIVE_INFINITY, Float.NEGATIVE_INFINITY)
            for (i in part.positions.indices) { lo[i % 3] = minOf(lo[i % 3], part.positions[i]); hi[i % 3] = maxOf(hi[i % 3], part.positions[i]) }

            val pBytes = part.positions.size * 4
            val iBytes = part.indices.size * 4
            val nBytes = normals.size * 4
            val uvBytes = (part.uv?.size ?: 0) * 4
            val png = if (sanitizedPNGs != null) sanitizedPNGs[partIndex] else part.png
            val texBytes = png?.size ?: 0
            val rawTotal = pBytes + iBytes + nBytes + uvBytes + texBytes
            val total = (rawTotal + 3) / 4 * 4
            while (chunks.size() % 4 != 0) chunks.write(0)
            val base = chunks.size()
            val pOff = chunks.size()
            part.positions.forEach { chunks.writeFloatLe(it) }
            val iOff = chunks.size()
            part.indices.forEach { chunks.writeIntLe(it) }
            val nOff = chunks.size()
            normals.forEach { chunks.writeFloatLe(it) }
            val uvOff = chunks.size()
            part.uv?.forEach { chunks.writeFloatLe(it) }
            val texOff = chunks.size()
            png?.let { chunks.write(it) }
            while (chunks.size() < base + total) chunks.write(0)

            val posView = views.size
            views.add("{\"buffer\":0,\"byteOffset\":$pOff,\"byteLength\":$pBytes,\"target\":34962}")
            val idxView = views.size
            views.add("{\"buffer\":0,\"byteOffset\":$iOff,\"byteLength\":$iBytes,\"target\":34963}")
            val nrmView = views.size
            views.add("{\"buffer\":0,\"byteOffset\":$nOff,\"byteLength\":$nBytes,\"target\":34962}")
            val posAcc = accessors.size
            accessors.add("{\"bufferView\":$posView,\"componentType\":5126,\"count\":$count,\"type\":\"VEC3\",\"min\":[${lo.joinToString(",")}],\"max\":[${hi.joinToString(",")}]}")
            val idxAcc = accessors.size
            accessors.add("{\"bufferView\":$idxView,\"componentType\":5125,\"count\":${part.indices.size},\"type\":\"SCALAR\"}")
            val nrmAcc = accessors.size
            accessors.add("{\"bufferView\":$nrmView,\"componentType\":5126,\"count\":$count,\"type\":\"VEC3\"}")
            var uvAcc = -1
            if (part.uv != null) {
                val uvView = views.size
                views.add("{\"buffer\":0,\"byteOffset\":$uvOff,\"byteLength\":$uvBytes,\"target\":34962}")
                uvAcc = accessors.size
                accessors.add("{\"bufferView\":$uvView,\"componentType\":5126,\"count\":$count,\"type\":\"VEC2\"}")
            }
            var textureJson = ""
            if (png != null && uvAcc >= 0) {
                val texView = views.size
                views.add("{\"buffer\":0,\"byteOffset\":$texOff,\"byteLength\":$texBytes}")
                val image = images.size
                images.add("{\"bufferView\":$texView,\"mimeType\":\"image/png\"}")
                val texture = textures.size
                textures.add("{\"source\":$image,\"sampler\":0}")
                textureJson = ",\"baseColorTexture\":{\"index\":$texture,\"texCoord\":0}"
            }
            val material = materials.size
            materials.add("{\"pbrMetallicRoughness\":{\"baseColorFactor\":[${part.baseColor.joinToString(",")}],\"metallicFactor\":${part.metallic},\"roughnessFactor\":${part.roughness}$textureJson}" +
                (if (part.doubleSided) ",\"doubleSided\":true" else "") + "}")
            val attributes = "{\"POSITION\":$posAcc,\"NORMAL\":$nrmAcc" + (if (uvAcc >= 0) ",\"TEXCOORD_0\":$uvAcc" else "") + "}"
            primitives.add("{\"attributes\":$attributes,\"indices\":$idxAcc,\"material\":$material}")
        }

        val json = "{\"asset\":{\"version\":\"2.0\"},\"scene\":0,\"scenes\":[{\"nodes\":[0]}]," +
            "\"nodes\":[{\"mesh\":0}],\"meshes\":[{\"primitives\":[${primitives.joinToString(",")}]}]," +
            "\"materials\":[${materials.joinToString(",")}]" +
            (if (images.isEmpty()) "" else ",\"images\":[${images.joinToString(",")}],\"samplers\":[{\"wrapS\":33071,\"wrapT\":33071}],\"textures\":[${textures.joinToString(",")}]") +
            ",\"buffers\":[{\"byteLength\":${chunks.size()}}],\"bufferViews\":[${views.joinToString(",")}]," +
            "\"accessors\":[${accessors.joinToString(",")}]}"
        val jsonBytes = json.toByteArray(Charsets.UTF_8)
        val padded = (jsonBytes.size + 3) / 4 * 4
        val out = ByteBuffer.allocateDirect(12 + 8 + padded + 8 + chunks.size()).order(ByteOrder.LITTLE_ENDIAN)
        out.putInt(0x46546c67).putInt(2).putInt(out.capacity()).putInt(padded).putInt(0x4e4f534a).put(jsonBytes)
        repeat(padded - jsonBytes.size) { out.put(32.toByte()) }
        out.putInt(chunks.size()).putInt(0x004e4942)
        out.put(chunks.toByteArray())
        out.flip(); return out
    }
}

private fun ByteArrayOutputStream.writeFloatLe(value: Float) {
    val bits = java.lang.Float.floatToIntBits(value)
    write(bits and 255); write((bits shr 8) and 255); write((bits shr 16) and 255); write((bits shr 24) and 255)
}
private fun ByteArrayOutputStream.writeIntLe(value: Int) {
    write(value and 255); write((value shr 8) and 255); write((value shr 16) and 255); write((value shr 24) and 255)
}
