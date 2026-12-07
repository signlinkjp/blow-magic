import SwiftUI
import ARKit
import SceneKit
import AVFoundation

// Separate experimental world-placement mode. Normal Capture is stopped before entry.
struct ARPlacementScreen: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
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
                WorldScene(kind:kind, scale:scale, yaw:yaw, reset:reset, active:phase == .active, status:$status)
                    .ignoresSafeArea()
            } else {
                Text("AR非対応またはカメラ許可がありません。\n通常カメラへ戻ってください。").multilineTextAlignment(.center).padding()
            }
            VStack(spacing:8) {
                HStack { Button("〈 通常カメラ") { dismiss() }; Spacer(); Text("AR配置・試作").font(.headline) }
                Text(status).font(.caption).frame(maxWidth:.infinity)
                Spacer()
                Picker("キャラクター",selection:$kind){ Text("🐉 ドラゴン").tag(1); Text("🦖 恐竜").tag(2) }.pickerStyle(.segmented)
                HStack { Text("サイズ"); Slider(value:$scale,in:0.5...2) }
                HStack { Text("向き"); Slider(value:$yaw,in:-180...180) }
                Button("配置を解除") { reset += 1 }
                Text("配置・サイズ・回転の検証用。魔法と撮影は通常カメラで利用できます。").font(.caption2)
            }.padding(14).background(alignment:.bottom){Color.clear}.buttonStyle(.borderedProminent)
        }.foregroundStyle(.white).preferredColorScheme(.dark)
        .onAppear {
            if AVCaptureDevice.authorizationStatus(for:.video) == .notDetermined {
                AVCaptureDevice.requestAccess(for:.video) { ok in DispatchQueue.main.async { allowed=ok } }
            }
        }
    }
}

private struct WorldScene: UIViewRepresentable {
    let kind:Int
    let scale:Double
    let yaw:Double
    let reset:Int
    let active:Bool
    @Binding var status:String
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
            view.session.pause(); c.running=false
        }
        if reset != c.lastReset { c.clear(); c.lastReset=reset }
        c.refresh()
    }
    static func dismantleUIView(_ view:ARSCNView,coordinator:Coordinator) {
        view.session.pause(); view.delegate=nil; view.session.delegate=nil
        coordinator.running=false
    }
    final class Coordinator:NSObject,ARSCNViewDelegate,ARSessionDelegate {
        var parent:WorldScene
        weak var view:ARSCNView?
        var running=false
        var lastReset=0
        var anchor:ARAnchor?
        var content:SCNNode?
        var renderedKind=0
        init(_ parent:WorldScene){self.parent=parent}
        func message(_ value:String){DispatchQueue.main.async { [weak self] in self?.parent.status=value }}
        func clear(){
            if let anchor=anchor {view?.session.remove(anchor:anchor)}
            content?.removeFromParentNode(); content=nil; anchor=nil; renderedKind=0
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
            message("配置しました。サイズ・向きを調整できます")
        }
        func renderer(_ renderer:SCNSceneRenderer,didAdd node:SCNNode,for anchor:ARAnchor){
            DispatchQueue.main.async { [weak self, weak node] in
                guard let self=self, let node=node, self.anchor?.identifier==anchor.identifier else{return}
                let content=SCNNode();node.addChildNode(content);self.content=content;self.refresh()
            }
        }
        func refresh(){
            guard let content=content else{return}
            if renderedKind != parent.kind {
                content.childNodes.forEach{$0.removeFromParentNode()}
                content.addChildNode(Self.model(parent.kind));renderedKind=parent.kind
            }
            let s=Float(parent.scale)*0.45
            content.scale=SCNVector3(s,s,s)
            content.eulerAngles.y=Float(parent.yaw*Double.pi/180)
        }
        func session(_ session:ARSession,didFailWithError error:Error){message("ARを開始できません。通常カメラに戻ってください")}
        func sessionWasInterrupted(_ session:ARSession){message("ARが中断されました")}
        func sessionInterruptionEnded(_ session:ARSession){message("床を再認識して配置してください");DispatchQueue.main.async{[weak self] in self?.clear()}}
        static func model(_ kind:Int)->SCNNode {
            let faces=CreatureMesh.pose(kind:kind,time:0)
            let points=faces.flatMap{ face in [face.a,face.b,face.c].map{CreatureMesh.transform(kind,$0,face.part,face.jaw,0,0,0)}}
            guard !points.isEmpty else{return SCNNode()}
            let minY=points.map{$0.y}.min() ?? 0
            let centerX=((points.map{$0.x}.min() ?? 0)+(points.map{$0.x}.max() ?? 0))/2
            let centerZ=((points.map{$0.z}.min() ?? 0)+(points.map{$0.z}.max() ?? 0))/2
            let vertices=points.map{SCNVector3(Float($0.x-centerX),Float($0.y-minY),Float($0.z-centerZ))}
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
