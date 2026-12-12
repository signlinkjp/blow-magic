import Foundation
import CoreFoundation

// No.023-B / No.025-B: container preflight and the user-facing reason table.
//
// The importer is shipped now, so a failing file has to say *why* it failed instead of
// "File not imported". `diagnose` is the single place that decides the reason code for both
// platforms (tests/fixtures/custom/manifest.json); `checkGLB` stays the container-only gate the
// No.023-B tests were written against. Neither function is permission to render the file: the
// strict decoder in CustomStaticMesh.swift still rebuilds every number it uses.
enum CustomCreatureIssue: String, Error, CaseIterable {
    case emptyFile
    case tooLarge
    case notGLB
    case corruptContainer
    case badJSON
    case versionUnsupported
    case malformed
    case rigged
    case animated
    case compressed
    case externalResource
    case multipleNodes
    case multipleMeshes
    case multiplePrimitives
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
        case .malformed:      return "3Dデータの構成が対応していません。静的メッシュ1つで書き出してください"
        case .rigged:         return "リグ（骨格）付きモデルは未対応です。リグを外して書き出してください"
        case .animated:       return "アニメーション付きモデルは未対応です。アニメーションを外して書き出してください"
        case .compressed:     return "圧縮（Dracoなど）されたGLBは未対応です。非圧縮で書き出してください"
        case .externalResource: return "外部ファイルを参照するGLBは未対応です。テクスチャを埋め込んで書き出してください"
        case .multipleNodes:  return "パーツが複数あるモデルは未対応です。1つに結合して書き出してください"
        case .multipleMeshes: return "メッシュが複数あるモデルは未対応です。1つに結合して書き出してください"
        case .multiplePrimitives: return "マテリアルが複数あるモデルは未対応です。マテリアルを1つにまとめてください"
        case .textureTooLarge: return "テクスチャが大きすぎます。2048px以下のPNGにしてください"
        case .textureUnsupported: return "テクスチャはPNG1枚だけに対応しています。JPEGなどはPNGに変換してください"
        case .imageUnsupported: return "画像を読み込めません。PNGかJPEGを選んでください"
        case .modelTooComplex: return "ポリゴン数が多すぎます。頂点20万・三角形40万以下にしてください"
        }
    }
}

enum CustomCreaturePreflight {
    static let maxBytes = 30 * 1024 * 1024
    static let maxJSON = 4 * 1024 * 1024
    static let maxVertices = 200_000
    static let maxIndices = 1_200_000
    static let maxImageBytes = 8 * 1024 * 1024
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
    /// The order is part of the contract: every fixture in tests/fixtures/custom expects exactly
    /// one code, and tests/custom_import_parity.py compares it with the Android answer.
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
        if let skins = root["skins"] as? [Any], !skins.isEmpty { return .rigged }
        if let animations = root["animations"] as? [Any], !animations.isEmpty { return .animated }
        guard let nodes = root["nodes"] as? [[String:Any]], !nodes.isEmpty else { return .malformed }
        if nodes.count > 1 { return .multipleNodes }
        if let attributes = firstAttributes(root),
           attributes["JOINTS_0"] != nil || attributes["WEIGHTS_0"] != nil { return .rigged }
        if nodes[0]["children"] != nil || nodes[0]["matrix"] != nil || nodes[0]["mesh"] == nil { return .malformed }
        guard let meshes = root["meshes"] as? [[String:Any]], !meshes.isEmpty else { return .malformed }
        if meshes.count > 1 { return .multipleMeshes }
        guard let primitives = meshes[0]["primitives"] as? [[String:Any]], !primitives.isEmpty else { return .malformed }
        if primitives.count > 1 { return .multiplePrimitives }
        if let count = accessorCount(root, primitives[0]["attributes"] as? [String:Any], key: "POSITION"),
           count > maxVertices { return .modelTooComplex }
        if let indices = primitives[0]["indices"] as? NSNumber, CFGetTypeID(indices) != CFBooleanGetTypeID(),
           let accessors = root["accessors"] as? [[String:Any]],
           indices.intValue >= 0, indices.intValue < accessors.count,
           let count = accessors[indices.intValue]["count"] as? NSNumber, count.intValue > maxIndices {
            return .modelTooComplex
        }
        return textureIssue(data, root, primitives[0])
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

    private static func firstAttributes(_ root: [String:Any]) -> [String:Any]? {
        guard let meshes = root["meshes"] as? [[String:Any]], let first = meshes.first,
              let primitives = first["primitives"] as? [[String:Any]],
              let attributes = primitives.first?["attributes"] as? [String:Any] else { return nil }
        return attributes
    }

    private static func accessorCount(_ root: [String:Any], _ attributes: [String:Any]?, key: String) -> Int? {
        guard let index = attributes?[key] as? NSNumber, CFGetTypeID(index) != CFBooleanGetTypeID(),
              let accessors = root["accessors"] as? [[String:Any]],
              index.intValue >= 0, index.intValue < accessors.count,
              let count = accessors[index.intValue]["count"] as? NSNumber else { return nil }
        return count.intValue
    }

    /// The base-colour texture is the only image the renderer reads, so it is the only one that
    /// can fail the import: one embedded PNG, at most 2048 px and 8 MB.
    private static func textureIssue(_ data: Data, _ root: [String:Any], _ primitive: [String:Any]) -> CustomCreatureIssue? {
        guard let materialIndex = primitive["material"] as? NSNumber,
              let materials = root["materials"] as? [[String:Any]],
              materialIndex.intValue >= 0, materialIndex.intValue < materials.count,
              let pbr = materials[materialIndex.intValue]["pbrMetallicRoughness"] as? [String:Any],
              let texture = pbr["baseColorTexture"] as? [String:Any],
              let textureIndex = texture["index"] as? NSNumber,
              let textures = root["textures"] as? [[String:Any]],
              textureIndex.intValue >= 0, textureIndex.intValue < textures.count,
              let source = textures[textureIndex.intValue]["source"] as? NSNumber,
              let images = root["images"] as? [[String:Any]],
              source.intValue >= 0, source.intValue < images.count else { return nil }
        let image = images[source.intValue]
        if image["uri"] != nil { return .externalResource }
        guard image["mimeType"] as? String == "image/png" else { return .textureUnsupported }
        guard let viewIndex = image["bufferView"] as? NSNumber,
              let views = root["bufferViews"] as? [[String:Any]],
              viewIndex.intValue >= 0, viewIndex.intValue < views.count else { return .malformed }
        guard let bytes = binarySlice(data, root, viewIndex.intValue), let size = pngSize(bytes) else {
            return .textureUnsupported
        }
        guard bytes.count <= maxImageBytes, (1...2048).contains(size.0), (1...2048).contains(size.1) else {
            return .textureTooLarge
        }
        return nil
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
