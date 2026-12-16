#if DEBUG
import SwiftUI
import SceneKit
import UIKit
import AVFoundation
import simd

/// No.022 creature render lab (debug builds only).
///
/// Renders the converted GLB with SceneKit: PBR materials, textures with normal maps,
/// GPU skeletal animation, the measured jaw control, a mouth socket that feeds the magic,
/// studio lighting with shadows, and an optional live-camera backdrop.
///
/// Launch arguments (used by CI to take screenshots):
///     -creatureLab trex|fire-dragon   show the lab instead of the home screen
///     -labJaw 0..1                    hold the breath power at this value
///     -labCamera                      composite over the camera preview
struct CreatureLabScreen: View {
    let specKey: String
    let fixedJaw: Double?
    let cameraMode: Bool

    var body: some View {
        CreatureLabRepresentable(specKey: specKey, fixedJaw: fixedJaw, cameraMode: cameraMode)
            .ignoresSafeArea()
    }

    /// Returns the launch configuration when the app was started for the lab.
    static func launchConfiguration() -> (specKey: String, jaw: Double?, camera: Bool)? {
        let args = CommandLine.arguments
        guard let index = args.firstIndex(of: "-creatureLab") else { return nil }
        let key = index + 1 < args.count ? args[index + 1] : "trex"
        var jaw: Double?
        if let jawIndex = args.firstIndex(of: "-labJaw"), jawIndex + 1 < args.count,
           let value = Double(args[jawIndex + 1]) {
            jaw = value
        }
        return (key, jaw, args.contains("-labCamera"))
    }
}

private struct CreatureLabRepresentable: UIViewRepresentable {
    let specKey: String
    let fixedJaw: Double?
    let cameraMode: Bool

    func makeUIView(context: Context) -> CreatureLabView {
        CreatureLabView(specKey: specKey, fixedJaw: fixedJaw, cameraMode: cameraMode)
    }

    func updateUIView(_ uiView: CreatureLabView, context: Context) {}
}

// --------------------------------------------------------------------------- view

final class CreatureLabView: UIView {

    private let sceneView = SCNView(frame: .zero)
    private let status = UILabel()
    private let jawSlider = UISlider()
    private var controller: CreatureSceneController?
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var captureSession: AVCaptureSession?
    private let specKey: String
    private let fixedJaw: Double?
    private let cameraMode: Bool

