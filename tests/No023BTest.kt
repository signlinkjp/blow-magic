package jp.signlink.blowmagic
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.UUID
fun main(){var count=0;fun test(value:Boolean,name:String){check(value){name};count++}
fun glb(json:String="{\"asset\":{\"version\":\"2.0\"}}",bin:Boolean=false):ByteArray {val j=json.toByteArray();val n=(j.size+3)/4*4;val b=ByteBuffer.allocate(20+n+if(bin)12 else 0).order(ByteOrder.LITTLE_ENDIAN);b.putInt(0x46546c67).putInt(2).putInt(b.capacity()).putInt(n).putInt(0x4e4f534a).put(j);repeat(n-j.size){b.put(32.toByte())};if(bin)b.putInt(4).putInt(0x004e4942).putInt(0);return b.array()}
val g=glb();test(CustomCreaturePreflight.checkGLB(g),"valid");test(CustomCreaturePreflight.checkGLB(glb(bin=true)),"bin");test(CustomCreaturePreflight.checkGLB(glb("  {\"asset\":{\"version\":\"2.0\"}}")),"space")
for(i in listOf(0,4,8,12,16)){val b=g.copyOf();b[i]=(-1).toByte();test(!CustomCreaturePreflight.checkGLB(b),"corrupt $i")}
test(!CustomCreaturePreflight.checkGLB(g.copyOf(g.size-1)),"truncation");test(!CustomCreaturePreflight.checkGLB(glb("[]")),"nonobject");test(!CustomCreaturePreflight.checkGLB(ByteArray(30*1024*1024+1)),"oversize")
fun desc(k:CustomCreatureDescriptor.Kind=CustomCreatureDescriptor.Kind.image2D,s:Double=1.0,a:List<Double> =listOf(.4,.5,0.0),d:List<Double> =listOf(1.0,0.0,0.0),j:String?=null)=CustomCreatureDescriptor(UUID.randomUUID(),k,s,a,d,j).isValid()
test(desc(),"image");test(desc(CustomCreatureDescriptor.Kind.rigged3D,1.0,listOf(5.0,2.0,1.0),j="Jaw"),"rigged");test(!desc(a=listOf(1.2,0.0,0.0)),"UV");test(!desc(CustomCreatureDescriptor.Kind.static3D,j="Jaw"),"static jaw");test(!desc(s=Double.NaN),"NaN");test(!desc(d=listOf(0.0,0.0,0.0)),"direction")
for(p in listOf(.12f,.5f,1f)){fun rate(fps:Int):Int{var carry=0.0;var n=0;repeat(fps){val b=MagicMath.timedSpawn(p,0,1.0/fps,carry);carry=b.carry;n+=b.count};return n};test(rate(30)==rate(60),"rate $p")}
test(MagicMath.timedSpawn(1f,159,.05,0.0).count==1,"cap");test(MagicMath.timedSpawn(1f,0,5.0,0.0).count<=6,"pause");val b=MagicMath.timedSpawn(0f,0,.05,.6);test(b.count==0 && b.carry==0.0,"release");println("Kotlin $count/$count PASS")}
