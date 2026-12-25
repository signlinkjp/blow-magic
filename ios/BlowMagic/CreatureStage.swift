import SwiftUI
import SceneKit
import UIKit
import Metal
import simd

// No.028: the bundled fire dragon stores its whole colour scheme in COLOR_0 over near-white
// albedo maps. SceneKit multiplies the material's diffuse colour by a `.color` geometry source,
// so carrying the attribute through the BMC container is what turns the chalk-white dragon into
// the red one Android already draws through Filament. An all-white attribute (the T-Rex) is
// skipped so its geometry stays exactly as it was.
extension CreatureModel.Primitive {
    func vertexColorSource() -> SCNGeometrySource? {
        guard vertexCount > 0, colors.count == vertexCount * 4 else { return nil }
        var tinted = false
        var i = 0
        while i < colors.count {
            if abs(colors[i] - 1) > 0.002 || abs(colors[i + 1] - 1) > 0.002 || abs(colors[i + 2] - 1) > 0.002 {
                tinted = true
                break
            }
            i += 4
        }
        guard tinted else { return nil }
        let data = colors.withUnsafeBufferPointer { Data(buffer: $0) }
        return SCNGeometrySource(data: data, semantic: .color, vectorCount: vertexCount,
                                 usesFloatComponents: true, componentsPerVector: 4,
                                 bytesPerComponent: MemoryLayout<Float>.size, dataOffset: 0, dataStride: 16)
    }
}

/// No.022-B: the real 3D creature inside the shipping LIVE MAGIC screen (iOS).
///
/// SceneKit draws the converted GLB over the camera preview while
/// `CreatureStageCore` decides everything it does: the jaw opens with the real microphone breath,
/// the head and neck turn toward the detected face, blinking has head/wing/tail follow-through,
/// and the mouth socket is projected to screen coordinates so the 2D magic starts between the
/// teeth. Photos and video frames composite the drawn scene under the magic layer.
final class CreatureStageHandle: ObservableObject {
    fileprivate weak var controller: CreatureStageController?
    @Published var ready = false
    fileprivate weak var customView:CreatureStageUIView?
    /// No.041: 顔の向き (head / neck turn) shared with AR MAGIC. Stored on the handle so a
    /// controller built asynchronously (dragon ↔ T-Rex) adopts the current value when ready.
    private(set) var headYaw: Double = MagicModelAdjust.headYawDefault
    private(set) var headPitch: Double = MagicModelAdjust.headPitchDefault
    func setHead(yaw: Double, pitch: Double) {
        headYaw = MagicModelAdjust.clampHeadYaw(yaw)
        headPitch = MagicModelAdjust.clampHeadPitch(pitch)
        controller?.setHeadAdjust(yaw: headYaw, pitch: headPitch)
    }
    /// No.044: 自動モード offsets (zero in 手動モード). Stored on the handle so a controller or an
    /// imported model adopted a moment later picks up the current automatic pose.
    private(set) var autoYaw: Double = 0
    private(set) var autoPitch: Double = 0
    private(set) var autoBodyYaw: Double = 0
    private(set) var autoBodyPitch: Double = 0
    private(set) var autoBreath: Double = 0
    func setAutoPose(yaw: Double, pitch: Double, bodyYaw: Double = 0, bodyPitch: Double = 0, breath: Double = 0) {
        autoYaw = yaw.isFinite ? yaw : 0
        autoPitch = pitch.isFinite ? pitch : 0
        autoBodyYaw = bodyYaw.isFinite ? bodyYaw : 0
        autoBodyPitch = bodyPitch.isFinite ? bodyPitch : 0
        autoBreath = breath.isFinite ? breath : 0
        controller?.setAutoPose(yaw: autoYaw, pitch: autoPitch)
        customView?.setAutoPose(bodyYaw: autoBodyYaw, bodyPitch: autoBodyPitch, breath: autoBreath)
    }

    /// No.046: 長押しドラッグで移動した画面上の位置 (view points from the framing position). Stored
    /// on the handle so a controller built asynchronously (dragon ↔ T-Rex) adopts the current
    /// offset and the mouth ray, light, shadow and snapshots follow the creature.
    private(set) var stageOffsetX: Double = 0
    private(set) var stageOffsetY: Double = 0
    func setStageOffset(x: Double, y: Double) {
        stageOffsetX = x.isFinite ? x : 0
        stageOffsetY = y.isFinite ? y : 0
        controller?.setStageOffset(x: stageOffsetX, y: stageOffsetY)
        // No.049: the imported (MY MAGIC CREATURE) stage takes the same 長押しドラッグ offset.
        customView?.setStageOffset(x: stageOffsetX, y: stageOffsetY)
    }

    /// No.053: importer watchdog hooks for the imported stage (see CreatureStageUIView).
    @discardableResult func placeCustomNow()->Bool { customView?.placeCustomNow() ?? false }
    func adoptCustomNow(_ scene:SCNScene) { customView?.adoptCustomNow(scene) }

    func mouthRay() -> (point: CGPoint, direction: CGPoint)? { customView?.customMouthRay() ?? controller?.mouthRay() }
    func mouthPoint() -> CGPoint? { customView?.customMouth() ?? controller?.mouthPoint() }
    func feetPoint() -> CGPoint? { controller?.feetPoint() }
    func customAnchor(at point:CGPoint)->[Double]? { customView?.customAnchor(at:point) }
    func snapshot(size: CGSize) -> UIImage? { customView?.customSnapshot(size: size) ?? controller?.snapshot(size: size) }
    func setPower(_ value: Float) { controller?.setPower(value); customView?.setCustomPower(value) }
    func setEffect(_ index: Int) { controller?.setEffect(index); customView?.setCustomEffect(index) }
    func setAim(_ point: CGPoint?, in size: CGSize) { controller?.setAim(point, in: size) }
    func clear() { controller?.clear() }
}

struct CreatureStageView: UIViewRepresentable {
    let handle: CreatureStageHandle
    let kind: Int
    var customScene:SCNScene?=nil
    var customAnchor:[Double]=[0.5,0.65,0.5]
    var customYaw:Double=0
    /// No.038: モデル調整 (model size 0.4×–2.5×, up/down pitch -45°…+45° and left/right yaw).
    var modelScale:Double=MagicModelAdjust.scaleDefault
    var modelPitch:Double=MagicModelAdjust.pitchDefault
    var modelYaw:Double=0
    /// No.050: true while the LIVE settings panel (full or compact) is on screen — the imported
    /// model is then framed in the clear upper area above the panel instead of behind its glass.
    var panelOpen:Bool=false

    func makeUIView(context: Context) -> CreatureStageUIView {
        let view = CreatureStageUIView(handle: handle)
        view.configure(kind:kind,custom:customScene,anchor:customAnchor,yaw:customYaw,modelScale:modelScale,modelPitch:modelPitch,modelYaw:modelYaw,panelOpen:panelOpen)
        return view
    }

    func updateUIView(_ view: CreatureStageUIView, context: Context) {
        view.configure(kind:kind,custom:customScene,anchor:customAnchor,yaw:customYaw,modelScale:modelScale,modelPitch:modelPitch,modelYaw:modelYaw,panelOpen:panelOpen)
    }
}

final class CreatureStageUIView: UIView {
    private let sceneView = SCNView(frame: .zero)
    private let handle: CreatureStageHandle
    private var controller: CreatureStageController?
    private var kind = 0
    private var customScene:SCNScene?
    private var anchor=[0.5,0.65,0.5]
    private let customLamp=SCNNode()
    private var customLightIntensity:Double=0
    private var customLightTime:Double=0
    /// No.048: the mouth light reads the same bounded glow table as the built-in stage.
    private var customEffectIndex=1
    private var customStageStart=ProcessInfo.processInfo.systemUptime
    /// No.029: the imported character gets its own rig, camera and contact shadow, so it is not
    /// drawn with the preview framing that came inside the GLB's scene.
    /// No.048: and it now lives in its OWN clean live-stage SCNScene built exactly like the
    /// built-in CreatureStageController.buildScene (fresh SCNScene, nil background, the built-in
    /// lighting environment + key/rim/bounce/ambient lights, the built-in camera parameters and
    /// the same contact shadow). The importer's preview scene — dark navy backdrop, its preview
    /// camera and its two preview lights — is never handed to the SCNView again.
    private var customRig:SCNNode?
    private var customMesh:SCNNode?
    private var customCamera:SCNNode?
    private var customShadow:SCNNode?
    private var customStage:SCNScene?
    /// No.048: geometry bounds, the local mouth anchor and its world position are computed once
    /// per placement / pose change instead of on every 60 fps magic tick (bounds(of:) walked the
    /// node tree with 8 convertPosition calls per part, and it ran 2-3× per tick while casting).
    private var customBoundsLo=SCNVector3Zero
    private var customBoundsHi=SCNVector3Zero
    private var customHasBounds=false
    private var customAnchorWorld=SCNVector3Zero
    private var customAnchorValid=false
    /// No.051: world-space direction out through the mouth anchor (anchor − body centre), used by
    /// `customMouthRay()` so the imported model's magic leaves the snout like the built-in one.
    private var customAimWorld=SCNVector3Zero
    private var customStageKey=""
    private var customAnchorKey=""
    private var customYawValue:Double=0
    /// No.038: model size / pitch / yaw chosen in the モデル調整 panel (shared with AR mode).
    private var modelScaleValue:Double=MagicModelAdjust.scaleDefault
    private var modelPitchValue:Double=MagicModelAdjust.pitchDefault
    private var modelYawValue:Double=0
    /// No.044: 自動モード pose for the imported (boneless) model — whole-body sway + breathing.
    private var autoBodyYaw:Double=0
    private var autoBodyPitch:Double=0
    private var autoBreath:Double=0
    private var customBaseScale:Double=1
    /// No.049: 長押しドラッグで位置を移動 for the imported model — the same view-point offset the
    /// built-in CreatureStageController receives (LiveStageMove), applied to the rig, the contact
    /// shadow and (through mesh.convertPosition) the cached mouth anchor.
    private var stageOffsetX:Double=0
    private var stageOffsetY:Double=0
    /// No.049: solver placement values kept for the offset maths (refreshed in applyCustomStage).
    private var customRigY:Double=0
    private var customFeetY:Double=0
    private var customCameraDistance:Double=0
    private var customFovDegrees:Double=42
    /// No.050: the LIVE settings panel is on screen → frame the imported model above it.
    private var customPanelOpen=false
    /// No.034: renders the imported scene offscreen at the output size (see customSnapshot).
    private var customRenderer:SCNRenderer?
    /// No.028: bumps on every 3D selection so a slower worker result cannot replace a newer one.
    private var stageGeneration = 0

