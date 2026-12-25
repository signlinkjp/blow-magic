import Foundation

/// Static description of a creature: which bones carry the jaw and head, and the measured
/// offsets that locate the mouth and the aim direction. These numbers come from
/// `tools/lab/measure_creature.py` and are identical to the Kotlin `CreatureLabRig` values,
/// so Android and iOS render the same mouth point from the same data.
///
/// No.043: the lip points are the FRONT edge of the lips (the mouth tip, 口先) measured from
/// the shipped GLB vertices (`scratch` measurement: front-most lower edge of the upper jaw and
/// front-most upper edge of the lower jaw, on the lateral centre line). The build-25 values
/// sat deeper in the mouth, so with the jaw wide open (breath) the socket slid back into the
/// face. `CreatureLabPose.mouthWorld` now weights the upper lip tip 0.75 / lower lip 0.25.
public struct CreatureLabSpec {
    public let key: String
    public let displayName: String
    public let assetName: String
    public let jawBone: String
    public let headBone: String
    public let eyeBones: [String]
    public let jawOpenSign: Double
    public let maxExtraJawDegrees: Double
    public let jawAxis: Vec3
    public let upperLipLocalInHead: Vec3
    public let lowerLipLocalInJaw: Vec3
    public let forwardLocalInHead: Vec3
    public let restMouthWorld: Vec3
    public let neckBones: [String]
    public let tailBones: [String]
    public let wingBones: [String]
    public let preferredAnimation: String

    public static let trex = CreatureLabSpec(
        key: "trex",
        displayName: "T. rex",
        assetName: "models/trex.bmc",
        jawBone: "DEF-jaw",
        headBone: "DEF-head",
        eyeBones: ["DEF-eye.L", "DEF-eye.R"],
        jawOpenSign: -1,
        maxExtraJawDegrees: 40,
        jawAxis: Vec3(1, 0, 0),
        upperLipLocalInHead: Vec3(-0.01011, 0.18516, -0.02010),
        lowerLipLocalInJaw: Vec3(-0.00760, 0.13157, -0.00115),
        forwardLocalInHead: Vec3(-0.05449, 0.99797, -0.03283),
        restMouthWorld: Vec3(-0.07477, 0.31188, 0.48943),
        neckBones: ["DEF-neck.01", "DEF-neck.02", "DEF-neck.03", "DEF-neck.04"],
        tailBones: (1...12).map { String(format: "DEF-tail.%02d", $0) },
        wingBones: [],
        preferredAnimation: "01_Idle"
    )

    public static let fireDragon = CreatureLabSpec(
        key: "fire-dragon",
        displayName: "Fire Dragon",
        assetName: "models/fire-dragon.bmc",
        jawBone: "Jaw",
        headBone: "Head",
        eyeBones: [],
        jawOpenSign: 1,
        maxExtraJawDegrees: 32,
        jawAxis: Vec3(1, 0, 0),
        upperLipLocalInHead: Vec3(-0.00241, -0.16402, 0.60338),
        lowerLipLocalInJaw: Vec3(-0.00435, -0.23364, 0.42262),
        forwardLocalInHead: Vec3(-0.00238, -0.16217, 0.98676),
        restMouthWorld: Vec3(-0.00289, 2.86085, 2.52020),
        neckBones: ["Neck1", "Neck2", "Neck3", "Neck4"],
        tailBones: (1...7).map { "Tail\($0)" },
        wingBones: [
            "Wing_Arm_L", "Wing_Fore_L", "Wing_Hand_L",
            "Wing_Arm_R", "Wing_Fore_R", "Wing_Hand_R",
        ],
        preferredAnimation: "Idle"
    )

    public static let all = [trex, fireDragon]

    public static func named(_ key: String?) -> CreatureLabSpec {
        all.first { $0.key == key } ?? trex
    }
}

/// Reader for the BMC1 container produced by `tools/lab/convert_model.py`.
public final class CreatureModel {

    public struct Node {
        public let name: String
        public let parent: Int
        public let translation: Vec3
        public let rotation: Quat
        public let scale: Vec3
        public var restMatrix: Mat4 { Mat4(translation: translation, rotation: rotation, scale: scale) }
    }

