package jp.signlink.blowmagic
import kotlin.math.*
// No.007: rig / animation checks. Run with the same source as the app core.
fun main(){
 var n=0
 fun check(name:String,ok:Boolean){if(!ok)throw IllegalStateException(name);n++;println("PASS $name")}
 val lipY=doubleArrayOf(0.0,0.452,0.362)
 for(kind in 1..2){
  val tag=if(kind==1)"dragon" else "trex"
  val ys=(listOf(0.0,0.28,0.68,1.0)).map{CreatureMesh.muzzleLocal(kind,0.4,it).y}
  check("$tag jaw opens with breath",ys[0]>ys[1] && ys[1]>ys[2] && ys[2]>ys[3])
  check("$tag jaw travel is visible",ys[0]-ys[3]>0.08)
  val m0=CreatureMesh.muzzleLocal(kind,0.4,0.0)
  check("$tag muzzle inside mouth",abs(m0.x-1.14)<0.09 || abs(m0.x-1.15)<0.09)
  val base=CreatureMesh.frame(kind,false,0.9,1.0).size
  val noOverlay=CreatureMesh.frame(kind,false,0.9,1.0,overlay=false).size
  val withOverlay=CreatureMesh.frame(kind,false,0.9,1.0,overlay=true).size
  check("$tag mouth cavity only when open",noOverlay==base && withOverlay==base+7)
  val closedOverlay=CreatureMesh.frame(kind,false,0.4,0.0,overlay=true).size
  check("$tag nothing added when closed",closedOverlay==CreatureMesh.frame(kind,false,0.4,0.0).size)
  // a face fully bound to the jaw must keep its shape (rotation only, no deformation)
  val rigFaces=CreatureMesh.pose(kind,0.4)
  val jawFace=rigFaces.first{it.jaw>0.4}
  fun edge(f:CreatureMesh.Face,p:Double):Double{
   val a=CreatureMesh.transform(kind,f.a,f.part,f.jaw,0.4,p,0.0);val b=CreatureMesh.transform(kind,f.b,f.part,f.jaw,0.4,p,0.0)
   return sqrt((a.x-b.x).pow(2)+(a.y-b.y).pow(2)+(a.z-b.z).pow(2))
  }
  check("$tag jaw face keeps its shape",abs(edge(jawFace,0.0)-edge(jawFace,1.0))<1e-9)
  val rigidFace=rigFaces.first{it.part==0}
  fun rigid(p:Double):Double{
   val a=CreatureMesh.transform(kind,rigidFace.a,rigidFace.part,rigidFace.jaw,0.4,p,0.0)
   val b=CreatureMesh.transform(kind,rigidFace.b,rigidFace.part,rigidFace.jaw,0.4,p,0.0)
   return sqrt((a.x-b.x).pow(2)+(a.y-b.y).pow(2)+(a.z-b.z).pow(2))
  }
  check("$tag body is rigid",abs(rigid(0.0)-rigid(1.0))<1e-12)
  check("$tag blink is bounded",CreatureMesh.blink(0.0)==0.0 && CreatureMesh.blink(1.0)==0.0 &&
        CreatureMesh.blink(3.09)>0.5 && CreatureMesh.blink(3.09)<=1.0)
  val blinkFrame=CreatureMesh.frame(kind,false,3.09,0.0,overlay=true).size
  check("$tag eyelids appear while blinking",blinkFrame==CreatureMesh.frame(kind,false,3.09,0.0).size+4)
  val ag0=CreatureMesh.muzzleLocal(kind,0.4,0.0,0.0).y
  val ag1=CreatureMesh.muzzleLocal(kind,0.4,0.0,0.5).y
  check("$tag after-shot keeps a soft opening",ag1<ag0)
  val idleA=CreatureMesh.muzzleLocal(kind,0.2,0.0);val idleB=CreatureMesh.muzzleLocal(kind,1.1,0.0)
  check("$tag idle keeps breathing",abs(idleA.y-idleB.y)>1e-6 || abs(idleA.x-idleB.x)>1e-6)
  val again=CreatureMesh.muzzleLocal(kind,0.4,0.68)
  check("$tag deterministic",again.x==CreatureMesh.muzzleLocal(kind,0.4,0.68).x)
 }
 // digest for cross-language parity (Swift core must print the same numbers)
 var sum=0.0
 for(kind in 1..2)for(t in listOf(0.0,0.4,1.75,3.05))for(p in listOf(0.0,0.28,0.68,1.0))for(ag in listOf(0.0,0.5)){
  val f=CreatureMesh.frame(kind,false,t,p,ag,true)
  sum+=f.size*1000.0+f.sumOf{it.a.x+it.b.y+it.c.z+it.shade}
  val m=CreatureMesh.muzzle(kind,false,t,p,ag)
  sum+=m.x*7+m.y*13+m.z*17
 }
 println("digest="+String.format("%.9f",sum))
 println("PASS $n rig/animation checks")
}
