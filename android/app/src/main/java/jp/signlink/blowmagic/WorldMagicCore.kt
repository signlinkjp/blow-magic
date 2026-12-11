package jp.signlink.blowmagic
import kotlin.math.*

/** Pure world-placement simulation, shared behavior with Swift. +X is creature forward. */
internal class WorldMagicCore {
    class Bounds(kind:Int) {
        private val points=CreatureMesh.pose(kind,0.0).flatMap{f->listOf(f.a,f.b,f.c).map{CreatureMesh.transform(kind,it,f.part,f.jaw,0.0,0.0,0.0)}}
        private val x=((points.minOfOrNull{it.x}?:0.0)+(points.maxOfOrNull{it.x}?:0.0))/2
        private val y=points.minOfOrNull{it.y}?:0.0
        private val z=((points.minOfOrNull{it.z}?:0.0)+(points.maxOfOrNull{it.z}?:0.0))/2
        fun local(p:CreatureMesh.V)=CreatureMesh.V(p.x-x,p.y-y,p.z-z)
    }
    data class Particle(val id:Int,val effect:Int,val origin:CreatureMesh.V,val speed:Double,val drift:Double,val rise:Double,val ttl:Double,val radius:Double,var age:Double=0.0,val yaw:Double=0.0){
        val position get():CreatureMesh.V{
            val phase=id*2.39996;val travel=speed*age
            return when(effect){
                0->{val swirl=.06+.19*age;CreatureMesh.V(origin.x+travel,origin.y+rise*age+sin(phase+age*18)*swirl,origin.z+drift*age+cos(phase+age*18)*swirl)}
                1->CreatureMesh.V(origin.x+travel,origin.y+rise*age,origin.z+drift*age+sin(phase+age*5)*.08*age)
                2->CreatureMesh.V(origin.x+travel,origin.y+rise*age+.38*age*age,origin.z+drift*age+sin(phase+age*23)*.045*age)
                4->CreatureMesh.V(origin.x+travel,origin.y+rise*age-.55*age*age,origin.z+drift*age)
                5->CreatureMesh.V(origin.x+travel,origin.y+rise*age-.12*age*age+sin(phase+age*7)*.05*age,origin.z+drift*age+sin(phase+age*9)*.16*age)
                else->CreatureMesh.V(origin.x+travel,origin.y+rise*age,origin.z+drift*age)
            }
        }
        val opacity get()=max(0.0,1-age/ttl)
        fun relativeTo(currentYaw:Double):CreatureMesh.V{val p=position;val a=yaw-currentYaw;return CreatureMesh.V(p.x*cos(a)+p.z*sin(a),p.y,-p.x*sin(a)+p.z*cos(a))}
    }
    var time=0.0; private set
    var power=0.0; private set
    var afterglow=0.0; private set
    private val items=mutableListOf<Particle>()
    val particles:List<Particle> get()=items
    private var carry=0.0; private var serial=0; private var lastKind=0; private var lastEffect=-1
    fun clear(){time=0.0;power=0.0;afterglow=0.0;items.clear();carry=0.0;serial=0;lastKind=0;lastEffect=-1}
    fun step(raw:Double,input:Double,kind:Int,effect:Int,bounds:Bounds,tracking:Boolean,aimYaw:Double=0.0){
        if(!tracking||kind !in 1..2||effect !in 0..5){clear();return}
        if(kind!=lastKind||effect!=lastEffect){items.clear();carry=0.0;afterglow=0.0;power=0.0;lastKind=kind;lastEffect=effect}
        val dt=if(raw.isFinite())raw.coerceIn(0.0,.08)else 0.0
        val target=if(input.isFinite())input.coerceIn(0.0,1.0)else 0.0
        time+=dt;power+=(target-power)*min(1.0,dt*(if(target>power)18 else 12))
        if(power<.025)power=0.0
        afterglow=if(power>.025)1.0 else max(0.0,afterglow-dt/1.1)
        val it=items.iterator();while(it.hasNext()){val p=it.next();p.age+=dt;if(p.age>=p.ttl)it.remove()}
        if(target<=.025||power<=.025){carry=0.0;return}
        carry+=dt*(12+power*44);val count=min(96-items.size,carry.toInt());carry-=carry.toInt()
        val mouth=bounds.local(CreatureMesh.muzzleLocal(kind,time,power,afterglow))
        repeat(max(0,count)){
            serial=(serial+1)%1000000
            val n=((serial*73)%101)/100.0-.5;val v=((serial*37)%97)/96.0
            val life=lifeTable[effect]
            val speed=speedTable[effect]*(.65+power*.7)
            val rise=riseTable[effect]+n*.18
            items.add(Particle(serial,effect,mouth,speed,n*(.55+power*.55),rise,life,(.035+v*.045)*(.8+power*.5),yaw=aimYaw))
        }
    }
    fun cancelEmission(){items.clear();carry=0.0;power=0.0;afterglow=0.0}
    companion object{
        private val lifeTable=doubleArrayOf(.55,1.65,.7,.8,.65,1.2)
        private val speedTable=doubleArrayOf(2.7,.95,3.5,2.1,2.8,1.1)
        private val riseTable=doubleArrayOf(.08,.38,.24,.02,-.48,.28)
        private val palette=arrayOf(floatArrayOf(.74f,.94f,1f),floatArrayOf(.55f,.92f,1f),floatArrayOf(1f,.43f,.08f),floatArrayOf(.38f,.85f,1f),floatArrayOf(.12f,.59f,1f),floatArrayOf(1f,.45f,.68f))
        // Read-only palette; renderer must not modify these arrays.
        fun color(effect:Int):FloatArray=palette[effect.coerceIn(0,5)]
    }
}


