package jp.signlink.blowmagic
import kotlin.math.abs
fun main(){
    var checks=0
    fun verify(ok:Boolean,msg:String){check(ok){msg};checks++}
    for(kind in 1..2){
        val bounds=WorldMagicCore.Bounds(kind)
        for(effect in 0..5){
            val core=WorldMagicCore()
            repeat(24){core.step(1.0/24,0.0,kind,effect,bounds,true)}
            verify(core.particles.isEmpty()&&core.power==0.0,"idle")
            repeat(48){core.step(1.0/24,1.0,kind,effect,bounds,true)}
            verify(core.power>.9&&core.particles.isNotEmpty()&&core.particles.size<=96,"cast/cap")
            verify(core.particles.all{it.effect==effect&&it.position.x>=it.origin.x&&it.opacity>=0},"forward/effect")
            val m=bounds.local(CreatureMesh.muzzleLocal(kind,core.time,core.power,core.afterglow))
            verify(core.particles.any{abs(it.age)<.000001&&abs(it.origin.x-m.x)<.000001&&abs(it.origin.y-m.y)<.000001&&abs(it.origin.z-m.z)<.000001},"same-frame muzzle")
            repeat(72){core.step(1.0/24,0.0,kind,effect,bounds,true)}
            verify(core.particles.isEmpty()&&core.power==0.0&&core.afterglow==0.0,"release")
            core.step(.08,1.0,kind,effect,bounds,true);core.step(.08,1.0,kind,effect,bounds,false)
            verify(core.particles.isEmpty()&&core.power==0.0,"tracking loss")
            core.step(Double.NaN,Double.NaN,kind,effect,bounds,true)
            verify(core.particles.isEmpty()&&core.power.isFinite(),"invalid input")
        }
    }
    println("AR core Kotlin $checks PASS")
}