    public struct Primitive {
        public let material: Int
        public let vertexCount: Int
        public let positions: [Float]
        public let normals: [Float]
        public let uvs: [Float]
        /// No.028: per-vertex COLOR_0 (linear RGBA). The bundled dragon carries its colour
        /// scheme here over near-white albedo maps; BMC v1 dropped it and the dragon drew white.
        public let colors: [Float]
        public let joints: [UInt16]
        public let weights: [Float]
        public let indices: [UInt32]
    }

    public struct Mesh {
        public let name: String
        public let node: Int
        public let primitives: [Primitive]
    }

    public struct Material {
        public let name: String
        public let baseColor: [Float]
        public let metallic: Float
        public let roughness: Float
        public let emissive: [Float]
        public let alphaCutoff: Float
        public let baseColorTexture: Int
        public let normalTexture: Int
        public let metallicRoughnessTexture: Int
        public let occlusionTexture: Int
        public let normalScale: Float
        public let occlusionStrength: Float
        public let doubleSided: Bool
        public let alphaMode: Int // 0 opaque, 1 mask, 2 blend
    }

    public struct Texture {
        public let isPNG: Bool
        public let data: Data
    }

    public struct Channel {
        public let node: Int
        public let path: Int // 0 translation, 1 rotation, 2 scale
        public let times: [Float]
        public let values: [Float]
        public let components: Int
    }

    public struct Animation {
        public let name: String
        public let duration: Double
        public let channels: [Channel]
    }

    public private(set) var names: [String] = []
    public private(set) var nodes: [Node] = []
    public private(set) var jointNodes: [Int] = []
    public private(set) var inverseBind: [Double] = []
    public private(set) var meshes: [Mesh] = []
    public private(set) var materials: [Material] = []
    public private(set) var textures: [Texture] = []
    public private(set) var animations: [Animation] = []

    public enum ParseError: Error, CustomStringConvertible {
        case notBMC
        case truncated(String)
        case unsupported(String)
        public var description: String {
            switch self {
            case .notBMC: return "not a BMC1 file"
            case .truncated(let what): return "truncated BMC1 while reading \(what)"
            case .unsupported(let what): return "unsupported BMC1: \(what)"
            }
        }
    }

    private struct Cursor {
        let bytes: [UInt8]
        var offset: Int = 0

        mutating func u8(_ what: String) throws -> UInt8 {
            guard offset + 1 <= bytes.count else { throw ParseError.truncated(what) }
            defer { offset += 1 }
            return bytes[offset]
        }

        mutating func u16(_ what: String) throws -> UInt16 {
            guard offset + 2 <= bytes.count else { throw ParseError.truncated(what) }
            let v = UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
            offset += 2
            return v
        }

        mutating func u32(_ what: String) throws -> UInt32 {
            guard offset + 4 <= bytes.count else { throw ParseError.truncated(what) }
            let v = UInt32(bytes[offset]) | (UInt32(bytes[offset + 1]) << 8)
                | (UInt32(bytes[offset + 2]) << 16) | (UInt32(bytes[offset + 3]) << 24)
            offset += 4
            return v
        }

        mutating func i32(_ what: String) throws -> Int32 {
            Int32(bitPattern: try u32(what))
        }

        mutating func f32(_ what: String) throws -> Float {
            Float(bitPattern: try u32(what))
        }

        mutating func floats(_ count: Int, _ what: String) throws -> [Float] {
            guard count >= 0, offset + count * 4 <= bytes.count else { throw ParseError.truncated(what) }
            var out = [Float](repeating: 0, count: count)
            var o = offset
            for i in 0..<count {
                let bits = UInt32(bytes[o]) | (UInt32(bytes[o + 1]) << 8)
                    | (UInt32(bytes[o + 2]) << 16) | (UInt32(bytes[o + 3]) << 24)
                out[i] = Float(bitPattern: bits)
                o += 4
            }
            offset = o
            return out
        }

        mutating func data(_ count: Int, _ what: String) throws -> Data {
            guard count >= 0, offset + count <= bytes.count else { throw ParseError.truncated(what) }
            let slice = Data(bytes[offset..<(offset + count)])
            offset += count
            return slice
        }
    }

