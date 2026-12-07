import SwiftUI
import ARKit
import SceneKit
import AVFoundation

// Separate experimental world-placement mode. Normal Capture is stopped before entry.
struct ARPlacementScreen: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @ObservedObject var capture:Capture
    @Binding var mic:Bool
    @Binding var sensitivity:Double
    @State private var effect=2
    @State private var touch=false
    @State private var placed=false
    @State private var settings=false
    @State private var kind = 1
    @State private var scale = 1.0
    @State private var yaw = 0.0
    @State private var reset = 0
    @State private var status = "床にカメラを向け、ゆっくり動かしてタップ"
    @State private var allowed = AVCaptureDevice.authorizationStatus(for:.video) == .authorized
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if ARWorldTrackingConfiguration.isSupported && allowed {
                WorldScene(kind:kind, scale:scale, yaw:yaw, reset:reset, effect:effect, input:Double(max(touch ? 0.75:0,capture.power)), active:phase == .active, status:$status, placed:$placed)
                    .ignoresSafeArea()
            } else {
                Text("AR非対応またはカメラ許可がありません。\n通常カメラへ戻ってください。").multilineTextAlignment(.center).padding()
            }
            VStack(spacing:8) {
                VStack(spacing:6) {
                    HStack { Button("〈 通常カメラ") { touch=false; capture.stop(); dismiss() }; Spacer(); Text("AR MAGIC").font(.headline); Button("調整") { settings.toggle() } }
                    Text(status).font(.caption).frame(maxWidth:.infinity)
                }.padding(10).background(.black.opacity(0.76),in:RoundedRectangle(cornerRadius:14))
                Spacer(minLength:12)
                VStack(spacing:8) {
                    Picker("キャラクター",selection:$kind){ Text("🐉 ドラゴン").tag(1); Text("🦖 恐竜").tag(2) }.pickerStyle(.segmented)
                    if settings {
                        HStack { Text("サイズ"); Slider(value:$scale,in:0.5...2).accessibilityLabel("サイズ") }
                        HStack { Text("向き"); Slider(value:$yaw,in:-180...180).accessibilityLabel("向き") }
                        HStack { Text("感度"); Slider(value:$sensitivity,in:0.5...2).accessibilityLabel("感度") }
                    }
                    HStack { Text(capture.micStatus).font(.caption); Spacer(); Toggle("息検知",isOn:$mic).labelsHidden().accessibilityLabel("息検知") }
                    ProgressView(value:Double(max(touch ? 0.75:0,capture.power))).tint(.mint).accessibilityLabel("息の強さ")
                    LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:3),spacing:5) {
                        ForEach(Array(Magic.allCases.enumerated()),id:\.offset) { item in
                            Button { effect=item.offset } label:{Text(item.element.rawValue).font(.subheadline).frame(maxWidth:.infinity,minHeight:44).background(effect==item.offset ? Color.teal:Color.white.opacity(0.12),in:RoundedRectangle(cornerRadius:9))}
                            .buttonStyle(.plain).accessibilityAddTraits(effect==item.offset ? .isSelected:[])
                        }
                    }
                    Text(placed ? "魔法を放つ（長押し）":"床をタップして配置").font(.headline).frame(maxWidth:.infinity,minHeight:48)
                        .background(placed ? (touch ? Color.orange:Color.indigo):Color.gray,in:RoundedRectangle(cornerRadius:12))
                        .gesture(DragGesture(minimumDistance:0).onChanged{_ in if placed {touch=true}}.onEnded{_ in touch=false})
                        .accessibilityAddTraits(.isButton)
                    HStack { Button("配置を解除") { touch=false;reset += 1 }; Spacer(); Text("撮影は通常カメラで").font(.caption2) }
                }.padding(12).background(.black.opacity(0.78),in:RoundedRectangle(cornerRadius:16))
            }.padding(12).buttonStyle(.bordered)
        }.foregroundStyle(.white).preferredColorScheme(.dark)
        .onAppear {
            if phase == .active && ARWorldTrackingConfiguration.isSupported {capture.startAudioOnly()}
            if AVCaptureDevice.authorizationStatus(for:.video) == .notDetermined {
                AVCaptureDevice.requestAccess(for:.video) { ok in DispatchQueue.main.async { allowed=ok } }
            }
        }
        .onDisappear { touch=false;capture.stop() }
        .onChange(of:phase) { p in touch=false;if p == .active && ARWorldTrackingConfiguration.isSupported {capture.startAudioOnly()} else {capture.stop()} }
        .onChange(of:mic) {capture.setMic($0)}
        .onChange(of:sensitivity) {capture.setSensitivity(Float($0))}
        .onChange(of:placed) {if !$0 {touch=false}}
    }
}

