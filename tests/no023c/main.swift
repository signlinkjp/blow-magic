import Foundation
let json = """
{"asset":{"version":"2.0"},"scene":0,"scenes":[{"nodes":[0]}],"nodes":[{"mesh":0}],"meshes":[{"primitives":[{"attributes":{"POSITION":0},"indices":1}]}],"buffers":[{"byteLength":48}],"bufferViews":[{"buffer":0,"byteLength":36},{"buffer":0,"byteOffset":36,"byteLength":12}],"accessors":[{"bufferView":0,"componentType":5126,"count":3,"type":"VEC3"},{"bufferView":1,"componentType":5125,"count":3,"type":"SCALAR"}]}
"""
func fixture(_ j:String=json, _ p:[Float]=[0,0,0,1,0,0,0,1,0], _ i:[UInt32]=[0,1,2])->Data {
 var d=Data(), js=Array(j.utf8);while js.count%4 != 0 {js.append(32)}
 func add(_ x:UInt32){var v=x.littleEndian;withUnsafeBytes(of:&v){d.append(contentsOf:$0)}}
 add(0x46546c67);add(2);add(UInt32(28+js.count+4*(p.count+i.count)));add(UInt32(js.count));add(0x4e4f534a);d.append(contentsOf:js);add(UInt32(4*(p.count+i.count)));add(0x004e4942);p.forEach{add($0.bitPattern)};i.forEach{add($0)};return d
}
var count=0
func check(_ condition:Bool,_ name:String){precondition(condition,name);count+=1;print("PASS \(name)")}
func rejected(_ d:Data)->Bool{(try? CustomStaticMesh.decode(d))==nil}
let mesh=try CustomStaticMesh.decode(fixture());check(mesh.positions == [0,0,0,1,0,0,0,1,0],"positions");check(mesh.indices == [0,1,2],"indices")
for (a,b,name) in [("\"byteLength\":48","\"byteLength\":48,\"uri\":\"https://example.com/x\"","URI"),("\"mesh\":0","\"mesh\":0,\"children\":[0]","cycle"),("\"byteOffset\":36","\"byteOffset\":32","overlap"),("\"byteOffset\":36","\"byteOffset\":40","out of bounds"),("\"byteOffset\":36","\"byteOffset\":35","alignment"),("\"count\":3","\"count\":100001","count"),("\"scene\":0","\"scene\":false","boolean"),("\"scene\":0","\"scene\":0.2","fraction"),("\"version\":\"2.0\"","\"version\":\"1.0\"","version"),("\"indices\":1","\"indices\":1,\"mode\":1","mode"),("\"type\":\"SCALAR\"","\"type\":\"VEC3\"","type")]{check(rejected(fixture(json.replacingOccurrences(of:a,with:b))),name)}
// No.025-B: a NORMAL attribute is what every real static export carries and is accepted
// (the renderer recomputes normals). No.026-E: a JOINTS_0 without a node skin is inert data and
// is ignored rather than refused — a rig is read through the skin, see rigged-simple.glb.
check(!rejected(fixture(json.replacingOccurrences(of:"\"POSITION\":0",with:"\"POSITION\":0,\"NORMAL\":0"))),"NORMAL accepted")
check(!rejected(fixture(json.replacingOccurrences(of:"\"POSITION\":0",with:"\"POSITION\":0,\"JOINTS_0\":0"))),"unskinned JOINTS ignored")
check(rejected(fixture(json,[0,0,0,1,0,0,0,1,0],[0,1,3])),"bad index");check(rejected(fixture(json,[Float.nan,0,0,1,0,0,0,1,0])),"NaN");check(rejected(fixture(json,[Float.infinity,0,0,1,0,0,0,1,0])),"infinity");check(rejected(fixture(json,[10001,0,0,1,0,0,0,1,0])),"position bound");check(rejected(Data(fixture().dropLast())),"truncated")
print("Swift \(count)/\(count) PASS")
