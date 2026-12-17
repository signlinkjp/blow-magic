import SwiftUI
import ARKit
import SceneKit
import AVFoundation
import Vision
import os
import simd

// Separate experimental world-placement mode. Normal Capture is stopped before entry.
struct ARPlacementScreen: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @ObservedObject var capture:Capture
    @StateObject private var arMedia=MagicMedia()
    @Binding var mic:Bool
    @Binding var sensitivity:Double
    var backTitle=tr("〈 通常カメラ")
    @State private var effect=2
    @State private var touch=false
    @State private var placed=false
    @State private var screenVisible=false
    @State private var faceMode=false
    @State private var targetReady=false
    @State private var faceBoxes:[ARFaceTarget]=[]
    @State private var selectedFace:ARFaceTarget?
    @State private var settings=false
    @State private var displayMode = 0 // 0 full, 1 essential controls, 2 viewing
    @State private var kind = 2
    @State private var proSheet=false
    @State private var scale = 1.0
    @State private var yaw = 0.0
    @State private var reset = 0
    @State private var status = tr("床にカメラを向け、ゆっくり動かしてタップ")
    @State private var allowed = AVCaptureDevice.authorizationStatus(for:.video) == .authorized
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if ARWorldTrackingConfiguration.isSupported && allowed {
                WorldScene(media:arMedia,sound:capture.sfx,touch:touch,kind:kind, scale:$scale, yaw:$yaw, reset:reset, effect:effect, input:Double(max(touch ? 0.75:0,capture.power)), active:phase == .active, faceMode:faceMode, status:$status, placed:$placed, targetReady:$targetReady, faceBoxes:$faceBoxes, selectedFace:$selectedFace)
                    .ignoresSafeArea()
                if displayMode != 2 { GeometryReader { geo in
                    ForEach(Array(faceBoxes.enumerated()),id:\.offset){item in
                        let f=item.element, chosen=selectedFace==item.element
                        RoundedRectangle(cornerRadius:8).stroke(chosen ? Color.green:Color.white.opacity(0.8),lineWidth:chosen ? 3:1.5).frame(width:CGFloat(f.w)*geo.size.width,height:CGFloat(f.h)*geo.size.height).position(x:CGFloat(f.x)*geo.size.width,y:CGFloat(f.y)*geo.size.height)
                    }
                }.ignoresSafeArea().allowsHitTesting(false) }
            } else {
                Text(tr("AR非対応またはカメラ許可がありません。\n戻るボタンで前の画面へ戻ってください。")).multilineTextAlignment(.center).padding()
            }
            VStack(spacing:8) {
                if displayMode != 2 { VStack(spacing:6) {
                    HStack { Button(backTitle) { screenVisible=false;touch=false;arMedia.stop();dismiss() }.disabled(arMedia.busy); Spacer(); Text("AR MAGIC").font(.headline); Button(tr("調整")) { settings.toggle() } }
                    Text(status).font(.caption).frame(maxWidth:.infinity)
                }.padding(10).background(.black.opacity(0.76),in:RoundedRectangle(cornerRadius:14)) }
                Spacer(minLength:12)
                HStack {
                    Spacer()
                    Button {
                        guard !arMedia.busy else { return }
                        touch = false
                        displayMode = (displayMode + 1) % 3
                    } label: {
                        Image(systemName: displayMode == 2 ? "eye" : "eye.slash")
                            .frame(width: 44, height: 44)
                            .background(.black.opacity(0.72), in: Circle())
                    }
                    .accessibilityLabel(displayMode == 2 ? tr("操作パネルを表示") : tr("操作パネルを隠す"))
                }
                if displayMode == 1 {
                    VStack(spacing:6) {
                        HoldCastButton(label:!placed ? tr("床をタップして配置"):faceMode && !targetReady ? tr("顔をタップして選択"):tr("魔法を放つ（長押し）"),enabled:placed && (!faceMode || targetReady) && phase == .active,held:$touch)
                        MediaControls(media:arMedia,cameraReady:placed && phase == .active,cameraNote:placed ? capture.cameraStatus : tr("床をタップして配置"))
                    }.padding(10).background(.black.opacity(0.78),in:RoundedRectangle(cornerRadius:16))
                }
                if displayMode == 2 && arMedia.recording {
                    Button(tr("録画停止")) { arMedia.stop() }.buttonStyle(.borderedProminent)
                }
                if displayMode == 0 {
                ScrollView { VStack(spacing:8) {
                    Picker(tr("キャラクター"),selection:$kind){ if MagicEditionAccess.pro {Text(tr("🐉 ドラゴン")).tag(1)} else {Text(tr("🐉 ドラゴン")+" PRO").tag(1)}; Text(tr("🦖 恐竜")).tag(2) }.pickerStyle(.segmented)
                        .onChange(of:kind){ choice in
                            // No.030: the dragon is the PRO creature; without a purchase the picker
                            // returns to the free T-Rex and the purchase screen opens.
                            if !MagicEditionAccess.pro && choice == 1 { kind = 2; proSheet = true }
                        }
                    HStack { Toggle(tr("人物を狙う"),isOn:$faceMode).font(.subheadline).disabled(!placed);Spacer();Text(faceMode ? (targetReady ? tr("追跡中"):tr("顔をタップ")) : tr("自由方向")).font(.caption) }
                    HStack { Text(tr("サイズ")); Slider(value:$scale,in:0.1...5,step:0.01).accessibilityLabel(tr("サイズ")); Text(String(format:"%.2f×",scale)).font(.caption.monospacedDigit()) }.disabled(arMedia.busy)
                    HStack { Text(tr("向き")); Slider(value:$yaw,in:-180...180,step:1).accessibilityLabel(tr("向き")).disabled(faceMode); Text("\(Int(yaw.rounded()))°").font(.caption.monospacedDigit()) }.disabled(arMedia.busy)
                    Button(tr("リセット")) { scale=1; yaw=0 }.disabled(arMedia.busy)
                    if settings {
                        HStack { Text(tr("感度")); Slider(value:$sensitivity,in:0.5...2).accessibilityLabel(tr("感度")) }
                    }
                    HStack { Text(capture.micStatus).font(.caption); Spacer(); Toggle(tr("息検知"),isOn:$mic).labelsHidden().accessibilityLabel(tr("息検知")) }
                    ProgressView(value:Double(max(touch ? 0.75:0,capture.power))).tint(.mint).accessibilityLabel(tr("息の強さ"))
                    LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:3),spacing:5) {
                        ForEach(Array(Magic.allCases.enumerated()),id:\.offset) { item in
                            let unlocked=MagicEditionAccess.magic(item.offset)
                            Button { if unlocked { capture.sfx.ui("ui_tap");effect=item.offset } else { touch=false;proSheet=true } } label:{VStack(spacing:1){ Text(tr(item.element.rawValue)).font(.subheadline).multilineTextAlignment(.center).minimumScaleFactor(0.75); if !unlocked { Text("PRO").font(.system(size:9,weight:.bold)).opacity(0.85) } }.frame(maxWidth:.infinity,minHeight:44).background(effect==item.offset ? Color.teal:Color.white.opacity(unlocked ? 0.12:0.05),in:RoundedRectangle(cornerRadius:9))}
                            .buttonStyle(.plain).accessibilityAddTraits(effect==item.offset ? .isSelected:[])
                        }
                    }
                    HoldCastButton(label:!placed ? tr("床をタップして配置"):faceMode && !targetReady ? tr("顔をタップして選択"):tr("魔法を放つ（長押し）"),enabled:placed && (!faceMode || targetReady) && phase == .active,held:$touch)
                    MediaControls(media:arMedia,cameraReady:placed && phase == .active,cameraNote:placed ? capture.cameraStatus : tr("床をタップして配置"))
                    HStack { Button(tr("配置を解除")) { touch=false;faceMode=false;reset += 1 }.disabled(arMedia.busy); Spacer(); Text(tr("最大15秒・無音")).font(.caption2) }
                }.padding(12) }.frame(maxHeight:UIScreen.main.bounds.height*0.62).fixedSize(horizontal:false,vertical:true).background(.black.opacity(0.78),in:RoundedRectangle(cornerRadius:16))
                }
            }.padding(12).buttonStyle(.bordered)
        }.foregroundStyle(.white).preferredColorScheme(.dark)
        .sheet(isPresented:$proSheet){ ProScreen() }
        .onAppear {
            screenVisible=true;kind=MagicEditionAccess.creature(kind)
            if kind == 0 { kind = 2 }
            if !MagicEditionAccess.magic(effect) { effect = 1 }
            arMedia.onSound={[weak capture] name in capture?.sfx.ui(name)}
            if phase == .active && ARWorldTrackingConfiguration.isSupported && allowed {capture.setMic(mic);capture.setSensitivity(Float(sensitivity));capture.startAudioOnly()}
            if AVCaptureDevice.authorizationStatus(for:.video) == .notDetermined {
                AVCaptureDevice.requestAccess(for:.video) { ok in DispatchQueue.main.async { guard screenVisible else{return};allowed=ok;if ok && phase == .active && ARWorldTrackingConfiguration.isSupported {capture.setMic(mic);capture.setSensitivity(Float(sensitivity));capture.startAudioOnly()} } }
            }
        }
        .onDisappear { screenVisible=false;touch=false;arMedia.stop() }
        .onChange(of:phase) { p in touch=false;if p == .active && ARWorldTrackingConfiguration.isSupported && allowed {capture.startAudioOnly()} else {arMedia.stop();capture.stop()} }
        .onChange(of:mic) {capture.setMic($0)}
        .onChange(of:sensitivity) {capture.setSensitivity(Float($0))}
        .onChange(of:placed) {if !$0 {touch=false}}
        .onChange(of:targetReady) {if !$0 && faceMode {touch=false}}
        .onChange(of:faceMode) {_ in touch=false;targetReady=false}
    }
}

