import Foundation
import CoreFoundation

// No.023-C/D, widened in No.025-B for real exports.
//
// One static triangle mesh, optionally with one embedded PNG base-colour texture. What a
// Blender / Tripo / Sketchfab "download as GLB" actually contains is accepted — a NORMAL
// attribute, accessors in any order, 8/16/32-bit indices, one node transform and a sampler —
// and everything that is not that is refused with a reason from `CustomCreatureIssue`.
//
// The reader never hands foreign JSON to a renderer: it copies positions, UVs and the PNG into
// the small `CustomStaticMesh` value, and the renderers build their geometry from that.
struct CustomStaticMesh {
    let positions:[Float]
    let indices:[UInt32]
    let baseColor:[Double]
    let metallic:Double
    let roughness:Double
    let uv:[Float]?
    let png:Data?
    enum Failure:Error { case issue(CustomCreatureIssue) }

    static func decode(_ data:Data) throws -> CustomStaticMesh {
        try CustomCreaturePreflight.checkGLB(data)
        let b=[UInt8](data)
        func fail(_ issue:CustomCreatureIssue) -> Failure { .issue(issue) }
        func u32(_ i:Int)->Int { Int(b[i]) | Int(b[i+1])<<8 | Int(b[i+2])<<16 | Int(b[i+3])<<24 }
        func dict(_ x:Any?) throws -> [String:Any] { guard let v=x as? [String:Any] else{throw fail(.malformed)};return v }
        func array(_ x:Any?) throws -> [Any] {guard let v=x as? [Any] else{throw fail(.malformed)};return v}
        func int(_ x:Any?) throws -> Int {
            guard let v=x as? NSNumber,CFGetTypeID(v) != CFBooleanGetTypeID(),v.doubleValue.isFinite,
                  v.doubleValue>=0,v.doubleValue<=30*1024*1024,v.doubleValue.rounded()==v.doubleValue else{throw fail(.malformed)}
            return v.intValue
        }
        func optInt(_ d:[String:Any],_ key:String,_ fallback:Int) throws -> Int {
            guard let raw=d[key] else{return fallback};return try int(raw)
        }
        func unit(_ x:Any?) throws -> Double {
            guard let v=x as? NSNumber,CFGetTypeID(v) != CFBooleanGetTypeID(),v.doubleValue.isFinite,(0...1).contains(v.doubleValue) else{throw fail(.malformed)}
            return v.doubleValue
        }
        func finite(_ x:Any?) throws -> Double {
            guard let v=x as? NSNumber,CFGetTypeID(v) != CFBooleanGetTypeID(),v.doubleValue.isFinite,abs(v.doubleValue)<=1000 else{throw fail(.malformed)}
            return v.doubleValue
        }

        let jsonLength=u32(12)
        guard jsonLength>0,20+jsonLength<=b.count else{throw fail(.corruptContainer)}
        guard let parsed=((try? JSONSerialization.jsonObject(with:Data(b[20..<20+jsonLength]))) as? [String:Any]) else{
            throw fail(.badJSON)
        }
        let root=parsed
        guard (root["asset"] as? [String:Any])?["version"] as? String=="2.0" else{throw fail(.versionUnsupported)}
        for key in ["extensionsRequired","extensionsUsed"] {
            if let list=root[key] as? [Any],!list.isEmpty { throw fail(.compressed) }
        }

        // ---------------------------------------------------------------- buffers
        let buffers=try array(root["buffers"])
        guard buffers.count==1 else{throw fail(.malformed)}
        let buffer=try dict(buffers[0])
        guard buffer["uri"]==nil else{throw fail(.externalResource)}
        let bufferLength=try int(buffer["byteLength"])
        let binStart=20+jsonLength+8
        guard binStart<=b.count, bufferLength<=b.count-binStart, b.count-binStart-bufferLength<=3 else{throw fail(.corruptContainer)}
        let binEnd=binStart+bufferLength
        let views=try array(root["bufferViews"])
        let accessors=try array(root["accessors"])

        struct Span { let start:Int; let count:Int; let stride:Int; let component:Int; let end:Int }
        func span(_ index:Any?,_ type:String,_ components:Int,_ componentsAllowed:[Int]) throws -> Span {
            let i=try int(index)
            guard i<accessors.count else{throw fail(.malformed)}
            let accessor=try dict(accessors[i])
            let component=try int(accessor["componentType"])
            guard componentsAllowed.contains(component) else{throw fail(.malformed)}
            guard accessor["type"] as? String==type else{throw fail(.malformed)}
            guard accessor["normalized"] == nil || accessor["normalized"] as? Bool == false else{throw fail(.malformed)}
            let count=try int(accessor["count"])
            guard count>0 else{throw fail(.malformed)}
            let viewIndex=try int(accessor["bufferView"])
            guard viewIndex<views.count else{throw fail(.malformed)}
            let view=try dict(views[viewIndex])
            guard try int(view["buffer"])==0 else{throw fail(.malformed)}
            let viewOffset=try optInt(view,"byteOffset",0)
            let viewLength=try int(view["byteLength"])
            guard viewOffset%4==0,viewLength>0,viewOffset+viewLength<=bufferLength else{throw fail(.malformed)}
            let componentSize:Int
            switch component { case 5121: componentSize=1; case 5123: componentSize=2; default: componentSize=4 }
            let element=componentSize*components
            let stride=try optInt(view,"byteStride",element)
            guard stride>=element,stride%componentSize==0 else{throw fail(.malformed)}
            let offset=try optInt(accessor,"byteOffset",0)
            guard offset%componentSize==0,offset+element<=viewLength else{throw fail(.malformed)}
            let start=binStart+viewOffset+offset
            guard start+(count-1)*stride+element<=binEnd else{throw fail(.malformed)}
            return Span(start:start,count:count,stride:stride,component:component,end:start+(count-1)*stride+element)
        }
        func float(_ offset:Int)->Float { Float(bitPattern:UInt32(u32(offset))) }
        /// The strict profile never lets two accessors share bytes: an overlap is what an
        /// exporter with a wrong byteOffset produces, and it reads as garbage geometry.
        var ranges:[(Int,Int)]=[]
        func note(_ start:Int,_ end:Int) throws {
            for existing in ranges {
                guard end<=existing.0 || start>=existing.1 else { throw fail(.malformed) }
            }
            ranges.append((start,end))
        }

        // ---------------------------------------------------------------- scene / node
        if let sceneIndex=root["scene"] { guard try int(sceneIndex)==0 else{throw fail(.malformed)} }
        let scenes=try array(root["scenes"])
        guard scenes.count==1 else{throw fail(.multipleNodes)}
        let scene=try dict(scenes[0])
        let sceneNodes=try array(scene["nodes"])
        guard sceneNodes.count==1,try int(sceneNodes[0])==0 else{throw fail(.multipleNodes)}
        let nodes=try array(root["nodes"])
        guard nodes.count==1 else{throw fail(.multipleNodes)}
        let node=try dict(nodes[0])
        guard node["children"]==nil,node["matrix"]==nil,node["skin"]==nil else{throw fail(.malformed)}
        guard try int(node["mesh"])==0 else{throw fail(.malformed)}

        let meshes=try array(root["meshes"])
        guard meshes.count==1 else{throw fail(.multipleMeshes)}
        let mesh=try dict(meshes[0])
        let primitives=try array(mesh["primitives"])
        guard primitives.count==1 else{throw fail(.multiplePrimitives)}
        let prim=try dict(primitives[0])
        guard try optInt(prim,"mode",4)==4 else{throw fail(.malformed)}
        let attrs=try dict(prim["attributes"])
        guard attrs["JOINTS_0"]==nil,attrs["WEIGHTS_0"]==nil else{throw fail(.rigged)}
        guard attrs["POSITION"] != nil else{throw fail(.malformed)}

        // ---------------------------------------------------------------- geometry
        let positionsSpan=try span(attrs["POSITION"],"VEC3",3,[5126])
        guard positionsSpan.count<=CustomCreaturePreflight.maxVertices else{throw fail(.modelTooComplex)}
        try note(positionsSpan.start,positionsSpan.end)
        var positions=[Float]();positions.reserveCapacity(positionsSpan.count*3)
        for i in 0..<positionsSpan.count {
            for k in 0..<3 {
                let v=float(positionsSpan.start+i*positionsSpan.stride+k*4)
                guard v.isFinite,abs(v)<=10000 else{throw fail(.malformed)}
                positions.append(v)
            }
        }
        // one node transform, baked in as glTF composes it: p' = T + R * (S * p)
        let translation: [Double]
        if let raw=node["translation"] { translation=try array(raw).map{try finite($0)};guard translation.count==3 else{throw fail(.malformed)} }
        else { translation=[0,0,0] }
        let scale: [Double]
        if let raw=node["scale"] { scale=try array(raw).map{try finite($0)};guard scale.count==3,scale.allSatisfy({abs($0)>0.000001}) else{throw fail(.malformed)} }
        else { scale=[1,1,1] }
        var rotation: [Float] = [1,0,0, 0,1,0, 0,0,1]
        if let raw=node["rotation"] {
            let q=try array(raw).map{try finite($0)}
            guard q.count==4 else{throw fail(.malformed)}
            let length=(q[0]*q[0]+q[1]*q[1]+q[2]*q[2]+q[3]*q[3]).squareRoot()
            guard length>0.000001,length.isFinite else{throw fail(.malformed)}
            let x=q[0]/length,y=q[1]/length,z=q[2]/length,w=q[3]/length
            rotation=[1-2*(y*y+z*z),2*(x*y-z*w),2*(x*z+y*w),
                      2*(x*y+z*w),1-2*(x*x+z*z),2*(y*z-x*w),
                      2*(x*z-y*w),2*(y*z+x*w),1-2*(x*x+y*y)].map{Float($0)}
        }
        let needsTransform=node["translation"] != nil || node["scale"] != nil || node["rotation"] != nil
        if needsTransform {
            for i in 0..<positionsSpan.count {
                let px=positions[i*3]*Float(scale[0])
                let py=positions[i*3+1]*Float(scale[1])
                let pz=positions[i*3+2]*Float(scale[2])
                let x=rotation[0]*px+rotation[1]*py+rotation[2]*pz
                let y=rotation[3]*px+rotation[4]*py+rotation[5]*pz
                let z=rotation[6]*px+rotation[7]*py+rotation[8]*pz
                positions[i*3]=x+Float(translation[0])
                positions[i*3+1]=y+Float(translation[1])
                positions[i*3+2]=z+Float(translation[2])
            }
        }

        var indices=[UInt32]();indices.reserveCapacity(positionsSpan.count*3)
        if let indexAccessor=prim["indices"] {
            let indexSpan=try span(indexAccessor,"SCALAR",1,[5121,5123,5125])
            guard indexSpan.count%3==0,indexSpan.count<=CustomCreaturePreflight.maxIndices else{throw fail(.modelTooComplex)}
            try note(indexSpan.start,indexSpan.end)
            for i in 0..<indexSpan.count {
                let at=indexSpan.start+i*indexSpan.stride
                let value:Int
                switch indexSpan.component {
                case 5121: value=Int(b[at])
                case 5123: value=Int(b[at]) | Int(b[at+1])<<8
                default: value=u32(at)
                }
                guard value<positionsSpan.count else{throw fail(.malformed)}
                indices.append(UInt32(value))
            }
        } else {
            guard positionsSpan.count%3==0 else{throw fail(.malformed)}
            indices=(0..<UInt32(positionsSpan.count)).map{$0}
        }

        // ---------------------------------------------------------------- material
        var baseColor=[0.04,0.62,0.58,1.0],metallic=0.08,roughness=0.58
        var uv:[Float]?=nil,png:Data?=nil
        if let materialValue=prim["material"] {
            let index=try int(materialValue)
            let materials=try array(root["materials"])
            guard index<materials.count else{throw fail(.malformed)}
            let material=try dict(materials[index])
            if let alpha=material["alphaMode"] as? String { guard alpha=="OPAQUE" || alpha=="MASK" else{throw fail(.textureUnsupported)} }
            if let pbrValue=material["pbrMetallicRoughness"] {
                let pbr=try dict(pbrValue)
                if let factor=pbr["baseColorFactor"] {
                    let values=try array(factor).map{try unit($0)}
                    guard values.count==4 else{throw fail(.malformed)}
                    baseColor=values;baseColor[3]=1
                }
                if let value=pbr["metallicFactor"] { metallic=try unit(value) }
                if let value=pbr["roughnessFactor"] { roughness=try unit(value) }
                if let textureValue=pbr["baseColorTexture"] {
                    let texture=try dict(textureValue)
                    if let coord=texture["texCoord"] { guard try int(coord)==0 else{throw fail(.textureUnsupported)} }
                    let textureIndex=try int(texture["index"])
                    let textures=try array(root["textures"])
                    guard textureIndex<textures.count else{throw fail(.textureUnsupported)}
                    let textureItem=try dict(textures[textureIndex])
                    let source=try int(textureItem["source"])
                    let images=try array(root["images"])
                    guard source<images.count else{throw fail(.textureUnsupported)}
                    let image=try dict(images[source])
                    guard image["uri"]==nil else{throw fail(.externalResource)}
                    guard image["mimeType"] as? String=="image/png" else{throw fail(.textureUnsupported)}
                    let viewIndex=try int(image["bufferView"])
                    guard viewIndex<views.count else{throw fail(.textureUnsupported)}
                    let view=try dict(views[viewIndex])
                    guard view["byteStride"]==nil,try int(view["buffer"])==0 else{throw fail(.textureUnsupported)}
                    let viewOffset=try optInt(view,"byteOffset",0)
                    let viewLength=try int(view["byteLength"])
                    guard viewOffset%4==0,viewOffset+viewLength<=bufferLength,
                          viewLength>=33,viewLength<=CustomCreaturePreflight.maxImageBytes else{throw fail(.textureTooLarge)}
                    try note(binStart+viewOffset,binStart+viewOffset+viewLength)
                    let bytes=Array(b[binStart+viewOffset..<binStart+viewOffset+viewLength])
                    guard let size=CustomCreaturePreflight.pngSize(bytes),(1...2048).contains(size.0),(1...2048).contains(size.1),
                          bytes[24]==8,bytes[25]==2 || bytes[25]==6,bytes[26]==0,bytes[27]==0,bytes[28]==0 else{
                        throw fail(.textureUnsupported)
                    }
                    png=Data(bytes)
                }
            }
        }
        if png != nil {
            guard let uvAccessor=attrs["TEXCOORD_0"] else{throw fail(.textureUnsupported)}
            let uvSpan=try span(uvAccessor,"VEC2",2,[5126])
            guard uvSpan.count==positionsSpan.count else{throw fail(.malformed)}
            try note(uvSpan.start,uvSpan.end)
            var coords=[Float]();coords.reserveCapacity(uvSpan.count*2)
            for i in 0..<uvSpan.count {
                for k in 0..<2 {
                    let value=float(uvSpan.start+i*uvSpan.stride+k*4)
                    guard value.isFinite,(0...1).contains(value) else{throw fail(.malformed)}
                    coords.append(value)
                }
            }
            uv=coords
        }
        return CustomStaticMesh(positions:positions,indices:indices,baseColor:baseColor,metallic:metallic,roughness:roughness,uv:uv,png:png)
    }
}
