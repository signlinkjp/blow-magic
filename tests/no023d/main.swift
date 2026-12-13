import Foundation
let texture = Data(base64Encoded:"iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAIAAAD91JpzAAAAFklEQVR4nGP8XyHCwMDAxMDAwMDAAAATmQGPkZEPTQAAAABJRU5ErkJggg==")!
func make(_ textured:Bool, png:Data=texture, uv:[Float]=[0,0,1,0,0,1], metallic:Double=0.35, roughness:Double=0.72, uri:Bool=false, overlap:Bool=false, uvCount:Int=3) throws -> Data {
 var bin=Data()
 func put(_ n:UInt32,_ d:inout Data){var x=n.littleEndian;withUnsafeBytes(of:&x){d.append(contentsOf:$0)}}
 for v:Float in [0,0,0,1,0,0,0,1,0]{put(v.bitPattern,&bin)}
 for i:UInt32 in [0,1,2]{put(i,&bin)}
 var pbr:[String:Any] = ["baseColorFactor":textured ? [1.0,1.0,1.0,1.0]:[0.2,0.4,0.6,1.0],"metallicFactor":metallic,"roughnessFactor":roughness]
 var attrs=["POSITION":0]
 var views:[[String:Any]]=[["buffer":0,"byteLength":36],["buffer":0,"byteOffset":36,"byteLength":12]]
 var acs:[[String:Any]]=[["bufferView":0,"componentType":5126,"count":3,"type":"VEC3"],["bufferView":1,"componentType":5125,"count":3,"type":"SCALAR"]]
 var root:[String:Any] = ["asset":["version":"2.0"],"scene":0,"scenes":[["nodes":[0]]],"nodes":[["mesh":0]]]
 if textured {
  attrs["TEXCOORD_0"]=2;pbr["baseColorTexture"]=["index":0]
  for v in uv {put(v.bitPattern,&bin)}
  views.append(["buffer":0,"byteOffset":overlap ? 36:48,"byteLength":uv.count*4]);views.append(["buffer":0,"byteOffset":bin.count,"byteLength":png.count])
  acs.append(["bufferView":2,"componentType":5126,"count":uvCount,"type":"VEC2"])
  var img:[String:Any]=["bufferView":3,"mimeType":"image/png"];if uri {img["uri"]="https://example.com/a.png"};root["images"]=[img];root["textures"]=[["source":0]];bin.append(png)
 }
 root["meshes"]=[["primitives":[["attributes":attrs,"indices":1,"material":0]]]];root["materials"]=[["pbrMetallicRoughness":pbr]];root["buffers"]=[["byteLength":bin.count]];root["bufferViews"]=views;root["accessors"]=acs
 var json=try JSONSerialization.data(withJSONObject:root,options:.sortedKeys);while json.count%4 != 0{json.append(32)};while bin.count%4 != 0{bin.append(0)}
 var data=Data();put(0x46546c67,&data);put(2,&data);put(UInt32(28+json.count+bin.count),&data);put(UInt32(json.count),&data);put(0x4e4f534a,&data);data.append(json);put(UInt32(bin.count),&data);put(0x004e4942,&data);data.append(bin);return data
}
var count=0
func check(_ x:Bool,_ name:String){precondition(x,name);count+=1;print("PASS \(name)")}
func reject(_ d:Data)->Bool{(try? CustomStaticMesh.decode(d))==nil}
let plain=try CustomStaticMesh.decode(make(false));check(plain.parts[0].baseColor==[0.2,0.4,0.6,1] && plain.parts[0].metallic==0.35 && plain.parts[0].roughness==0.72,"PBR factors")
let textured=try CustomStaticMesh.decode(make(true));check(textured.parts[0].uv==[0,0,1,0,0,1] && textured.parts[0].png==texture,"real PNG and UV bytes")
check(reject(try make(false,metallic:1.1)),"metallic range")
check(reject(try make(false,roughness:-0.01)),"roughness range")
check(reject(try make(true,uv:[0,0,1,0,0,1.4])),"UV range")
check(reject(try make(true,uv:[0,0,Float.nan,0,0,1])),"UV NaN")
check(reject(try make(true,uri:true)),"external texture URI")
check(reject(try make(true,overlap:true)),"UV overlap")
check(reject(try make(true,uvCount:2)),"UV count")
var bad=texture;bad[0]=0;check(reject(try make(true,png:bad)),"PNG signature")
var huge=texture;huge[18]=16;check(reject(try make(true,png:huge)),"oversized PNG dimensions")
var depth=texture;depth[24]=16;check(reject(try make(true,png:depth)),"unsupported PNG depth")
check(reject(try make(true,png:Data(texture.prefix(20)))),"truncated header")
print("Swift material / texture \(count)/\(count) PASS")
