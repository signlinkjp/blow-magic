package jp.signlink.blowmagic
import kotlin.math.*
fun main(){
    var n=0;var seed=1234u
    fun verify(ok:Boolean,msg:String){check(ok){msg};n++;println("PASS $msg")}
    fun noise(count:Int,amp:Float)=FloatArray(count){seed=1664525u*seed+1013904223u;(seed.toFloat()/UInt.MAX_VALUE.toFloat()*2-1)*amp}
    for(rate in listOf(16000.0,44100.0,48000.0)){
        val d=EnhancedBreathDetector();val count=(rate*.020).toInt();var p=0f
        repeat(8){p=d.process(noise(count,.18f),sampleRate=rate)};verify(p>.08f,"broadband $rate")
        verify(d.process(noise(count,.8f),sampleRate=rate,suppressed=true)==0f,"feedback gate $rate")
        verify(d.process(noise(count,.18f),sampleRate=rate)==0f,"fresh onset required $rate")
        d.reset();val voiced=FloatArray(count){i->(.10*sin(i*2*PI*220/rate)+.065*sin(i*2*PI*1760/rate)).toFloat()}
        repeat(10){p=d.process(voiced,sampleRate=rate)};verify(p==0f,"periodic signal $rate")
        val pop=FloatArray(count);pop[count/2]=1f;repeat(8){p=d.process(pop,sampleRate=rate)};verify(p==0f,"impulse $rate")
    }
    verify(EnhancedBreathDetector().process(floatArrayOf(0f,Float.NaN,0f))==0f,"nonfinite")
    println("Enhanced breath Kotlin $n PASS")
}
