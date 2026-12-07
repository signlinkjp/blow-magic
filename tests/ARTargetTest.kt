package jp.signlink.blowmagic
import kotlin.math.*
fun main(){
 var n=0
 fun verify(v:Boolean,m:String){check(v){m};n++}
 fun face(x:Double,w:Double=.12)=ARFaceTarget(x,.5,w,.2,x,1.0,2.0)
 val t=ARTargetLock()
 verify(t.fresh(0.0)==null,"no selection")
 verify(t.select(listOf(face(.2),face(.7)),.2,.5,1.0),"select")
 t.update(listOf(face(.22),face(.7)),1.1);verify(t.fresh(1.1)?.x==.22,"follow")
 verify(t.fresh(1.7)==null,"stale")
 t.update(listOf(face(.7)),1.2);verify(t.selected==null,"no switch")
 verify(!t.select(listOf(face(.2),face(.22)),.21,.5,2.0),"overlap")
 verify(t.select(listOf(face(.3)),.3,.5,3.0),"reselect")
 t.update(listOf(face(.28),face(.32)),3.1);verify(t.selected==null,"ambiguity")
 verify(abs(ARTargetLock.delta(3.13,-3.13))<.03,"wrap")
 verify(abs(ARTargetLock.turn(0.0,2.0,.04)-.128)<.00001,"turn cap")
 val p=WorldMagicCore.Particle(1,3,CreatureMesh.V(1.0,0.0,0.0),1.0,0.0,0.0,2.0,.1,1.0,0.0)
 val q=p.relativeTo(PI/2);verify(abs(q.x)<.00001&&abs(q.z-2)<.00001,"anchor-stable particle")
 val origin=CreatureMesh.V(0.0,0.0,0.0)
 fun particle(effect:Int)=WorldMagicCore.Particle(3,effect,origin,1.0,0.0,0.0,2.0,.1,.5)
 verify(abs(particle(0).position.z)>.01,"wind swirl")
 verify(abs(particle(4).position.y+.1375)<.00001,"water gravity")
 verify(particle(2).position.y>.05,"flame rise")
 verify(ARRenderCadence.intervalMs(8.0,1000.0/60,false,false)==16L,"60fps capable camera")
 verify(ARRenderCadence.intervalMs(8.0,1000.0/30,false,false)==33L,"30fps camera cap")
 verify(ARRenderCadence.intervalMs(8.0,1000.0/60,true,false)==40L,"thermal limit")
 verify(ARRenderCadence.intervalMs(8.0,1000.0/60,false,true)==40L,"idle limit")
 val sim=WorldMagicCore();val b=WorldMagicCore.Bounds(1);repeat(20){sim.step(.04,1.0,1,2,b,true)};sim.cancelEmission();verify(sim.particles.isEmpty()&&sim.power==0.0,"stop")
 println("AR target Kotlin $n PASS")
}
