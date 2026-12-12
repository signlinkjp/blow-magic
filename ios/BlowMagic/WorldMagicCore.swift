import Foundation

// Renderer-independent AR simulation. Coordinates are model-local; +X is forward.
// Bounds come from the neutral pose once, never from the moving jaw or wings.
struct WorldMagicCore {
    struct Bounds {
        let x:Double, y:Double, z:Double
        init(kind:Int) {
            let points=CreatureMesh.pose(kind:kind,time:0).flatMap{f in [f.a,f.b,f.c].map{CreatureMesh.transform(kind,$0,f.part,f.jaw,0,0,0)}}
            x=((points.map{$0.x}.min() ?? 0)+(points.map{$0.x}.max() ?? 0))/2
            y=points.map{$0.y}.min() ?? 0
            z=((points.map{$0.z}.min() ?? 0)+(points.map{$0.z}.max() ?? 0))/2
        }
        func local(_ p:CreatureMesh.V)->CreatureMesh.V { .init(x:p.x-x,y:p.y-y,z:p.z-z) }
    }
    struct Particle {
        let id:Int, effect:Int, origin:CreatureMesh.V, speed:Double, drift:Double, rise:Double, ttl:Double, radius:Double
        var age:Double
        var yaw:Double=0
        var position:CreatureMesh.V {
            let phase=Double(id)*2.39996
            let travel=speed*age
            switch effect {
            case 0: // Wind twists around the forward axis.
                let swirl=0.06+0.19*age
                return .init(x:origin.x+travel,y:origin.y+rise*age+sin(phase+age*18)*swirl,z:origin.z+drift*age+cos(phase+age*18)*swirl)
            case 1: // Bubbles float with a gentle side-to-side drift.
                return .init(x:origin.x+travel,y:origin.y+rise*age,z:origin.z+drift*age+sin(phase+age*5)*0.08*age)
            case 2: // Flame lifts, flickers, then leaves a fading ember.
                return .init(x:origin.x+travel,y:origin.y+rise*age+0.38*age*age,z:origin.z+drift*age+sin(phase+age*23)*0.045*age)
            case 4: // Water falls under gravity.
                return .init(x:origin.x+travel,y:origin.y+rise*age-0.55*age*age,z:origin.z+drift*age)
            case 5: // Petals tumble in the airflow.
                return .init(x:origin.x+travel,y:origin.y+rise*age-0.12*age*age+sin(phase+age*7)*0.05*age,z:origin.z+drift*age+sin(phase+age*9)*0.16*age)
            default: return .init(x:origin.x+travel,y:origin.y+rise*age,z:origin.z+drift*age)
            }
        }
        var opacity:Double { max(0,1-age/ttl) }
        func position(relativeTo currentYaw:Double)->CreatureMesh.V {let p=position,a=yaw-currentYaw;return .init(x:p.x*cos(a)+p.z*sin(a),y:p.y,z:-p.x*sin(a)+p.z*cos(a))}
    }
    private(set) var time=0.0
    private(set) var power=0.0
    private(set) var afterglow=0.0
    private(set) var particles:[Particle]=[]
    private var carry=0.0
    private var serial=0
    private var lastKind=0
    private var lastEffect = -1
    mutating func clear(){self=WorldMagicCore()}
    mutating func step(dt raw:Double,input:Double,kind:Int,effect:Int,bounds:Bounds,tracking:Bool,aimYaw:Double=0,mouthOverride:CreatureMesh.V?=nil){
        guard tracking, (1...2).contains(kind), (0...5).contains(effect) else {clear();return}
        if kind != lastKind || effect != lastEffect {particles.removeAll();carry=0;afterglow=0;power=0;lastKind=kind;lastEffect=effect}
        let dt=raw.isFinite ? min(0.08,max(0,raw)) : 0
        let target=input.isFinite ? min(1,max(0,input)) : 0
        time += dt
        power += (target-power)*min(1,dt*(target>power ? 18:12))
        if power<0.025 {power=0}
        afterglow=power>0.025 ? 1 : max(0,afterglow-dt/1.1)
        particles=particles.compactMap{p in var q=p;q.age+=dt;return q.age<q.ttl ? q:nil}
        guard target>0.025 && power>0.025 else {carry=0;return}
        carry += dt*(12+power*44)
        let count=min(96-particles.count,Int(carry))
        carry -= Double(Int(carry))
        let mouth=mouthOverride ?? bounds.local(CreatureMesh.muzzleLocal(kind:kind,time:time,power:power,afterglow:afterglow))
        for _ in 0..<max(0,count) {
            serial=(serial+1)%1000000
            let n=Double((serial*73)%101)/100-0.5
            let v=Double((serial*37)%97)/96
            let life=[0.55,1.65,0.7,0.8,0.65,1.2][effect]
            let speed=[2.7,0.95,3.5,2.1,2.8,1.1][effect]*(0.65+power*0.7)
            let rise=[0.08,0.38,0.24,0.02,-0.48,0.28][effect]+n*0.18
            particles.append(.init(id:serial,effect:effect,origin:mouth,speed:speed,drift:n*(0.55+power*0.55),rise:rise,ttl:life,radius:(0.035+v*0.045)*(0.8+power*0.5),age:0,yaw:aimYaw))
        }
    }
    mutating func cancelEmission(){particles.removeAll();carry=0;power=0;afterglow=0}
    static func color(_ effect:Int)->(Double,Double,Double) {
        [(0.74,0.94,1),(0.55,0.92,1),(1,0.43,0.08),(0.38,0.85,1),(0.12,0.59,1),(1,0.45,0.68)][min(5,max(0,effect))]
    }
}


