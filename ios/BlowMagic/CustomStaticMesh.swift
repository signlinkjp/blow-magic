import Foundation
import CoreFoundation

// Restricted, untextured single-mesh GLB prototype. No untrusted data reaches SceneKit.
struct CustomStaticMesh {
    let positions:[Float]
    let indices:[UInt32]
    let baseColor:[Double]
    let metallic:Double
    let roughness:Double
    enum Failure:Error { case unsupported }
    static func decode(_ data:Data) throws -> CustomStaticMesh {
        try CustomCreaturePreflight.checkGLB(data)
        let b=[UInt8](data)
        func u32(_ i:Int)->Int { Int(b[i]) | Int(b[i+1])<<8 | Int(b[i+2])<<16 | Int(b[i+3])<<24 }
        func fail() -> Failure { .unsupported }
        func dict(_ x:Any?) throws -> [String:Any] { guard let v=x as? [String:Any] else {throw fail()};return v }
        func array(_ x:Any?,_ n:Int) throws -> [Any] {guard let v=x as? [Any],v.count==n else{throw fail()};return v}
        func int(_ x:Any?) throws -> Int {guard let v=x as? NSNumber,CFGetTypeID(v) != CFBooleanGetTypeID(),v.doubleValue.isFinite,v.doubleValue>=0,v.doubleValue<=30*1024*1024,v.doubleValue.rounded()==v.doubleValue else{throw fail()};return v.intValue}
        func keys(_ d:[String:Any],_ allowed:Set<String>) throws {guard Set(d.keys).isSubset(of:allowed) else{throw fail()}}
        let n=u32(12),start=20+n+8
        guard start<=b.count, u32(20+n+4)==0x004e4942 else {throw fail()}
        let root=try dict(JSONSerialization.jsonObject(with:Data(b[20..<20+n])))
        try keys(root,["asset","scene","scenes","nodes","meshes","buffers","bufferViews","accessors","materials"])
        let asset=try dict(root["asset"]);try keys(asset,["version","generator"])
        guard try int(root["scene"])==0 else{throw fail()}
        let scene=try dict(array(root["scenes"],1)[0]);try keys(scene,["nodes"])
        guard try int(array(scene["nodes"],1)[0])==0 else{throw fail()}
        let node=try dict(array(root["nodes"],1)[0]);try keys(node,["mesh","name"])
        guard try int(node["mesh"])==0 else{throw fail()}
        let mesh=try dict(array(root["meshes"],1)[0]);try keys(mesh,["primitives","name"])
        let prim=try dict(array(mesh["primitives"],1)[0]);try keys(prim,["attributes","indices","mode","material"])
        let attrs=try dict(prim["attributes"]);try keys(attrs,["POSITION"])
        guard try int(attrs["POSITION"])==0,try int(prim["indices"])==1,try int(prim["mode"] ?? 4)==4 else{throw fail()}
        var baseColor=[0.04,0.62,0.58,1.0], metallic=0.08, roughness=0.58
        func unit(_ x:Any?) throws -> Double {
            guard let v=x as? NSNumber,CFGetTypeID(v) != CFBooleanGetTypeID(),v.doubleValue.isFinite,(0...1).contains(v.doubleValue) else {throw fail()}
            return v.doubleValue
        }
        if let matIndex=prim["material"] {
            guard try int(matIndex)==0 else {throw fail()}
            let mat=try dict(array(root["materials"],1)[0]);try keys(mat,["name","pbrMetallicRoughness","alphaMode"])
            guard mat["alphaMode"]==nil || mat["alphaMode"] as? String=="OPAQUE" else {throw fail()}
            let pbr=try dict(mat["pbrMetallicRoughness"] ?? [String:Any]())
            try keys(pbr,["baseColorFactor","metallicFactor","roughnessFactor"])
            baseColor=try array(pbr["baseColorFactor"] ?? [1.0,1.0,1.0,1.0],4).map{try unit($0)}
            baseColor[3]=1
            metallic=try unit(pbr["metallicFactor"] ?? 1.0)
            roughness=try unit(pbr["roughnessFactor"] ?? 1.0)
        } else if root["materials"] != nil {throw fail()}
        let buffer=try dict(array(root["buffers"],1)[0]);try keys(buffer,["byteLength"])
        let length=try int(buffer["byteLength"])
        guard length<=b.count-start,b.count-start-length<=3 else{throw fail()}
        let views=try array(root["bufferViews"],2),acs=try array(root["accessors"],2)
        func range(_ i:Int,_ component:Int,_ type:String,_ stride:Int,_ maxCount:Int) throws -> (Int,Int) {
            let a=try dict(acs[i]);try keys(a,["bufferView","byteOffset","componentType","count","type","min","max"])
            guard try int(a["bufferView"])==i,try int(a["componentType"])==component,a["type"] as? String==type,try int(a["byteOffset"] ?? 0)==0 else{throw fail()}
            let count=try int(a["count"]);guard count>0,count<=maxCount else{throw fail()}
            let v=try dict(views[i]);try keys(v,["buffer","byteOffset","byteLength","target"])
            let off=try int(v["byteOffset"] ?? 0),len=try int(v["byteLength"])
            guard try int(v["buffer"])==0,off%4==0,len==count*stride,off<=length,len<=length-off else{throw fail()}
            return (start+off,count)
        }
        let (po,pc)=try range(0,5126,"VEC3",12,100000)
        let (io,ic)=try range(1,5125,"SCALAR",4,300000)
        guard ic%3==0,po+pc*12<=io || io+ic*4<=po else{throw fail()}
        var positions=[Float]();positions.reserveCapacity(pc*3)
        for i in 0..<pc*3 {let v=Float(bitPattern:UInt32(u32(po+i*4)));guard v.isFinite,abs(v)<=10000 else{throw fail()};positions.append(v)}
        var indices=[UInt32]();indices.reserveCapacity(ic)
        for i in 0..<ic {let v=u32(io+i*4);guard v<pc else{throw fail()};indices.append(UInt32(v))}
        return CustomStaticMesh(positions:positions,indices:indices,baseColor:baseColor,metallic:metallic,roughness:roughness)
    }
}
