import Foundation
import CoreFoundation

// No.023-B / No.025-B / No.026-E: container preflight and the user-facing reason table.
//
// The importer is shipped now, so a failing file has to say *why* it failed instead of
// "File not imported". `diagnose` is the single place that decides the reason code for both
// platforms (tests/fixtures/custom/manifest.json); `checkGLB` stays the container-only gate the
// No.023-B tests were written against. Neither function is permission to render the file: the
// strict decoder in CustomStaticMesh.swift still rebuilds every number it uses.
//
// No.026-E widened the profile to what a character export actually is — a node tree, several
// primitives and materials, a skinned mesh and animation clips — so `rigged`, `animated` and the
// multiple-node/mesh/primitive reasons are gone; what is left is the size and structure a phone
// can draw. An animated model is shown at the first frame of its first clip (see
// CustomStaticMesh.swift), and the model is saved and restored as the original file.
enum CustomCreatureIssue: String, Error, CaseIterable {
    case emptyFile
    case tooLarge
    case notGLB
    case corruptContainer
    case badJSON
    case versionUnsupported
    case malformed
    case compressed
    case externalResource
    case textureTooLarge
    case textureUnsupported
    case imageUnsupported
    case modelTooComplex

    /// Japanese source text; the UI runs it through `tr()` so all 12 languages carry it.
    var message: String {
        switch self {
        case .emptyFile:      return "ファイルが空です"
        case .tooLarge:       return "30MBを超えています。30MB以下のGLBを選んでください"
        case .notGLB:         return "GLBファイルではありません。拡張子.glbのファイルを選んでください"
        case .corruptContainer: return "ファイルが壊れています。書き出し直してください"
        case .badJSON:        return "GLBの中身を読み取れません。壊れているか、別の形式です"
        case .versionUnsupported: return "glTF 2.0のGLBだけに対応しています"
        case .malformed:      return "3Dデータの構成が対応していません。書き出し直してください"
        case .compressed:     return "圧縮（Dracoなど）されたGLBは未対応です。非圧縮で書き出してください"
        case .externalResource: return "外部ファイルを参照するGLBは未対応です。テクスチャを埋め込んで書き出してください"
        case .textureTooLarge: return "テクスチャが大きすぎます。2048px以下のPNGにしてください"
        case .textureUnsupported: return "テクスチャはPNGに対応しています。JPEGなどはPNGに変換してください"
        case .imageUnsupported: return "画像を読み込めません。PNGかJPEGを選んでください"
        case .modelTooComplex: return "データが大きすぎます。頂点30万・三角形40万・ボーン128本以下にしてください"
        }
    }
}

enum CustomCreaturePreflight {
    static let maxBytes = 30 * 1024 * 1024
    static let maxJSON = 4 * 1024 * 1024
    static let maxVertices = 300_000
    static let maxIndices = 1_200_000
    static let maxImageBytes = 8 * 1024 * 1024
    static let maxNodes = 256
    static let maxJoints = 128
    static let maxParts = 64
    enum Failure: Error { case size, header, chunk, json }

    /// Container-only gate (No.023-B): size, header, chunk walk and a parseable JSON chunk.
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

    /// The reason the file cannot be imported, or nil when it is inside the supported profile.
    /// The container reasons are answered before the decoder runs; the structural ones are the
    /// decoder's own, so the two platforms cannot drift apart on which file is refused.
    static func diagnose(_ data: Data) -> CustomCreatureIssue? {
        if data.isEmpty { return .emptyFile }
        if data.count > maxBytes { return .tooLarge }
        guard data.count >= 12 else { return .notGLB }
        let b = [UInt8](data)
        func u32(_ i: Int) -> Int { Int(b[i]) | Int(b[i+1]) << 8 | Int(b[i+2]) << 16 | Int(b[i+3]) << 24 }
        guard u32(0) == 0x46546c67 else { return .notGLB }
        guard u32(4) == 2 else { return .versionUnsupported }
        guard u32(8) == b.count else { return .corruptContainer }
        guard data.count >= 20 else { return .corruptContainer }
        let jsonLength = u32(12)
        guard jsonLength > 0, jsonLength <= maxJSON, 20+jsonLength <= b.count, u32(16) == 0x4e4f534a else {
            return .corruptContainer
        }
        let afterJSON = 20 + jsonLength
        guard b.count-afterJSON == 0 || b.count-afterJSON >= 8 else { return .corruptContainer }
        if b.count-afterJSON >= 8 {
            let length = u32(afterJSON), kind = u32(afterJSON+4)
            guard kind == 0x004e4942, length > 0, length % 4 == 0, afterJSON+8+length == b.count else {
                return .corruptContainer
            }
        }
        guard let root = jsonObject(data) else { return .badJSON }
        guard (root["asset"] as? [String:Any])?["version"] as? String == "2.0" else { return .versionUnsupported }
        if let required = root["extensionsRequired"] as? [Any], !required.isEmpty { return .compressed }
        if let used = root["extensionsUsed"] as? [Any], !used.isEmpty { return .compressed }
        if let buffers = root["buffers"] as? [[String:Any]] {
            if buffers.count != 1 { return .malformed }
            if buffers[0]["uri"] != nil { return .externalResource }
        } else {
            return .malformed
        }
        do {
            _ = try CustomStaticMesh.decode(data)
            return nil
        } catch let error as CustomStaticMesh.Failure {
            if case .issue(let reason) = error { return reason }
            return .malformed
        } catch {
            return .malformed
        }
    }

    // ------------------------------------------------------------------ helpers

    private static func jsonObject(_ data: Data) -> [String:Any]? {
        guard data.count >= 20 else { return nil }
        let b = [UInt8](data)
        func u32(_ i: Int) -> Int { Int(b[i]) | Int(b[i+1]) << 8 | Int(b[i+2]) << 16 | Int(b[i+3]) << 24 }
        let length = u32(12)
        guard length > 0, length <= maxJSON, 20+length <= b.count else { return nil }
        return (try? JSONSerialization.jsonObject(with: Data(b[20..<20+length]))) as? [String:Any]
    }

    static func pngSize(_ bytes: [UInt8]) -> (Int, Int)? {
        guard bytes.count >= 24, Array(bytes[0..<8]) == [137, 80, 78, 71, 13, 10, 26, 10] else { return nil }
        func be32(_ i: Int) -> Int { Int(bytes[i]) << 24 | Int(bytes[i+1]) << 16 | Int(bytes[i+2]) << 8 | Int(bytes[i+3]) }
        guard be32(8) == 13, Array(bytes[12..<16]) == [73, 72, 68, 82] else { return nil }
        return (be32(16), be32(20))
    }

    /// The bytes of one bufferView, resolved inside the file's BIN chunk.
    static func binarySlice(_ data: Data, _ root: [String:Any], _ viewIndex: Int) -> [UInt8]? {
        guard let views = root["bufferViews"] as? [[String:Any]],
              viewIndex >= 0, viewIndex < views.count else { return nil }
        let view = views[viewIndex]
        let offset = (view["byteOffset"] as? NSNumber)?.intValue ?? 0
        guard let length = (view["byteLength"] as? NSNumber)?.intValue else { return nil }
        let b = [UInt8](data)
        func u32(_ i: Int) -> Int { Int(b[i]) | Int(b[i+1]) << 8 | Int(b[i+2]) << 16 | Int(b[i+3]) << 24 }
        let jsonLength = u32(12)
        let binStart = 20 + jsonLength + 8
        guard binStart <= b.count, offset >= 0, length > 0, binStart+offset+length <= b.count else { return nil }
        return Array(b[binStart+offset..<binStart+offset+length])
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