private struct WorldScene: UIViewRepresentable {
    let media:MagicMedia
    let sound:MagicAudio
    let touch:Bool
    let kind:Int
    @Binding var scale:Double
    @Binding var yaw:Double
    let reset:Int
    let effect:Int
    let input:Double
    let active:Bool
    let faceMode:Bool
    @Binding var status:String
    @Binding var placed:Bool
    @Binding var targetReady:Bool
    @Binding var faceBoxes:[ARFaceTarget]
    @Binding var selectedFace:ARFaceTarget?
    func makeCoordinator()->Coordinator { Coordinator(self) }
    func makeUIView(context:Context)->ARSCNView {
        let view=ARSCNView(frame:.zero)
        view.scene=SCNScene()
        view.automaticallyUpdatesLighting=true
        view.autoenablesDefaultLighting=true
        view.delegate=context.coordinator
        view.session.delegate=context.coordinator
        view.addGestureRecognizer(UITapGestureRecognizer(target:context.coordinator,action:#selector(Coordinator.place(_:))))
        let pinch=UIPinchGestureRecognizer(target:context.coordinator,action:#selector(Coordinator.resize(_:)))
        let rotate=UIRotationGestureRecognizer(target:context.coordinator,action:#selector(Coordinator.turn(_:)))
        let pan=UIPanGestureRecognizer(target:context.coordinator,action:#selector(Coordinator.move(_:)))
        pan.maximumNumberOfTouches=1
        for gesture in [pinch as UIGestureRecognizer,rotate,pan] {
            gesture.delegate=context.coordinator;view.addGestureRecognizer(gesture)
        }
        context.coordinator.view=view
        view.preferredFramesPerSecond=60
        return view
    }
    func updateUIView(_ view:ARSCNView,context:Context) {
        let c=context.coordinator
        let changed=c.parent.faceMode != faceMode
        c.parent=self
        if changed {c.resetTarget()}
        if active && !c.running {
            let config=ARWorldTrackingConfiguration()
            config.planeDetection=[.horizontal]
            config.isLightEstimationEnabled=true
            view.session.run(config)
            c.running=true
            if c.content != nil {c.startTimer()}
        } else if !active && c.running {
            view.session.pause(); c.running=false;c.placementGeneration+=1;c.stopTimer();c.suspend()
        }
        if reset != c.lastReset { c.clear(); c.lastReset=reset }
    }
    static func dismantleUIView(_ view:ARSCNView,coordinator:Coordinator) {
        view.session.pause(); view.delegate=nil; view.session.delegate=nil
        coordinator.parent.media.stop();coordinator.running=false;coordinator.timer?.invalidate();coordinator.timer=nil;coordinator.suspend()
    }
    final class Coordinator:NSObject,ARSCNViewDelegate,ARSessionDelegate,UIGestureRecognizerDelegate {
        var parent:WorldScene
        weak var view:ARSCNView?
        var running=false
        var lastReset=0
        var placementGeneration=0
        var anchor:ARAnchor?
        var content:SCNNode?
        var renderedKind=0
        var timer:Timer?
        var frameInterval=1.0/25
        var frameCost=0.0
        #if DEBUG || BLOWMAGIC_INTERNAL_METRICS
        let devMetrics=ARDevMetrics()
        #endif
        var lastCameraTimestamp=0.0
        var cameraPeriod=0.0
        var fastCameraFrames=0
        var simulation=WorldMagicCore()
        var bounds=WorldMagicCore.Bounds(kind:1)
        var meshNode:SCNNode?
        var worldCreature:CreatureStageController?
        var particleNodes:[Int:SCNNode]=[:]
        var particleShapes:[Int:SCNGeometry]=[:]
        // Recycle detached particles; the six effect geometries are shared.
        var particlePool:[SCNNode]=[]
        var suspended=true
        var lastTick=0.0
        private var filteredARLight=1.0
        var lastScale=1.0,lastYaw=0.0
        var aimYaw=0.0
        var target=ARTargetLock()
        var faces:[ARFaceTarget]=[]
        var lastFaces = -Double.infinity
        var faceBusy=false
        var faceGeneration=0
        let faceQueue=DispatchQueue(label:"magic.ar.faces",qos:.userInitiated)
        init(_ parent:WorldScene){self.parent=parent}
        func message(_ value:String){DispatchQueue.main.async { [weak self] in self?.parent.status=value }}
        func startTimer(){guard running,content != nil,timer==nil else{return};timer=Timer.scheduledTimer(withTimeInterval:frameInterval,repeats:true){[weak self] _ in self?.refresh()}}
        func updateFrameBudget(_ started:Double){
            let cost=ProcessInfo.processInfo.systemUptime-started
            frameCost=frameCost==0 ? cost : frameCost*0.9+cost*0.1
            let thermal=ProcessInfo.processInfo.thermalState
            let idle=simulation.power<0.025 && simulation.particles.isEmpty && !parent.touch && !parent.faceMode && !parent.media.recording
            let desired=ARRenderCadence.interval(cost:frameCost,cameraPeriod:fastCameraFrames>=8 ? cameraPeriod : 0,thermalLimited:thermal == .serious || thermal == .critical,idle:idle)
            if abs(desired-frameInterval)>0.001 {
                frameInterval=desired
                view?.preferredFramesPerSecond=Int((1.0/desired).rounded())
                stopTimer();startTimer()
            }
        }
        func stopTimer(){timer?.invalidate();timer=nil}
        func resetTarget(){faceGeneration+=1;target.clear();faces=[];lastFaces = -Double.infinity;simulation.cancelEmission();publishTarget(ready:false)}
        func publishTarget(ready:Bool){let boxes=faces,selected=target.selected;DispatchQueue.main.async{[weak self] in guard let self=self else{return};if self.parent.faceBoxes != boxes {self.parent.faceBoxes=boxes};if self.parent.selectedFace != selected {self.parent.selectedFace=selected};if self.parent.targetReady != ready {self.parent.targetReady=ready}}}
        func suspend(){guard !suspended || parent.media.recording || parent.placed else{return};suspended=true;parent.sound.cancel(mode:"ar");if parent.media.recording {parent.media.stop()};if target.selected != nil || !faces.isEmpty {resetTarget()};simulation.clear();lastTick=0;filteredARLight=1.0;fastCameraFrames=0;lastCameraTimestamp=0;particleNodes.values.forEach{$0.removeFromParentNode()};particleNodes.removeAll();content?.isHidden=true;setPlaced(false)
            #if DEBUG || BLOWMAGIC_INTERNAL_METRICS
            devMetrics.reset()
            #endif
        }
        func setPlaced(_ value:Bool){if parent.placed != value {parent.placed=value}}
        func clear(){
            placementGeneration+=1
            stopTimer()
            if let anchor=anchor {view?.session.remove(anchor:anchor)}
            suspend();content?.removeFromParentNode(); content=nil; anchor=nil; renderedKind=0;meshNode=nil;worldCreature=nil
            message(tr("床にカメラを向け、ゆっくり動かしてタップ"))
        }
        func gestureRecognizer(_ gestureRecognizer:UIGestureRecognizer,shouldRecognizeSimultaneouslyWith otherGestureRecognizer:UIGestureRecognizer)->Bool {
            (gestureRecognizer is UIPinchGestureRecognizer && otherGestureRecognizer is UIRotationGestureRecognizer) ||
            (gestureRecognizer is UIRotationGestureRecognizer && otherGestureRecognizer is UIPinchGestureRecognizer)
        }
        func gestureRecognizerShouldBegin(_ gestureRecognizer:UIGestureRecognizer)->Bool {
            guard running,content != nil,parent.placed,!parent.media.busy else{return false}
            return gestureRecognizer is UIPinchGestureRecognizer || !parent.faceMode
        }
        @objc func resize(_ gesture:UIPinchGestureRecognizer){
            guard running,parent.placed,!parent.media.busy else{return}
            if gesture.state == .changed {
                parent.scale=ARPlacementPolicy.userScale(parent.scale*Double(gesture.scale))
                gesture.scale=1
            }
        }
        @objc func turn(_ gesture:UIRotationGestureRecognizer){
            guard running,parent.placed,!parent.media.busy,!parent.faceMode else{return}
            if gesture.state == .changed {
                parent.yaw=ARPlacementPolicy.wrapYaw(parent.yaw+Double(gesture.rotation)*180/Double.pi)
                gesture.rotation=0
            }
        }
        // Re-anchor only at drag release; retain the current anchor when the raycast fails.
        @objc func move(_ gesture:UIPanGestureRecognizer){
            guard gesture.state == .ended,running,parent.placed,!parent.media.busy,!parent.faceMode,let view=view else{return}
            placementGeneration+=1
            tryPlacement(gesture.location(in:view),token:placementGeneration,attempt:0)
        }
        @objc func place(_ gesture:UITapGestureRecognizer){
            guard running, let view=view else {return}
            let point=gesture.location(in:view)
            if parent.media.busy && !parent.faceMode {return}
            if parent.faceMode && content != nil {
                let now=ProcessInfo.processInfo.systemUptime
                guard now-lastFaces<=0.5,view.bounds.width>0,view.bounds.height>0 else{resetTarget();message(tr("顔を認識中です"));return}
                simulation.cancelEmission()
                if target.select(faces,x:Double(point.x/view.bounds.width),y:Double(point.y/view.bounds.height),now:now){message(tr("人物を選択しました")) }else{message(tr("顔の枠を1つタップしてください"))}
                return
            }
            placementGeneration+=1
            tryPlacement(point,token:placementGeneration,attempt:0)
        }
        // Keep a tap for up to 2 seconds while the plane map converges.
        // An estimated plane is allowed only after exact/extended existing planes have failed.
        private func tryPlacement(_ point:CGPoint,token:Int,attempt:Int){
            guard running,token==placementGeneration,let view=view,!parent.media.busy,!parent.faceMode else{return}
            if let frame=view.session.currentFrame,case .normal=frame.camera.trackingState {
                let camera=frame.camera.transform.columns.3
                func valid(_ hit:ARRaycastResult)->Bool {
                    let t=hit.worldTransform.columns.3
                    let distance=simd_length(SIMD3<Float>(t.x-camera.x,t.y-camera.y,t.z-camera.z))
                    return ARPlacementPolicy.accepts(distance:Double(distance),belowCamera:Double(camera.y-t.y))
                }
                func ray(_ p:CGPoint,_ mode:ARRaycastQuery.Target)->ARRaycastResult? {
                    guard view.bounds.contains(p),let query=view.raycastQuery(from:p,allowing:mode,alignment:.horizontal) else{return nil}
                    return view.session.raycast(query).first(where:valid)
                }
                let radius=min(view.bounds.width,view.bounds.height)*CGFloat(ARPlacementPolicy.neighborFraction)
                let nearby=ARPlacementPolicy.neighbors(x:Double(point.x),y:Double(point.y),radius:Double(radius)).map{CGPoint(x:$0.x,y:$0.y)}
                let exact=ray(point,.existingPlaneGeometry)
                let extended=exact == nil ? ray(point,.existingPlaneInfinite):nil
                let neighbor=(exact == nil && extended == nil) ? nearby.lazy.compactMap{ray($0,.existingPlaneGeometry)}.first:nil
                let estimated=(attempt>=3 && exact == nil && extended == nil && neighbor == nil) ? ray(point,.estimatedPlane):nil
                if let hit=exact ?? extended ?? neighbor ?? estimated {
                    resetTarget();clear()
                    let next=ARAnchor(transform:hit.worldTransform)
                    anchor=next;view.session.add(anchor:next)
                    message(tr("配置しました。息を吹くか長押しで魔法を放てます"))
                    return
                }
            }
            guard !ARPlacementPolicy.expired(elapsed:Double(attempt+1)*ARPlacementPolicy.retryInterval) else{message(tr("床を認識できません。ゆっくりカメラを動かしてください"));return}
            message(tr("空間を認識中です"))
            DispatchQueue.main.asyncAfter(deadline:.now()+ARPlacementPolicy.retryInterval){[weak self] in self?.tryPlacement(point,token:token,attempt:attempt+1)}
        }
        func renderer(_ renderer:SCNSceneRenderer,didAdd node:SCNNode,for anchor:ARAnchor){
            DispatchQueue.main.async { [weak self, weak node] in
                guard let self=self, let node=node, self.anchor?.identifier==anchor.identifier else{return}
                let content=SCNNode();node.addChildNode(content);self.content=content;self.startTimer();self.refresh()
            }
        }
        func scanFaces(_ frame:ARFrame,view:ARSCNView,now:Double){
            guard !faceBusy,now-lastFaces>=0.14,view.bounds.width>0,view.bounds.height>0 else{return}
            faceBusy=true;let generation=faceGeneration
            let image=frame.capturedImage, intr=frame.camera.intrinsics, pose=frame.camera.transform
            let iw=Double(CVPixelBufferGetWidth(image)),ih=Double(CVPixelBufferGetHeight(image))
            let transform=frame.displayTransform(for:.portrait,viewportSize:view.bounds.size)
            faceQueue.async{[weak self] in
                let request=VNDetectFaceRectanglesRequest()
                let handler=VNImageRequestHandler(cvPixelBuffer:image,orientation:.right,options:[:])
                let observations=(try? handler.perform([request])) != nil ? (request.results ?? []):[]
                let result:[ARFaceTarget]=observations.compactMap{obs in
                    let b=obs.boundingBox
                    let corners=[CGPoint(x:b.minX,y:1-b.minY),CGPoint(x:b.maxX,y:1-b.minY),CGPoint(x:b.minX,y:1-b.maxY),CGPoint(x:b.maxX,y:1-b.maxY)]
                    let raw=corners.map{CGPoint(x:$0.y,y:1-$0.x)};let screen=raw.map{$0.applying(transform)}
                    guard let minX=screen.map({$0.x}).min(),let maxX=screen.map({$0.x}).max(),let minY=screen.map({$0.y}).min(),let maxY=screen.map({$0.y}).max() else{return nil}
                    let x=Double((minX+maxX)/2),y=Double((minY+maxY)/2),w=Double(maxX-minX),h=Double(maxY-minY)
                    guard x>=0,x<=1,y>=0,y<=1,w>0.015,h>0.015 else{return nil}
                    let px=Double(1-b.midY)*iw,py=Double(1-b.midX)*ih
                    let fx=Double(intr.columns.0.x),fy=Double(intr.columns.1.y),cx=Double(intr.columns.2.x),cy=Double(intr.columns.2.y)
                    guard fx>0,fy>0 else{return nil}
                    let extent=max(Double(b.width)*ih,Double(b.height)*iw)
                    let depth=min(8,max(0.45,0.20*max(fx,fy)/max(1,extent)))
                    let p=pose*SIMD4<Float>(Float((px-cx)/fx*depth),Float(-(py-cy)/fy*depth),Float(-depth),1)
                    return ARFaceTarget(x:x,y:y,w:w,h:h,wx:Double(p.x),wy:Double(p.y),wz:Double(p.z))
                }
                DispatchQueue.main.async{[weak self] in guard let self=self else{return};self.faceBusy=false;guard self.running,self.parent.faceMode,self.faceGeneration==generation else{return};self.faces=result;self.lastFaces=now;self.target.update(result,now:now)}
            }
        }
        func refresh(){
            guard running,let content=content,let frame=view?.session.currentFrame,case .normal=frame.camera.trackingState else {suspend();return}
            let frameStart=ProcessInfo.processInfo.systemUptime
            defer {updateFrameBudget(frameStart)}
            #if DEBUG || BLOWMAGIC_INTERNAL_METRICS
            devMetrics.frame(now:frameStart,targetFPS:Int((1.0/frameInterval).rounded()))
            #endif
            if frame.timestamp>0,frame.timestamp != lastCameraTimestamp {
                if lastCameraTimestamp>0 {
                    cameraPeriod=frame.timestamp-lastCameraTimestamp
                    fastCameraFrames=(0.010...0.022).contains(cameraPeriod) ? min(12,fastCameraFrames+1) : 0
                }
                lastCameraTimestamp=frame.timestamp
            }
            suspended=false;content.isHidden=false;setPlaced(true)
            let now=ProcessInfo.processInfo.systemUptime,dt=lastTick==0 ? 1.0/24:now-lastTick;lastTick=now
            if renderedKind != parent.kind {
                content.childNodes.forEach{$0.removeFromParentNode()};particleNodes.removeAll()
                simulation.clear();bounds=WorldMagicCore.Bounds(kind:parent.kind)
                let node=SCNNode();content.addChildNode(node);meshNode=node;renderedKind=parent.kind
                worldCreature=nil
                // No.026-D: the qualified skinned PBR model is part of the shipping AR screen, not a
                // debug extra. It stays best-effort: when the model or its measured rig is missing,
                // the refresh below keeps drawing the procedural mesh (the fallback stays).
                if let view=view {
                    let spec=renderedKind==2 ? CreatureLabSpec.trex : CreatureLabSpec.fireDragon
                    if let (model,_)=CreatureStageAssets.load(spec:spec) {
                        let pose=CreatureLabPose(model:model,spec:spec)
                        if pose.headNode != nil && pose.jawNode != nil {
                            let detail=CreatureStageController(model:model,pose:pose,spec:spec,sceneView:view,worldMode:true)
                            detail.attachWorld(to:node);worldCreature=detail
                            view.scene.lightingEnvironment.contents=CreatureStageLighting.environmentImage()
                            view.scene.lightingEnvironment.intensity=1.25
                            NSLog("AR_WORLD_CREATURE ok kind=%d",renderedKind)
                        } else { NSLog("AR_WORLD_CREATURE fallback kind=%d reason=rig",renderedKind) }
                    } else { NSLog("AR_WORLD_CREATURE fallback kind=%d reason=model",renderedKind) }
                } else { NSLog("AR_WORLD_CREATURE fallback kind=%d reason=no-view",renderedKind) }
            }
            // No.026-C: smooth real scene illumination for the qualified PBR world model.
            if worldCreature != nil,let view=view {
                let measured=frame.lightEstimate.map{Double($0.ambientIntensity)/1000.0} ?? 1.0
                let target=measured.isFinite ? min(1.4,max(0.45,measured)) : 1.0
                filteredARLight += (target-filteredARLight)*(1-exp(-min(0.1,max(0,dt))*5))
                view.scene.lightingEnvironment.intensity=CGFloat(1.25*filteredARLight)
            }
            if abs(lastScale-parent.scale)>0.0001 || abs(lastYaw-parent.yaw)>0.0001 {
                simulation.clear();particleNodes.values.forEach{$0.removeFromParentNode()};particleNodes.removeAll()
                lastScale=parent.scale;lastYaw=parent.yaw
            }
            var ready=true
            if parent.faceMode,let view=view,let anchor=anchor {
                scanFaces(frame,view:view,now:now)
                if now-lastFaces>0.5 {faces=[];target.clear()}
                if let face=target.fresh(now) {
                    let p=simd_inverse(anchor.transform)*SIMD4<Float>(Float(face.wx),Float(face.wy),Float(face.wz),1)
                    let desired=atan2(-Double(p.z),Double(p.x))
                    aimYaw=ARTargetLock.turn(aimYaw,desired,dt:dt)
                    ready=hypot(Double(p.x),Double(p.z))>0.15 && abs(ARTargetLock.delta(aimYaw,desired))<0.30
                }else{ready=false}
                publishTarget(ready:ready)
                if !ready {simulation.cancelEmission()}
            }else{aimYaw=parent.yaw*Double.pi/180;ready=true}
            let input=ready ? parent.input:0
            var origin:CreatureMesh.V?=nil
            if let detail=worldCreature,let p=detail.updateWorld(time:simulation.time,power:simulation.power,effect:parent.effect),
               p.x.isFinite,p.y.isFinite,p.z.isFinite {
                origin=CreatureMesh.V(x:Double(p.x),y:Double(p.y),z:Double(p.z))
            }
            simulation.step(dt:dt,input:input,kind:renderedKind,effect:parent.effect,bounds:bounds,tracking:true,aimYaw:aimYaw,mouthOverride:origin)
            parent.sound.update(mode:"ar",effect:parent.effect,kind:renderedKind,power:Float(simulation.power),touch:parent.touch,ready:ready)
            let scale=Float(ARPlacementPolicy.scale(kind:renderedKind,userScale:parent.scale))
            content.scale=SCNVector3(scale,scale,scale)
            content.eulerAngles.y=Float(aimYaw)
            if worldCreature==nil {meshNode?.geometry=Self.model(renderedKind,time:simulation.time,power:simulation.power,afterglow:simulation.afterglow,bounds:bounds).geometry}
            let alive=Set(simulation.particles.map{$0.id})
            for id in Array(particleNodes.keys) where !alive.contains(id) {
                if let node=particleNodes.removeValue(forKey:id) {node.removeFromParentNode();if particlePool.count<96 {particlePool.append(node)}}
            }
            for p in simulation.particles {
                let node:SCNNode
                if let old=particleNodes[p.id] {node=old} else {
                    let shape:SCNGeometry
                    if let cached=particleShapes[p.effect]{shape=cached}else{
                        let sphere=SCNSphere(radius:1);sphere.segmentCount=8
                        let mat=SCNMaterial(),rgb=WorldMagicCore.color(p.effect)
                        let color=UIColor(red:rgb.0,green:rgb.1,blue:rgb.2,alpha:1)
                        mat.diffuse.contents=color;mat.emission.contents=color;mat.lightingModel = .constant;mat.writesToDepthBuffer=false
                        sphere.materials=[mat];particleShapes[p.effect]=sphere;shape=sphere
                    }
                    node=particlePool.popLast() ?? SCNNode()
                    node.geometry=shape;content.addChildNode(node);particleNodes[p.id]=node
                }
                let v=p.position(relativeTo:aimYaw), radius=Float(p.radius*(p.effect==2 ? 1+p.age:1))
                node.position=SCNVector3(Float(v.x),Float(v.y),Float(v.z))
                node.scale=SCNVector3(radius*(p.effect==0 ? 2.4:1),radius,radius)
                node.opacity=CGFloat(p.opacity*(p.effect==1 ? 0.58:0.9))
            }
            // ARSCNView only: SwiftUI controls and face boxes are separate siblings.
            if let view=view,frame.timestamp>0,parent.media.wantsFrame(now),view.bounds.width>0,view.bounds.height>0 {
                let image=view.snapshot()
                parent.media.ingestComposite(image,viewSize:view.bounds.size,now:now)
            }
        }
        func session(_ session:ARSession,didFailWithError error:Error){message(tr("ARを開始できません。通常カメラに戻ってください"));DispatchQueue.main.async{[weak self] in self?.running=false;self?.stopTimer();self?.suspend()}}
        func sessionWasInterrupted(_ session:ARSession){message(tr("ARが中断されました"));DispatchQueue.main.async{[weak self] in self?.resetTarget();self?.suspend()}}
        func sessionInterruptionEnded(_ session:ARSession){message(tr("床を再認識して配置してください"));DispatchQueue.main.async{[weak self] in self?.clear()}}
        private static let meshMaterial:SCNMaterial={let m=SCNMaterial();m.diffuse.contents=UIColor.white;m.isDoubleSided=true;m.lightingModel = .lambert;return m}()
        static func model(_ kind:Int,time:Double,power:Double,afterglow:Double,bounds:WorldMagicCore.Bounds)->SCNNode {
            let faces=CreatureMesh.pose(kind:kind,time:time)+CreatureMesh.mouth(kind,time:time,power:power,afterglow:afterglow)+CreatureMesh.eyelids(kind,time:time)
            guard !faces.isEmpty else{return SCNNode()}
            var vertices=[SCNVector3]();vertices.reserveCapacity(faces.count*3)
            var rgba=[Float]();rgba.reserveCapacity(faces.count*12)
            var normals=[SCNVector3]();normals.reserveCapacity(faces.count*3)
            for face in faces {
                let a0=bounds.local(CreatureMesh.transform(kind,face.a,face.part,face.jaw,time,power,afterglow))
                let b0=bounds.local(CreatureMesh.transform(kind,face.b,face.part,face.jaw,time,power,afterglow))
                let c0=bounds.local(CreatureMesh.transform(kind,face.c,face.part,face.jaw,time,power,afterglow))
                let a=SCNVector3(Float(a0.x),Float(a0.y),Float(a0.z))
                let b=SCNVector3(Float(b0.x),Float(b0.y),Float(b0.z))
                let c=SCNVector3(Float(c0.x),Float(c0.y),Float(c0.z))
                vertices.append(a);vertices.append(b);vertices.append(c)
                let u=SCNVector3(b.x-a.x,b.y-a.y,b.z-a.z),v=SCNVector3(c.x-a.x,c.y-a.y,c.z-a.z)
                let x=u.y*v.z-u.z*v.y,y=u.z*v.x-u.x*v.z,z=u.x*v.y-u.y*v.x
                let length=max(Float(0.00001),sqrt(x*x+y*y+z*z))
                let normal=SCNVector3(x/length,y/length,z/length)
                let red=Float((face.color>>16)&255)/255
                let green=Float((face.color>>8)&255)/255
                let blue=Float(face.color&255)/255
                for _ in 0..<3 { normals.append(normal);rgba.append(red);rgba.append(green);rgba.append(blue);rgba.append(1) }
            }
            let color=rgba.withUnsafeBufferPointer{ Data(buffer:$0) }
            let colors=SCNGeometrySource(data:color,semantic:.color,vectorCount:vertices.count,usesFloatComponents:true,componentsPerVector:4,bytesPerComponent:4,dataOffset:0,dataStride:16)
            let indices=(0..<vertices.count).map{UInt32($0)}
            let indexData=indices.withUnsafeBufferPointer{Data(buffer:$0)}
            let element=SCNGeometryElement(data:indexData,primitiveType:.triangles,primitiveCount:faces.count,bytesPerIndex:4)
            let geometry=SCNGeometry(sources:[SCNGeometrySource(vertices:vertices),SCNGeometrySource(normals:normals),colors],elements:[element])
            geometry.materials=[meshMaterial]
            return SCNNode(geometry:geometry)
        }
    }
}

#if DEBUG || BLOWMAGIC_INTERNAL_METRICS
// Developer console and, for internal TestFlight builds, the device unified log
// (subsystem jp.signlink.BlowMagic, category BlowMagicDev) plus a local text file in
// Documents that only internal builds expose through the Files app.
// No persistent telemetry beyond that file, no network requests, no customer UI.
private final class ARDevMetrics {
    private let log=Logger(subsystem:"jp.signlink.BlowMagic",category:"BlowMagicDev")
    private static var metricsFileAllowed:Bool{
        #if BLOWMAGIC_INTERNAL_METRICS
        true
        #else
        false
        #endif
    }
    private let file:URL?=ARDevMetrics.metricsFileAllowed ? FileManager.default.urls(for:.documentDirectory,in:.userDomainMask).first?.appendingPathComponent("BlowMagicDevMetrics.txt") : nil
    private var started=0.0
    private var previous=0.0
    private var frames=0
    private var worstGap=0.0
    private var batteryStart:Float = -1
    init(){
        UIDevice.current.isBatteryMonitoringEnabled=true
    }
    private func store(_ line:String){
        guard let file=file else{return}
        let attributes=try? FileManager.default.attributesOfItem(atPath:file.path)
        if let size=attributes?[.size] as? NSNumber,size.intValue>524288 { try? FileManager.default.removeItem(at:file) }
        let data=(line+"\n").data(using:.utf8)!
        if let handle=try? FileHandle(forWritingTo:file){
            handle.seekToEndOfFile();handle.write(data);try? handle.close()
        }else{
            try? data.write(to:file)
        }
    }
    func reset(){started=0;previous=0;frames=0;worstGap=0;batteryStart = -1}
    func frame(now:Double,targetFPS:Int){
        if started==0 {started=now;previous=now;batteryStart=UIDevice.current.batteryLevel;return}
        worstGap=max(worstGap,now-previous);previous=now;frames+=1
        let elapsed=now-started
        guard elapsed>=5 else{return}
        var info=mach_task_basic_info()
        var count=mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size/MemoryLayout<natural_t>.size)
        let result=withUnsafeMutablePointer(to:&info){pointer in
            pointer.withMemoryRebound(to:integer_t.self,capacity:Int(count)){
                task_info(mach_task_self_,task_flavor_t(MACH_TASK_BASIC_INFO),$0,&count)
            }
        }
        let memory=result==KERN_SUCCESS ? String(info.resident_size/1024) : "unknown"
        let battery=UIDevice.current.batteryLevel
        let delta=battery>=0 && batteryStart>=0 ? String(format:"%.1f",(battery-batteryStart)*100) : "unknown"
        let line=String(format:"BlowMagicDev AR fps=%.1f minInstantFps=%.1f targetFps=%d memoryKiB=%@ thermal=%@ batteryDeltaPercent=%@ windowSec=%.1f",Double(frames)/elapsed,1/max(worstGap,0.00001),targetFPS,memory,String(describing:ProcessInfo.processInfo.thermalState),delta,elapsed)
        print(line)
        log.notice("\(line, privacy: .public)")
        store(line)
        started=now;frames=0;worstGap=0;batteryStart=battery
    }
}
#endif
