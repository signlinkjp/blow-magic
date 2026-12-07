import Foundation
var detector=BreathDetector()
var seed: UInt32=1234
func noise(_ amplitude:Float)->[Float] { (0..<320).map{_ in seed=1664525 &* seed &+ 1013904223; return (Float(seed)/Float(UInt32.max)*2-1)*amplitude } }
func check(_ name:String,_ condition:Bool){ if !condition { fatalError(name) }; print("PASS \(name)") }
let silence=[Float](repeating:0,count:320)
check("silence",detector.process(silence)==0)
let tone=(0..<320).map { 0.15*Float(sin(Double($0)*2*Double.pi*180/16000)) }
for _ in 0..<20 { _=detector.process(tone) }; check("pure tone rejection",detector.power==0)
_ = detector.process(noise(0.1)); check("single frame debounce",detector.power==0)
for _ in 0..<8 { _=detector.process(noise(0.1)) }; let weak=detector.power; check("weak noise response",weak>0.1)
for _ in 0..<8 { _=detector.process(noise(0.3)) }; check("stronger noise response",detector.power>weak)
for _ in 0..<10 { _=detector.process(silence) }; check("release",detector.power==0)
detector.reset(); for _ in 0..<8 { _=detector.process(noise(0.02),sensitivity:0.5) }; check("low sensitivity rejects",detector.power==0)
detector.reset(); for _ in 0..<8 { _=detector.process(noise(0.02),sensitivity:2) }; check("high sensitivity detects",detector.power>0)

check("emitter off",MagicMath.spawnCount(power:0,live:10)==0)
check("emitter weak",MagicMath.spawnCount(power:0.2,live:0)==1)
check("emitter strong",MagicMath.spawnCount(power:1,live:0)==4)
check("emitter cap",MagicMath.spawnCount(power:1,live:159)==1 && MagicMath.spawnCount(power:1,live:160)==0)
let centered=MagicMath.aspectFill(x:0.5,y:0.5,iw:720,ih:1280,w:390,h:844)!
check("aspect fill center",abs(centered.0-195)<0.001 && abs(centered.1-422)<0.001)
let edge=MagicMath.aspectFill(x:0,y:0,iw:720,ih:1280,w:390,h:844)!
check("aspect fill crop",edge.0<0 && abs(edge.1)<0.001)
check("aspect fill invalid",MagicMath.aspectFill(x:0,y:0,iw:0,ih:1280,w:390,h:844)==nil)
check("3D off",CreatureMesh.frame(kind:0,flip:false,time:0,power:0).isEmpty)
let dragon=CreatureMesh.frame(kind:1,flip:false,time:0,power:0)
let dinosaur=CreatureMesh.frame(kind:2,flip:false,time:0,power:0)
check("dragon mesh",dragon.count==1344)
check("dinosaur mesh",dinosaur.count==1820)
check("3D depth sort",zip(dragon,dragon.dropFirst()).allSatisfy{$0.depth <= $1.depth})
let point=CreatureMesh.V(x:0.96,y:0.41,z:0)
let a=CreatureMesh.project(point,flip:false,time:0,power:0), b=CreatureMesh.project(point,flip:true,time:0,power:0)
check("muzzle mirror",abs(a.x+b.x)<0.00001 && a.y==b.y)
let jawClosed=CreatureMesh.project(point,part:1,flip:false,time:0,power:0), jawOpen=CreatureMesh.project(point,part:1,flip:false,time:0,power:1)
check("jaw animation",jawOpen.y>jawClosed.y)

let vx=MagicMath.flightVelocity(from:30,to:200,seconds:0.34)
check("flight target",abs(30+vx*0.34-200)<0.00001)
check("flight stops at target",abs(MagicMath.flightStep(age:0.32,dt:0.05,seconds:0.34)-0.02)<0.00001 && MagicMath.flightStep(age:0.4,dt:0.05,seconds:0.34)==0)

let vid=MediaMath.dimensions(width:390,height:844,video:true)!
check("video dimensions aligned",vid.0%16==0 && vid.1%16==0 && vid.0<=480 && vid.1<=960)
check("invalid export size",MediaMath.dimensions(width:0,height:844,video:false)==nil)
let photoSize=MediaMath.dimensions(width:390,height:844,video:false)!
check("photo bounds",photoSize.0<=1080 && photoSize.1<=1920 && photoSize.0%2==0 && photoSize.1%2==0)
let normalLight=MediaMath.litColor(0x405060,shade:0.8,power:1,fire:false),fireLight=MediaMath.litColor(0x405060,shade:0.8,power:1,fire:true)
check("fire light warms character",fireLight.0>normalLight.0 && fireLight.0-normalLight.0>fireLight.2-normalLight.2)
