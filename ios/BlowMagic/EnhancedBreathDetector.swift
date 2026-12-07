import Foundation
// Production input refinement; retain legacy detector/mesh and all regression tests.
struct EnhancedBreathDetector {
    private var core=BreathDetector()
    private var noiseFloor:Float=0.003
    mutating func reset(){self=EnhancedBreathDetector()}
    mutating func process(_ samples:[Float],sensitivity:Float=1,sampleRate:Double=16000,suppressed:Bool=false)->Float {
        guard !suppressed,samples.count>1,sampleRate.isFinite,sampleRate>=8000,sampleRate<=192000,samples.allSatisfy({$0.isFinite})else{core.reset();return 0}
        let rate=min(16000,sampleRate),ratio=sampleRate/rate
        var pcm=samples
        if ratio>1{
            let n=Int(Double(samples.count)/ratio)
            guard n>1 else{core.reset();return 0}
            pcm=(0..<n).map{i in
                let lo=Int(Double(i)*ratio),hi=min(samples.count,max(lo+1,Int(Double(i+1)*ratio)))
                var v:Float=0;for j in lo..<hi{v+=samples[j]};return v/Float(hi-lo)
            }
        }
        let mean=pcm.reduce(0,+)/Float(pcm.count),x=pcm.map{$0-mean}
        var sum:Float=0,peak:Float=0
        for v in x{sum+=v*v;peak=max(peak,abs(v))}
        let rms=sqrt(sum/Float(x.count)),sens=sensitivity.isFinite ? max(0.5,min(2,sensitivity)):1
        let threshold=max(0.012,noiseFloor*4)/sens
        if rms<threshold && core.power==0{noiseFloor=max(0.001,min(0.025,noiseFloor*0.98+rms*0.02))}
        var periodic=false
        if rms>threshold{
            let lo=max(2,Int(rate/500)),hi=min(Int(rate/80),x.count/2)
            if lo<=hi{for lag in stride(from:lo,through:hi,by:2){
                var dot:Float=0,aa:Float=0,bb:Float=0
                for i in 0..<(x.count-lag){let u=x[i],v=x[i+lag];dot+=u*v;aa+=u*u;bb+=v*v}
                if dot/max(0.000000001,sqrt(aa*bb))>0.82{periodic=true;break}
            }}
        }
        if periodic || peak/max(rms,0.00001)>8{core.reset();return 0}
        // Keep the legacy detector's validated amplitude response. Do not train on rejected noise.
        if rms<threshold{return core.process(Array(repeating:0,count:pcm.count),sensitivity:sens)}
        return core.process(pcm,sensitivity:sens)
    }
}
