package jp.signlink.blowmagic
import kotlin.math.*
fun main(){
 val d=BreathDetector(); var seed=1234u
 fun noise(a:Float)=FloatArray(320){seed=1664525u*seed+1013904223u;(seed.toFloat()/UInt.MAX_VALUE.toFloat()*2-1)*a}
 fun test(n:String,ok:Boolean){check(ok){n};println("PASS $n")}
 val silence=FloatArray(320); test("silence",d.process(silence)==0f)
 val tone=FloatArray(320){0.15f*sin(it*2*PI*180/16000).toFloat()}; var p=0f
 repeat(20){p=d.process(tone)};test("pure tone rejection",p==0f)
 test("single frame debounce",d.process(noise(0.1f))==0f)
 repeat(8){p=d.process(noise(0.1f))}; val weak=p;test("weak noise response",weak>0.1)
 repeat(8){p=d.process(noise(0.3f))};test("stronger noise response",p>weak)
 repeat(10){p=d.process(silence)};test("release",p==0f)
 d.reset();repeat(8){p=d.process(noise(0.02f),0.5f)};test("low sensitivity rejects",p==0f)
 d.reset();repeat(8){p=d.process(noise(0.02f),2f)};test("high sensitivity detects",p>0f)
 test("emitter off",MagicMath.spawnCount(0f,10)==0)
 test("emitter weak",MagicMath.spawnCount(.2f,0)==1)
 test("emitter strong",MagicMath.spawnCount(1f,0)==4)
 test("emitter cap",MagicMath.spawnCount(1f,159)==1 && MagicMath.spawnCount(1f,160)==0)
 test("3D off",CreatureMesh.frame(0,false,0.0,0.0).isEmpty())
 val dragon=CreatureMesh.frame(1,false,0.0,0.0);val dinosaur=CreatureMesh.frame(2,false,0.0,0.0)
 test("dragon mesh",dragon.size==1344);test("dinosaur mesh",dinosaur.size==1820)
 test("3D depth sort",dragon.zipWithNext().all{it.first.depth<=it.second.depth})
 val point=CreatureMesh.V(.96,.41,0.0)
 val a=CreatureMesh.project(point,flip=false,time=0.0,power=0.0);val b=CreatureMesh.project(point,flip=true,time=0.0,power=0.0)
 test("muzzle mirror",abs(a.x+b.x)<.00001 && a.y==b.y)
 val closed=CreatureMesh.project(point,1,false,0.0,0.0);val open=CreatureMesh.project(point,1,false,0.0,1.0)
 test("jaw animation",open.y>closed.y)
 val vx=MagicMath.flightVelocity(30f,200f,.34f)
 test("flight target",abs(30f+vx*.34f-200f)<.001f)
 test("flight stops at target",abs(MagicMath.flightStep(.32f,.05f,.34f)-.02f)<.00001f && MagicMath.flightStep(.4f,.05f,.34f)==0f)
 test("video YUV black",MediaMath.i420(IntArray(4),2,2).map{it.toInt() and 255}==listOf(16,16,16,16,128,128))
 test("video YUV white",MediaMath.i420(IntArray(4){0xffffff},2,2).map{it.toInt() and 255}==listOf(235,235,235,235,128,128))
 test("video YUV red",MediaMath.i420(IntArray(4){0xff0000},2,2).map{it.toInt() and 255}==listOf(82,82,82,82,90,240))
 test("video YUV odd size rejected",runCatching{MediaMath.i420(IntArray(3),3,1)}.isFailure)
 val vid=MediaMath.dimensions(390,844,true)!!
 test("video dimensions aligned",vid.first%16==0 && vid.second%16==0 && vid.first<=480 && vid.second<=960)
 test("invalid export size",MediaMath.dimensions(0,844,false)==null)
 val photoSize=MediaMath.dimensions(390,844,false)!!
 test("photo bounds",photoSize.first<=1080 && photoSize.second<=1920 && photoSize.first%2==0 && photoSize.second%2==0)
 val normalLight=MediaMath.litColor(0x405060,.8,1.0,false);val fireLight=MediaMath.litColor(0x405060,.8,1.0,true)
 test("fire light warms character",(fireLight shr 16 and 255)>(normalLight shr 16 and 255) && (fireLight shr 16 and 255)-(normalLight shr 16 and 255)>(fireLight and 255)-(normalLight and 255))
}