    init(handle: CreatureStageHandle) {
        self.handle = handle
        super.init(frame: .zero)
        backgroundColor = .clear
        isOpaque = false
        sceneView.frame = bounds
        sceneView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        sceneView.backgroundColor = .clear
        sceneView.isOpaque = false
        sceneView.antialiasingMode = .multisampling4X
        sceneView.preferredFramesPerSecond = 30
        sceneView.isPlaying = true
        sceneView.allowsCameraControl = false
        sceneView.isUserInteractionEnabled = false
        addSubview(sceneView)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func configure(kind:Int,custom:SCNScene?,anchor:[Double],yaw:Double=0,modelScale:Double=MagicModelAdjust.scaleDefault,modelPitch:Double=MagicModelAdjust.pitchDefault,modelYaw:Double=0,panelOpen:Bool=false){
        self.anchor=anchor
        customPanelOpen=panelOpen
        // No.053: this is the live stage view — remember it on the handle as soon as SwiftUI
        // configures it (not only after an adoption), so the importer's watchdog can reach the
        // stage even when an import finished while SwiftUI was rebuilding the representable.
        handle.customView=self
        // No.048: only re-project the cached mouth anchor when the anchor itself changed.
        let anchorKey=anchor.map{"\($0)"}.joined(separator:",")
        if anchorKey != customAnchorKey { customAnchorKey=anchorKey; applyAnchorWorld() }
        let nextScale=MagicModelAdjust.liveScale(modelScale)
        let nextPitch=MagicModelAdjust.pitch(modelPitch)
        let nextYaw=MagicModelAdjust.yaw(modelYaw)
        let adjustChanged=nextScale != modelScaleValue || nextPitch != modelPitchValue || nextYaw != modelYawValue
        modelScaleValue=nextScale
        modelPitchValue=nextPitch
        modelYawValue=nextYaw
        if let custom {
            // No.050: adopt whenever the scene changed OR this view has no working stage yet (a
            // re-created representable / an adoption that could not find the mesh). adoptCustom
            // resolves the mesh from the preview scene or the adopted-mesh cache, so calling it
            // again with the same scene rebuilds the live stage instead of emptying the SCNView.
            if customScene !== custom || customStage == nil { adoptCustom(custom) }
            customYawValue=(yaw.isFinite && yaw >= -180 && yaw <= 180) ? yaw : 0
            applyCustomStage()
        }else{
            if customScene != nil {releaseCustom()}
            setKind(kind)
            if adjustChanged { controller?.setModelAdjust(scale: nextScale, pitch: nextPitch, yaw: nextYaw) }
        }
    }
    /// No.053: the importer's watchdog. Re-solve the imported stage right now and report whether
    /// the character really is placed on screen. A representable that SwiftUI creates while an
    /// import is finishing is configured before it has a size, so the first placement could be
    /// skipped; the layout pass re-runs it, and this lets the importer check a moment later that
    /// the model is on screen instead of silently showing an empty stage.
    @discardableResult func placeCustomNow()->Bool {
        guard customScene != nil, customStage != nil, bounds.width>1, bounds.height>1 else { return false }
        customStageKey=""
        applyCustomStage()
        return customHasBounds && sceneView.scene != nil
    }
    /// No.053: hand the stage the imported scene explicitly (idempotent) — a re-created
    /// representable can miss the update that set the scene.
    func adoptCustomNow(_ scene:SCNScene) {
        if customScene !== scene || customStage == nil { adoptCustom(scene) }
        customStageKey=""
        applyCustomStage()
    }
    /// No.049: 長押しドラッグ offset of the imported model (view points from the framing position).
    func setStageOffset(x:Double,y:Double) {
        let nx=x.isFinite ? x:0, ny=y.isFinite ? y:0
        if abs(nx-stageOffsetX)<0.0001 && abs(ny-stageOffsetY)<0.0001 { return }
        stageOffsetX=nx;stageOffsetY=ny
        if customScene != nil { applyCustomAdjust() }
    }
    /// No.038: imported-model path of the モデル調整 controls.
    private func applyCustomAdjust() {
        guard let rig=customRig else{return}
        // No.044: 自動モード adds the natural whole-body sway on top of the manual yaw / pitch and
        // a breathing swell on the rig scale (both zero / 1.0 in 手動モード).
        let totalYaw=MagicModelAdjust.liveYaw(custom: customYawValue, shared: modelYawValue)+autoBodyYaw
        let yaw=Float(totalYaw)*Float.pi/180
        let pitch=Float(MagicModelAdjust.livePitchXDegrees(modelPitchValue+autoBodyPitch))*Float.pi/180
        rig.simdOrientation=simd_quatf(angle:yaw,axis:simd_float3(0,1,0)) * simd_quatf(angle:pitch,axis:simd_float3(1,0,0))
        let swell=Float(1+AutoShowCore.meshBreathAmount*autoBreath)
        rig.scale=SCNVector3(Float(customBaseScale)*swell,Float(customBaseScale)*swell,Float(customBaseScale)*swell)
        // No.049: the built-in stage pre-multiplies a camera-plane offset onto its root; the imported
        // model gets the same screen-point move through LiveStageMove on the rig position (its
        // camera looks straight ahead from +Z, so yaw and pitch are 0), the contact shadow moves
        // with it and the cached mouth anchor is re-converted below so every cast still starts at
        // the mouth point the marker shows.
        let world=LiveStageMove.worldOffset(offsetX: stageOffsetX, offsetY: stageOffsetY,
                                           cameraYawDegrees: 0, cameraPitchDegrees: 0,
                                           cameraDistance: customCameraDistance, fovDegrees: customFovDegrees,
                                           viewHeight: Double(bounds.height))
        rig.position=SCNVector3(Float(world.x),Float(customRigY)+Float(world.y),Float(world.z))
        if let shadow=customShadow {
            shadow.position=SCNVector3(Float(world.x),Float(customFeetY)+Float(world.y),Float(world.z))
        }
        applyAnchorWorld()
    }
    /// No.044: 自動モード pose for the imported (boneless) model, called per frame from the LIVE
    /// magic step. The mouth anchor is projected from `mesh`, so it follows the sway and swell.
    func setAutoPose(bodyYaw:Double,bodyPitch:Double,breath:Double) {
        let y=bodyYaw.isFinite ? bodyYaw:0, p=bodyPitch.isFinite ? bodyPitch:0, b=breath.isFinite ? breath:0
        if abs(y-autoBodyYaw)<1e-6 && abs(p-autoBodyPitch)<1e-6 && abs(b-autoBreath)<1e-6 { return }
        autoBodyYaw=y;autoBodyPitch=p;autoBreath=b
        if customScene != nil { applyCustomAdjust() }
    }

    /// No.029/No.048: the importer's preview scene (its own camera four units in front, a tilted
    /// parent node, dark navy backdrop and two preview lights) is only a carrier for the mesh.
    /// The mesh is taken out of it and put into a BRAND-NEW live-stage SCNScene that is built the
    /// same way as the built-in CreatureStageController.buildScene() + addLighting() + addCamera()
    /// + addContactShadow() — the exact combination that already draws the T-Rex and dragon over
    /// the live camera on device. The preview scene itself is never handed to the SCNView.
    /// No.050: the imported "custom-mesh" node, remembered for the scene it came in. Build 33
    /// moved the node out of the importer's preview scene on the first adoption
    /// (`removeFromParentNode()`), so any later adoption of the same SCNScene — SwiftUI
    /// re-creating the representable, a second configure, a stage lost mid-session — searched the
    /// preview scene, found no `custom-mesh`, set `sceneView.scene=nil` and the character vanished
    /// for good while the mouth ring and contact shadow stayed on screen (device recording 18:05:
    /// the dragon showed for exactly one frame after the file pick). One cached mesh is kept, so
    /// an adoption can always resolve the character again — and a new import replaces the entry.
    private static var adoptedMesh:(scene:SCNScene,mesh:SCNNode)?
    private static func customMeshNode(for custom:SCNScene)->SCNNode? {
        if let hit=adoptedMesh,hit.scene === custom { return hit.mesh }
        guard let mesh=custom.rootNode.childNode(withName:"custom-mesh",recursively:true) else { return nil }
        adoptedMesh=(scene:custom,mesh:mesh)
        return mesh
    }
    private func adoptCustom(_ custom:SCNScene) {
        // No.050: resolve the mesh FIRST and never tear down a working stage when it is missing.
        guard let mesh=Self.customMeshNode(for:custom) else { return }
        // No.053: adopt a private copy of the cached node and leave the cached node where it is.
        // Until Build 36 the stage took the cached node itself (`removeFromParentNode()`), so two
        // stage views (or a view SwiftUI re-created while the import finished) fought over one
        // node: whichever adopted last emptied the other stage, and a failed lookup could leave a
        // re-created view with no character at all. A clone shares the geometry and materials, so
        // the copy costs nothing while every adoption is now independent and repeatable.
        guard let adopted=mesh.clone() as? SCNNode else { return }
        controller?.stop();controller=nil;handle.controller=nil;handle.ready=false
        sceneView.delegate=nil;self.kind=0
        customRig?.removeFromParentNode();customMesh=nil;customRig=nil
        customCamera?.removeFromParentNode();customCamera=nil
        customShadow?.removeFromParentNode();customShadow=nil
        customLamp.removeFromParentNode()
        customScene=custom
        customStage=nil
        customRenderer=nil
        customHasBounds=false;customAnchorValid=false;customStageKey="";customAnchorKey=""
        customLightIntensity=0;customLightTime=0;customStageStart=ProcessInfo.processInfo.systemUptime
        handle.customView=self
        adopted.eulerAngles=SCNVector3Zero
        adopted.scale=SCNVector3(1,1,1)
        adopted.position=SCNVector3Zero

        // No.048: clean stage scene — exactly the built-in scene recipe.
        let stage=SCNScene()
        stage.background.contents=nil
        stage.lightingEnvironment.contents=CreatureStageLighting.environmentImage()
        stage.lightingEnvironment.intensity=1.45
        let key=SCNNode();let keyLight=SCNLight()
        keyLight.type = .directional
        keyLight.color=UIColor(red:1.0,green:0.955,blue:0.90,alpha:1)
        keyLight.intensity=1950;keyLight.castsShadow=false
        key.light=keyLight;key.eulerAngles=SCNVector3(-0.75,-0.55,0)
        stage.rootNode.addChildNode(key)
        let rim=SCNNode();let rimLight=SCNLight()
        rimLight.type = .directional
        rimLight.color=UIColor(red:0.55,green:0.70,blue:1.0,alpha:1)
        rimLight.intensity=820
        rim.light=rimLight;rim.eulerAngles=SCNVector3(-0.25,2.4,0)
        stage.rootNode.addChildNode(rim)
        let bounce=SCNNode();let bounceLight=SCNLight()
        bounceLight.type = .directional
        bounceLight.color=UIColor(red:0.92,green:0.74,blue:0.58,alpha:1)
        bounceLight.intensity=320;bounceLight.castsShadow=false
        bounce.light=bounceLight;bounce.eulerAngles=SCNVector3(0.85,0.15,0)
        stage.rootNode.addChildNode(bounce)
        let ambient=SCNNode();let ambientLight=SCNLight()
        ambientLight.type = .ambient
        ambientLight.color=UIColor(red:0.35,green:0.42,blue:0.55,alpha:1)
        ambientLight.intensity=175
        ambient.light=ambientLight
        stage.rootNode.addChildNode(ambient)
        // Mouth light: the same short-range omni the built-in stage uses (bounded by mouthGlow).
        let lamp=SCNLight();lamp.type = .omni;lamp.intensity=0;lamp.castsShadow=false
        lamp.attenuationStartDistance=0.02;lamp.attenuationEndDistance=0.60
        customLamp.light=lamp;stage.rootNode.addChildNode(customLamp)
        // Contact shadow: same texture / blend / depth settings as addContactShadow().
        let plane=SCNPlane(width:1,height:0.72)
        let material=SCNMaterial()
        material.lightingModel = .constant
        material.diffuse.contents=CreatureStageLighting.shadowImage()
        material.blendMode = .alpha
        material.writesToDepthBuffer=false
        material.readsFromDepthBuffer=false
        material.isDoubleSided=true
        plane.materials=[material]
        let shadow=SCNNode(geometry:plane)
        shadow.name="custom-shadow"
        shadow.eulerAngles=SCNVector3(-Float.pi/2,0,0)
        shadow.renderingOrder = -1
        stage.rootNode.addChildNode(shadow)
        customShadow=shadow
        // Rig + imported mesh.
        let rig=SCNNode();rig.name="custom-rig"
        stage.rootNode.addChildNode(rig)
        rig.addChildNode(adopted)
        customRig=rig;customMesh=adopted
        // Camera: same parameters as the built-in addCamera().
        let camera=SCNNode();camera.name="custom-stage-camera"
        let cam=SCNCamera()
        cam.fieldOfView=42
        cam.projectionDirection = .vertical
        cam.wantsHDR=true
        cam.bloomIntensity=0.38;cam.bloomThreshold=0.82;cam.bloomBlurRadius=10
        cam.wantsExposureAdaptation=false
        cam.screenSpaceAmbientOcclusionIntensity=0.72
        cam.zNear=0.05;cam.zFar=40
        camera.camera=cam
        stage.rootNode.addChildNode(camera)
        customCamera=camera
        customStage=stage
        sceneView.backgroundColor = .clear
        sceneView.isOpaque = false
        sceneView.scene=stage
        sceneView.pointOfView=camera
        sceneView.isPlaying=true
    }

    private func releaseCustom() {
        customRenderer=nil
        customLamp.removeFromParentNode()
        customRig?.removeFromParentNode();customRig=nil;customMesh=nil
        customCamera?.removeFromParentNode();customCamera=nil
        customShadow?.removeFromParentNode();customShadow=nil
        customStage=nil
        customScene=nil;handle.customView=nil
        customHasBounds=false;customAnchorValid=false;customStageKey="";customAnchorKey=""
        sceneView.scene=nil;sceneView.isPlaying=false
    }

    /// No.048: 1) the placement is solved only when an input really changed (view size, モデル調整
    /// size/pitch/yaw or the imported model's own 向き) — SwiftUI re-runs updateUIView for every face
    /// pass and the old code re-solved bounds + re-set 8 SceneKit properties at 6-10 Hz.
    private func applyCustomStage() {
        guard customScene != nil,let mesh=customMesh,let rig=customRig,let camera=customCamera,
              bounds.width>1,bounds.height>1 else{return}
        let key="\(Int(bounds.width.rounded()))x\(Int(bounds.height.rounded()))|\(modelScaleValue)|\(modelPitchValue)|\(modelYawValue)|\(customYawValue)|\(customPanelOpen ? "panel" : "clear")"
        if key == customStageKey, customHasBounds { return }
        guard let (lo,hi)=CustomStaticScene.bounds(of:mesh),
              let placed=CustomStagePlacement.solve(lo:(Double(lo.x),Double(lo.y),Double(lo.z)),
                                                   hi:(Double(hi.x),Double(hi.y),Double(hi.z)),
                                                   viewWidth:Double(bounds.width),viewHeight:Double(bounds.height),
                                                   frame:customPanelOpen ? CustomStagePlacement.abovePanel : CustomStagePlacement.standard) else{return}
        customStageKey=key
        customBoundsLo=lo;customBoundsHi=hi;customHasBounds=true
        // No.049: keep the solver values for the 長押しドラッグ offset (applyCustomAdjust).
        // No.050: the rig centre follows the feet (feetY + 0.5 × 大きさ) so pinching resizes the
        // imported model from its feet — ground line, contact shadow and mouth anchor stay put,
        // the same way the built-in dragon / T-Rex resize.
        customRigY=CustomStagePlacement.rigCenterY(feetY:placed.feetY,modelScale:modelScaleValue);customFeetY=placed.feetY;customCameraDistance=placed.cameraDistance;customFovDegrees=placed.fovDegrees
        mesh.position=SCNVector3(-(lo.x+hi.x)/2,-(lo.y+hi.y)/2,-(lo.z+hi.z)/2)
        customBaseScale=placed.scale*modelScaleValue
        rig.scale=SCNVector3(Float(customBaseScale),Float(customBaseScale),Float(customBaseScale))
        rig.position=SCNVector3(0,Float(customRigY),0)
        if let cam=camera.camera {
            cam.fieldOfView=CGFloat(placed.fovDegrees)
            cam.projectionDirection = .vertical
            cam.zNear=0.05
            cam.zFar=40
            cam.wantsHDR=true
            cam.bloomIntensity=0.38;cam.bloomThreshold=0.82;cam.bloomBlurRadius=10
            cam.screenSpaceAmbientOcclusionIntensity=0.72
            cam.wantsExposureAdaptation=false
        }
        camera.position=SCNVector3(0,0,Float(placed.cameraDistance))
        camera.look(at:SCNVector3(0,0,0),up:SCNVector3(0,1,0),localFront:SCNVector3(0,0,-1))
        if let shadow=customShadow,let plane=shadow.geometry as? SCNPlane {
            plane.width=CGFloat(placed.shadowWidth)
            plane.height=CGFloat(placed.shadowWidth*0.72)
            shadow.position=SCNVector3(0,Float(placed.feetY),0)
        }
        applyCustomAdjust()
    }
    /// No.048: world position of the mouth anchor (bounds-relative `anchor`) for the cached
    /// geometry bounds. One convertPosition per placement / pose change instead of per tick.
    private func applyAnchorWorld() {
        guard customHasBounds,let mesh=customMesh,anchor.count==3,
              anchor.allSatisfy({$0.isFinite && (0...1).contains($0)}) else { customAnchorValid=false; return }
        let lo=customBoundsLo,hi=customBoundsHi
        let local=SCNVector3(lo.x+(hi.x-lo.x)*Float(anchor[0]),lo.y+(hi.y-lo.y)*Float(anchor[1]),lo.z+(hi.z-lo.z)*Float(anchor[2]))
        let p=mesh.convertPosition(local,to:nil)
        guard p.x.isFinite,p.y.isFinite,p.z.isFinite else { customAnchorValid=false; return }
        customAnchorWorld=SCNVector3(p.x,p.y,p.z)
        customAnchorValid=true
        // No.051: outward direction (anchor − bounds centre) in world space, refreshed with the
        // anchor so a turned / pitched / swaying model aims the way its mouth points.
        let out=mesh.convertVector(SCNVector3(local.x-(lo.x+hi.x)/2,local.y-(lo.y+hi.y)/2,local.z-(lo.z+hi.z)/2),to:nil)
        customAimWorld=(out.x.isFinite && out.y.isFinite && out.z.isFinite) ? out : SCNVector3Zero
    }
    // No.026-B: static imported meshes also receive the selected magic's local light.
    // No.048: bounded through the same MagicVfxCore.mouthGlow table the built-in stage uses.
    func setCustomEffect(_ index:Int) { customEffectIndex=min(5,max(0,index)) }
    func setCustomPower(_ value:Float) {
        guard customScene != nil,customAnchorValid else{return}
        let power=value.isFinite ? Double(min(1,max(0,value))) : 0
        let now=ProcessInfo.processInfo.systemUptime
        let dt=customLightTime == 0 ? 1.0/30.0 : min(0.1,max(0,now-customLightTime))
        customLightTime=now
        let glow=MagicVfxCore.mouthGlow(effect:customEffectIndex,power:power,time:now-customStageStart)
        customLightIntensity += (glow.intensity-customLightIntensity)*(1-exp(-dt*10))
        if customLightIntensity < 0.5 {customLightIntensity=0}
        let p=customAnchorWorld
        customLamp.position=SCNVector3(p.x,p.y+0.06,p.z+0.12)
        customLamp.light?.intensity=CGFloat(customLightIntensity)
        if let light=customLamp.light, customLightIntensity > 0 {
            light.color=UIColor(red: CGFloat(glow.r), green: CGFloat(glow.g), blue: CGFloat(glow.b), alpha: 1)
        }
    }
    func customMouth()->CGPoint? {
        guard customScene != nil,customAnchorValid,bounds.width>0,bounds.height>0 else{return nil}
        let p=sceneView.projectPoint(customAnchorWorld)
        guard p.x.isFinite,p.y.isFinite,p.z.isFinite,p.z>=0,p.z<=1 else{return nil}
        // No.049: an anchor projected just past a screen edge (large 大きさ, a turned model or a
        // 長押しドラッグを移動した model) still casts from the nearest on-screen point instead of
        // silently blocking every cast (`customMouth()` used to return nil → power forced to 0).
        return CGPoint(x:min(bounds.width,max(0,CGFloat(p.x))),y:min(bounds.height,max(0,CGFloat(p.y))))
    }
    func customAnchor(at point:CGPoint)->[Double]? {
        guard customScene != nil,let mesh=customMesh,customHasBounds else{return nil}
        // No.049: every hit is searched (the old single-nearest-hit request returned only the
        // nearest object of the whole stage, so a hit on the contact-shadow plane — or any other
        // stage node in front of the model — made the surface tap do nothing). The nearest surface
        // that belongs to the imported model wins and its world point is converted back to the
        // mesh's own space, the same space the cached bounds were taken in, so the marker lands
        // exactly under the finger.
        let hits=sceneView.hitTest(point,options:[SCNHitTestOption.searchMode:SCNHitTestSearchMode.all.rawValue])
        var chosen:SCNHitTestResult?=nil
        for result in hits {
            var current:SCNNode?=result.node
            while let item=current {if item === mesh {chosen=result;break};current=item.parent}
            if chosen != nil {break}
        }
        guard let hit=chosen else{return nil}
        let p=mesh.convertPosition(hit.worldCoordinates,from:nil)
        let lo=customBoundsLo,hi=customBoundsHi
        func coord(_ v:Float,_ a:Float,_ b:Float)->Double{b-a>0.000001 ? Double(min(1,max(0,(v-a)/(b-a)))):0.5}
        return [coord(p.x,lo.x,hi.x),coord(p.y,lo.y,hi.y),coord(p.z,lo.z,hi.z)]
    }
    /// No.051: the imported model's mouth ray — the anchor point on screen plus the direction the
    /// magic leaves in, the same shape `CreatureStageController.mouthRay()` returns for the
    /// built-in dragon / T-Rex. The direction is the outward vector through the anchor (bounds
    /// centre → anchor), projected to screen and passed through `CustomMouthAim`, which turns a
    /// head-on model into the Build 34 upward plume (0, −1) so it never stalls at the lips.
    func customMouthRay()->(point: CGPoint,direction: CGPoint)? {
        guard customScene != nil,customAnchorValid,bounds.width>0,bounds.height>0 else{return nil}
        let p=sceneView.projectPoint(customAnchorWorld)
        guard p.x.isFinite,p.y.isFinite,p.z.isFinite,p.z>=0,p.z<=1 else{return nil}
        let point=CGPoint(x:min(bounds.width,max(0,CGFloat(p.x))),y:min(bounds.height,max(0,CGFloat(p.y))))
        let aim=customAimWorld
        let tip=sceneView.projectPoint(SCNVector3(customAnchorWorld.x+aim.x*0.10,customAnchorWorld.y+aim.y*0.10,customAnchorWorld.z+aim.z*0.10))
        guard tip.x.isFinite,tip.y.isFinite else{return (point,CGPoint(x:0,y:-1))}
        let d=CustomMouthAim.direction(worldX: Double(aim.x),worldY: Double(aim.y),worldZ: Double(aim.z),
                                       screenX: Double(tip.x-p.x),screenY: Double(tip.y-p.y))
        return (point,CGPoint(x:CGFloat(d.x),y:CGFloat(d.y)))
    }
    /// No.029: the imported scene used to be snapshotted at the screen's 3x scale for every
    /// recorded or photographed frame (tens of milliseconds on the main thread, the same stutter
    /// No.028 removed from the bundled creature).
    /// No.034: it is rendered by its own offscreen SCNRenderer at the output size. Touching the
    /// on-screen SCNView's contentScaleFactor for a snapshot resized the live drawable several
    /// times a second, which is what made the preview wobble while recording.
    /// No.048: the offscreen renderer renders the clean live-stage scene (not the preview scene).
    func customSnapshot(size:CGSize)->UIImage? {
        guard customScene != nil,customStage != nil,bounds.width>0,bounds.height>0,size.width>1,size.height>1 else{return nil}
        if customRenderer == nil, let scene=customStage, let camera=customCamera, let device=MTLCreateSystemDefaultDevice() {
            let renderer=SCNRenderer(device:device,options:nil)
            renderer.scene=scene; renderer.pointOfView=camera; customRenderer=renderer
        }
        if let renderer=customRenderer { return renderer.snapshot(atTime:0,with:size,antialiasingMode:.multisampling2X) }
        return drawableCustomSnapshot(size:size)
    }
    /// Fallback only when no Metal device exists (an older simulator).
    private func drawableCustomSnapshot(size:CGSize)->UIImage? {
        let needed=max(1,min(3,Double(size.width)/Double(bounds.width)))
        let previous=sceneView.contentScaleFactor
        if needed < Double(previous)-0.01 { sceneView.contentScaleFactor=CGFloat(needed) }
        let image=sceneView.snapshot()
        if sceneView.contentScaleFactor != previous { sceneView.contentScaleFactor=previous }
        return image
    }
    func setKind(_ value: Int) {
        guard value != kind else { return }
        kind = value
        stageGeneration &+= 1
        controller?.stop()
        controller = nil
        handle.ready = false
        guard value != 0 else { sceneView.scene = nil; sceneView.isPlaying = false; return }
        let spec = value == 2 ? CreatureLabSpec.trex : CreatureLabSpec.fireDragon
        // No.028: reading the BMC (4 MB of geometry) and building 68k skinned vertices used to
        // happen on the main thread on the first toggle, which froze the live camera for about a
        // second. The model is parsed and the SceneKit scene built on a worker, then adopted here
        // in one step; a newer selection discards the older result.
        let generation = stageGeneration
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            guard let (model, pose) = CreatureStageAssets.load(spec: spec) else {
                NSLog("CreatureStage: model missing for %@", spec.key)
                return
            }
            let built = CreatureStageController(model: model, pose: pose, spec: spec,
                                                sceneView: self.sceneView)
            DispatchQueue.main.async {
                guard self.stageGeneration == generation, self.kind == (spec.key == CreatureLabSpec.trex.key ? 2 : 1) else { return }
                self.controller = built
                built.setModelAdjust(scale: self.modelScaleValue, pitch: self.modelPitchValue, yaw: self.modelYawValue)
                built.setHeadAdjust(yaw: self.handle.headYaw, pitch: self.handle.headPitch)
                built.setAutoPose(yaw: self.handle.autoYaw, pitch: self.handle.autoPitch)
                built.setStageOffset(x: self.handle.stageOffsetX, y: self.handle.stageOffsetY)
                built.stageSize = self.bounds.size
                self.sceneView.scene = built.scene
                self.sceneView.delegate = built
                self.sceneView.pointOfView = built.cameraNode
                self.sceneView.isPlaying = true
                built.start()
                self.handle.controller = built
                self.handle.ready = true
            }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        sceneView.frame = bounds
        controller?.stageSize = bounds.size
        if customScene != nil { applyCustomStage() }
    }

    /// No.053: a stage view that is attached to a window after its scene was adopted (SwiftUI
    /// creates the representable before it has a size) places the character as soon as it is
    /// really in a window; before this, only a later size change would ever run the solver.
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil, customScene != nil { applyCustomStage() }
    }

}

