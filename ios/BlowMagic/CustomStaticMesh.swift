import Foundation
import CoreFoundation

// No.023-C/D, widened in No.025-B for real exports, widened again in No.026-E for the models a
// real character export carries: a node tree, several primitives and materials, a skinned mesh
// with a joint hierarchy, and animation clips.
//
// The file is still never handed to a foreign renderer. The reader copies every number it needs
// into `CustomMeshPart` values and rebuilds the geometry itself, so what SceneKit and the Android
// canonical GLB draw is data this file validated:
//
//   * the skin is baked at one pose — the first frame of the first animation when the file has
//     one, the node rest pose otherwise — because both platforms have to draw the same picture
//     and a 200k-vertex CPU skin per frame is not a shipping renderer;
//   * joint matrices are `inverse(meshNode) * globalJoint * inverseBindMatrix`, composed here;
//   * node transforms are composed down the scene graph, with the animation's first keyframe
//     substituted for translation/rotation/scale where a channel targets a node;
//   * each primitive keeps its own base-colour factor / material and one embedded PNG, so a
//     character whose face and armour use different images keeps both.
//
// Everything else (Draco, external buffers, GPU instancing, more parts than the profile allows)
// is refused with a reason from `CustomCreatureIssue`.
struct CustomMeshPart {
    let positions: [Float]
    let indices: [UInt32]
    let baseColor: [Double]
    let metallic: Double
    let roughness: Double
    let uv: [Float]?
    let png: Data?
    /// No.026-E fixes: the source normal (already rotated, normalised), and the material's
    /// `doubleSided` flag. An imported character's robe and feather fan are authored as
    /// single-surface sheets with `doubleSided: true`; dropping that flag culled the cloth and
    /// left the flat body colour showing — the "flat coloured, unrecognisable" import.
    let normals: [Float]?
    let doubleSided: Bool
    var vertexCount: Int { positions.count / 3 }
    var triangleCount: Int { indices.count / 3 }
}

struct CustomStaticMesh {
    let parts: [CustomMeshPart]
    /// No.049: a suggested mouth anchor, normalised 0…1 against the decoded bounds exactly like the
    /// X / Y / Z anchor sliders. Filled from the model's own rig when it names a breath / mouth
    /// socket (posed with the same first-animation-frame matrices that skin the mesh), otherwise
    /// from the front-most point of the central band (the muzzle of a static mesh). Nil when the
    /// model gives no usable hint — the caller keeps the old bounding-box default.
    var mouthAnchor: [Double]? = nil
    enum Failure: Error { case issue(CustomCreatureIssue) }

    var positions: [Float] { parts.flatMap { $0.positions } }
    var indices: [UInt32] {
        var out = [UInt32]()
        out.reserveCapacity(parts.reduce(0) { $0 + $1.indices.count })
        var base: UInt32 = 0
        for part in parts {
            out.append(contentsOf: part.indices.map { $0 + base })
            base += UInt32(part.vertexCount)
        }
        return out
    }
    var vertexCount: Int { parts.reduce(0) { $0 + $1.vertexCount } }
    var triangleCount: Int { parts.reduce(0) { $0 + $1.triangleCount } }