    init(specKey: String, fixedJaw: Double?, cameraMode: Bool) {
        self.specKey = specKey
        self.fixedJaw = fixedJaw
        self.cameraMode = cameraMode
        super.init(frame: .zero)
        backgroundColor = .black
        sceneView.frame = bounds
        sceneView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        sceneView.isPlaying = true
        sceneView.antialiasingMode = .multisampling4X
        sceneView.preferredFramesPerSecond = 60
        sceneView.backgroundColor = cameraMode ? .clear : .black
        if cameraMode { sceneView.isOpaque = false; sceneView.backgroundColor = .clear }
        addSubview(sceneView)
        buildOverlay()

        let spec = CreatureLabSpec.named(specKey)
        if let (model, pose) = CreatureLabAssetCache.load(spec: spec) {
            let controller = CreatureSceneController(scene: sceneView.scene ?? SCNScene(),
                                                    model: model, pose: pose, spec: spec,
                                                    cameraMode: cameraMode)
            controller.onStatus = { [weak self] text in self?.status.text = text }
            self.controller = controller
            sceneView.scene = controller.scene
            sceneView.delegate = controller
            sceneView.pointOfView = controller.cameraNode
            controller.start(fixedJaw: fixedJaw)
            status.text = "\(spec.displayName): 骨 \(model.jointNodes.count) / 素材 \(model.textures.count)枚"
            if cameraMode { startCamera() }
        } else {
            status.text = "モデルがありません（tools/lab/convert_model.py を実行）"
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private func buildOverlay() {
        status.textColor = .white
        status.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        status.numberOfLines = 3
        status.backgroundColor = UIColor(white: 0.05, alpha: 0.75)
        status.layer.cornerRadius = 10
        status.clipsToBounds = true
        status.textAlignment = .center
        status.translatesAutoresizingMaskIntoConstraints = false
        addSubview(status)

        jawSlider.minimumValue = 0
        jawSlider.maximumValue = 1
        jawSlider.value = Float(fixedJaw ?? 0)
        jawSlider.isUserInteractionEnabled = fixedJaw == nil
        jawSlider.addTarget(self, action: #selector(jawChanged), for: .valueChanged)
        jawSlider.translatesAutoresizingMaskIntoConstraints = false
        addSubview(jawSlider)

        NSLayoutConstraint.activate([
            status.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            status.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            status.bottomAnchor.constraint(equalTo: jawSlider.topAnchor, constant: -10),
            jawSlider.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 20),
            jawSlider.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -20),
            jawSlider.bottomAnchor.constraint(equalTo: safeAreaLayoutGuide.bottomAnchor, constant: -18),
        ])
    }

    @objc private func jawChanged() {
        controller?.breathPower = Double(jawSlider.value)
    }

    func startCamera() {
        let session = AVCaptureSession()
        session.sessionPreset = .high
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else { return }
        session.addInput(input)
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        layer.frame = bounds
        self.layer.insertSublayer(layer, at: 0)
        previewLayer = layer
        captureSession = session
        DispatchQueue.global(qos: .userInitiated).async { session.startRunning() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        previewLayer?.frame = bounds
    }
}

// --------------------------------------------------------------------------- assets

enum CreatureLabAssetCache {
    private static var cache: [String: (CreatureModel, CreatureLabPose)] = [:]

    static func load(spec: CreatureLabSpec) -> (CreatureModel, CreatureLabPose)? {
        if let hit = cache[spec.key] { return hit }
        let name = (spec.assetName as NSString).deletingPathExtension
        let directory = (spec.assetName as NSString).deletingLastPathComponent
        guard let url = Bundle.main.url(forResource: name, withExtension: "bmc", subdirectory: directory)
            ?? Bundle.main.url(forResource: name, withExtension: "bmc") else {
            return nil
        }
        do {
            let model = try CreatureModel(data: Data(contentsOf: url))
            let pose = CreatureLabPose(model: model, spec: spec)
            cache[spec.key] = (model, pose)
            return (model, pose)
        } catch {
            NSLog("CreatureLab: failed to read %@: %@", url.lastPathComponent, "\(error)")
            return nil
        }
    }
}

// --------------------------------------------------------------------------- controller

final class CreatureSceneController: NSObject, SCNSceneRendererDelegate {

    let scene: SCNScene
    let model: CreatureModel
    let pose: CreatureLabPose
    let spec: CreatureLabSpec
    let cameraNode = SCNNode()

    private var boneNodes: [SCNNode] = []
    private let creatureRoot = SCNNode()
    private var modelScale: Double = 1
    private var eyeNodes: [SCNNode] = []
    private var sparkNodes: [SCNNode] = []
    private var sparks: [CreatureLabPose.Spark] = []
    private var started = CACurrentMediaTime()
    private var breathBurstStart: Double?
    private var sparkSeed = 0
    private var frames = 0
    private var fpsWindow = CACurrentMediaTime()
    private var fps: Double = 0
    private var lastStatus = 0.0
    private var cameraMode = false

    var breathPower: Double = 0 {
        didSet {
            if breathPower > 0.95 { startBreath() }
        }
    }

    var onStatus: ((String) -> Void)?

    init(scene: SCNScene, model: CreatureModel, pose: CreatureLabPose, spec: CreatureLabSpec, cameraMode: Bool) {
        self.scene = scene
        self.model = model
        self.pose = pose
        self.spec = spec
        self.cameraMode = cameraMode
        super.init()
        buildScene()
    }

    func start(fixedJaw: Double?) {
        started = CACurrentMediaTime()
        if let fixedJaw { breathPower = fixedJaw }
    }

    private func startBreath() {
        if breathBurstStart == nil {
            sparkSeed += 1
            sparks = []
            breathBurstStart = CACurrentMediaTime() - started
        }
    }

    // ------------------------------------------------------------------ scene

    private func buildScene() {
        if cameraMode {
            scene.background.contents = nil
        } else {
            scene.background.contents = CreatureLabScene.backgroundImage()
        }

        // One identity root holds the skeleton, the skinned meshes and the effect nodes.
        // Normalisation (about 1 unit tall, feet on y = 0) is applied to this single node.
        creatureRoot.name = "creatureRoot"
        scene.rootNode.addChildNode(creatureRoot)

        var nodes: [SCNNode] = []
        nodes.reserveCapacity(model.nodes.count)
        for node in model.nodes {
            let scn = SCNNode()
            scn.name = node.name
            nodes.append(scn)
        }
        for (index, node) in model.nodes.enumerated() {
            if node.parent >= 0, node.parent < nodes.count, node.parent != index {
                nodes[node.parent].addChildNode(nodes[index])
            } else {
                creatureRoot.addChildNode(nodes[index])
            }
        }
        boneNodes = nodes

        let boneInverse: [NSValue] = stride(from: 0, to: model.inverseBind.count, by: 16).map { start in
            let v = Array(model.inverseBind[start..<min(start + 16, model.inverseBind.count)])
            guard v.count == 16 else { return NSValue(scnMatrix4: SCNMatrix4Identity) }
            // glTF and SceneKit store translation at indices 12...14 / m41...m43.
            let m = SCNMatrix4(
                m11: Float(v[0]), m12: Float(v[1]), m13: Float(v[2]), m14: Float(v[3]),
                m21: Float(v[4]), m22: Float(v[5]), m23: Float(v[6]), m24: Float(v[7]),
                m31: Float(v[8]), m32: Float(v[9]), m33: Float(v[10]), m34: Float(v[11]),
                m41: Float(v[12]), m42: Float(v[13]), m43: Float(v[14]), m44: Float(v[15])
            )
            return NSValue(scnMatrix4: m)
        }
        let skinBones: [SCNNode] = model.jointNodes.compactMap { index in
            index >= 0 && index < nodes.count ? nodes[index] : nil
        }
        let canSkin = !skinBones.isEmpty && skinBones.count == boneInverse.count

        for mesh in model.meshes {
            guard mesh.node >= 0, mesh.node < nodes.count else { continue }
            let host = nodes[mesh.node]
            for (primitiveIndex, primitive) in mesh.primitives.enumerated() {
                let vertexCount = primitive.vertexCount
                guard vertexCount > 0 else { continue }

                var vertices = [SCNVector3](repeating: SCNVector3Zero, count: vertexCount)
                var normals = [SCNVector3](repeating: SCNVector3Zero, count: vertexCount)
                var uvs = [CGPoint](repeating: .zero, count: vertexCount)
                for i in 0..<vertexCount {
                    vertices[i] = SCNVector3(primitive.positions[i * 3], primitive.positions[i * 3 + 1], primitive.positions[i * 3 + 2])
                    normals[i] = SCNVector3(primitive.normals[i * 3], primitive.normals[i * 3 + 1], primitive.normals[i * 3 + 2])
                    uvs[i] = CGPoint(x: CGFloat(primitive.uvs[i * 2]), y: CGFloat(primitive.uvs[i * 2 + 1]))
                }
                var sources: [SCNGeometrySource] = [
                    SCNGeometrySource(vertices: vertices),
                    SCNGeometrySource(normals: normals),
                    SCNGeometrySource(textureCoordinates: uvs),
                ]
                if let colors = primitive.vertexColorSource() { sources.append(colors) }

                if canSkin && primitive.weights.contains(where: { $0 > 0 }) {
                    var weightValues = [Float](repeating: 0, count: vertexCount * 4)
                    // SceneKit only accepts uint8 / uint16 bone indices; a Float source is rejected
                    // ("SCNSkinner: bone indices must be uint8 or uint16").
                    var indexValues = [UInt16](repeating: 0, count: vertexCount * 4)
                    for i in 0..<(vertexCount * 4) {
                        weightValues[i] = primitive.weights[i]
                        indexValues[i] = primitive.joints[i]
                    }
                    let weightData = weightValues.withUnsafeBufferPointer { Data(buffer: $0) }
                    let indexData = indexValues.withUnsafeBufferPointer { Data(buffer: $0) }
                    let weightsSource = SCNGeometrySource(
                        data: weightData, semantic: .boneWeights, vectorCount: vertexCount,
                        usesFloatComponents: true, componentsPerVector: 4,
                        bytesPerComponent: MemoryLayout<Float>.size, dataOffset: 0, dataStride: 16
                    )
                    let indicesSource = SCNGeometrySource(
                        data: indexData, semantic: .boneIndices, vectorCount: vertexCount,
                        usesFloatComponents: false, componentsPerVector: 4,
                        bytesPerComponent: MemoryLayout<UInt16>.size, dataOffset: 0, dataStride: 8
                    )
                    // SceneKit takes the weights and indices through the skinner, not as
                    // regular geometry sources.
                    let geometry = SCNGeometry(sources: sources, elements: [Self.element(primitive.indices)])
                    let skin = SCNSkinner(baseGeometry: geometry, bones: skinBones,
                                          boneInverseBindTransforms: boneInverse,
                                          boneWeights: weightsSource, boneIndices: indicesSource)
                    skin.skeleton = creatureRoot
                    geometry.materials = [material(for: primitive.material)]
                    let vertexNode = SCNNode(geometry: geometry)
                    vertexNode.name = "\(mesh.name)_\(primitiveIndex)"
                    vertexNode.skinner = skin
                    host.addChildNode(vertexNode)
                } else {
                    let geometry = SCNGeometry(sources: sources, elements: [Self.element(primitive.indices)])
                    geometry.materials = [material(for: primitive.material)]
                    let vertexNode = SCNNode(geometry: geometry)
                    vertexNode.name = "\(mesh.name)_\(primitiveIndex)"
                    host.addChildNode(vertexNode)
                }
            }
        }

        // normalise: about 1 unit tall, standing on y = 0, centred on x/z
        let height = max(0.0001, pose.boundsMax.y - pose.boundsMin.y)
        let scale = 1.0 / height
        let centerX = (pose.boundsMin.x + pose.boundsMax.x) / 2
        let centerZ = (pose.boundsMin.z + pose.boundsMax.z) / 2
        creatureRoot.scale = SCNVector3(Float(scale), Float(scale), Float(scale))
        creatureRoot.position = SCNVector3(Float(-centerX * scale), Float(-pose.boundsMin.y * scale), Float(-centerZ * scale))
        modelScale = scale

        cameraMode ? addCameraOnly() : addStudio()
        addGround()
        addSparks(in: creatureRoot)
        addEyes()
    }

    /// Index buffer as raw data: avoids overload ambiguity in SCNGeometryElement.
    private static func element(_ indices: [UInt32]) -> SCNGeometryElement {
        let data = indices.withUnsafeBufferPointer { Data(buffer: $0) }
        return SCNGeometryElement(data: data, primitiveType: .triangles,
                                  primitiveCount: indices.count / 3, bytesPerIndex: 4)
    }

    private func material(for index: Int) -> SCNMaterial {
        let m = SCNMaterial()
        guard index >= 0, index < model.materials.count else { return m }
        let source = model.materials[index]
        m.lightingModel = .physicallyBased
        m.isDoubleSided = source.doubleSided
        if let baseImage = texture(source.baseColorTexture) {
            m.diffuse.contents = baseImage
        } else {
            m.diffuse.contents = UIColor(red: CGFloat(source.baseColor[0]), green: CGFloat(source.baseColor[1]),
                                         blue: CGFloat(source.baseColor[2]), alpha: CGFloat(source.baseColor[3]))
        }
        if source.alphaMode == 2 { m.blendMode = .alpha }
        if let normal = texture(source.normalTexture) {
            m.normal.contents = normal
            m.normal.intensity = CGFloat(source.normalScale)
        }
        if let orm = texture(source.metallicRoughnessTexture) {
            m.metalness.contents = orm
            m.metalness.textureComponents = .blue
            m.roughness.contents = orm
            m.roughness.textureComponents = .green
            m.metalness.intensity = CGFloat(source.metallic)
            m.roughness.intensity = CGFloat(source.roughness)
        } else {
            m.metalness.contents = NSNumber(value: source.metallic)
            m.roughness.contents = NSNumber(value: source.roughness)
        }
        if let occlusion = texture(source.occlusionTexture) {
            m.ambientOcclusion.contents = occlusion
            m.ambientOcclusion.textureComponents = .red
            m.ambientOcclusion.intensity = CGFloat(source.occlusionStrength)
        }
        if source.emissive.count == 3, source.emissive[0] + source.emissive[1] + source.emissive[2] > 0 {
            m.emission.contents = UIColor(red: CGFloat(source.emissive[0]), green: CGFloat(source.emissive[1]), blue: CGFloat(source.emissive[2]), alpha: 1)
            m.emission.intensity = 1.4
        }
        for property in [m.diffuse, m.normal, m.metalness, m.roughness] {
            property.wrapS = .repeat
            property.wrapT = .repeat
            property.mipFilter = .linear
        }
        return m
    }

    private var imageCache: [Int: UIImage] = [:]

    private func texture(_ index: Int) -> UIImage? {
        guard index >= 0, index < model.textures.count else { return nil }
        if let hit = imageCache[index] { return hit }
        guard let image = UIImage(data: model.textures[index].data) else { return nil }
        imageCache[index] = image
        return image
    }

    private func addCameraOnly() {
        addCamera()
    }

    private func addStudio() {
        scene.lightingEnvironment.contents = CreatureLabScene.environmentImage()
        scene.lightingEnvironment.intensity = 1.35

        let key = SCNNode()
        key.name = "key"
        let keyLight = SCNLight()
        keyLight.type = .directional
        keyLight.color = UIColor(red: 1.0, green: 0.955, blue: 0.90, alpha: 1)
        keyLight.intensity = 1900
        keyLight.castsShadow = true
        keyLight.shadowMode = .deferred
        keyLight.shadowSampleCount = 16
        keyLight.shadowRadius = 3
        keyLight.shadowMapSize = CGSize(width: 2048, height: 2048)
        keyLight.automaticallyAdjustsShadowProjection = true
        keyLight.maximumShadowDistance = 12
        key.light = keyLight
        key.eulerAngles = SCNVector3(-0.75, -0.55, 0)
        scene.rootNode.addChildNode(key)

        let rim = SCNNode()
        rim.name = "rim"
        let rimLight = SCNLight()
        rimLight.type = .directional
        rimLight.color = UIColor(red: 0.55, green: 0.70, blue: 1.0, alpha: 1)
        rimLight.intensity = 900
        rim.light = rimLight
        rim.eulerAngles = SCNVector3(-0.25, 2.4, 0)
        scene.rootNode.addChildNode(rim)

        let ambient = SCNNode()
        ambient.name = "ambient"
        let ambientLight = SCNLight()
        ambientLight.type = .ambient
        ambientLight.color = UIColor(red: 0.35, green: 0.42, blue: 0.55, alpha: 1)
        ambientLight.intensity = 220
        ambient.light = ambientLight
        scene.rootNode.addChildNode(ambient)
        addCamera()
    }

    private func addCamera() {
        let camera = SCNCamera()
        camera.fieldOfView = 42
        camera.wantsHDR = true
        camera.bloomIntensity = 0.45
        camera.bloomThreshold = 0.75
        camera.bloomBlurRadius = 12
        camera.wantsExposureAdaptation = false
        camera.screenSpaceAmbientOcclusionIntensity = 0.6
        camera.zNear = 0.02
        camera.zFar = 60
        cameraNode.camera = camera
        cameraNode.name = "camera"
        cameraNode.position = SCNVector3(0.55, 0.62, 1.95)
        cameraNode.look(at: SCNVector3(0, 0.52, 0), up: SCNVector3(0, 1, 0), localFront: SCNVector3(0, 0, -1))
        scene.rootNode.addChildNode(cameraNode)
    }

    private func addGround() {
        let plane = SCNPlane(width: 12, height: 12)
        let material = SCNMaterial()
        material.lightingModel = .physicallyBased
        material.diffuse.contents = UIColor(red: 0.055, green: 0.062, blue: 0.075, alpha: 1)
        material.roughness.contents = NSNumber(value: 0.85)
        material.metalness.contents = NSNumber(value: 0)
        plane.materials = [material]
        let node = SCNNode(geometry: plane)
        node.name = "ground"
        node.eulerAngles = SCNVector3(-Float.pi / 2, 0, 0)
        node.position = SCNVector3(0, 0, 0)
        if cameraMode { node.isHidden = true }
        scene.rootNode.addChildNode(node)
    }

    private func addSparks(in root: SCNNode) {
        for _ in 0..<14 {
            let sphere = SCNSphere(radius: 1)
            sphere.segmentCount = 10
            let material = SCNMaterial()
            material.lightingModel = .constant
            material.diffuse.contents = UIColor(red: 1.0, green: 0.55, blue: 0.18, alpha: 1)
            material.emission.contents = UIColor(red: 1.0, green: 0.42, blue: 0.09, alpha: 1)
            material.emission.intensity = 3.0
            material.writesToDepthBuffer = false
            sphere.materials = [material]
            let node = SCNNode(geometry: sphere)
            node.name = "spark"
            node.scale = SCNVector3(0.0001, 0.0001, 0.0001)
            root.addChildNode(node)
            sparkNodes.append(node)
        }
    }

    private func addEyes() {
        for name in ["Eye.L", "Eye.R"] {
            if let node = scene.rootNode.childNode(withName: name, recursively: true) {
                eyeNodes.append(node)
            }
        }
    }

    // ------------------------------------------------------------------ frame

    func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
        let seconds = time - started
        var power = breathPower
        if let burstStart = breathBurstStart {
            let elapsed = seconds - burstStart
            power = max(power, CreatureLabPose.breathEnvelope(elapsed))
            if elapsed > 2.6 { breathBurstStart = nil }
        }

        pose.update(time: seconds, breathPower: power)

        for (index, node) in boneNodes.enumerated() where index < pose.localMatrices.count {
            node.simdTransform = CreatureLabScene.simd(pose.localMatrices[index])
        }

        // eyes: a small gaze toward the viewer plus an eyelid-less blink approximation
        let blink = CreatureLabScene.blinkAmount(seconds)
        for node in eyeNodes {
            node.scale = SCNVector3(1, 1 - 0.82 * Float(blink), 1)
        }

        updateSparks(seconds: seconds, power: power)

        frames += 1
        if time - fpsWindow > 1.0 {
            fps = Double(frames) / (time - fpsWindow)
            frames = 0
            fpsWindow = time
        }
        if time - lastStatus > 0.3 {
            lastStatus = time
            let m = pose.mouthWorld
            onStatus?(String(format: "%@  口 %.2f,%.2f,%.2f  顎 %.0f°  息 %.2f  %.0ffps",
                             spec.displayName, m.x, m.y, m.z, pose.jawDegrees, power, fps))
        }
    }

    private func updateSparks(seconds: Double, power: Double) {
        if sparks.isEmpty, breathBurstStart != nil {
            sparks = CreatureLabPose.burst(origin: pose.mouthWorld, direction: pose.aimWorld,
                                           power: max(0.35, power), seed: sparkSeed)
        }
        if !sparks.isEmpty {
            sparks = CreatureLabPose.step(sparks, dt: 1.0 / 60.0)
        }
        let height = max(0.0001, pose.boundsMax.y - pose.boundsMin.y)
        for (index, node) in sparkNodes.enumerated() {
            guard index < sparks.count else {
                node.scale = SCNVector3(0.0001, 0.0001, 0.0001)
                continue
            }
            let spark = sparks[index]
            node.position = SCNVector3(Float(spark.x), Float(spark.y), Float(spark.z))
            let s = Float(spark.size * (0.6 + spark.fade) * height)
            node.scale = SCNVector3(s, s, s)
        }
    }
}

// --------------------------------------------------------------------------- helpers

enum CreatureLabScene {
    static func simd(_ m: Mat4) -> simd_float4x4 {
        simd_float4x4(
            SIMD4<Float>(Float(m.m[0]), Float(m.m[1]), Float(m.m[2]), Float(m.m[3])),
            SIMD4<Float>(Float(m.m[4]), Float(m.m[5]), Float(m.m[6]), Float(m.m[7])),
            SIMD4<Float>(Float(m.m[8]), Float(m.m[9]), Float(m.m[10]), Float(m.m[11])),
            SIMD4<Float>(Float(m.m[12]), Float(m.m[13]), Float(m.m[14]), Float(m.m[15]))
        )
    }