// --------------------------------------------------------------------------- assets

enum CreatureStageAssets {
    private static var cache: [String: (CreatureModel, CreatureLabPose)] = [:]
    private static let lock = NSLock()

    /// No.028: parse both bundled creatures ahead of the first toggle so switching to a 3D
    /// creature does not start from a cold 4 MB decode while the camera is running.
    static func preload() {
        DispatchQueue.global(qos: .utility).async {
            for spec in CreatureLabSpec.all { _ = load(spec: spec) }
        }
    }

    static func load(spec: CreatureLabSpec) -> (CreatureModel, CreatureLabPose)? {
        lock.lock()
        if let hit = cache[spec.key] { lock.unlock(); return hit }
        lock.unlock()
        let name = (spec.assetName as NSString).deletingPathExtension
        let directory = (spec.assetName as NSString).deletingLastPathComponent
        guard let url = Bundle.main.url(forResource: name, withExtension: "bmc", subdirectory: directory)
            ?? Bundle.main.url(forResource: name, withExtension: "bmc") else { return nil }
        do {
            let model = try CreatureModel(data: Data(contentsOf: url))
            let pose = CreatureLabPose(model: model, spec: spec)
            lock.lock(); cache[spec.key] = (model, pose); lock.unlock()
            return (model, pose)
        } catch {
            NSLog("CreatureStage: failed to read %@: %@", url.lastPathComponent, "\(error)")
            return nil
        }
    }
}