    public init(data: Data) throws {
        var c = Cursor(bytes: [UInt8](data))
        let magic = try c.data(4, "magic")
        guard magic == Data([0x42, 0x4D, 0x43, 0x31]) else { throw ParseError.notBMC }
        let version = try c.u32("version")
        // v1 has no COLOR_0 block; v2 appends 4 floats per vertex after the UVs.
        guard version == 1 || version == 2 else { throw ParseError.unsupported("version \(version)") }

        let nameCount = Int(try c.u32("nameCount"))
        var table: [String] = []
        table.reserveCapacity(nameCount)
        for _ in 0..<nameCount {
            let length = Int(try c.u16("nameLength"))
            let raw = try c.data(length, "name")
            table.append(String(decoding: raw, as: UTF8.self))
        }
        names = table
        func name(_ index: UInt32) -> String {
            let i = Int(index)
            return i >= 0 && i < table.count ? table[i] : ""
        }

        let nodeCount = Int(try c.u32("nodeCount"))
        var parsedNodes: [Node] = []
        parsedNodes.reserveCapacity(nodeCount)
        for _ in 0..<nodeCount {
            let n = Int(try c.u32("nodeName"))
            let parent = Int(try c.i32("nodeParent"))
            let t = try c.floats(3, "nodeTranslation")
            let r = try c.floats(4, "nodeRotation")
            let s = try c.floats(3, "nodeScale")
            parsedNodes.append(Node(
                name: name(UInt32(n)),
                parent: parent,
                translation: Vec3(Double(t[0]), Double(t[1]), Double(t[2])),
                rotation: Quat(Double(r[0]), Double(r[1]), Double(r[2]), Double(r[3])),
                scale: Vec3(Double(s[0]), Double(s[1]), Double(s[2]))
            ))
        }
        nodes = parsedNodes

        let jointCount = Int(try c.u32("jointCount"))
        var joints: [Int] = []
        joints.reserveCapacity(jointCount)
        for _ in 0..<jointCount { joints.append(Int(try c.u32("jointNode"))) }
        jointNodes = joints
        inverseBind = try c.floats(16 * jointCount, "inverseBind").map(Double.init)

        let meshCount = Int(try c.u32("meshCount"))
        var parsedMeshes: [Mesh] = []
        for _ in 0..<meshCount {
            let meshName = name(try c.u32("meshName"))
            let meshNode = Int(try c.u32("meshNode"))
            let primCount = Int(try c.u32("primCount"))
            var prims: [Primitive] = []
            for _ in 0..<primCount {
                let material = Int(try c.u32("primMaterial"))
                let vertexCount = Int(try c.u32("vertexCount"))
                let indexCount = Int(try c.u32("indexCount"))
                let sixteen = try c.u8("indexWidth") == 1
                let positions = try c.floats(3 * vertexCount, "positions")
                let normals = try c.floats(3 * vertexCount, "normals")
                let uvs = try c.floats(2 * vertexCount, "uvs")
                let colors = version >= 2 ? try c.floats(4 * vertexCount, "colors") : [Float]()
                guard c.offset + 8 * vertexCount <= c.bytes.count else { throw ParseError.truncated("joints") }
                var jnt = [UInt16](repeating: 0, count: 4 * vertexCount)
                var o = c.offset
                for i in 0..<(4 * vertexCount) {
                    jnt[i] = UInt16(c.bytes[o]) | (UInt16(c.bytes[o + 1]) << 8)
                    o += 2
                }
                c.offset = o
                let weights = try c.floats(4 * vertexCount, "weights")
                var indices = [UInt32](repeating: 0, count: indexCount)
                if sixteen {
                    guard c.offset + 2 * indexCount <= c.bytes.count else { throw ParseError.truncated("indices16") }
                    o = c.offset
                    for i in 0..<indexCount {
                        indices[i] = UInt32(c.bytes[o]) | (UInt32(c.bytes[o + 1]) << 8)
                        o += 2
                    }
                    c.offset = o
                } else {
                    guard c.offset + 4 * indexCount <= c.bytes.count else { throw ParseError.truncated("indices32") }
                    o = c.offset
                    for i in 0..<indexCount {
                        indices[i] = UInt32(c.bytes[o]) | (UInt32(c.bytes[o + 1]) << 8)
                            | (UInt32(c.bytes[o + 2]) << 16) | (UInt32(c.bytes[o + 3]) << 24)
                        o += 4
                    }
                    c.offset = o
                }
                prims.append(Primitive(
                    material: material,
                    vertexCount: vertexCount,
                    positions: positions,
                    normals: normals,
                    uvs: uvs,
                    colors: colors,
                    joints: jnt,
                    weights: weights,
                    indices: indices
                ))
            }
            parsedMeshes.append(Mesh(name: meshName, node: meshNode, primitives: prims))
        }
        meshes = parsedMeshes

        let materialCount = Int(try c.u32("materialCount"))
        var parsedMaterials: [Material] = []
        for _ in 0..<materialCount {
            let materialName = name(try c.u32("materialName"))
            let base = try c.floats(4, "baseColor")
            let metallic = try c.f32("metallic")
            let roughness = try c.f32("roughness")
            let emissive = try c.floats(3, "emissive")
            let cutoff = try c.f32("alphaCutoff")
            let baseTex = Int(try c.i32("baseColorTexture"))
            let normalTex = Int(try c.i32("normalTexture"))
            let mrTex = Int(try c.i32("metallicRoughnessTexture"))
            let occTex = Int(try c.i32("occlusionTexture"))
            let normalScale = try c.f32("normalScale")
            let occlusionStrength = try c.f32("occlusionStrength")
            let doubleSided = try c.u8("doubleSided") == 1
            let alphaMode = Int(try c.u8("alphaMode"))
            parsedMaterials.append(Material(
                name: materialName,
                baseColor: base,
                metallic: metallic,
                roughness: roughness,
                emissive: emissive,
                alphaCutoff: cutoff,
                baseColorTexture: baseTex,
                normalTexture: normalTex,
                metallicRoughnessTexture: mrTex,
                occlusionTexture: occTex,
                normalScale: normalScale,
                occlusionStrength: occlusionStrength,
                doubleSided: doubleSided,
                alphaMode: alphaMode
            ))
        }
        materials = parsedMaterials

        let textureCount = Int(try c.u32("textureCount"))
        var parsedTextures: [Texture] = []
        for _ in 0..<textureCount {
            let mime = try c.u8("textureMime")
            let length = Int(try c.u32("textureLength"))
            let payload = try c.data(length, "textureData")
            parsedTextures.append(Texture(isPNG: mime == 0, data: payload))
        }
        textures = parsedTextures

        let animationCount = Int(try c.u32("animationCount"))
        var parsedAnimations: [Animation] = []
        for _ in 0..<animationCount {
            let animationName = name(try c.u32("animationName"))
            let duration = Double(try c.f32("animationDuration"))
            let channelCount = Int(try c.u32("channelCount"))
            var channels: [Channel] = []
            for _ in 0..<channelCount {
                let node = Int(try c.u32("channelNode"))
                let path = Int(try c.u8("channelPath"))
                let keyCount = Int(try c.u32("channelKeys"))
                let times = try c.floats(keyCount, "channelTimes")
                let components = path == 1 ? 4 : 3
                let values = try c.floats(keyCount * components, "channelValues")
                channels.append(Channel(node: node, path: path, times: times, values: values, components: components))
            }
            parsedAnimations.append(Animation(name: animationName, duration: duration, channels: channels))
        }
        animations = parsedAnimations
    }

    public func nodeIndex(_ name: String) -> Int? {
        nodes.firstIndex { $0.name == name }
    }

    public func animation(named name: String) -> Animation? {
        animations.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
            ?? animations.first { $0.name.lowercased().contains("idle") }
            ?? animations.first
    }

    /// Bone-space offsets measured from the GLB, expressed for the pose evaluator.
    public func skinIndex(ofNode node: Int) -> Int? {
        jointNodes.firstIndex(of: node)
    }
}
