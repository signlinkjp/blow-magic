import Foundation

// No.025-B: the import profile, exercised on the real fixture bytes.
//
//   swiftc CustomCreaturePreflight.swift CustomStaticMesh.swift tests/custom_import/main.swift
//
// Prints one JSON line per fixture (and per extra case) so the Kotlin harness can be compared
// number for number by tests/custom_import_parity.py.

struct Report: Codable {
    let name: String
    let issue: String?
    let vertices: Int?
    let triangles: Int?
    let bounds: [Float]?
    /// No.026-E: parts that kept their authored normal / their double-sided flag.
    let normals: Int?
    let doubleSided: Int?
}

func emit(_ report: Report) {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    let data = (try? encoder.encode(report)) ?? Data()
    print("RESULT " + String(data: data, encoding: .utf8)!)
}

func describe(_ name: String, _ data: Data) {
    let issue = CustomCreaturePreflight.diagnose(data)
    if issue != nil {
        emit(Report(name: name, issue: issue!.rawValue, vertices: nil, triangles: nil, bounds: nil, normals: nil, doubleSided: nil))
        return
    }
    do {
        let mesh = try CustomStaticMesh.decode(data)
        var lo = [Float.infinity, Float.infinity, Float.infinity]
        var hi = [-Float.infinity, -Float.infinity, -Float.infinity]
        for i in stride(from: 0, to: mesh.positions.count, by: 3) {
            for k in 0..<3 {
                lo[k] = min(lo[k], mesh.positions[i + k])
                hi[k] = max(hi[k], mesh.positions[i + k])
            }
        }
        let bounds: [Float] = (mesh.positions.isEmpty ? [0, 0, 0, 0, 0, 0] : [lo[0], lo[1], lo[2], hi[0], hi[1], hi[2]])
            .map { Float((Double($0) * 1000).rounded() / 1000) }
        let normals = mesh.parts.filter { $0.normals != nil }.reduce(0) { $0 + $1.vertexCount }
        let doubleSided = mesh.parts.filter { $0.doubleSided }.count
        emit(Report(name: name, issue: nil, vertices: mesh.positions.count / 3,
                    triangles: mesh.indices.count / 3, bounds: bounds,
                    normals: normals, doubleSided: doubleSided))
    } catch {
        let issue = (error as? CustomStaticMesh.Failure)
        var code = "decodeFailed"
        if case .issue(let reason)? = issue { code = reason.rawValue }
        emit(Report(name: name, issue: code, vertices: nil, triangles: nil, bounds: nil, normals: nil, doubleSided: nil))
    }
}

let directory = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "tests/fixtures/custom"
let url = URL(fileURLWithPath: directory)
let files = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil))?
    .filter { $0.pathExtension == "glb" }
    .sorted { $0.lastPathComponent < $1.lastPathComponent } ?? []
for file in files {
    guard let data = try? Data(contentsOf: file) else { continue }
    describe(file.lastPathComponent, data)
}

// the single slot: save, load, delete, and refuse an out-of-range asset
let slot = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("custom-slot-\(UUID().uuidString)")
try? FileManager.default.createDirectory(at: slot, withIntermediateDirectories: true)
var slotOk = false
if let glb = files.first(where: { $0.lastPathComponent == "static-uv-texture.glb" }), let bytes = try? Data(contentsOf: glb) {
    let item = CustomSavedAsset(bytes: bytes, glb: true, anchor: [0.5, 0.65, 0.5], scale: 0.65)
    let bad = CustomSavedAsset(bytes: bytes, glb: true, anchor: [1.5, 0.65, 0.5], scale: 0.65)
    slotOk = item.valid && !bad.valid
    try? item.save(into: slot)
    if let loaded = try? CustomSavedAsset.load(from: slot) { slotOk = slotOk && loaded.bytes == item.bytes && loaded.glb }
    try? CustomSavedAsset.delete(in: slot)
    if FileManager.default.fileExists(atPath: try! CustomSavedAsset.url(in: slot).path) { slotOk = false }
    slotOk = slotOk && ((try? CustomSavedAsset.load(from: slot)) == nil)
}
print("RESULT " + #"{"name":"single-slot","issue":\#(slotOk ? "null" : "\"slotFailed\"")}"#)
try? FileManager.default.removeItem(at: slot)

// the 30 MB + 1 byte case is made here instead of being stored in the repository
describe("generated-oversize-30mb.glb", Data(count: 30 * 1024 * 1024 + 1))
// a real file that is inside the profile must also survive a second decode with the same answer
if let first = files.first(where: { $0.lastPathComponent == "static-normals-typical.glb" }),
   let data = try? Data(contentsOf: first) {
    let a = try? CustomStaticMesh.decode(data)
    let b = try? CustomStaticMesh.decode(data)
    print("RESULT " + #"{"deterministic":\#(a != nil && b != nil && a!.positions == b!.positions),"name":"repeat-decode"}"#)
}
