import Foundation
var checks=0
func check(_ v:Bool,_ m:String){if !v{fatalError(m)};checks+=1}
func face(_ x:Double,_ w:Double=0.12)->ARFaceTarget{.init(x:x,y:0.5,w:w,h:0.2,wx:x,wy:1,wz:2)}
var t=ARTargetLock()
check(t.fresh(0)==nil,"no selection")
check(t.select([face(0.2),face(0.7)],x:0.2,y:0.5,now:1),"select")
t.update([face(0.22),face(0.7)],now:1.1);check(t.fresh(1.1)?.x==0.22,"follow")
check(t.fresh(1.7)==nil,"stale")
t.update([face(0.7)],now:1.2);check(t.selected==nil,"no switch")
check(!t.select([face(0.2),face(0.22)],x:0.21,y:0.5,now:2),"overlap")
check(t.select([face(0.3)],x:0.3,y:0.5,now:3),"reselect")
t.update([face(0.28),face(0.32)],now:3.1);check(t.selected==nil,"ambiguity")
check(abs(ARTargetLock.delta(3.13,-3.13))<0.03,"wrap")
check(abs(ARTargetLock.turn(0,2,dt:0.04)-0.128)<0.00001,"turn cap")
let p=WorldMagicCore.Particle(id:1,effect:3,origin:.init(x:1,y:0,z:0),speed:1,drift:0,rise:0,ttl:2,radius:0.1,age:1,yaw:0)
let q=p.position(relativeTo:Double.pi/2);check(abs(q.x)<0.00001 && abs(q.z-2)<0.00001,"anchor-stable particle")
let origin=CreatureMesh.V(x:0,y:0,z:0)
let wind=WorldMagicCore.Particle(id:3,effect:0,origin:origin,speed:1,drift:0,rise:0,ttl:2,radius:0.1,age:0.5)
let water=WorldMagicCore.Particle(id:3,effect:4,origin:origin,speed:1,drift:0,rise:0,ttl:2,radius:0.1,age:0.5)
let flame=WorldMagicCore.Particle(id:3,effect:2,origin:origin,speed:1,drift:0,rise:0,ttl:2,radius:0.1,age:0.5)
check(abs(wind.position.z)>0.01,"wind swirl")
check(abs(water.position.y+0.1375)<0.00001,"water gravity")
check(flame.position.y>0.05,"flame rise")
var sim=WorldMagicCore();let b=WorldMagicCore.Bounds(kind:1)
for _ in 0..<20{sim.step(dt:0.04,input:1,kind:1,effect:2,bounds:b,tracking:true)}
sim.cancelEmission();check(sim.particles.isEmpty&&sim.power==0,"stop")
print("AR target Swift \(checks) PASS")