// --------------------------------------------------------------------------- controller

final class CreatureStageController: NSObject, SCNSceneRendererDelegate {

    let scene: SCNScene
    let model: CreatureModel
    let pose: CreatureLabPose
    let spec: CreatureLabSpec
    let cameraNode = SCNNode()
    /// The viewport the framing was resolved for; a layout change re-solves it.
    var stageSize: CGSize = .zero {
        didSet { if stageSize != oldValue { applyFraming() } }
    }
    /// Camera and placement resolved for the current viewport (see `CreatureStageCore.framing`).
    private(set) var framing: CreatureStageCore.Framing?
    /// Normalisation (model height -> 1 unit, feet on y = 0) applied before the stage frame.
    private var normaliseMatrix = Mat4()

    private let sceneView: SCNView
    private let worldMode:Bool

    private var boneNodes: [SCNNode] = []
    private let creatureRoot = SCNNode()
    private var started = CACurrentMediaTime()
    private var lastTime: TimeInterval = 0
    private var state = CreatureStageCore.State()
    private var rawPower: Double = 0
    private var effectIndex = 1
    private let magicLight = SCNNode()
    /// No.024: the rim light tints toward the effect colour while a cast is being drawn.
    private let rimNode = SCNNode()
    private static let magicRGB: [(Double,Double,Double)] = [
        (0.72,0.92,1), (0.65,0.90,1), (1.00,0.43,0.09),
        (0.35,0.75,1), (0.24,0.65,1), (1.00,0.48,0.70)
    ]
    private var magicIntensity: Double = 0
    private var aimScreen: CGPoint?
    private var mouthWorld = Vec3()
    private var mouthAxis = Vec3()
    /// No.038: LIVE モデル調整. `userMatrix` is applied on top of the framed root matrix so the
    /// model scales around its feet (0.4×–2.5×) and tilts around its body centre (-45°…+45°);
    /// the camera framing is not re-solved, and every projection (mouth, feet, light) uses it.
    private var userScale: Double = MagicModelAdjust.scaleDefault
    private var userPitch: Double = MagicModelAdjust.pitchDefault
    private var userYaw: Double = 0
    /// No.041: manual 顔の向き offset (head / neck bones) added on top of the tracking cue.
    private var userHeadYaw: Double = MagicModelAdjust.headYawDefault
    private var userHeadPitch: Double = MagicModelAdjust.headPitchDefault
    /// No.044: 自動モード head / neck offset from `AutoShowCore` (zero in 手動モード).
    private var autoHeadYaw: Double = 0
    private var autoHeadPitch: Double = 0
    private var userMatrix = Mat4()
    /// No.046: 長押しドラッグで移動 — screen-point offset from the framed position and the world
    /// translation it resolves to for the current framing (pre-multiplied onto the creature root).
    private var stageOffsetX: Double = 0
    private var stageOffsetY: Double = 0
    private var offsetMatrix = Mat4()
    private let lock = NSLock()
    /// No.041 (world/AR mode): the yaw that turned the rest head aim onto content +X, and the
    /// current head aim direction in the content node's space (so the VFX plume follows the face).
    private var worldAimYaw: Double = 0
    private(set) var worldAim: (x: Double, y: Double, z: Double) = (1, 0, 0)

