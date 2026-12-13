package jp.signlink.blowmagic

// No.025-B: the same fixture set through the Android decoder, printing the same lines as
// tests/custom_import/main.swift so tests/custom_import_parity.py can compare both.
//
//   kotlinc CustomJson.kt CustomCreaturePreflight.kt CustomStaticMesh.kt tests/custom_import/main.kt

import java.io.File
import kotlin.math.round

private fun out(name: String, issue: String?, vertices: Int?, triangles: Int?, bounds: List<Float>?, normals: Int? = null, doubleSided: Int? = null) {
    val fields = mutableListOf("\"name\":\"$name\"")
    fields += if (issue != null) "\"issue\":\"$issue\"" else "\"issue\":null"
    if (vertices != null) fields += "\"vertices\":$vertices"
    if (triangles != null) fields += "\"triangles\":$triangles"
    if (bounds != null) fields += "\"bounds\":[" + bounds.joinToString(",") { it.toString() } + "]"
    if (normals != null) fields += "\"normals\":$normals"
    if (doubleSided != null) fields += "\"doubleSided\":$doubleSided"
    println("RESULT {" + fields.joinToString(",") + "}")
}

private fun describe(name: String, bytes: ByteArray) {
    val issue = CustomCreaturePreflight.diagnose(bytes)
    if (issue != null) { out(name, issue.code, null, null, null); return }
    val mesh = runCatching { CustomStaticMesh.decodeOrThrow(bytes) }
    mesh.fold(
        onSuccess = { m ->
            val lo = FloatArray(3) { Float.POSITIVE_INFINITY }
            val hi = FloatArray(3) { Float.NEGATIVE_INFINITY }
            var i = 0
            while (i < m.positions.size) {
                for (k in 0..2) {
                    lo[k] = minOf(lo[k], m.positions[i + k]); hi[k] = maxOf(hi[k], m.positions[i + k])
                }
                i += 3
            }
            val bounds = if (m.positions.isEmpty()) listOf(0f, 0f, 0f, 0f, 0f, 0f)
            else listOf(lo[0], lo[1], lo[2], hi[0], hi[1], hi[2]).map { (round(it * 100) / 100).toFloat() }
            out(name, null, m.positions.size / 3, m.indices.size / 3, bounds,
                m.parts.filter { it.normals != null }.sumOf { it.vertexCount },
                m.parts.count { it.doubleSided })
        },
        onFailure = { error ->
            val code = (error as? CustomImportException)?.issue?.code ?: "decodeFailed"
            out(name, code, null, null, null)
        },
    )
}

fun main(args: Array<String>) {
    val directory = File(if (args.isNotEmpty()) args[0] else "tests/fixtures/custom")
    directory.listFiles { file -> file.extension == "glb" }?.sortedBy { it.name }?.forEach { file ->
        describe(file.name, file.readBytes())
    }
    // the 30 MB + 1 byte case is made here instead of being stored in the repository
    describe("generated-oversize-30mb.glb", ByteArray(30 * 1024 * 1024 + 1))
    directory.listFiles { file -> file.name == "static-normals-typical.glb" }?.firstOrNull()?.let { file ->
        val bytes = file.readBytes()
        val a = CustomStaticMesh.decode(bytes)
        val b = CustomStaticMesh.decode(bytes)
        println("RESULT {\"deterministic\":${a != null && b != null && a.positions.contentEquals(b.positions)},\"name\":\"repeat-decode\"}")
    }
}
