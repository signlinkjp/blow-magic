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