    init(model: CreatureModel, pose: CreatureLabPose, spec: CreatureLabSpec, sceneView: SCNView, worldMode:Bool=false) {
        self.model = model
        self.pose = pose
        self.spec = spec
        self.sceneView = sceneView
        self.worldMode=worldMode
        self.scene = SCNScene()
        super.init()
        buildScene()
    }

    func start() {
        started = CACurrentMediaTime()
        lastTime = started
        state = CreatureStageCore.State()
    }

    func stop() {
        setPower(0)
        aimScreen = nil
        sceneView.delegate = nil
    }

    func clear() {
        setPower(0)
        aimScreen = nil
        state = CreatureStageCore.State()
    }

    func setPower(_ value: Float) { lock.lock(); rawPower = value.isFinite ? Double(min(1, max(0, value))) : 0; lock.unlock() }

    /// No.041: manual head / neck turn (顔の向き). Safe from the main thread while the renderer
    /// reads it under the same lock.
    func setHeadAdjust(yaw: Double, pitch: Double) {
        let y = MagicModelAdjust.clampHeadYaw(yaw), p = MagicModelAdjust.clampHeadPitch(pitch)
        lock.lock(); userHeadYaw = y; userHeadPitch = p; lock.unlock()
    }
    /// No.044: 自動モード head / neck offset (user-facing degrees). Safe from the main thread while
    /// the renderer reads it under the same lock.
    func setAutoPose(yaw: Double, pitch: Double) {
        let y = yaw.isFinite ? yaw : 0, p = pitch.isFinite ? pitch : 0
        lock.lock(); autoHeadYaw = y; autoHeadPitch = p; lock.unlock()
    }
    func setEffect(_ index: Int) { lock.lock(); effectIndex = min(5,max(0,index)); lock.unlock() }

    /// No.038: apply the モデル調整 size / pitch / yaw sliders. Call on the main thread; re-frames
    /// the model transform only (camera stays where the resolver put it).
    func setModelAdjust(scale: Double, pitch: Double, yaw: Double = 0) {
        let s = MagicModelAdjust.liveScale(scale)
        let p = MagicModelAdjust.pitch(pitch)
        let y = MagicModelAdjust.yaw(yaw)
        lock.lock(); userScale = s; userPitch = p; userYaw = y; lock.unlock()
        // No.038: only the model transform changes while a slider is dragged — the camera
        // framing is already solved, so skip the re-solve and just re-apply the user matrix.
        if framing != nil { applyUserTransform() } else { applyFraming() }
    }

    /// No.046: move the creature in the screen plane (view points from the framed position). The
    /// camera is untouched; the offset is pre-multiplied onto the creature root, so every
    /// projection (mouth ray → magic origin and aim, feet, light, shadow) follows.
    func setStageOffset(x: Double, y: Double) {
        let nx = x.isFinite ? x : 0, ny = y.isFinite ? y : 0
        lock.lock(); stageOffsetX = nx; stageOffsetY = ny; lock.unlock()
        if framing != nil { applyUserTransform() }
    }

    func setAim(_ point: CGPoint?, in size: CGSize) {
        // No.034: the view owns its size (layoutSubviews). The magic overlay's geometry used to
        // overwrite stageSize on every cast step; when the two differed by a point the framing
        // was re-solved back and forth and the creature jumped between two sizes mid-cast.
        if stageSize.width <= 1 || stageSize.height <= 1 { stageSize = size }
        aimScreen = point
    }

