package jp.signlink.blowmagic
import kotlin.math.*
// Production refinement wraps existing tested amplitude detector.
internal class EnhancedBreathDetector{
    private var core=BreathDetector()
    private var quiet=.003f
    private var previous=0f
    fun reset(){core.reset();quiet=.003f;previous=0f}
    fun process(samples:FloatArray,sensitivity:Float=1f,sampleRate:Double=16000.0,suppressed:Boolean=false):Float{
        if(suppressed||samples.size<2||!sampleRate.isFinite()||sampleRate !in 8000.0..192000.0||samples.any{!it.isFinite()}){core.reset();previous=0f;return 0f}
        val rate=min(16000.0,sampleRate);val ratio=sampleRate/rate
        val pcm=if(ratio>1){val n=(samples.size/ratio).toInt();if(n<2){core.reset();previous=0f;return 0f};FloatArray(n){i->val lo=(i*ratio).toInt();val hi=min(samples.size,max(lo+1,((i+1)*ratio).toInt()));var v=0f;for(j in lo until hi)v+=samples[j];v/(hi-lo)}}else samples
        var mean=0f;for(v in pcm)mean+=v;mean/=pcm.size
        val x=FloatArray(pcm.size){pcm[it]-mean};var sum=0f;var peak=0f
        for(v in x){sum+=v*v;peak=max(peak,abs(v))}
        val rms=sqrt(sum/x.size);val sens=if(sensitivity.isFinite())sensitivity.coerceIn(.5f,2f)else 1f
        val threshold=max(.012f,quiet*4)/sens
        if(rms<threshold&&previous==0f)quiet=(quiet*.98f+rms*.02f).coerceIn(.001f,.025f)
        var periodic=false
        if(rms>threshold){
            val lo=max(2,(rate/500).toInt());val hi=min((rate/80).toInt(),x.size/2)
            for(lag in lo..hi step 2){var dot=0f;var aa=0f;var bb=0f
                for(i in 0 until x.size-lag){val u=x[i];val v=x[i+lag];dot+=u*v;aa+=u*u;bb+=v*v}
                if(dot/max(.000000001f,sqrt(aa*bb))>.82f){periodic=true;break}
            }
        }
        if(periodic||peak/max(rms,.00001f)>8){core.reset();previous=0f;return 0f}
        previous=core.process(if(rms<threshold)FloatArray(pcm.size)else pcm,sens);return previous
    }
}
