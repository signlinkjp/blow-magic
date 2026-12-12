import simd
import SceneKit
import UIKit
import ImageIO

// Prototype renderer takes validated numeric data, not a foreign asset or URL.
enum CustomStaticScene {
    static func make(_ mesh:CustomStaticMesh)->SCNNode? {
        let vertices=stride(from:0,to:mesh.positions.count,by:3).map { SCNVector3(mesh.positions[$0],mesh.positions[$0+1],mesh.positions[$0+2]) }
        var normals=Array(repeating:SIMD3<Float>(repeating:0),count:vertices.count)
        for i in stride(from:0,to:mesh.indices.count,by:3) {
            let a=Int(mesh.indices[i]),b=Int(mesh.indices[i+1]),c=Int(mesh.indices[i+2])
            func v(_ j:Int)->SIMD3<Float>{SIMD3(vertices[j].x,vertices[j].y,vertices[j].z)}
            let n=simd_cross(v(b)-v(a),v(c)-v(a))
            normals[a]+=n;normals[b]+=n;normals[c]+=n
        }
        let normalVectors=normals.map { n -> SCNVector3 in let l=simd_length(n);let u=l>0.000001 ? n/l : SIMD3<Float>(0,1,0);return SCNVector3(u.x,u.y,u.z) }
        let indexData=mesh.indices.withUnsafeBufferPointer { Data(buffer:$0) }
        var sources=[SCNGeometrySource(vertices:vertices),SCNGeometrySource(normals:normalVectors)]
        var texture:UIImage?=nil
        if let uv=mesh.uv,let png=mesh.png {
            guard uv.count==vertices.count*2,let source=CGImageSourceCreateWithData(png as CFData,nil),CGImageSourceGetCount(source)==1,
                  let props=CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],
                  let w=props[kCGImagePropertyPixelWidth] as? Int,let h=props[kCGImagePropertyPixelHeight] as? Int,
                  (1...2048).contains(w),(1...2048).contains(h),let decoded=CGImageSourceCreateImageAtIndex(source,0,nil),decoded.width==w,decoded.height==h else{return nil}
            texture=UIImage(cgImage:decoded)
            let coords=stride(from:0,to:uv.count,by:2).map{CGPoint(x:CGFloat(uv[$0]),y:CGFloat(1-uv[$0+1]))}
            sources.append(SCNGeometrySource(textureCoordinates:coords))
        }else if mesh.uv != nil || mesh.png != nil {return nil}
        let geometry=SCNGeometry(sources:sources,elements:[SCNGeometryElement(data:indexData,primitiveType:.triangles,primitiveCount:mesh.indices.count/3,bytesPerIndex:4)])
        let material=SCNMaterial();material.lightingModel = .physicallyBased;material.diffuse.contents=UIColor(cgColor: CGColor(colorSpace:CGColorSpace(name:CGColorSpace.linearSRGB)!,components:mesh.baseColor.map{CGFloat($0)}) ?? UIColor.systemTeal.cgColor);material.roughness.contents=mesh.roughness;material.metalness.contents=mesh.metallic
        if let texture {material.diffuse.contents=texture;material.diffuse.wrapS = .clamp;material.diffuse.wrapT = .clamp;material.diffuse.mipFilter = .linear;material.diffuse.maxAnisotropy=4}
        geometry.materials=[material]
        return SCNNode(geometry:geometry)
    }
}

