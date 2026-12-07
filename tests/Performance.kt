package jp.signlink.blowmagic
fun main(){
 for(kind in 1..2){
  repeat(30){CreatureMesh.frame(kind,false,it/30.0,.5)}
  val start=System.nanoTime()
  repeat(120){val t=it/30.0;CreatureMesh.frame(kind,false,t,.5);CreatureMesh.muzzle(kind,false,t,.5)}
  val ms=(System.nanoTime()-start)/1e6/120
  val runtime=Runtime.getRuntime()
  println("kind=$kind CPU pose+projection+sort+muzzle average_ms=$ms JVM_used_bytes=${runtime.totalMemory()-runtime.freeMemory()}")
  fun arGeometry(time:Double):Int {
   val faces=CreatureMesh.pose(kind,time)+CreatureMesh.mouth(kind,time,.5,0.0)+CreatureMesh.eyelids(kind,time)
   var count=0
   for(face in faces){
    val a=CreatureMesh.transform(kind,face.a,face.part,face.jaw,time,.5,0.0)
    val b=CreatureMesh.transform(kind,face.b,face.part,face.jaw,time,.5,0.0)
    val c=CreatureMesh.transform(kind,face.c,face.part,face.jaw,time,.5,0.0)
    val ux=b.x-a.x;val uy=b.y-a.y;val uz=b.z-a.z
    val vx=c.x-a.x;val vy=c.y-a.y;val vz=c.z-a.z
    val normal=(uy*vz-uz*vy)+(uz*vx-ux*vz)+(ux*vy-uy*vx)
    if(normal.isFinite())count+=3
   }
   return count
  }
  repeat(30){arGeometry(it/30.0)}
  val arStart=System.nanoTime()
  var vertices=0
  repeat(120){vertices+=arGeometry(it/30.0)}
  val arMs=(System.nanoTime()-arStart)/1e6/120
  println("kind=$kind CPU AR pose+transform+normals average_ms=$arMs vertices=$vertices (desktop JVM, no GL upload)")
 }
 println("Desktop JVM only; excludes native Canvas, camera, encoding and device heat")
}
