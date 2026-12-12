import Foundation

// No.023-B: container preflight only. Never send a passing file to a renderer
// until the JSON schema, accessors, nodes, external URIs and image budgets pass too.
enum CustomCreaturePreflight {
    static let maxBytes = 30 * 1024 * 1024
    static let maxJSON = 4 * 1024 * 1024
    enum Failure: Error { case size, header, chunk, json }
    static func checkGLB(_ bytes: Data) throws {
        guard bytes.count >= 24, bytes.count <= maxBytes else { throw Failure.size }
        let b = [UInt8](bytes)
        func u32(_ i: Int) -> Int {
            Int(b[i]) | Int(b[i+1]) << 8 | Int(b[i+2]) << 16 | Int(b[i+3]) << 24
        }
        guard u32(0) == 0x46546c67, u32(4) == 2, u32(8) == b.count else { throw Failure.header }
        var offset = 12, chunks = 0
        while offset < b.count {
            guard b.count-offset >= 8 else { throw Failure.chunk }
            let length = u32(offset), kind = u32(offset+4)
            offset += 8
            guard length > 0, length % 4 == 0, length <= b.count-offset else { throw Failure.chunk }
            if chunks == 0 {
                guard kind == 0x4e4f534a, length <= maxJSON else { throw Failure.json }
                let json = Data(b[offset..<offset+length])
                guard let root = try? JSONSerialization.jsonObject(with:json) as? [String:Any],
                      let asset = root["asset"] as? [String:Any], asset["version"] as? String == "2.0" else { throw Failure.json }
            } else {
                guard chunks == 1, kind == 0x004e4942 else { throw Failure.chunk }
            }
            chunks += 1; offset += length
        }
        guard chunks > 0, offset == b.count else { throw Failure.chunk }
    }
}

struct CustomCreatureDescriptor: Codable {
    enum Kind: String, Codable { case static3D, rigged3D, image2D }
    let id: UUID
    let kind: Kind
    let scale: Double
    // Anchor is model-local for 3D, normalized UV with z=0 for image2D.
    let anchor: [Double]
    let direction: [Double]
    let jawNode: String?
    var isValid: Bool {
        guard scale.isFinite, (0.05...10).contains(scale), anchor.count == 3, direction.count == 3,
              anchor.allSatisfy({ $0.isFinite && abs($0) <= 10000 }),
              direction.allSatisfy({ $0.isFinite && abs($0) <= 1 }),
              direction.reduce(0, { $0 + $1*$1 }) > 0.000001 else { return false }
        if kind == .image2D { return (0...1).contains(anchor[0]) && (0...1).contains(anchor[1]) && anchor[2] == 0 && jawNode == nil }
        if kind == .static3D { return jawNode == nil }
        return jawNode.map { !$0.isEmpty && $0.utf8.count <= 256 } ?? true
    }
}
