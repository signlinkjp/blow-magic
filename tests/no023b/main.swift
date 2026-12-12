import Foundation
var count=0
func test(_ value:Bool,_ name:String){if !value { fatalError(name) };count+=1}
func glb(_ json:String="{\"asset\":{\"version\":\"2.0\"}}", bin:Bool=false)->Data {
 var j=Array(json.utf8);while j.count%4 != 0 {j.append(32)}
 var d=Data();func add(_ x:UInt32){var v=x.littleEndian;withUnsafeBytes(of:&v){d.append(contentsOf:$0)}}
 add(0x46546c67);add(2);add(UInt32(20+j.count+(bin ? 12 : 0)));add(UInt32(j.count));add(0x4e4f534a);d.append(contentsOf:j)
 if bin {add(4);add(0x004e4942);add(0)};return d
}
func accepts(_ d:Data)->Bool { do {try CustomCreaturePreflight.checkGLB(d);return true}catch{return false} }
let g=glb();test(accepts(g),"valid");test(accepts(glb(bin:true)),"bin");test(accepts(glb("  {\"asset\":{\"version\":\"2.0\"}}")),"space")
for i in [0,4,8,12,16] {var d=g;d[i]=255;test(!accepts(d),"corrupt \(i)")}
test(!accepts(Data(g.dropLast())),"truncation");test(!accepts(glb("{oops")),"bad json");test(!accepts(glb("{\"asset\":{\"version\":\"1.0\"}}")),"wrong version");test(!accepts(Data(count:30*1024*1024+1)),"oversize")
func descriptor(_ kind:CustomCreatureDescriptor.Kind = .image2D, _ scale:Double=1,_ anchor:[Double]=[0.4,0.5,0],_ direction:[Double]=[1,0,0],_ jaw:String?=nil)->Bool {CustomCreatureDescriptor(id:UUID(),kind:kind,scale:scale,anchor:anchor,direction:direction,jawNode:jaw).isValid}
test(descriptor(),"image");test(descriptor(.rigged3D,1,[5,2,1],[1,0,0],"Jaw"),"rigged");test(!descriptor(.image2D,1,[1.2,0,0]),"UV");test(!descriptor(.static3D,1,[0,0,0],[1,0,0],"Jaw"),"static jaw");test(!descriptor(.image2D,.nan),"NaN");test(!descriptor(.image2D,1,[0,0,0],[0,0,0]),"direction")
for p:Float in [0.12,0.5,1] {func rate(_ fps:Int)->Int {var carry=0.0;return (0..<fps).reduce(0){n,_ in n+MagicMath.timedSpawn(power:p,live:0,dt:1/Double(fps),carry:&carry)}};test(rate(30)==rate(60),"rate \(p)")}
var carry=0.0;test(MagicMath.timedSpawn(power:1,live:159,dt:0.05,carry:&carry)==1,"cap");test(MagicMath.timedSpawn(power:1,live:0,dt:5,carry:&carry)<=6,"pause");test(MagicMath.timedSpawn(power:0,live:0,dt:0.05,carry:&carry)==0 && carry==0,"release")
print("Swift \(count)/\(count) PASS")