    // ------------------------------------------------------------------ scene

    private func buildScene() {
        scene.background.contents = nil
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
                    // ("SCNSkinner: bone indices must be uint8 or uint16") and the skinned mesh then
                    // never follows the rig.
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
                        bytesPerComponent: MemoryLayout<Float>.size, dataOffset: 0, dataStride: 16)
                    let indicesSource = SCNGeometrySource(
                        data: indexData, semantic: .boneIndices, vectorCount: vertexCount,
                        usesFloatComponents: false, componentsPerVector: 4,
                        bytesPerComponent: MemoryLayout<UInt16>.size, dataOffset: 0, dataStride: 8)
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

        // normalise: about 1 unit tall, feet on y = 0, facing the camera
        let height = max(0.0001, pose.boundsMax.y - pose.boundsMin.y)
        let scale = 1.0 / height
        let centerX = (pose.boundsMin.x + pose.boundsMax.x) / 2
        let centerZ = (pose.boundsMin.z + pose.boundsMax.z) / 2
        normaliseMatrix = Mat4.translation(-centerX * scale, -pose.boundsMin.y * scale, -centerZ * scale)
            * Mat4.scale(scale, scale, scale)

        if worldMode {
            pose.update(time:0,breathPower:0)
            let forward=pose.aimWorld
            let yaw=atan2(forward.z,forward.x)
            worldAimYaw=yaw
            let orientation=Mat4.rotation(axis:Vec3(0,1,0),degrees:yaw*180/Double.pi)
            creatureRoot.simdTransform=CreatureStageLighting.simd(orientation*normaliseMatrix)
            // No.037: a bounded, near-field omni light (see MagicVfxCore.mouthGlow) — the old
            // 650·p² light at this range clipped every lit PBR facet to the white/yellow "zebra".
            let light=SCNLight();light.type = .omni;light.intensity=0;light.castsShadow=false
            light.attenuationStartDistance=0.08;light.attenuationEndDistance=1.4;light.attenuationFalloffExponent=2
            magicLight.light=light;creatureRoot.addChildNode(magicLight)
        }else{
            addLighting()
            addContactShadow()
            addCamera()
            applyFraming()
        }
    }

    // Independent pose instance and root for world-space AR; no LIVE camera or shadow.
    func attachWorld(to parent:SCNNode){guard worldMode else{return};parent.addChildNode(creatureRoot)}
    func updateWorld(time:Double,power:Double,effect:Int,vfxScale:Double = 1)->SCNVector3? {
        guard worldMode,pose.headNode != nil,pose.jawNode != nil else{return nil}
        // No.041: the placed creature's head / neck follows the manual 顔の向き offset too; the
        // mouth socket and aim direction below then come from the turned head automatically.
        // No.044: 自動モード adds its natural look-around / windup / strike offset on top.
        lock.lock(); let headY = userHeadYaw; let headP = userHeadPitch; let autoY = autoHeadYaw; let autoP = autoHeadPitch; lock.unlock()
        let hc = MagicModelAdjust.headCue(yawDeg: headY, pitchDeg: headP)
        let ac = MagicModelAdjust.autoHeadCue(yawDeg: autoY, pitchDeg: autoP)
        var stage = CreatureLabPose.StageCue()
        stage.headYaw = MagicModelAdjust.clampAutoCombined(hc.headYaw + ac.headYaw, limit: MagicModelAdjust.autoCombinedYawLimit)
        stage.headPitch = MagicModelAdjust.clampAutoCombined(hc.headPitch + ac.headPitch, limit: MagicModelAdjust.autoCombinedPitchLimit)
        stage.neckYaw = MagicModelAdjust.clampAutoCombined(hc.neckYaw + ac.neckYaw, limit: MagicModelAdjust.autoCombinedNeckYawLimit)
        stage.neckPitch = MagicModelAdjust.clampAutoCombined(hc.neckPitch + ac.neckPitch, limit: MagicModelAdjust.autoCombinedNeckPitchLimit)
        pose.update(time:time,breathPower:power,stage:stage)
        // No.041: head aim in content space = model aim rotated by the placement orientation.
        let aim = pose.aimWorld
        let cy = cos(worldAimYaw), sy = sin(worldAimYaw)
        worldAim = (aim.x * cy + aim.z * sy, aim.y, -aim.x * sy + aim.z * cy)
        for (index,node) in boneNodes.enumerated() where index<pose.localMatrices.count {node.simdTransform=CreatureStageLighting.simd(pose.localMatrices[index])}
        let p=pose.mouthWorld
        // No.037: the glow sits a little in front of the lips and is bounded + pulsed through the
        // shared table, so the jaw and chest catch a warm orange bounce instead of blowing out.
        let forward=pose.aimWorld
        let lamp=SCNVector3(Float(p.x+forward.x*0.12),Float(p.y+forward.y*0.12+0.03),Float(p.z+forward.z*0.12))
        magicLight.position=lamp
        let glow=MagicVfxCore.mouthGlow(effect:effect,power:power,time:time,scale:vfxScale)
        magicLight.light?.intensity=CGFloat(glow.intensity)
        magicLight.light?.color=UIColor(red: CGFloat(glow.r), green: CGFloat(glow.g), blue: CGFloat(glow.b), alpha: 1)
        return creatureRoot.convertPosition(SCNVector3(Float(p.x),Float(p.y),Float(p.z)),to:creatureRoot.parent)
    }

    // ------------------------------------------------------------------ framing

    /// Places the creature and the camera for the current viewport so the whole silhouette stays
    /// inside the frame. Both the transform and the camera come from the shared solver, so the
    /// mouth projection, the magic origin and Android's Filament camera agree.
    private func applyFraming() {
        // No.028: never read the view here — the controller is built on a worker. The view hands
        // its size over through `stageSize` when it adopts the controller or lays out.
        let size = stageSize
        guard size.width > 1, size.height > 1 else { return }
        let bounds = CreatureStageCore.Bounds.of(pose.boundsMin, pose.boundsMax)
        // No.028-B: the dragon is framed on its body and head (wing tips may leave the sides);
        // the T. rex and imported characters keep the whole-silhouette fit they shipped with.
        let resolved = CreatureStageCore.framing(bounds: bounds,
                                                 width: Double(size.width), height: Double(size.height),
                                                 guide: CreatureStageCore.FramingGuide.forCreature(spec.key))
        framing = resolved
        // No.038: scale around the feet (y = 0 after normalisation), tilt around the scaled body
        // centre (y = 0.5·scale) and turn around the vertical axis. Positive slider degrees always
        // mean 上向き: the LIVE model faces +Z toward the camera, so 上向き is a negative X rotation.
        applyUserTransform()
        let cam = resolved.camera
        let yr = cam.yawDegrees * Double.pi / 180
        let pr = cam.pitchDegrees * Double.pi / 180
        cameraNode.position = SCNVector3(
            Float(cam.distance * cos(pr) * sin(yr)),
            Float(cam.targetY + cam.distance * sin(pr)),
            Float(cam.distance * cos(pr) * cos(yr))
        )
        cameraNode.look(at: SCNVector3(0, Float(cam.targetY), 0), up: SCNVector3(0, 1, 0),
                        localFront: SCNVector3(0, 0, -1))
    }

    /// No.038: apply the モデル調整 size / pitch / yaw to the creature root without touching the
    /// camera or re-solving the framing.
    private func applyUserTransform() {
        guard let resolved = framing else { return }
        lock.lock(); let us = userScale, up = userPitch, uy = userYaw; let ox = stageOffsetX, oy = stageOffsetY; lock.unlock()
        let centre = 0.5 * us
        let scaleM = Mat4.scale(us, us, us)
        let pitchM = Mat4.translation(0, centre, 0)
            * Mat4.rotation(axis: Vec3(1, 0, 0), degrees: MagicModelAdjust.livePitchXDegrees(up))
            * Mat4.translation(0, -centre, 0)
        let yawM = Mat4.rotation(axis: Vec3(0, 1, 0), degrees: uy)
        let user = yawM * pitchM * scaleM
        // No.046: 長押しドラッグの画面上オフセットをカメラ平面のワールド移動へ (LiveStageMove).
        let cam = resolved.camera
        let world = LiveStageMove.worldOffset(offsetX: ox, offsetY: oy,
                                               cameraYawDegrees: cam.yawDegrees, cameraPitchDegrees: cam.pitchDegrees,
                                               cameraDistance: cam.distance, fovDegrees: cam.fovDegrees,
                                               viewHeight: Double(stageSize.height))
        let offset = Mat4.translation(world.x, world.y, world.z)
        lock.lock(); userMatrix = user; offsetMatrix = offset; lock.unlock()
        creatureRoot.simdTransform = CreatureStageLighting.simd(offset * user * CreatureStageCore.rootMatrix(resolved.frame) * normaliseMatrix)
    }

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
        if let image = texture(source.baseColorTexture) {
            m.diffuse.contents = image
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
            m.emission.contents = UIColor(red: CGFloat(source.emissive[0]), green: CGFloat(source.emissive[1]),
                                          blue: CGFloat(source.emissive[2]), alpha: 1)
            m.emission.intensity = 1.4
        }
        for property in [m.diffuse, m.normal, m.metalness, m.roughness, m.ambientOcclusion] {
            property.wrapS = .repeat
            property.wrapT = .repeat
            property.minificationFilter = .linear
            property.magnificationFilter = .linear
            property.mipFilter = .linear
            // Preserve skin and scale detail at grazing angles without new textures.
            property.maxAnisotropy = 4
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

    private func addLighting() {
        scene.lightingEnvironment.contents = CreatureStageLighting.environmentImage()
        // No.026-D: a slightly stronger environment plus a brighter key/rim separates the PBR
        // scales and membranes from the background; the ambient is lowered so the same change
        // does not wash the model out.
        scene.lightingEnvironment.intensity = 1.45
        let key = SCNNode()
        let keyLight = SCNLight()
        keyLight.type = .directional
        keyLight.color = UIColor(red: 1.0, green: 0.955, blue: 0.90, alpha: 1)
        keyLight.intensity = 1950
        keyLight.castsShadow = false
        key.light = keyLight
        key.eulerAngles = SCNVector3(-0.75, -0.55, 0)
        scene.rootNode.addChildNode(key)

        let rimLight = SCNLight()
        rimLight.type = .directional
        rimLight.color = UIColor(red: 0.55, green: 0.70, blue: 1.0, alpha: 1)
        rimLight.intensity = 820
        rimNode.light = rimLight
        rimNode.eulerAngles = SCNVector3(-0.25, 2.4, 0)
        scene.rootNode.addChildNode(rimNode)

        // No.024: a warm bounce from below, so the belly and the underside of the jaw are not
        // black holes against a real floor. Cheap (one more directional light, no shadow map).
        let bounce = SCNNode()
        let bounceLight = SCNLight()
        bounceLight.type = .directional
        bounceLight.color = UIColor(red: 0.92, green: 0.74, blue: 0.58, alpha: 1)
        bounceLight.intensity = 320
        bounceLight.castsShadow = false
        bounce.light = bounceLight
        bounce.eulerAngles = SCNVector3(0.85, 0.15, 0)
        scene.rootNode.addChildNode(bounce)

        let ambient = SCNNode()
        let ambientLight = SCNLight()
        ambientLight.type = .ambient
        ambientLight.color = UIColor(red: 0.35, green: 0.42, blue: 0.55, alpha: 1)
        ambientLight.intensity = 175
        ambient.light = ambientLight
        scene.rootNode.addChildNode(ambient)
        let lamp = SCNLight(); lamp.type = .omni; lamp.intensity = 0
        lamp.attenuationStartDistance = 0.02; lamp.attenuationEndDistance = 0.60
        lamp.castsShadow = false; magicLight.light = lamp
        scene.rootNode.addChildNode(magicLight)
    }

    /// A soft contact shadow so the creature sits on the real floor without a visible plane.
    private func addContactShadow() {
        // No.026-D: a wider, shallower ellipse with a two-lobe gradient grounds the feet; the old
        // square 1.5 m plane read as a round dot under the body.
        let plane = SCNPlane(width: 1.85, height: 1.35)
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.diffuse.contents = CreatureStageLighting.shadowImage()
        material.blendMode = .alpha
        material.writesToDepthBuffer = false
        material.readsFromDepthBuffer = false
        material.isDoubleSided = true
        plane.materials = [material]
        let node = SCNNode(geometry: plane)
        node.name = "contactShadow"
        node.eulerAngles = SCNVector3(-Float.pi / 2, 0, 0)
        node.position = SCNVector3(0, 0.002, 0)
        node.renderingOrder = -1
        creatureRoot.addChildNode(node)
    }

    private func addCamera() {
        let cam = CreatureStageCore.camera
        let camera = SCNCamera()
        camera.fieldOfView = CGFloat(cam.fovDegrees)
        camera.projectionDirection = .vertical
        camera.wantsHDR = true
        camera.bloomIntensity = 0.38
        camera.bloomThreshold = 0.82
        camera.bloomBlurRadius = 10
        camera.wantsExposureAdaptation = false
        camera.screenSpaceAmbientOcclusionIntensity = 0.72
        camera.zNear = cam.near
        camera.zFar = cam.far
        cameraNode.camera = camera
        cameraNode.name = "camera"
        scene.rootNode.addChildNode(cameraNode)
    }

    // ------------------------------------------------------------------ frame

    func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
        let seconds = time - started
        let dt = lastTime == 0 ? 1.0 / 60.0 : time - lastTime
        lastTime = time

        // No.028: the view's size arrives through `stageSize`; this callback runs on the render
        // thread, so it must not read UIKit.
        guard stageSize.width > 1, stageSize.height > 1 else { return }
        let size = stageSize
        let width = Double(size.width)
        let height = Double(size.height)
        let stageCamera = framing?.camera ?? CreatureStageCore.camera
        let vp = CreatureStageCore.viewProjection(stageCamera, width: width, height: height)
        // No.038: the head-tracking anchor and mouth light must follow the モデル調整 transform.
        let stageFrame = framing?.frame ?? CreatureStageCore.frame
        lock.lock(); let um = userMatrix; let om = offsetMatrix; lock.unlock()
        let stageMatrix = om * um * CreatureStageCore.rootMatrix(stageFrame) * normaliseMatrix
        let anchorWorld = stageMatrix.transform(pose.mouthWorld)
        let anchor = CreatureStageCore.project(anchorWorld, vp, width: width, height: height)

        let aim = aimScreen
        lock.lock(); let breath = rawPower; let activeEffect = effectIndex; lock.unlock()
        var input = CreatureStageCore.Input(rawPower: breath, seconds: seconds, dt: dt)
        input.width = width
        input.height = height
        input.anchorX = anchor.x
        input.anchorY = anchor.y
        if let aim {
            input.targeting = true
            input.targetX = Double(aim.x)
            input.targetY = Double(aim.y)
        }
        state = CreatureStageCore.step(previous: state, input: input, spec: spec)

        var cue = CreatureLabPose.StageCue()
        // No.041: the manual 顔の向き offset adds on top of the automatic face tracking.
        // No.044: 自動モード adds its natural look-around / windup / strike offset on top of both.
        lock.lock(); let headY = userHeadYaw; let headP = userHeadPitch; let autoY = autoHeadYaw; let autoP = autoHeadPitch; lock.unlock()
        let hc = MagicModelAdjust.headCue(yawDeg: headY, pitchDeg: headP)
        let ac = MagicModelAdjust.autoHeadCue(yawDeg: autoY, pitchDeg: autoP)
        cue.headYaw = state.headYaw + hc.headYaw + ac.headYaw
        cue.headPitch = state.headPitch + hc.headPitch + ac.headPitch
        cue.neckYaw = state.neckYaw + hc.neckYaw + ac.neckYaw
        cue.neckPitch = state.neckPitch + hc.neckPitch + ac.neckPitch
        if autoY != 0 || autoP != 0 {
            cue.headYaw = MagicModelAdjust.clampAutoCombined(cue.headYaw, limit: MagicModelAdjust.autoCombinedYawLimit)
            cue.headPitch = MagicModelAdjust.clampAutoCombined(cue.headPitch, limit: MagicModelAdjust.autoCombinedPitchLimit)
            cue.neckYaw = MagicModelAdjust.clampAutoCombined(cue.neckYaw, limit: MagicModelAdjust.autoCombinedNeckYawLimit)
            cue.neckPitch = MagicModelAdjust.clampAutoCombined(cue.neckPitch, limit: MagicModelAdjust.autoCombinedNeckPitchLimit)
        }
        cue.blinkDip = state.blinkDip
        cue.blink = state.blink
        cue.wingKick = state.wingKick
        cue.tailKick = state.tailKick
        pose.update(time: seconds, breathPower: state.power, stage: cue)

        for (index, node) in boneNodes.enumerated() where index < pose.localMatrices.count {
            node.simdTransform = CreatureStageLighting.simd(pose.localMatrices[index])
        }

        // A bounded, smoothly decaying light illuminates the actual model materials. No.024 raised
        // the cast response from power^2 to power^1.5; No.037 routes both modes through the shared
        // bounded glow table (MagicVfxCore.mouthGlow) so PBR facets never clip to "zebra" stripes.
        let glow = MagicVfxCore.mouthGlow(effect: activeEffect, power: state.power, time: seconds)
        let targetIntensity = glow.intensity
        let blend = 1 - exp(-min(0.05,max(0,dt))*10)
        magicIntensity += (targetIntensity-magicIntensity)*blend
        if magicIntensity < 0.5 { magicIntensity = 0 }
        magicLight.light?.intensity = CGFloat(magicIntensity)
        magicLight.light?.color = UIColor(red: CGFloat(glow.r), green: CGFloat(glow.g), blue: CGFloat(glow.b), alpha: 1)
        // No.024: the rim light picks up the effect colour and brightens as the cast builds, so
        // the creature is reflected in its own magic instead of only being lit from the front.
        if let rim = rimNode.light {
            let base=(0.55,0.70,1.0), tint=Self.magicRGB[activeEffect]
            let mix=min(0.35, 0.35*state.power)
            rim.color = UIColor(red: CGFloat(base.0+(tint.0-base.0)*mix),
                                green: CGFloat(base.1+(tint.1-base.1)*mix),
                                blue: CGFloat(base.2+(tint.2-base.2)*mix), alpha: 1)
            rim.intensity = CGFloat(700+320*state.power)
        }
        let socket = pose.mouthWorld
        let placedSocket = stageMatrix.transform(socket)
        magicLight.position = SCNVector3(Float(placedSocket.x),Float(placedSocket.y)+0.06,Float(placedSocket.z)+0.12)
        lock.lock()
        mouthWorld = pose.mouthWorld
        mouthAxis = pose.aimWorld
        lock.unlock()
    }

    // ------------------------------------------------------------------ output

    /// Mouth socket in view points, projected by the same camera that drew the scene.
    func mouthPoint() -> CGPoint? { mouthRay()?.point }

    func mouthRay() -> (point: CGPoint, direction: CGPoint)? {
        lock.lock()
        let axis = mouthAxis
        let world = mouthWorld
        lock.unlock()
        // No.024: `pose.mouthWorld` is in the creature's model space. The stage places the model
        // through `creatureRoot` (normalise + framing), and `feetPoint()` already applies that
        // transform before projecting. Projecting the bare model-space mouth put the socket where
        // the creature would be at the origin at scale 1 — off screen for the dragon, and below
        // the jaw for the T-Rex — so the flame never actually started at the mouth.
        let matrix = creatureRoot.simdWorldTransform
        let placed = matrix * SIMD4<Float>(Float(world.x), Float(world.y), Float(world.z), 1)
        let point = sceneView.projectPoint(SCNVector3(placed.x, placed.y, placed.z))
        guard point.x.isFinite, point.y.isFinite, point.z >= 0, point.z <= 1 else { return nil }
        let bounds = sceneView.bounds
        guard point.x >= -40, point.y >= -40, point.x <= Float(bounds.width) + 40, point.y <= Float(bounds.height) + 40 else { return nil }
        // Project both ends with the same model transform, including manual pitch and yaw.
        let delta = matrix * SIMD4<Float>(Float(axis.x), Float(axis.y), Float(axis.z), 0)
        let tip = placed + delta * Float(0.10)
        let end = sceneView.projectPoint(SCNVector3(tip.x, tip.y, tip.z))
        let dx = CGFloat(end.x - point.x), dy = CGFloat(end.y - point.y)
        guard dx.isFinite, dy.isFinite else { return nil }
        // Near head-on, shrink screen travel smoothly instead of amplifying tiny jitter.
        let length = max(2, hypot(dx, dy))
        return (CGPoint(x: CGFloat(point.x), y: CGFloat(point.y)), CGPoint(x: dx/length, y: dy/length))
    }

    func feetPoint() -> CGPoint? {
        let world = creatureRoot.simdWorldTransform * SIMD4<Float>(0, 0, 0, 1)
        let point = sceneView.projectPoint(SCNVector3(world.x, world.y, world.z))
        guard point.x.isFinite, point.y.isFinite else { return nil }
        return CGPoint(x: CGFloat(point.x), y: CGFloat(point.y))
    }

    /// The scene alone, transparent, at the requested size (for photo/video compositing).
    /// No.034: a dedicated offscreen SCNRenderer renders it at the output's pixel size. The old
    /// version lowered the ON-SCREEN SCNView's contentScaleFactor to 1x, called its snapshot() and
    /// restored the scale — for every recorded frame. Changing the content scale of a visible view
    /// resizes its Metal drawable and forces a re-render, so the live 3D preview kept flickering,
    /// dimming and jumping while a video was recorded (and the main thread paid a synchronous
    /// SceneKit pass per frame on top of it). The on-screen view is now never touched.
    private var offscreen:SCNRenderer?
    private var offscreenChecked=false
    private func offscreenRenderer()->SCNRenderer?{
        if !offscreenChecked {
            offscreenChecked=true
            if let device=MTLCreateSystemDefaultDevice(){
                let renderer=SCNRenderer(device:device,options:nil)
                renderer.scene=scene; renderer.pointOfView=cameraNode; offscreen=renderer
            }
        }
        return offscreen
    }
    func snapshot(size: CGSize) -> UIImage? {
        guard size.width > 1, size.height > 1 else { return nil }
        if let renderer=offscreenRenderer() { return renderer.snapshot(atTime:0,with:size,antialiasingMode:.multisampling2X) }
        return drawableSnapshot(size: size)
    }
    /// Fallback only when no Metal device exists (an older simulator): the live view is asked for
    /// its image at the output scale and immediately restored.
    private func drawableSnapshot(size: CGSize) -> UIImage? {
        // No.028: a video frame only needs about 480x960, so the drawable scale is lowered to
        // match, then restored.
        let boundsWidth = max(1, sceneView.bounds.width)
        let needed = max(1, min(3, size.width / boundsWidth))
        let previous = sceneView.contentScaleFactor
        if needed < previous - 0.01 { sceneView.contentScaleFactor = needed }
        let image = sceneView.snapshot()
        if sceneView.contentScaleFactor != previous { sceneView.contentScaleFactor = previous }
        if abs(image.size.width - size.width) < 1 && abs(image.size.height - size.height) < 1 { return image }
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}