// Ephemeral screen-space association only; no identity recognition or retained face data.
struct ARFaceTarget: Equatable {
    let x:Double,y:Double,w:Double,h:Double,wx:Double,wy:Double,wz:Double
    func contains(_ px:Double,_ py:Double)->Bool {abs(px-x)<=w/2 && abs(py-y)<=h/2}
}
struct ARTargetLock {
    private(set) var selected:ARFaceTarget?
    private(set) var timestamp = -Double.infinity
    mutating func clear(){selected=nil;timestamp = -Double.infinity}
    mutating func select(_ faces:[ARFaceTarget],x:Double,y:Double,now:Double)->Bool{
        let hits=faces.filter{$0.contains(x,y)}
        guard hits.count==1 else{clear();return false}
        selected=hits[0];timestamp=now;return true
    }
    mutating func update(_ faces:[ARFaceTarget],now:Double){
        guard let old=selected,now-timestamp<=0.5 else{clear();return}
        let matches=faces.filter{hypot($0.x-old.x,$0.y-old.y)<max(0.045,min(0.15,old.w*0.8)) && $0.w/max(0.001,old.w)>0.6 && $0.w/max(0.001,old.w)<1.65}
        guard matches.count==1 else{clear();return}
        selected=matches[0];timestamp=now
    }
    func fresh(_ now:Double)->ARFaceTarget? {now>=timestamp && now-timestamp<=0.5 ? selected:nil}
    static func delta(_ from:Double,_ to:Double)->Double {atan2(sin(to-from),cos(to-from))}
    static func turn(_ from:Double,_ to:Double,dt:Double)->Double {
        let maxStep=max(0,min(0.08,dt))*3.2
        return from+max(-maxStep,min(maxStep,delta(from,to)))
    }
}

// AR render cadence only; geometry, particles and capture dimensions stay unchanged.
enum ARRenderCadence {
    static func interval(cost:Double,cameraPeriod:Double,thermalLimited:Bool,idle:Bool)->Double {
        if thermalLimited || idle || cost > 0.030 { return 1.0/25 }
        if cameraPeriod > 0 && cameraPeriod < 0.022 && cost < 0.012 { return 1.0/60 }
        return cost < 0.024 ? 1.0/30 : 1.0/25
    }
}
