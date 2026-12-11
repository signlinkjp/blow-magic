import Foundation
var n=0
func check(_ ok:Bool,_ msg:String){if !ok{fatalError(msg)};n+=1;print("PASS \(msg)")}
var seed:UInt32=1234
func noise(_ count:Int,_ amp:Float)->[Float]{(0..<count).map{_ in seed=1664525 &* seed &+ 1013904223;return (Float(seed)/Float(UInt32.max)*2-1)*amp}}
for rate in [16000.0,44100,48000]{
    var d=EnhancedBreathDetector();let count=Int(rate*0.020)
    var p:Float=0
    for _ in 0..<8{p=d.process(noise(count,0.18),sampleRate:rate)}
    check(p>0.08,"broadband \(rate)")
    check(d.process(noise(count,0.8),sampleRate:rate,suppressed:true)==0,"feedback gate \(rate)")
    check(d.process(noise(count,0.18),sampleRate:rate)==0,"fresh onset required \(rate)")
    d.reset()
    let voiced:[Float]=(0..<count).map{i in
        let a:Double=0.10*sin(Double(i)*2*Double.pi*220/rate)
        let b:Double=0.065*sin(Double(i)*2*Double.pi*1760/rate)
        return Float(a+b)
    }
    for _ in 0..<10{p=d.process(voiced,sampleRate:rate)}
    check(p==0,"periodic signal \(rate)")
    var pop=[Float](repeating:0,count:count);pop[count/2]=1
    for _ in 0..<8{p=d.process(pop,sampleRate:rate)}
    check(p==0,"impulse \(rate)")
}
var d=EnhancedBreathDetector();check(d.process([0,.nan,0])==0,"nonfinite")
print("Enhanced breath Swift \(n) PASS")