    static func decode(_ data: Data) throws -> CustomStaticMesh {
        try CustomCreaturePreflight.checkGLB(data)
        let b = [UInt8](data)
        func fail(_ issue: CustomCreatureIssue) -> Failure { .issue(issue) }
        func u32(_ i: Int) -> Int { Int(b[i]) | Int(b[i+1])<<8 | Int(b[i+2])<<16 | Int(b[i+3])<<24 }
        func dict(_ x: Any?) throws -> [String: Any] { guard let v = x as? [String: Any] else { throw fail(.malformed) }; return v }
        func array(_ x: Any?) throws -> [Any] { guard let v = x as? [Any] else { throw fail(.malformed) }; return v }
        func int(_ x: Any?) throws -> Int {
            guard let v = x as? NSNumber, CFGetTypeID(v) != CFBooleanGetTypeID(), v.doubleValue.isFinite,
                  v.doubleValue >= 0, v.doubleValue <= 30*1024*1024, v.doubleValue.rounded() == v.doubleValue else {
                throw fail(.malformed)
            }
            return v.intValue
        }
        func optInt(_ d: [String: Any], _ key: String, _ fallback: Int) throws -> Int {
            guard let raw = d[key] else { return fallback }; return try int(raw)
        }
        func unit(_ x: Any?) throws -> Double {
            guard let v = x as? NSNumber, CFGetTypeID(v) != CFBooleanGetTypeID(), v.doubleValue.isFinite,
                  (0...1).contains(v.doubleValue) else { throw fail(.malformed) }
            return v.doubleValue
        }
        func finite(_ x: Any?) throws -> Double {
            guard let v = x as? NSNumber, CFGetTypeID(v) != CFBooleanGetTypeID(), v.doubleValue.isFinite,
                  abs(v.doubleValue) <= 10000 else { throw fail(.malformed) }
            return v.doubleValue
        }

        // ---------------------------------------------------------------- container / JSON
        let jsonLength = u32(12)
        guard jsonLength > 0, 20+jsonLength <= b.count else { throw fail(.corruptContainer) }
        guard let parsed = ((try? JSONSerialization.jsonObject(with: Data(b[20..<20+jsonLength]))) as? [String: Any]) else {
            throw fail(.badJSON)
        }
        let root = parsed
        guard (root["asset"] as? [String: Any])?["version"] as? String == "2.0" else { throw fail(.versionUnsupported) }
        for key in ["extensionsRequired", "extensionsUsed"] {
            if let list = root[key] as? [Any], !list.isEmpty { throw fail(.compressed) }
        }

        // ---------------------------------------------------------------- buffers
        let buffers = try array(root["buffers"])
        guard buffers.count == 1 else { throw fail(.malformed) }
        let buffer = try dict(buffers[0])
        guard buffer["uri"] == nil else { throw fail(.externalResource) }
        let bufferLength = try int(buffer["byteLength"])
        let binStart = 20+jsonLength+8
        guard binStart <= b.count, bufferLength <= b.count-binStart, b.count-binStart-bufferLength <= 3 else {
            throw fail(.corruptContainer)
        }
        let binEnd = binStart+bufferLength
        let views = try array(root["bufferViews"])
        let accessors = try array(root["accessors"])

        // Validate untrusted accessor references before subscripting (Swift traps on a bad index).
        func checkedAccessor(_ index: Any?) throws -> [String: Any] {
            let i = try int(index)
            guard accessors.indices.contains(i) else { throw fail(.malformed) }
            return try dict(accessors[i])
        }

        struct Span { let start: Int; let count: Int; let stride: Int; let component: Int }
        func span(_ index: Any?, _ type: String, _ components: Int, _ componentsAllowed: [Int],
                  normalized: Bool = false) throws -> Span {
            let accessor = try checkedAccessor(index)
            let component = try int(accessor["componentType"])
            guard componentsAllowed.contains(component) else { throw fail(.malformed) }
            guard accessor["type"] as? String == type else { throw fail(.malformed) }
            let flag = (accessor["normalized"] as? NSNumber).map { $0.boolValue } ?? false
            guard flag == normalized else { throw fail(.malformed) }
            let count = try int(accessor["count"])
            guard count > 0 else { throw fail(.malformed) }
            let viewIndex = try int(accessor["bufferView"])
            guard viewIndex < views.count else { throw fail(.malformed) }
            let view = try dict(views[viewIndex])
            guard try int(view["buffer"]) == 0 else { throw fail(.malformed) }
            let viewOffset = try optInt(view, "byteOffset", 0)
            let viewLength = try int(view["byteLength"])
            guard viewOffset%4 == 0, viewLength > 0, viewOffset+viewLength <= bufferLength else { throw fail(.malformed) }
            let componentSize: Int
            switch component { case 5121: componentSize = 1; case 5123: componentSize = 2; default: componentSize = 4 }
            let element = componentSize*components
            let stride = try optInt(view, "byteStride", element)
            guard stride >= element, stride%componentSize == 0 else { throw fail(.malformed) }
            let offset = try optInt(accessor, "byteOffset", 0)
            guard offset%componentSize == 0, offset+element <= viewLength,
                  count-1 <= (viewLength-offset-element)/stride else { throw fail(.malformed) }
            let start = binStart+viewOffset+offset
            return Span(start: start, count: count, stride: stride, component: component)
        }
        func float(_ offset: Int) -> Float { Float(bitPattern: UInt32(u32(offset))) }
        /// Two accessors may point at the very same bytes (a shared index buffer); a real
        /// *partial* overlap is what an exporter with a wrong byteOffset writes, and it reads as
        /// garbage geometry, so only exact duplicates are allowed.
        var ranges: [(Int, Int)] = []
        func note(_ start: Int, _ end: Int) throws {
            for existing in ranges where !(end <= existing.0 || start >= existing.1) {
                guard start == existing.0, end == existing.1 else { throw fail(.malformed) }
            }
            ranges.append((start, end))
        }

        // ---------------------------------------------------------------- node tree
        let scenes = try array(root["scenes"])
        guard !scenes.isEmpty else { throw fail(.malformed) }
        if let sceneIndex = root["scene"] { guard try int(sceneIndex) == 0 else { throw fail(.malformed) } }
        let sceneNodes = try array((try dict(scenes[0]))["nodes"])
        let nodes = try array(root["nodes"])
        guard !nodes.isEmpty, nodes.count <= CustomCreaturePreflight.maxNodes else { throw fail(.modelTooComplex) }

        typealias Mat = [Float]
        let identity: Mat = [1,0,0,0, 0,1,0,0, 0,0,1,0, 0,0,0,1]
        func multiply(_ a: Mat, _ b: Mat) -> Mat {
            // column-major, `b` applied first
            var out = [Float](repeating: 0, count: 16)
            for c in 0..<4 { for r in 0..<4 {
                var sum: Float = 0
                for k in 0..<4 { sum += a[k*4+r]*b[c*4+k] }
                out[c*4+r] = sum
            } }
            return out
        }
        func translation(_ t: [Float]) -> Mat { var m = identity; m[12] = t[0]; m[13] = t[1]; m[14] = t[2]; return m }
        func scale(_ s: [Float]) -> Mat { var m = identity; m[0] = s[0]; m[5] = s[1]; m[10] = s[2]; return m }
        func rotation(_ q: [Float]) -> Mat {
            var x = q[0], y = q[1], z = q[2], w = q[3]
            let length = (x*x+y*y+z*z+w*w).squareRoot()
            if length > 0.000001 && length.isFinite { x/=length; y/=length; z/=length; w/=length }
            else { x = 0; y = 0; z = 0; w = 1 }
            return [1-2*(y*y+z*z), 2*(x*y+z*w), 2*(x*z-y*w), 0,
                    2*(x*y-z*w), 1-2*(x*x+z*z), 2*(y*z+x*w), 0,
                    2*(x*z+y*w), 2*(y*z-x*w), 1-2*(x*x+y*y), 0,
                    0, 0, 0, 1]
        }
        func inverse(_ m: Mat) -> Mat? {
            // Gauss-Jordan on doubles with a partial pivot: exact enough for bind matrices and
            // small enough not to matter next to the skin loop it feeds.
            var a = [[Double]](); var inv = [[Double]]()
            for r in 0..<4 {
                a.append((0..<4).map { Double(m[$0*4+r]) })
                inv.append((0..<4).map { $0 == r ? 1 : 0 })
            }
            for c in 0..<4 {
                var pivot = c
                for r in c..<4 where abs(a[r][c]) > abs(a[pivot][c]) { pivot = r }
                guard abs(a[pivot][c]) > 1e-12 else { return nil }
                if pivot != c { a.swapAt(pivot, c); inv.swapAt(pivot, c) }
                let d = a[c][c]
                for k in 0..<4 { a[c][k] /= d; inv[c][k] /= d }
                for r in 0..<4 where r != c {
                    let factor = a[r][c]
                    if factor == 0 { continue }
                    for k in 0..<4 { a[r][k] -= factor*a[c][k]; inv[r][k] -= factor*inv[c][k] }
                }
            }
            var out = [Float](repeating: 0, count: 16)
            for r in 0..<4 { for c in 0..<4 { out[c*4+r] = Float(inv[r][c]) } }
            guard out.allSatisfy({ $0.isFinite }) else { return nil }
            return out
        }
        func vec3(_ x: Any?, _ fallback: [Float]) throws -> [Float] {
            guard let raw = x else { return fallback }
            let values = try array(raw).map { try finite($0) }
            guard values.count == 3 else { throw fail(.malformed) }
            return values.map { Float($0) }
        }
        func vec4(_ x: Any?) throws -> [Float]? {
            guard let raw = x else { return nil }
            let values = try array(raw).map { try finite($0) }
            guard values.count == 4 else { throw fail(.malformed) }
            return values.map { Float($0) }
        }

        // ---------------------------------------------------------------- first animation frame
        var overrides: [Int: [String: [Float]]] = [:]
        if let animations = root["animations"] as? [Any], let first = animations.first {
            let animation = try dict(first)
            let samplers = try array(animation["samplers"])
            var frames = 0
            for channelValue in try array(animation["channels"]) {
                frames += 1
                guard frames <= 512 else { throw fail(.modelTooComplex) }
                let channel = try dict(channelValue)
                let target = try dict(channel["target"])
                guard let path = target["path"] as? String else { continue }
                guard path == "translation" || path == "rotation" || path == "scale" else { continue }
                let nodeIndex = try int(target["node"])
                guard nodeIndex < nodes.count else { continue }
                let sampler = try dict(samplers[try int(channel["sampler"])])
                let outputIndex = try int(sampler["output"])
                let components = path == "rotation" ? 4 : 3
                let kind = path == "rotation" ? "VEC4" : "VEC3"
                let values = try span(outputIndex, kind, components, [5126])
                // CUBICSPLINE stores [in-tangent, value, out-tangent] per key; every other
                // interpolation starts with the value itself.
                let offset = ((sampler["interpolation"] as? String) == "CUBICSPLINE" && values.count >= 3) ? 1 : 0
                guard offset < values.count else { throw fail(.malformed) }
                var item = [Float]()
                for k in 0..<components { item.append(float(values.start+offset*values.stride+k*4)) }
                guard item.allSatisfy({ $0.isFinite }) else { throw fail(.malformed) }
                overrides[nodeIndex, default: [:]][path] = item
            }
        }

        // ---------------------------------------------------------------- world transforms
        var world: [Int: Mat] = [:]
        var onPath = Set<Int>()
        func walk(_ index: Int, _ parent: Mat, _ depth: Int) throws {
            guard depth <= 64, index >= 0, index < nodes.count, !onPath.contains(index) else {
                throw fail(.modelTooComplex)
            }
            onPath.insert(index)
            defer { onPath.remove(index) }
            let node = try dict(nodes[index])
            var local: Mat
            if let raw = node["matrix"] {
                let values = try array(raw).map { try finite($0) }
                guard values.count == 16 else { throw fail(.malformed) }
                local = values.map { Float($0) }
            } else {
                let override = overrides[index]
                let t: [Float]
                if let raw = override?["translation"] { t = raw } else { t = try vec3(node["translation"], [0,0,0]) }
                let s: [Float]
                if let raw = override?["scale"] { s = raw } else { s = try vec3(node["scale"], [1,1,1]) }
                guard s.allSatisfy({ abs($0) > 0.000001 }) else { throw fail(.malformed) }
                let q: [Float]
                if let raw = override?["rotation"] { q = raw } else { q = (try vec4(node["rotation"])) ?? [0,0,0,1] }
                local = multiply(multiply(translation(t), rotation(q)), scale(s))
            }
            let matrix = multiply(parent, local)
            world[index] = matrix
            if let children = node["children"] as? [Any] {
                for child in children { try walk(try int(child), matrix, depth+1) }
            }
        }
        for sceneNode in sceneNodes { try walk(try int(sceneNode), identity, 0) }

        // ---------------------------------------------------------------- skins
        let skins = (root["skins"] as? [Any]) ?? []
        func skinMatrices(_ index: Int, meshWorld: Mat) throws -> [[Float]] {
            guard index >= 0, index < skins.count else { throw fail(.malformed) }
            let skin = try dict(skins[index])
            let joints = try array(skin["joints"]).map { try int($0) }
            guard !joints.isEmpty, joints.count <= CustomCreaturePreflight.maxJoints else { throw fail(.modelTooComplex) }
            guard joints.allSatisfy({ $0 < nodes.count }) else { throw fail(.malformed) }
            var inverseBind = [[Float]]()
            if let raw = skin["inverseBindMatrices"] {
                let accessorIndex = try int(raw)
                let values = try span(accessorIndex, "MAT4", 16, [5126])
                guard values.count == joints.count else { throw fail(.malformed) }
                try note(values.start, values.start+(values.count-1)*values.stride+64)
                for i in 0..<values.count {
                    var m = [Float](repeating: 0, count: 16)
                    for k in 0..<16 { m[k] = float(values.start+i*values.stride+k*4) }
                    guard m.allSatisfy({ $0.isFinite }) else { throw fail(.malformed) }
                    inverseBind.append(m)
                }
            }
            let toMesh = inverse(meshWorld) ?? identity
            return joints.enumerated().map { offset, joint in
                let jointWorld = world[joint] ?? identity
                let bind = offset < inverseBind.count ? inverseBind[offset] : identity
                return multiply(toMesh, multiply(jointWorld, bind))
            }
        }

        // ---------------------------------------------------------------- meshes / primitives
        let meshes = try array(root["meshes"])
        guard !meshes.isEmpty else { throw fail(.malformed) }
        let materials = (root["materials"] as? [Any]) ?? []
        let textures = (root["textures"] as? [Any]) ?? []
        let images = (root["images"] as? [Any]) ?? []
        var imageCache: [Int: Data] = [:]
        var parts = [CustomMeshPart]()
        var totalVertices = 0
        var totalIndices = 0
        // No.049: the first node that carries a mesh (its world matrix maps the rig sockets back
        // into the same space the decoded vertices live in) and whether that mesh was skinned.
        var meshNodeIndex = -1
        var meshNodeSkinned = false

        func embeddedPNG(_ imageIndex: Int) throws -> Data {
            if let cached = imageCache[imageIndex] { return cached }
            guard imageIndex >= 0, imageIndex < images.count else { throw fail(.textureUnsupported) }
            let image = try dict(images[imageIndex])
            guard image["uri"] == nil else { throw fail(.externalResource) }
            guard image["mimeType"] as? String == "image/png" else { throw fail(.textureUnsupported) }
            let viewIndex = try int(image["bufferView"])
            guard viewIndex < views.count else { throw fail(.textureUnsupported) }
            let view = try dict(views[viewIndex])
            guard view["byteStride"] == nil, try int(view["buffer"]) == 0 else { throw fail(.textureUnsupported) }
            let viewOffset = try optInt(view, "byteOffset", 0)
            let viewLength = try int(view["byteLength"])
            guard viewOffset%4 == 0, viewOffset+viewLength <= bufferLength,
                  viewLength >= 33, viewLength <= CustomCreaturePreflight.maxImageBytes else { throw fail(.textureTooLarge) }
            try note(binStart+viewOffset, binStart+viewOffset+viewLength)
            let bytes = Array(b[binStart+viewOffset..<binStart+viewOffset+viewLength])
            guard let size = CustomCreaturePreflight.pngSize(bytes) else { throw fail(.textureUnsupported) }
            guard bytes[24] == 8, bytes[25] == 2 || bytes[25] == 6, bytes[26] == 0, bytes[27] == 0, bytes[28] == 0 else {
                throw fail(.textureUnsupported)
            }
            guard (1...2048).contains(size.0), (1...2048).contains(size.1) else { throw fail(.textureTooLarge) }
            let data = Data(bytes)
            imageCache[imageIndex] = data
            return data
        }

        for nodeIndex in 0..<nodes.count {
            let node = try dict(nodes[nodeIndex])
            guard let meshValue = node["mesh"] else { continue }
            if meshNodeIndex < 0 { meshNodeIndex = nodeIndex; meshNodeSkinned = (node["skin"] != nil) }
            let meshIndex = try int(meshValue)
            guard meshIndex < meshes.count else { throw fail(.malformed) }
            let mesh = try dict(meshes[meshIndex])
            let primitives = try array(mesh["primitives"])
            let skinned = node["skin"] != nil
            let matrices = skinned ? try skinMatrices(try int(node["skin"]), meshWorld: world[nodeIndex] ?? identity) : []
            let nodeWorld = world[nodeIndex] ?? identity
            for primitiveValue in primitives {
                guard parts.count < CustomCreaturePreflight.maxParts else { throw fail(.modelTooComplex) }
                let prim = try dict(primitiveValue)
                guard try optInt(prim, "mode", 4) == 4 else { throw fail(.malformed) }
                let attrs = try dict(prim["attributes"])
                guard attrs["POSITION"] != nil else { throw fail(.malformed) }
                if attrs["JOINTS_1"] != nil || attrs["WEIGHTS_1"] != nil { throw fail(.modelTooComplex) }
                // The accessor count is checked before the bytes are read, so a file that merely
                // claims a huge mesh gets the size reason instead of a container error.
                let declaredVertices = try int((try checkedAccessor(attrs["POSITION"]))["count"])
                guard declaredVertices <= CustomCreaturePreflight.maxVertices else { throw fail(.modelTooComplex) }
                if let indexAccessor = prim["indices"] {
                    let declaredIndices = try int((try checkedAccessor(indexAccessor))["count"])
                    guard declaredIndices <= CustomCreaturePreflight.maxIndices else { throw fail(.modelTooComplex) }
                }

                let positionsSpan = try span(attrs["POSITION"], "VEC3", 3, [5126])
                guard totalVertices+positionsSpan.count <= CustomCreaturePreflight.maxVertices else {
                    throw fail(.modelTooComplex)
                }
                try note(positionsSpan.start, positionsSpan.start+(positionsSpan.count-1)*positionsSpan.stride+12)
                var positions = [Float](); positions.reserveCapacity(positionsSpan.count*3)
                for i in 0..<positionsSpan.count {
                    for k in 0..<3 {
                        let v = float(positionsSpan.start+i*positionsSpan.stride+k*4)
                        guard v.isFinite, abs(v) <= 10000 else { throw fail(.malformed) }
                        positions.append(v)
                    }
                }

                // No.026-E: the authored normal, rotated with the vertices. Recomputing it from
                // the winding is only a fallback — a double-sided cloth sheet is authored with
                // its own facing, and guessing it from triangle order lit the robe from inside.
                var sourceNormals: [Float]? = nil
                if let normalAccessor = attrs["NORMAL"] {
                    let component = try int((try checkedAccessor(normalAccessor))["componentType"])
                    if component == 5126 || component == 5120 || component == 5122 {
                        let normalSpan = try span(normalAccessor, "VEC3", 3, [5126, 5120, 5122], normalized: component != 5126)
                        if normalSpan.count == positionsSpan.count {
                            var values = [Float](); values.reserveCapacity(normalSpan.count*3)
                            for i in 0..<normalSpan.count {
                                for k in 0..<3 {
                                    let value: Float
                                    if component == 5126 { value = float(normalSpan.start+i*normalSpan.stride+k*4) }
                                    else if component == 5120 { value = Float(Int8(bitPattern: b[normalSpan.start+i*normalSpan.stride+k]))/127 }
                                    else {
                                        let at = normalSpan.start+i*normalSpan.stride+k*2
                                        value = Float(Int16(bitPattern: UInt16(b[at]) | UInt16(b[at+1])<<8))/32767
                                    }
                                    guard value.isFinite else { throw fail(.malformed) }
                                    values.append(value)
                                }
                            }
                            sourceNormals = values
                        }
                    }
                }
                var outputNormals: [Float]? = sourceNormals.map { source in [Float](repeating: 0, count: source.count) }

                // skin, when the node carries one and the primitive carries joints
                if skinned, let jointIndex = attrs["JOINTS_0"], let weightIndex = attrs["WEIGHTS_0"] {
                    let weightComponent = try int((try checkedAccessor(weightIndex))["componentType"])
                    let jointsSpan = try span(jointIndex, "VEC4", 4, [5121, 5123])
                    let weightsSpan = try span(weightIndex, "VEC4", 4, [5126, 5121, 5123],
                                               normalized: weightComponent != 5126)
                    guard jointsSpan.count == positionsSpan.count, weightsSpan.count == positionsSpan.count else {
                        throw fail(.malformed)
                    }
                    let weightScale: Float = weightComponent == 5121 ? 1/255 : (weightComponent == 5123 ? 1/65535 : 1)
                    for i in 0..<positionsSpan.count {
                        var weights = [Float](repeating: 0, count: 4)
                        var jointIDs = [Int](repeating: 0, count: 4)
                        for k in 0..<4 {
                            let jointAt = jointsSpan.start+i*jointsSpan.stride+k*(jointsSpan.component == 5121 ? 1:2)
                            jointIDs[k] = jointsSpan.component == 5121 ? Int(b[jointAt]) : (Int(b[jointAt]) | Int(b[jointAt+1])<<8)
                            if weightComponent == 5126 {
                                weights[k] = float(weightsSpan.start+i*weightsSpan.stride+k*4)
                            } else if weightComponent == 5121 {
                                weights[k] = Float(b[weightsSpan.start+i*weightsSpan.stride+k])*weightScale
                            } else {
                                let at = weightsSpan.start+i*weightsSpan.stride+k*2
                                weights[k] = Float(Int(b[at]) | Int(b[at+1])<<8)*weightScale
                            }
                        }
                        let sum = weights.reduce(0,+)
                        guard weights.allSatisfy({ $0.isFinite && $0 >= 0 }), sum.isFinite else { throw fail(.malformed) }
                        guard sum > 0.000001 else { continue }
                        var x: Float = 0, y: Float = 0, z: Float = 0
                        let px = positions[i*3], py = positions[i*3+1], pz = positions[i*3+2]
                        let n0 = sourceNormals?[i*3] ?? 0, n1 = sourceNormals?[i*3+1] ?? 0, n2 = sourceNormals?[i*3+2] ?? 0
                        var nx: Float = 0, ny: Float = 0, nz: Float = 0
                        for k in 0..<4 where weights[k] > 0 {
                            let j = jointIDs[k]
                            guard j < matrices.count else { throw fail(.malformed) }
                            let m = matrices[j]
                            let w = weights[k]/sum
                            x += w*(m[0]*px+m[4]*py+m[8]*pz+m[12])
                            y += w*(m[1]*px+m[5]*py+m[9]*pz+m[13])
                            z += w*(m[2]*px+m[6]*py+m[10]*pz+m[14])
                            nx += w*(m[0]*n0+m[4]*n1+m[8]*n2)
                            ny += w*(m[1]*n0+m[5]*n1+m[9]*n2)
                            nz += w*(m[2]*n0+m[6]*n1+m[10]*n2)
                        }
                        positions[i*3] = x; positions[i*3+1] = y; positions[i*3+2] = z
                        outputNormals?[i*3] = nx; outputNormals?[i*3+1] = ny; outputNormals?[i*3+2] = nz
                    }
                } else {
                    for i in 0..<positionsSpan.count {
                        let px = positions[i*3], py = positions[i*3+1], pz = positions[i*3+2]
                        positions[i*3] = nodeWorld[0]*px+nodeWorld[4]*py+nodeWorld[8]*pz+nodeWorld[12]
                        positions[i*3+1] = nodeWorld[1]*px+nodeWorld[5]*py+nodeWorld[9]*pz+nodeWorld[13]
                        positions[i*3+2] = nodeWorld[2]*px+nodeWorld[6]*py+nodeWorld[10]*pz+nodeWorld[14]
                        if let n = sourceNormals {
                            let n0 = n[i*3], n1 = n[i*3+1], n2 = n[i*3+2]
                            outputNormals?[i*3] = nodeWorld[0]*n0+nodeWorld[4]*n1+nodeWorld[8]*n2
                            outputNormals?[i*3+1] = nodeWorld[1]*n0+nodeWorld[5]*n1+nodeWorld[9]*n2
                            outputNormals?[i*3+2] = nodeWorld[2]*n0+nodeWorld[6]*n1+nodeWorld[10]*n2
                        }
                    }
                }
                totalVertices += positionsSpan.count
                if var normals = outputNormals, sourceNormals != nil {
                    for i in stride(from: 0, to: normals.count, by: 3) {
                        let length = (normals[i]*normals[i]+normals[i+1]*normals[i+1]+normals[i+2]*normals[i+2]).squareRoot()
                        if length > 0.000001 && length.isFinite {
                            normals[i] /= length; normals[i+1] /= length; normals[i+2] /= length
                        } else {
                            normals[i] = 0; normals[i+1] = 1; normals[i+2] = 0
                        }
                    }
                    outputNormals = normals
                }

                var indices = [UInt32](); indices.reserveCapacity(positionsSpan.count*3)
                if let indexAccessor = prim["indices"] {
                    let indexSpan = try span(indexAccessor, "SCALAR", 1, [5121, 5123, 5125])
                    guard indexSpan.count%3 == 0, totalIndices+indexSpan.count <= CustomCreaturePreflight.maxIndices else {
                        throw fail(.modelTooComplex)
                    }
                    try note(indexSpan.start, indexSpan.start+(indexSpan.count-1)*indexSpan.stride+indexSpan.stride)
                    for i in 0..<indexSpan.count {
                        let at = indexSpan.start+i*indexSpan.stride
                        let value: Int
                        switch indexSpan.component {
                        case 5121: value = Int(b[at])
                        case 5123: value = Int(b[at]) | Int(b[at+1])<<8
                        default: value = u32(at)
                        }
                        guard value < positionsSpan.count else { throw fail(.malformed) }
                        indices.append(UInt32(value))
                    }
                } else {
                    guard positionsSpan.count%3 == 0 else { throw fail(.malformed) }
                    indices = (0..<UInt32(positionsSpan.count)).map { $0 }
                }
                totalIndices += indices.count

                // ------------------------------------------------------------ material
                var baseColor = [0.04, 0.62, 0.58, 1.0], metallic = 0.08, roughness = 0.58
                var uv: [Float]? = nil, png: Data? = nil
                var doubleSided = false
                if let materialValue = prim["material"] {
                    let index = try int(materialValue)
                    guard index < materials.count else { throw fail(.malformed) }
                    let material = try dict(materials[index])
                    if let alpha = material["alphaMode"] as? String {
                        guard alpha == "OPAQUE" || alpha == "MASK" else { throw fail(.textureUnsupported) }
                    }
                    doubleSided = (material["doubleSided"] as? Bool) ?? false
                    if let pbrValue = material["pbrMetallicRoughness"] {
                        let pbr = try dict(pbrValue)
                        if let factor = pbr["baseColorFactor"] {
                            let values = try array(factor).map { try unit($0) }
                            guard values.count == 4 else { throw fail(.malformed) }
                            baseColor = values; baseColor[3] = 1
                        }
                        if let value = pbr["metallicFactor"] { metallic = try unit(value) }
                        if let value = pbr["roughnessFactor"] { roughness = try unit(value) }
                        if let textureValue = pbr["baseColorTexture"] {
                            let texture = try dict(textureValue)
                            if let coord = texture["texCoord"] { guard try int(coord) == 0 else { throw fail(.textureUnsupported) } }
                            let textureIndex = try int(texture["index"])
                            guard textureIndex < textures.count else { throw fail(.textureUnsupported) }
                            let textureItem = try dict(textures[textureIndex])
                            png = try embeddedPNG(try int(textureItem["source"]))
                        }
                    }
                }
                if png != nil {
                    guard let uvAccessor = attrs["TEXCOORD_0"] else { throw fail(.textureUnsupported) }
                    let uvSpan = try span(uvAccessor, "VEC2", 2, [5126])
                    guard uvSpan.count == positionsSpan.count else { throw fail(.malformed) }
                    try note(uvSpan.start, uvSpan.start+(uvSpan.count-1)*uvSpan.stride+uvSpan.stride)
                    var coords = [Float](); coords.reserveCapacity(uvSpan.count*2)
                    for i in 0..<uvSpan.count {
                        for k in 0..<2 {
                            let value = float(uvSpan.start+i*uvSpan.stride+k*4)
                            // a texture seam may bleed a few percent outside 0…1 before it is
                            // clamped by the sampler; anything further is not a UV set
                            guard value.isFinite, (-0.25...1.25).contains(value) else { throw fail(.malformed) }
                            coords.append(min(1, max(0, value)))
                        }
                    }
                    uv = coords
                }
                parts.append(CustomMeshPart(positions: positions, indices: indices, baseColor: baseColor,
                                            metallic: metallic, roughness: roughness, uv: uv, png: png,
                                            normals: sourceNormals == nil ? nil : outputNormals,
                                            doubleSided: doubleSided))
            }
        }
        guard !parts.isEmpty else { throw fail(.malformed) }
        // No.049: a named breath / mouth socket in the model's own rig (Ashwing's `breath_socket`),
        // posed with the same animation frame-0 world matrices that skin the mesh and brought into
        // the mesh space the decoded vertices were baked in (inverse(meshWorld) when skinned, world
        // space for a static node). The first match wins; no socket → the static-mesh heuristic.
        var suggested: [Float]? = nil
        let socketNames = ["breath_socket", "breathsocket", "mouth_socket", "mouthsocket", "mouth", "muzzle"]
        socketLoop: for name in socketNames {
            for (index, value) in nodes.enumerated() {
                guard let node = value as? [String: Any], let raw = node["name"] as? String,
                      raw.lowercased().contains(name), let socket = world[index], socket.count == 16 else { continue }
                if meshNodeSkinned, let mesh = world[meshNodeIndex], let toMesh = inverse(mesh) {
                    let local = multiply(toMesh, socket)
                    suggested = [local[12], local[13], local[14]]
                } else {
                    suggested = [socket[12], socket[13], socket[14]]
                }
                break socketLoop
            }
        }
        return CustomStaticMesh(parts: parts, mouthAnchor: suggestMouthAnchor(parts: parts, suggested: suggested))
    }

