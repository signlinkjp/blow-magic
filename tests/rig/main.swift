import Foundation
// No.007: same rig/animation checks as tests/RigTest.kt, plus a parity digest.
var n = 0
func check(_ name:String,_ ok:Bool){ if !ok { fatalError(name) }; n += 1; print("PASS \(name)") }
for kind in 1...2 {
    let tag = kind == 1 ? "dragon" : "trex"
    let ys = [0.0,0.28,0.68,1.0].map { CreatureMesh.muzzleLocal(kind:kind,time:0.4,power:$0).y }
    check("\(tag) jaw opens with breath", ys[0]>ys[1] && ys[1]>ys[2] && ys[2]>ys[3])
    check("\(tag) jaw travel is visible", ys[0]-ys[3] > 0.08)
    let m0 = CreatureMesh.muzzleLocal(kind:kind,time:0.4,power:0)
    check("\(tag) muzzle inside mouth", abs(m0.x-1.14)<0.09 || abs(m0.x-1.15)<0.09)
    let base = CreatureMesh.frame(kind:kind,flip:false,time:0.9,power:1.0).count
    let noOverlay = CreatureMesh.frame(kind:kind,flip:false,time:0.9,power:1.0,overlay:false).count
    let withOverlay = CreatureMesh.frame(kind:kind,flip:false,time:0.9,power:1.0,overlay:true).count
    check("\(tag) mouth cavity only when open", noOverlay==base && withOverlay==base+7)
    let closedOverlay = CreatureMesh.frame(kind:kind,flip:false,time:0.4,power:0.0,overlay:true).count
    check("\(tag) nothing added when closed", closedOverlay==CreatureMesh.frame(kind:kind,flip:false,time:0.4,power:0.0).count)
    let rigFaces = CreatureMesh.pose(kind:kind,time:0.4)
    let jawFace = rigFaces.first { $0.jaw > 0.4 }!
    func edge(_ f:CreatureMesh.Face,_ p:Double)->Double {
        let a = CreatureMesh.transform(kind,f.a,f.part,f.jaw,0.4,p,0.0)
        let b = CreatureMesh.transform(kind,f.b,f.part,f.jaw,0.4,p,0.0)
        return sqrt((a.x-b.x)*(a.x-b.x)+(a.y-b.y)*(a.y-b.y)+(a.z-b.z)*(a.z-b.z))
    }
    check("\(tag) jaw face keeps its shape", abs(edge(jawFace,0.0)-edge(jawFace,1.0))<1e-9)
    let rigidFace = rigFaces.first { $0.part == 0 }!
    func rigid(_ p:Double)->Double {
        let a = CreatureMesh.transform(kind,rigidFace.a,rigidFace.part,rigidFace.jaw,0.4,p,0.0)
        let b = CreatureMesh.transform(kind,rigidFace.b,rigidFace.part,rigidFace.jaw,0.4,p,0.0)
        return sqrt((a.x-b.x)*(a.x-b.x)+(a.y-b.y)*(a.y-b.y)+(a.z-b.z)*(a.z-b.z))
    }
    check("\(tag) body is rigid", abs(rigid(0.0)-rigid(1.0))<1e-12)
    check("\(tag) blink is bounded", CreatureMesh.blink(0.0)==0.0 && CreatureMesh.blink(1.0)==0.0 &&
          CreatureMesh.blink(3.09)>0.5 && CreatureMesh.blink(3.09)<=1.0)
    let blinkFrame = CreatureMesh.frame(kind:kind,flip:false,time:3.09,power:0.0,overlay:true).count
    check("\(tag) eyelids appear while blinking", blinkFrame==CreatureMesh.frame(kind:kind,flip:false,time:3.09,power:0.0).count+4)
    let ag0 = CreatureMesh.muzzleLocal(kind:kind,time:0.4,power:0.0,afterglow:0.0).y
    let ag1 = CreatureMesh.muzzleLocal(kind:kind,time:0.4,power:0.0,afterglow:0.5).y
    check("\(tag) after-shot keeps a soft opening", ag1<ag0)
    let idleA = CreatureMesh.muzzleLocal(kind:kind,time:0.2,power:0.0)
    let idleB = CreatureMesh.muzzleLocal(kind:kind,time:1.1,power:0.0)
    check("\(tag) idle keeps breathing", abs(idleA.y-idleB.y)>1e-6 || abs(idleA.x-idleB.x)>1e-6)
    let again = CreatureMesh.muzzleLocal(kind:kind,time:0.4,power:0.68)
    check("\(tag) deterministic", again.x==CreatureMesh.muzzleLocal(kind:kind,time:0.4,power:0.68).x)
}
var sum = 0.0
for kind in 1...2 {
    for t in [0.0,0.4,1.75,3.05] {
        for p in [0.0,0.28,0.68,1.0] {
            for ag in [0.0,0.5] {
                let f = CreatureMesh.frame(kind:kind,flip:false,time:t,power:p,afterglow:ag,overlay:true)
                sum += Double(f.count)*1000.0 + f.reduce(0.0) { $0 + $1.a.x + $1.b.y + $1.c.z + $1.shade }
                let m = CreatureMesh.muzzle(kind:kind,flip:false,time:t,power:p,afterglow:ag)
                sum += m.x*7 + m.y*13 + m.z*17
            }
        }
    }
}
print(String(format:"digest=%.9f", sum))
print("PASS \(n) rig/animation checks")