// Screen-position association; not biometric identification.
internal data class ARFaceTarget(val x:Double,val y:Double,val w:Double,val h:Double,val wx:Double,val wy:Double,val wz:Double){
    fun contains(px:Double,py:Double)=abs(px-x)<=w/2&&abs(py-y)<=h/2
}
internal class ARTargetLock{
    var selected:ARFaceTarget?=null;private set
    private var timestamp=Double.NEGATIVE_INFINITY
    fun clear(){selected=null;timestamp=Double.NEGATIVE_INFINITY}
    fun select(faces:List<ARFaceTarget>,x:Double,y:Double,now:Double):Boolean{
        val hits=faces.filter{it.contains(x,y)};if(hits.size!=1){clear();return false}
        selected=hits[0];timestamp=now;return true
    }
    fun update(faces:List<ARFaceTarget>,now:Double){
        val old=selected ?: return
        if(now-timestamp>.5){clear();return}
        val matches=faces.filter{hypot(it.x-old.x,it.y-old.y)<max(.045,min(.15,old.w*.8))&&it.w/max(.001,old.w)>.6&&it.w/max(.001,old.w)<1.65}
        if(matches.size!=1){clear();return};selected=matches[0];timestamp=now
    }
    fun fresh(now:Double)=if(now>=timestamp&&now-timestamp<=.5)selected else null
    companion object{
        fun delta(from:Double,to:Double)=atan2(sin(to-from),cos(to-from))
        fun turn(from:Double,to:Double,dt:Double):Double{val step=dt.coerceIn(0.0,.08)*3.2;return from+delta(from,to).coerceIn(-step,step)}
    }
}

/** Render cadence only. Does not change model, particles or capture resolution. */
internal object ARRenderCadence {
    fun intervalMs(cost:Double,cameraPeriod:Double,thermalLimited:Boolean,idle:Boolean):Long {
        if(thermalLimited||idle||cost>30.0)return 40L
        if(cameraPeriod>0.0&&cameraPeriod<22.0&&cost<12.0)return 16L
        return if(cost<24.0)33L else 40L
    }
}