// --------------------------------------------------------------------------- helpers

enum CreatureStageLighting {
    static func simd(_ m: Mat4) -> simd_float4x4 {
        simd_float4x4(
            SIMD4<Float>(Float(m.m[0]), Float(m.m[1]), Float(m.m[2]), Float(m.m[3])),
            SIMD4<Float>(Float(m.m[4]), Float(m.m[5]), Float(m.m[6]), Float(m.m[7])),
            SIMD4<Float>(Float(m.m[8]), Float(m.m[9]), Float(m.m[10]), Float(m.m[11])),
            SIMD4<Float>(Float(m.m[12]), Float(m.m[13]), Float(m.m[14]), Float(m.m[15]))
        )
    }

    static func environmentImage() -> UIImage {
        // No.024: a 256x128 equirect instead of a three-band strip. A visible horizon, a warm sun
        // and a cool bounce from the floor give the PBR materials something to reflect, which is
        // what separates a lit model from a flat one on a phone screen.
        let size = CGSize(width: 256, height: 128)
        return UIGraphicsImageRenderer(size: size).image { context in
            let cg = context.cgContext
            let colors = [UIColor(red: 0.16, green: 0.27, blue: 0.52, alpha: 1).cgColor,
                          UIColor(red: 0.44, green: 0.52, blue: 0.66, alpha: 1).cgColor,
                          UIColor(red: 0.72, green: 0.66, blue: 0.58, alpha: 1).cgColor,
                          UIColor(red: 0.22, green: 0.19, blue: 0.17, alpha: 1).cgColor,
                          UIColor(red: 0.08, green: 0.07, blue: 0.07, alpha: 1).cgColor]
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray,
                                         locations: [0, 0.34, 0.52, 0.56, 1]) {
                cg.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
            }
            // Sun: a hot disc with two soft haloes, placed above the horizon.
            let sun = CGPoint(x: size.width*0.72, y: size.height*0.20)
            if let halo = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                     colors: [UIColor(red: 1.0, green: 0.93, blue: 0.78, alpha: 0.95).cgColor,
                                              UIColor(red: 1.0, green: 0.86, blue: 0.62, alpha: 0.35).cgColor,
                                              UIColor(red: 1.0, green: 0.80, blue: 0.55, alpha: 0).cgColor] as CFArray,
                                     locations: [0, 0.30, 1]) {
                cg.drawRadialGradient(halo, startCenter: sun, startRadius: 0, endCenter: sun, endRadius: 34, options: [])
            }
            if let disc = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                     colors: [UIColor(white: 1, alpha: 1).cgColor,
                                              UIColor(red: 1, green: 0.95, blue: 0.84, alpha: 0).cgColor] as CFArray,
                                     locations: [0, 1]) {
                cg.drawRadialGradient(disc, startCenter: sun, startRadius: 0, endCenter: sun, endRadius: 12, options: [])
            }
            // Cool sky patch opposite the sun, so the rim side has something to pick up.
            let sky = CGPoint(x: size.width*0.16, y: size.height*0.10)
            if let fill = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                     colors: [UIColor(red: 0.55, green: 0.72, blue: 1, alpha: 0.35).cgColor,
                                              UIColor(red: 0.55, green: 0.72, blue: 1, alpha: 0).cgColor] as CFArray,
                                     locations: [0, 1]) {
                cg.drawRadialGradient(fill, startCenter: sky, startRadius: 0, endCenter: sky, endRadius: 46, options: [])
            }
        }
    }

    static func shadowImage() -> UIImage {
        // No.026-D: two lobes in one texture — a dense core under the feet and a wide, faint veil.
        let size = CGSize(width: 128, height: 128)
        return UIGraphicsImageRenderer(size: size).image { context in
            let cg = context.cgContext
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let veil = [UIColor(white: 0, alpha: 0.26).cgColor, UIColor(white: 0, alpha: 0).cgColor]
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: veil as CFArray, locations: [0, 1]) {
                cg.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center, endRadius: size.width / 2, options: [])
            }
            let core = [UIColor(white: 0, alpha: 0.40).cgColor, UIColor(white: 0, alpha: 0).cgColor]
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: core as CFArray, locations: [0.15, 1]) {
                cg.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center, endRadius: size.width * 0.32, options: [])
            }
        }
    }
}
