package jp.signlink.blowmagic
fun main(){
 for(kind in 1..2){
  repeat(30){CreatureMesh.frame(kind,false,it/30.0,.5)}
  val start=System.nanoTime()
  repeat(120){val t=it/30.0;CreatureMesh.frame(kind,false,t,.5);CreatureMesh.muzzle(kind,false,t,.5)}
  val ms=(System.nanoTime()-start)/1e6/120
  val runtime=Runtime.getRuntime()
  println("kind=$kind CPU pose+projection+sort+muzzle average_ms=$ms JVM_used_bytes=${runtime.totalMemory()-runtime.freeMemory()}")
 }
 println("Desktop JVM only; excludes native Canvas, camera, encoding and device heat")
}
