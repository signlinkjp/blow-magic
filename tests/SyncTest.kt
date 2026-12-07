package jp.signlink.blowmagic
import kotlin.math.*
fun main(){
 var checks=0
 fun checkSync(ok:Boolean){check(ok);checks++}
 for(t in listOf(0.0,.12,.7,1.3,2.49,2.5))for(p in listOf(0.0,.25,.75,1.0)){
  val m=CreatureMesh.muzzle(2,false,t,p);val f=CreatureMesh.muzzle(2,true,t,p)
  checkSync(m.x.isFinite()&&m.y.isFinite());checkSync(abs(m.x+f.x)<1e-9&&abs(m.y-f.y)<1e-9)
  val frame=CreatureMesh.frame(2,false,t,p);checkSync(frame.size==1820)
 }
 val a=CreatureMesh.muzzle(2,false,.7,0.0);val b=CreatureMesh.muzzle(2,false,.7,1.0)
 checkSync(b.y>a.y)
 val before=CreatureMesh.muzzle(2,false,.15624,.5);val after=CreatureMesh.muzzle(2,false,.15626,.5)
 checkSync(hypot(after.x-before.x,after.y-before.y)<.001)
 println("PASS $checks mouth/pose numerical checks; no device capture validation")
}