#if DEBUG
import SwiftUI
// Actual SceneKit importer fixture, isolated from LIVE and release.
struct CustomTextureLab:View {
    private static let fixture="Z2xURgIAAAAkBwAASAMAAEpTT057ImFzc2V0Ijp7InZlcnNpb24iOiIyLjAifSwic2NlbmUiOjAsInNjZW5lcyI6W3sibm9kZXMiOlswXX1dLCJub2RlcyI6W3sibWVzaCI6MH1dLCJtZXNoZXMiOlt7InByaW1pdGl2ZXMiOlt7ImF0dHJpYnV0ZXMiOnsiUE9TSVRJT04iOjAsIlRFWENPT1JEXzAiOjJ9LCJpbmRpY2VzIjoxLCJtYXRlcmlhbCI6MH1dfV0sImJ1ZmZlcnMiOlt7ImJ5dGVMZW5ndGgiOjk1OH1dLCJidWZmZXJWaWV3cyI6W3siYnVmZmVyIjowLCJieXRlT2Zmc2V0IjowLCJieXRlTGVuZ3RoIjoyODh9LHsiYnVmZmVyIjowLCJieXRlT2Zmc2V0IjoyODgsImJ5dGVMZW5ndGgiOjE0NH0seyJidWZmZXIiOjAsImJ5dGVPZmZzZXQiOjQzMiwiYnl0ZUxlbmd0aCI6MTkyfSx7ImJ1ZmZlciI6MCwiYnl0ZU9mZnNldCI6NjI0LCJieXRlTGVuZ3RoIjozMzR9XSwiYWNjZXNzb3JzIjpbeyJidWZmZXJWaWV3IjowLCJjb21wb25lbnRUeXBlIjo1MTI2LCJjb3VudCI6MjQsInR5cGUiOiJWRUMzIn0seyJidWZmZXJWaWV3IjoxLCJjb21wb25lbnRUeXBlIjo1MTI1LCJjb3VudCI6MzYsInR5cGUiOiJTQ0FMQVIifSx7ImJ1ZmZlclZpZXciOjIsImNvbXBvbmVudFR5cGUiOjUxMjYsImNvdW50IjoyNCwidHlwZSI6IlZFQzIifV0sIm1hdGVyaWFscyI6W3sicGJyTWV0YWxsaWNSb3VnaG5lc3MiOnsiYmFzZUNvbG9yRmFjdG9yIjpbMSwxLDEsMV0sImJhc2VDb2xvclRleHR1cmUiOnsiaW5kZXgiOjB9LCJtZXRhbGxpY0ZhY3RvciI6MC4yMiwicm91Z2huZXNzRmFjdG9yIjowLjV9fV0sInRleHR1cmVzIjpbeyJzb3VyY2UiOjB9XSwiaW1hZ2VzIjpbeyJidWZmZXJWaWV3IjozLCJtaW1lVHlwZSI6ImltYWdlL3BuZyJ9XX3AAwAAQklOAGZmJj9mZia/ZmYmv2ZmJj9mZiY/ZmYmv2ZmJj9mZiY/ZmYmP2ZmJj9mZia/ZmYmP2ZmJr9mZia/ZmYmP2ZmJr9mZiY/ZmYmP2ZmJr9mZiY/ZmYmv2ZmJr9mZia/ZmYmv2ZmJr9mZiY/ZmYmv2ZmJr9mZiY/ZmYmP2ZmJj9mZiY/ZmYmP2ZmJj9mZiY/ZmYmv2ZmJr9mZia/ZmYmP2ZmJr9mZia/ZmYmv2ZmJj9mZia/ZmYmv2ZmJj9mZia/ZmYmP2ZmJr9mZia/ZmYmP2ZmJj9mZia/ZmYmP2ZmJj9mZiY/ZmYmP2ZmJr9mZiY/ZmYmP2ZmJj9mZia/ZmYmv2ZmJr9mZia/ZmYmv2ZmJr9mZiY/ZmYmv2ZmJj9mZiY/ZmYmvwAAAAABAAAAAgAAAAAAAAACAAAAAwAAAAQAAAAFAAAABgAAAAQAAAAGAAAABwAAAAgAAAAJAAAACgAAAAgAAAAKAAAACwAAAAwAAAANAAAADgAAAAwAAAAOAAAADwAAABAAAAARAAAAEgAAABAAAAASAAAAEwAAABQAAAAVAAAAFgAAABQAAAAWAAAAFwAAAAAAAAAAAIA/AACAPwAAgD8AAIA/AAAAAAAAAAAAAAAAAAAAAAAAgD8AAIA/AACAPwAAgD8AAAAAAAAAAAAAAAAAAAAAAACAPwAAgD8AAIA/AACAPwAAAAAAAAAAAAAAAAAAAAAAAIA/AACAPwAAgD8AAIA/AAAAAAAAAAAAAAAAAAAAAAAAgD8AAIA/AACAPwAAgD8AAAAAAAAAAAAAAAAAAAAAAACAPwAAgD8AAIA/AACAPwAAAAAAAAAAAAAAAIlQTkcNChoKAAAADUlIRFIAAABAAAAAQAgCAAAAJQvmiQAAARVJREFUeJztmCsOwkAURV8JaCQLIGkReGyx1CFq2BAbQYAgQYBF4xGUHXQHSMSQpkk/JLTDndfe4woJr2dOO5PgJWHgXx+ik/QWDdD30BT1Al4SBlYHjLdTq7+vvkA/BFzepnpQwCy/sxG6XiC/8G5G6HoB96kTKD4zDj5F3S1QtdiuRehogfpldiqC+gLD0k+fy9mf7+Nn1BegABoKoKEAmvJzoAlfz+n0FrU4jgUqyM7y/D9zk8W59UHqC6gX8Px9y1mTeCUiweFiLkenV/bVfbcWkfnm2OI49QUogMbWNmreBBGR2NKEDyxQINt/DPldyAbqC1AADQXQUAANBdBQAA0F0FAADQXQUAANBdBQAA0F0LwBmeIwzuRZQksAAAAASUVORK5CYIIAAA=="
    private let scene:SCNScene?
    init(){
        guard let data=Data(base64Encoded:Self.fixture),let mesh=try? CustomStaticMesh.decode(data),let node=CustomStaticScene.make(mesh) else{scene=nil;NSLog("CUSTOM_TEXTURE_LAB_FAIL");return}
        let s=SCNScene();s.background.contents=UIColor(red:0.045,green:0.065,blue:0.10,alpha:1)
        node.eulerAngles=SCNVector3(-0.25,0.5,0);s.rootNode.addChildNode(node)
        let cam=SCNNode();cam.camera=SCNCamera();cam.position=SCNVector3(0,0,4);cam.camera?.fieldOfView=44;s.rootNode.addChildNode(cam)
        let key=SCNNode();key.light=SCNLight();key.light?.type = .omni;key.light?.intensity=1400;key.position=SCNVector3(-2,3,4);s.rootNode.addChildNode(key)
        let fill=SCNNode();fill.light=SCNLight();fill.light?.type = .ambient;fill.light?.intensity=450;s.rootNode.addChildNode(fill)
        scene=s;NSLog("CUSTOM_TEXTURE_LAB_LOADED vertices=%d triangles=%d",mesh.positions.count/3,mesh.indices.count/3)
    }
    var body:some View {
        if let scene {SceneView(scene:scene,pointOfView:scene.rootNode.childNodes.first(where:{$0.camera != nil}),options:[],preferredFramesPerSecond:30,antialiasingMode:.multisampling2X).ignoresSafeArea()}
        else {Text("CUSTOM_TEXTURE_LAB_FAIL").foregroundColor(.red)}
    }
}
#endif
