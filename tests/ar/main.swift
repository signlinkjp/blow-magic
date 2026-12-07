import Foundation
var checks=0
func check(_ ok:Bool,_ msg:String){if !ok {fatalError(msg)};checks+=1}
for kind in 1...2 {
    let bounds=WorldMagicCore.Bounds(kind:kind)
    for effect in 0...5 {
        var core=WorldMagicCore()
        for _ in 0..<24 {core.step(dt:1.0/24,input:0,kind:kind,effect:effect,bounds:bounds,tracking:true)}
        check(core.particles.isEmpty && core.power==0,"idle")
        for _ in 0..<48 {core.step(dt:1.0/24,input:1,kind:kind,effect:effect,bounds:bounds,tracking:true)}
        check(core.power>0.9 && !core.particles.isEmpty && core.particles.count<=96,"cast/cap")
        check(core.particles.allSatisfy{$0.effect==effect && $0.position.x >= $0.origin.x && $0.opacity>=0},"forward / effect")
        let m=bounds.local(CreatureMesh.muzzleLocal(kind:kind,time:core.time,power:core.power,afterglow:core.afterglow))
        check(core.particles.contains{abs($0.age)<0.000001 && abs($0.origin.x-m.x)<0.000001 && abs($0.origin.y-m.y)<0.000001 && abs($0.origin.z-m.z)<0.000001},"same-frame muzzle")
        for _ in 0..<72 {core.step(dt:1.0/24,input:0,kind:kind,effect:effect,bounds:bounds,tracking:true)}
        check(core.particles.isEmpty && core.power==0 && core.afterglow==0,"release")
        core.step(dt:0.08,input:1,kind:kind,effect:effect,bounds:bounds,tracking:true)
        core.step(dt:0.08,input:1,kind:kind,effect:effect,bounds:bounds,tracking:false)
        check(core.particles.isEmpty && core.power==0,"tracking loss")
        core.step(dt:Double.nan,input:Double.nan,kind:kind,effect:effect,bounds:bounds,tracking:true)
        check(core.particles.isEmpty && core.power.isFinite,"invalid input")
    }
}
print("AR core Swift \(checks) PASS")