    /// Blink pulse every 4.7 s lasting ~0.14 s. The models have no eyelids, so the lab
    /// squashes the eye meshes; it is an approximation, not a morph-target blink.
    static func blinkAmount(_ seconds: Double) -> Double {
        let period = 4.7
        let phase = seconds.truncatingRemainder(dividingBy: period)
        if phase < 0.14 { return sin(phase / 0.14 * Double.pi) }
        return 0
    }

    static func backgroundImage() -> UIImage {
        let size = CGSize(width: 32, height: 512)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { context in
            let colors = [UIColor(red: 0.09, green: 0.13, blue: 0.19, alpha: 1).cgColor,
                          UIColor(red: 0.02, green: 0.03, blue: 0.05, alpha: 1).cgColor]
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0, 1])!
            context.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
        }
    }

    static func environmentImage() -> UIImage {
        let size = CGSize(width: 256, height: 128)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { context in
            let colors = [UIColor(red: 0.30, green: 0.40, blue: 0.58, alpha: 1).cgColor,
                          UIColor(red: 0.05, green: 0.06, blue: 0.08, alpha: 1).cgColor,
                          UIColor(red: 0.20, green: 0.18, blue: 0.15, alpha: 1).cgColor]
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0, 0.55, 1])!
            context.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
            // a soft warm patch that reads as a light source in the reflections
            context.cgContext.setFillColor(UIColor(red: 1.0, green: 0.92, blue: 0.80, alpha: 0.85).cgColor)
            context.cgContext.fillEllipse(in: CGRect(x: 150, y: 18, width: 54, height: 34))
        }
    }
}
#endif