private struct WorldScene: UIViewRepresentable {
    let kind:Int
    let scale:Double
    let yaw:Double
    let reset:Int
    let effect:Int
    let input:Double
    let active:Bool
    @Binding var status:String
    @Binding var placed:Bool
    func makeCoordinator()->Coordinator { Coordinator(self) }
    func makeUIView(context:Context)->ARSCNView {
        let view=ARSCNView(frame:.zero)
        view.scene=SCNScene()
        view.automaticallyUpdatesLighting=true
        view.autoenablesDefaultLighting=true
        view.delegate=context.coordinator
        view.session.delegate=context.coordinator
        view.addGestureRecognizer(UITapGestureRecognizer(target:context.coordinator,action:#selector(Coordinator.place(_:))))
        context.coordinator.view=view
        context.coordinator.startTimer()
        return view
    }
    func updateUIView(_ view:ARSCNView,context:Context) {
        let c=context.coordinator
        c.parent=self
        if active && !c.running {
            let config=ARWorldTrackingConfiguration()
            config.planeDetection=[.horizontal]
            config.isLightEstimationEnabled=true
            view.session.run(config)
            c.running=true
        } else if !active && c.running {
            view.session.pause(); c.running=false;c.suspend()
        }
        if reset != c.lastReset { c.clear(); c.lastReset=reset }
    }
    static func dismantleUIView(_ view:ARSCNView,coordinator:Coordinator) {
        view.session.pause(); view.delegate=nil; view.session.delegate=nil
        coordinator.running=false;coordinator.timer?.invalidate();coordinator.timer=nil;coordinator.suspend()
    }
    final class Coordinator:NSObject,ARSCNViewDelegate,ARSessionDelegate {
        var parent:WorldScene
        weak var view:ARSCNView?
        var running=false
        var lastReset=0
        var anchor:ARAnchor?
        var content:SCNNode?
        var renderedKind=0
        var timer:Timer?
        var simulation=WorldMagicCore()
        var bounds=WorldMagicCore.Bounds(kind:1)
        var meshNode:SCNNode?
        var particleNodes:[Int:SCNNode]=[:]
        var lastTick=0.0
        var lastScale=1.0,lastYaw=0.0
        init(_ parent:WorldScene){self.parent=parent}
        func message(_ value:String){DispatchQueue.main.async { [weak self] in self?.parent.status=value }}
        func startTimer(){timer=Timer.scheduledTimer(withTimeInterval:1.0/24,repeats:true){[weak self] _ in self?.refresh()}}
        func suspend(){simulation.clear();lastTick=0;particleNodes.values.forEach{$0.removeFromParentNode()};particleNodes.removeAll();content?.isHidden=true;setPlaced(false)}
        func setPlaced(_ value:Bool){if parent.placed != value {parent.placed=value}}
        func clear(){
            if let anchor=anchor {view?.session.remove(anchor:anchor)}
            suspend();content?.removeFromParentNode(); content=nil; anchor=nil; renderedKind=0;meshNode=nil
            message("床にカメラを向け、ゆっくり動かしてタップ")
        }
        @objc func place(_ gesture:UITapGestureRecognizer){
            guard running, let view=view, let frame=view.session.currentFrame,
                  case .normal=frame.camera.trackingState else {message("空間を認識中です");return}
            let point=gesture.location(in:view)
            guard let query=view.raycastQuery(from:point,allowing:.existingPlaneGeometry,alignment:.horizontal),
                  let hit=view.session.raycast(query).first else {message("床を認識できません。ゆっくりカメラを動かしてください");return}
            clear()
            let next=ARAnchor(transform:hit.worldTransform)
            anchor=next
            view.session.add(anchor:next)
            message("配置しました。息を吹くか長押しで魔法を放てます")
        }
        func renderer(_ renderer:SCNSceneRenderer,didAdd node:SCNNode,for anchor:ARAnchor){
            DispatchQueue.main.async { [weak self, weak node] in
                guard let self=self, let node=node, self.anchor?.identifier==anchor.identifier else{return}
                let content=SCNNode();node.addChildNode(content);self.content=content;self.refresh()
            }
        }
        func refresh(){
            guard running,let content=content,let frame=view?.session.currentFrame,case .normal=frame.camera.trackingState else {suspend();return}
            content.isHidden=false;setPlaced(true)
            let now=ProcessInfo.processInfo.systemUptime,dt=lastTick==0 ? 1.0/24:now-lastTick;lastTick=now
            if renderedKind != parent.kind {
                content.childNodes.forEach{$0.removeFromParentNode()};particleNodes.removeAll()
                simulation.clear();bounds=WorldMagicCore.Bounds(kind:parent.kind)
                let node=SCNNode();content.addChildNode(node);meshNode=node;renderedKind=parent.kind
            }
            if abs(lastScale-parent.scale)>0.0001 || abs(lastYaw-parent.yaw)>0.0001 {
                simulation.clear();particleNodes.values.forEach{$0.removeFromParentNode()};particleNodes.removeAll()
                lastScale=parent.scale;lastYaw=parent.yaw
            }
            simulation.step(dt:dt,input:parent.input,kind:renderedKind,effect:parent.effect,bounds:bounds,tracking:true)
            let scale=Float(parent.scale)*0.45
            content.scale=SCNVector3(scale,scale,scale)
            content.eulerAngles.y=Float(parent.yaw*Double.pi/180)
            meshNode?.geometry=Self.model(renderedKind,time:simulation.time,power:simulation.power,afterglow:simulation.afterglow,bounds:bounds).geometry
            let alive=Set(simulation.particles.map{$0.id})
            for id in Array(particleNodes.keys) where !alive.contains(id) {particleNodes.removeValue(forKey:id)?.removeFromParentNode()}
            for p in simulation.particles {
                let node:SCNNode
                if let old=particleNodes[p.id] {node=old} else {
                    let shape=SCNSphere(radius:1);shape.segmentCount=8
                    let mat=SCNMaterial(),rgb=WorldMagicCore.color(p.effect)
                    let color=UIColor(red:rgb.0,green:rgb.1,blue:rgb.2,alpha:1)
                    mat.diffuse.contents=color;mat.emission.contents=color;mat.lightingModel = .constant;mat.writesToDepthBuffer=false
                    shape.materials=[mat];node=SCNNode(geometry:shape);content.addChildNode(node);particleNodes[p.id]=node
                }
                let v=p.position, radius=Float(p.radius*(p.effect==2 ? 1+p.age:1))
                node.position=SCNVector3(Float(v.x),Float(v.y),Float(v.z))
                node.scale=SCNVector3(radius*(p.effect==0 ? 2.4:1),radius,radius)
                node.opacity=CGFloat(p.opacity*(p.effect==1 ? 0.58:0.9))
            }
        }
        func session(_ session:ARSession,didFailWithError error:Error){message("ARを開始できません。通常カメラに戻ってください");DispatchQueue.main.async{[weak self] in self?.running=false;self?.suspend()}}
        func sessionWasInterrupted(_ session:ARSession){message("ARが中断されました")}
        func sessionInterruptionEnded(_ session:ARSession){message("床を再認識して配置してください");DispatchQueue.main.async{[weak self] in self?.clear()}}
        static func model(_ kind:Int,time:Double,power:Double,afterglow:Double,bounds:WorldMagicCore.Bounds)->SCNNode {
            let faces=CreatureMesh.pose(kind:kind,time:time)+CreatureMesh.mouth(kind,time:time,power:power,afterglow:afterglow)+CreatureMesh.eyelids(kind,time:time)
            let points=faces.flatMap{ face in [face.a,face.b,face.c].map{bounds.local(CreatureMesh.transform(kind,$0,face.part,face.jaw,time,power,afterglow))}}
            guard !points.isEmpty else{return SCNNode()}
            let vertices=points.map{SCNVector3(Float($0.x),Float($0.y),Float($0.z))}
            var rgba=[Float]();var normals=[SCNVector3]()
            for (i,face) in faces.enumerated(){
                let a=vertices[i*3],b=vertices[i*3+1],c=vertices[i*3+2]
                let u=SCNVector3(b.x-a.x,b.y-a.y,b.z-a.z),v=SCNVector3(c.x-a.x,c.y-a.y,c.z-a.z)
                let x=u.y*v.z-u.z*v.y,y=u.z*v.x-u.x*v.z,z=u.x*v.y-u.y*v.x
                let length=max(Float(0.00001),sqrt(x*x+y*y+z*z))
                for _ in 0..<3 { normals.append(SCNVector3(x/length,y/length,z/length));rgba += [Float((face.color>>16)&255)/255,Float((face.color>>8)&255)/255,Float(face.color&255)/255,1] }
            }
            let color=rgba.withUnsafeBufferPointer{ Data(buffer:$0) }
            let colors=SCNGeometrySource(data:color,semantic:.color,vectorCount:vertices.count,usesFloatComponents:true,componentsPerVector:4,bytesPerComponent:4,dataOffset:0,dataStride:16)
            let indices=(0..<vertices.count).map{UInt32($0)}
            let indexData=indices.withUnsafeBufferPointer{Data(buffer:$0)}
            let element=SCNGeometryElement(data:indexData,primitiveType:.triangles,primitiveCount:faces.count,bytesPerIndex:4)
            let geometry=SCNGeometry(sources:[SCNGeometrySource(vertices:vertices),SCNGeometrySource(normals:normals),colors],elements:[element])
            let material=SCNMaterial();material.diffuse.contents=UIColor.white;material.isDoubleSided=true;material.lightingModel = .lambert
            geometry.materials=[material]
            return SCNNode(geometry:geometry)
        }
    }
}