    /// No.049: suggested mouth anchor, normalised 0…1 to the decoded bounds (the same mapping the
    /// X / Y / Z anchor sliders use, so `applyAnchorWorld()` puts the marker on that surface point).
    /// With no `suggested` socket point, a static mesh uses the front-most (+Z) vertex of its
    /// central band — the muzzle of a dragon facing +Z. Nil when neither exists.
    static func suggestMouthAnchor(parts: [CustomMeshPart], suggested: [Float]?) -> [Double]? {
        var lo = [Float](repeating: .infinity, count: 3)
        var hi = [Float](repeating: -.infinity, count: 3)
        for part in parts {
            for i in stride(from: 0, to: part.positions.count, by: 3) {
                for k in 0..<3 {
                    lo[k] = min(lo[k], part.positions[i+k]); hi[k] = max(hi[k], part.positions[i+k])
                }
            }
        }
        func normalised(_ p: [Float]) -> [Double]? {
            var out = [Double](repeating: 0.5, count: 3)
            for k in 0..<3 {
                let span = hi[k] - lo[k]
                guard p[k].isFinite, span > 0.000001 else { return nil }
                out[k] = Double(min(1, max(0, (p[k] - lo[k]) / span)))
            }
            return out
        }
        if let suggested, suggested.count == 3, let anchor = normalised(suggested) { return anchor }
        let width = hi[0] - lo[0], height = hi[1] - lo[1]
        guard width > 0.000001, height > 0.000001, hi[2] - lo[2] > 0.000001 else { return nil }
        let centreX = (hi[0] + lo[0]) * 0.5
        var best: [Float]? = nil
        for part in parts {
            for i in stride(from: 0, to: part.positions.count, by: 3) {
                let x = part.positions[i], y = part.positions[i + 1], z = part.positions[i + 2]
                guard abs(x - centreX) <= width * 0.20,
                      y >= lo[1] + height * 0.35, y <= lo[1] + height * 0.70 else { continue }
                if best == nil || z > best![2] { best = [x, y, z] }
            }
        }
        guard let front = best else { return nil }
        return normalised(front)
    }
}
