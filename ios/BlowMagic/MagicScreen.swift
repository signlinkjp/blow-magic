import SwiftUI
import UIKit

enum Magic: String, CaseIterable { case wind="🌪️ 風", bubble="🫧 泡", fire="🔥 炎", ice="🧊 氷", water="💧 水", petals="🌸 花" }

struct MagicScreen: View {
    @StateObject private var capture = Capture()
    @Environment(\.scenePhase) private var phase
    @State private var effect: Magic = .bubble
    @State private var mic = true
    @State private var touch = false
    @State private var sensitivity = 1.0
    @State private var autoTrack = true
    @State private var origin = CGPoint(x:0.5,y:0.32)
    @State private var creature = 0
    @State private var creatureChoice = 1
    @State private var advanced = false
    var body: some View {
        ZStack {
            CameraPreview(session:capture.session,front:capture.front).ignoresSafeArea()
            GeometryReader { geo in
                MagicParticles(capture:capture, effect:effect, power:max(touch ? 0.75 : 0,capture.power), origin:origin, mouth: autoTrack ? capture.mouth : nil, front:capture.front, creature:creature).id(capture.front)
                    .allowsHitTesting(false)
                Color.clear.contentShape(Rectangle()).gesture(DragGesture(minimumDistance:0).onChanged { value in
                    if autoTrack && capture.selectFace(at:value.location,in:geo.size) { return }
                    autoTrack = false
                    origin = CGPoint(x:max(0,min(1,value.location.x/max(1,geo.size.width))),y:max(0,min(1,value.location.y/max(1,geo.size.height))))
                })
            }
            .ignoresSafeArea()
            VStack(spacing:12) {
                HStack {
                    VStack(alignment:.leading) { Text("BLOW MAGIC!!").font(.headline.bold()); Text("v0.5.0 • 息の魔法").font(.caption) }
                    Spacer()
                    Button { guard !capture.media.busy else{return}; autoTrack = true; origin = capture.front ? CGPoint(x:0.5,y:0.32) : CGPoint(x:0.5,y:0.42); capture.switchCamera() } label: { Image(systemName:"camera.rotate").font(.title2).frame(width:48,height:48) }.accessibilityLabel("カメラ切替")
                }.padding(12).background(.black.opacity(0.70),in:RoundedRectangle(cornerRadius:18))
                if !capture.cameraStatus.isEmpty { Text(capture.cameraStatus).font(.caption).padding(8).background(.black.opacity(0.8),in:Capsule()) }
                Spacer()
                VStack(spacing:10) {
                    HStack { Text(capture.micStatus).font(.caption); Spacer(); Toggle("息検知",isOn:$mic).labelsHidden().onChange(of:mic){ capture.setMic($0) } }
                    ProgressView(value:Double(max(touch ? 0.75 : 0,capture.power))).tint(.mint).accessibilityLabel("息の強さ")
                    DisclosureGroup("感度・追跡設定",isExpanded:$advanced) {
                    HStack { Text("感度").font(.caption); Slider(value:$sensitivity,in:0.5...2).onChange(of:sensitivity){ capture.setSensitivity(Float($0)) } }
                    Toggle(capture.front ? "口元自動追跡" : "相手の顔を自動追跡", isOn:$autoTrack).font(.caption)
                    }.font(.caption)
                    HStack { Toggle("3D合成",isOn:Binding(get:{creature != 0},set:{creature = $0 ? creatureChoice : 0})).font(.caption); if creature != 0 { Picker("キャラ",selection:$creatureChoice) { Text("🐉 ドラゴン").tag(1); Text("🦖 恐竜").tag(2) }.pickerStyle(.segmented).onChange(of:creatureChoice){creature=$0} } }
                    LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:6),count:3),spacing:6) { ForEach(Magic.allCases,id:\.self) { m in
                        Button { effect=m } label: { Text(m.rawValue).font(.headline).frame(maxWidth:.infinity,minHeight:48).background(effect==m ? Color.teal : Color.white.opacity(0.14),in:RoundedRectangle(cornerRadius:12)) }
                    }}
                    Text("魔法を放つ").font(.headline).frame(maxWidth:.infinity,minHeight:48).background(touch ? Color.orange : Color.indigo,in:RoundedRectangle(cornerRadius:14)).gesture(DragGesture(minimumDistance:0).onChanged{ _ in touch=true }.onEnded{ _ in touch=false })
                    MediaControls(media:capture.media,cameraReady:capture.cameraStatus.isEmpty)
                    if advanced {Text("画面タッチで手動指定・顔追跡は再ON可能").font(.caption2)}
                }.padding(12).background(.black.opacity(0.78),in:RoundedRectangle(cornerRadius:20))
            }.padding(12).foregroundStyle(.white)
        }.preferredColorScheme(.dark)
        .onAppear { if phase == .active { capture.start() } }
        .onDisappear { capture.stop(); touch=false }
        .onChange(of:phase) { p in if p == .active { capture.start() } else { capture.stop(); touch=false } }
    }
}

struct MediaControls: View {
    @ObservedObject var media:MagicMedia
    let cameraReady:Bool
    var body:some View {
        VStack(spacing:4){
            HStack {
                Button {media.requestPhoto()} label:{Label("写真",systemImage:"camera").frame(maxWidth:.infinity,minHeight:44)}.disabled(media.busy || !cameraReady)
                Button {if media.recording {media.stop()} else {media.start()}} label:{Label(media.recording ? "録画停止" : "動画",systemImage:media.recording ? "stop.circle.fill" : "record.circle").frame(maxWidth:.infinity,minHeight:44)}.disabled(!media.recording && (media.busy || !cameraReady))
            }.buttonStyle(.borderedProminent)
            Text(media.status).font(.caption)
        }
    }
}
struct MagicParticles: View {
    let capture:Capture
    let effect: Magic; let power: Float; let origin: CGPoint; let mouth: MouthSample?; let front:Bool; let creature:Int
    @Environment(\.scenePhase) private var phase
    @State private var particles: [Particle] = []
    @State private var last: Date?
    @State private var afterglow: Double = 0
    @State private var lastShot: Double = -10
    struct Particle { let kind: Magic; var x: CGFloat; var y: CGFloat; let vx: CGFloat; let vy: CGFloat; let radius: CGFloat; var age: Double = 0; let ttl: Double; let spin: Double; var flight:Double? = nil; var seed: Double = 0 }
    func step(_ now: Date, size: CGSize) {
        guard phase == .active else { particles.removeAll(); last=nil; return }
        let dt = min(0.05,max(0,now.timeIntervalSince(last ?? now))); last = now
        particles = particles.compactMap { original in
            var p = original; let move = p.flight.map { MagicMath.flightStep(age:p.age,dt:dt,seconds:$0) } ?? dt; p.age += dt; p.x += p.vx*move; p.y += p.vy*move
            return p.age < p.ttl ? p : nil
        }
        let nowT = now.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy:1000)
        if power > 0.025 { lastShot = nowT }
        afterglow = max(0, 1 - (nowT - lastShot) / 1.1)
        guard power > 0.025, size.width > 0, size.height > 0 else { return }
        let aim = target(size); let layout = placement(size,aim:aim); let t = now.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy:1000)
        var start = front ? aim : CGPoint(x:size.width*0.5,y:size.height*0.60)
        if creature != 0 { let m = CreatureMesh.muzzle(kind:creature,flip:layout.flip,time:t,power:Double(power)); start=CGPoint(x:layout.x+m.x*layout.scale,y:layout.y+m.y*layout.scale) }
        let strength=CGFloat(power)
        for _ in 0..<MagicMath.spawnCount(power:power,live:particles.count) {
            let spread: CGFloat = effect == .fire ? 75 : 125
            let speed: CGFloat = effect == .fire ? 260 : 150
            let flight:Double? = front ? nil : 0.34
            let jitter = CGFloat.random(in:-12...12)
            let vx = flight.map { MagicMath.flightVelocity(from:start.x,to:aim.x+jitter,seconds:$0) } ?? CGFloat.random(in:-spread...spread)*strength
            let vy = flight.map { MagicMath.flightVelocity(from:start.y,to:aim.y+jitter,seconds:$0) } ?? -(speed+CGFloat.random(in:0...100))*max(0.35,strength)
            let rr: CGFloat = effect == .fire ? CGFloat.random(in:7...15)*(0.6+strength) : (effect == .bubble ? CGFloat.random(in:7...19)*(0.7+strength) : CGFloat.random(in:6...17)*(0.65+strength))
            let ttl: Double = effect == .fire ? Double.random(in:0.48...0.78) : (effect == .bubble ? Double.random(in:1.1...2.1) : Double.random(in:0.55...1.15))
            particles.append(Particle(kind:effect,x:start.x,y:start.y,vx:vx,vy:vy,radius:rr,ttl:ttl,spin:Double.random(in:0...6.28),flight:flight,seed:Double.random(in:0...100)))
        }
    }
    func target(_ size:CGSize)->CGPoint {
        if let m=mouth, ProcessInfo.processInfo.systemUptime-m.time<0.45, let (x,y)=MagicMath.aspectFill(x:m.point.x,y:m.point.y,iw:m.imageSize.width,ih:m.imageSize.height,w:size.width,h:size.height), x>=0, y>=0, x<=size.width, y<=size.height { return CGPoint(x:x,y:y) }
        return CGPoint(x:origin.x*size.width,y:origin.y*size.height)
    }
    func placement(_ size:CGSize,aim:CGPoint)->(x:CGFloat,y:CGFloat,scale:CGFloat,flip:Bool) { let flip=aim.x<size.width*0.5; return (size.width*(flip ? 0.78:0.22),size.height*0.49,min(size.width,size.height)*0.155,flip) }
    func draw(_ ctx:GraphicsContext,size:CGSize,now:Date) {
                    if creature != 0 {
                        let l=placement(size,aim:target(size)), t=now.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy:1000)
                        let shadow=Path(ellipseIn:CGRect(x:l.x-l.scale*0.9,y:l.y+l.scale*0.85,width:l.scale*1.8,height:l.scale*0.28))
                        ctx.fill(shadow,with:.radialGradient(Gradient(colors:[.black.opacity(0.34),.clear]),center:CGPoint(x:l.x,y:l.y+l.scale*0.99),startRadius:0,endRadius:l.scale*0.9))
                        for face in CreatureMesh.frame(kind:creature,flip:l.flip,time:t,power:Double(power),afterglow:afterglow,overlay:true) {
                            var path=Path(); path.move(to:CGPoint(x:l.x+face.a.x*l.scale,y:l.y+face.a.y*l.scale)); path.addLine(to:CGPoint(x:l.x+face.b.x*l.scale,y:l.y+face.b.y*l.scale)); path.addLine(to:CGPoint(x:l.x+face.c.x*l.scale,y:l.y+face.c.y*l.scale)); path.closeSubpath()
                            let (r,g,b)=MediaMath.litColor(face.color,shade:face.shade,power:Double(power),fire:effect == .fire); ctx.fill(path,with:.color(Color(red:r,green:g,blue:b)))
                        }
                    }
                    for p in particles {
                        let f=p.age/p.ttl, a=max(0,1-f)
                        let x=p.x, y=p.y, center=CGPoint(x:x,y:y)
                        switch p.kind {
                        case .fire:
                            // layered flame: white core, yellow body, orange edge, ember, smoke tail
                            let flare=CGFloat(1+f*1.5)
                            let r=p.radius*flare
                            let sway=CGFloat(sin(p.age*11+p.seed))*r*0.22
                            let rect=CGRect(x:x-r+sway,y:y-r*1.35,width:r*2,height:r*2.7)
                            ctx.fill(Path(ellipseIn:rect),with:.radialGradient(Gradient(colors:[.white.opacity(a*0.95),.yellow.opacity(a*0.9),.orange.opacity(a*0.62),.red.opacity(0)]),center:CGPoint(x:x+sway,y:y),startRadius:0,endRadius:r*1.45))
                            let core=CGRect(x:x-r*0.42+sway*0.5,y:y-r*0.55,width:r*0.84,height:r*1.25)
                            ctx.fill(Path(ellipseIn:core),with:.radialGradient(Gradient(colors:[.white.opacity(a*0.95),.yellow.opacity(a*0.45),.clear]),center:CGPoint(x:x,y:y),startRadius:0,endRadius:r*0.8))
                            if p.seed.truncatingRemainder(dividingBy:1) > 0.55 {
                                let er=p.radius*0.16+0.8
                                ctx.fill(Path(ellipseIn:CGRect(x:x-r*0.6+sway,y:y-r*1.1,width:er*2,height:er*2)),with:.color(.white.opacity(a*(0.6+0.4*sin(p.age*40+p.seed)))))
                            }
                            if f > 0.45 {
                                let smokeR=p.radius*(1.6+f*1.2), sa=(f-0.45)/0.55*(1-f)*0.5
                                ctx.fill(Path(ellipseIn:CGRect(x:x-smokeR+sway*2,y:y-smokeR*1.6,width:smokeR*2,height:smokeR*2)),with:.color(Color(white:0.55).opacity(sa)))
                            }
                        case .bubble:
                            let wobble=CGFloat(sin(p.age*7+p.seed))*p.radius*0.12
                            let bob=CGFloat(sin(p.age*4.3+p.seed*2))*p.radius*0.08
                            let bx=x+wobble, by=y+bob
                            let r=p.radius*(0.75+f*0.65)
                            let circle=Path(ellipseIn:CGRect(x:bx-r,y:by-r,width:r*2,height:r*2))
                            ctx.fill(circle,with:.radialGradient(Gradient(colors:[.clear,.cyan.opacity(a*0.10),.pink.opacity(a*0.30),.clear]),center:CGPoint(x:bx,y:by),startRadius:r*0.2,endRadius:r))
                            ctx.stroke(circle,with:.linearGradient(Gradient(colors:[.white.opacity(a*0.95),.pink.opacity(a*0.55),.cyan.opacity(a*0.75),.white.opacity(a*0.9)]),startPoint:CGPoint(x:bx-r,y:by-r),endPoint:CGPoint(x:bx+r,y:by+r)),lineWidth:max(1.1,r*0.10))
                            ctx.fill(Path(ellipseIn:CGRect(x:bx-r*0.55,y:by-r*0.62,width:r*0.55,height:r*0.26)),with:.color(.white.opacity(a*0.9)))
                            ctx.fill(Path(ellipseIn:CGRect(x:bx+r*0.28,y:by+r*0.30,width:r*0.28,height:r*0.16)),with:.color(.white.opacity(a*0.35)))
                            if f > 0.86 {   // pop
                                let pr=r*(1+(f-0.86)*6), pa=(1-f)/0.14
                                ctx.stroke(Path(ellipseIn:CGRect(x:bx-pr,y:by-pr,width:pr*2,height:pr*2)),with:.color(.cyan.opacity(pa*0.7)),lineWidth:1.2)
                            }
                        case .wind:
                            let dir:CGFloat = p.vx >= 0 ? 1 : -1
                            let r=p.radius*(0.9+f*0.9)
                            let phase=p.age*9+p.seed
                            for k in 0..<3 {
                                let off=CGFloat(k)*r*0.42
                                var path=Path()
                                let sx=x-r*2.2*dir+off*dir, sy=y+r-off*0.8
                                path.move(to:CGPoint(x:sx,y:sy))
                                path.addQuadCurve(to:CGPoint(x:x+r*2.2*dir+off*dir,y:y-r+off*0.8),control:CGPoint(x:x+CGFloat(sin(phase+Double(k)))*r*0.6,y:y-r*1.5+off))
                                ctx.stroke(path,with:.color(.cyan.opacity(a*0.18)),style:StrokeStyle(lineWidth:r*0.42,lineCap:.round))
                                ctx.stroke(path,with:.color(.white.opacity(a*0.85)),style:StrokeStyle(lineWidth:max(1,r*0.10),lineCap:.round))
                            }
                        case .ice:
                            var path=Path(); for i in 0..<6 { let angle=Double(i)*Double.pi/3+p.spin; path.move(to:center); path.addLine(to:CGPoint(x:x+cos(angle)*p.radius*(0.7+f*0.7),y:y+sin(angle)*p.radius*(0.7+f*0.7))) }
                            ctx.stroke(path,with:.color(.cyan.opacity(a)),lineWidth:3); ctx.stroke(path,with:.color(.white.opacity(a)),lineWidth:1)
                        case .water:
                            let r=p.radius*(0.7+f*0.7)
                            let drop=Path(ellipseIn:CGRect(x:x-r*0.55,y:y-r,width:r*1.1,height:r*2))
                            ctx.fill(drop,with:.radialGradient(Gradient(colors:[.white.opacity(a),.cyan.opacity(a*0.8),.blue.opacity(a*0.25)]),center:CGPoint(x:x-r*0.2,y:y-r*0.35),startRadius:0,endRadius:r*1.4))
                        case .petals:
                            let r=p.radius*(0.7+f*0.7)
                            var local=ctx; local.translateBy(x:x,y:y); local.rotate(by:.radians(p.spin+f*5)); let petal=Path(ellipseIn:CGRect(x:-r*0.45,y:-r,width:r*0.9,height:r*2)); local.fill(petal,with:.linearGradient(Gradient(colors:[.white.opacity(a),.pink.opacity(a)]),startPoint:CGPoint(x:0,y:-r),endPoint:CGPoint(x:0,y:r)))
                        }
                    }
    var body: some View {
        ZStack {
            CameraPreview(session:capture.session,front:capture.front).ignoresSafeArea()
            GeometryReader { geo in
                MagicParticles(capture:capture, effect:effect, power:max(touch ? 0.75 : 0,capture.power), origin:origin, mouth: autoTrack ? capture.mouth : nil, front:capture.front, creature:creature).id(capture.front)
                    .allowsHitTesting(false)
                Color.clear.contentShape(Rectangle()).gesture(DragGesture(minimumDistance:0).onChanged { value in
                    if autoTrack && capture.selectFace(at:value.location,in:geo.size) { return }
                    autoTrack = false
                    origin = CGPoint(x:max(0,min(1,value.location.x/max(1,geo.size.width))),y:max(0,min(1,value.location.y/max(1,geo.size.height))))
                })
            }
            .ignoresSafeArea()
            VStack(spacing:12) {
                HStack {
                    VStack(alignment:.leading) { Text("BLOW MAGIC!!").font(.headline.bold()); Text("v0.5.0 • 息の魔法").font(.caption) }
                    Spacer()
                    Button { guard !capture.media.busy else{return}; autoTrack = true; origin = capture.front ? CGPoint(x:0.5,y:0.32) : CGPoint(x:0.5,y:0.42); capture.switchCamera() } label: { Image(systemName:"camera.rotate").font(.title2).frame(width:48,height:48) }.accessibilityLabel("カメラ切替")
                }.padding(12).background(.black.opacity(0.70),in:RoundedRectangle(cornerRadius:18))
                if !capture.cameraStatus.isEmpty { Text(capture.cameraStatus).font(.caption).padding(8).background(.black.opacity(0.8),in:Capsule()) }
                Spacer()
                VStack(spacing:10) {
                    HStack { Text(capture.micStatus).font(.caption); Spacer(); Toggle("息検知",isOn:$mic).labelsHidden().onChange(of:mic){ capture.setMic($0) } }
                    ProgressView(value:Double(max(touch ? 0.75 : 0,capture.power))).tint(.mint).accessibilityLabel("息の強さ")
                    DisclosureGroup("感度・追跡設定",isExpanded:$advanced) {
                    HStack { Text("感度").font(.caption); Slider(value:$sensitivity,in:0.5...2).onChange(of:sensitivity){ capture.setSensitivity(Float($0)) } }
                    Toggle(capture.front ? "口元自動追跡" : "相手の顔を自動追跡", isOn:$autoTrack).font(.caption)
                    }.font(.caption)
                    HStack { Toggle("3D合成",isOn:Binding(get:{creature != 0},set:{creature = $0 ? creatureChoice : 0})).font(.caption); if creature != 0 { Picker("キャラ",selection:$creatureChoice) { Text("🐉 ドラゴン").tag(1); Text("🦖 恐竜").tag(2) }.pickerStyle(.segmented).onChange(of:creatureChoice){creature=$0} } }
                    LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:6),count:3),spacing:6) { ForEach(Magic.allCases,id:\.self) { m in
                        Button { effect=m } label: { Text(m.rawValue).font(.headline).frame(maxWidth:.infinity,minHeight:48).background(effect==m ? Color.teal : Color.white.opacity(0.14),in:RoundedRectangle(cornerRadius:12)) }
                    }}
                    Text("魔法を放つ").font(.headline).frame(maxWidth:.infinity,minHeight:48).background(touch ? Color.orange : Color.indigo,in:RoundedRectangle(cornerRadius:14)).gesture(DragGesture(minimumDistance:0).onChanged{ _ in touch=true }.onEnded{ _ in touch=false })
                    MediaControls(media:capture.media,cameraReady:capture.cameraStatus.isEmpty)
                    if advanced {Text("画面タッチで手動指定・顔追跡は再ON可能").font(.caption2)}
                }.padding(12).background(.black.opacity(0.78),in:RoundedRectangle(cornerRadius:20))
            }.padding(12).foregroundStyle(.white)
        }.preferredColorScheme(.dark)
        .onAppear { if phase == .active { capture.start() } }
        .onDisappear { capture.stop(); touch=false }
        .onChange(of:phase) { p in if p == .active { capture.start() } else { capture.stop(); touch=false } }
    }
}

struct MediaControls: View {
    @ObservedObject var media:MagicMedia
    let cameraReady:Bool
    var body:some View {
        VStack(spacing:4){
            HStack {
                Button {media.requestPhoto()} label:{Label("写真",systemImage:"camera").frame(maxWidth:.infinity,minHeight:44)}.disabled(media.busy || !cameraReady)
                Button {if media.recording {media.stop()} else {media.start()}} label:{Label(media.recording ? "録画停止" : "動画",systemImage:media.recording ? "stop.circle.fill" : "record.circle").frame(maxWidth:.infinity,minHeight:44)}.disabled(!media.recording && (media.busy || !cameraReady))
            }.buttonStyle(.borderedProminent)
            Text(media.status).font(.caption)
        }
    }
}
struct MagicParticles: View {
    let capture:Capture
    let effect: Magic; let power: Float; let origin: CGPoint; let mouth: MouthSample?; let front:Bool; let creature:Int
    @Environment(\.scenePhase) private var phase
    @State private var particles: [Particle] = []
    @State private var last: Date?
    @State private var afterglow: Double = 0
    @State private var lastShot: Double = -10
    struct Particle { let kind: Magic; var x: CGFloat; var y: CGFloat; let vx: CGFloat; let vy: CGFloat; let radius: CGFloat; var age: Double = 0; let ttl: Double; let spin: Double; var flight:Double? = nil; var seed: Double = 0 }
    func step(_ now: Date, size: CGSize) {
        guard phase == .active else { particles.removeAll(); last=nil; return }
        let dt = min(0.05,max(0,now.timeIntervalSince(last ?? now))); last = now
        particles = particles.compactMap { original in
            var p = original; let move = p.flight.map { MagicMath.flightStep(age:p.age,dt:dt,seconds:$0) } ?? dt; p.age += dt; p.x += p.vx*move; p.y += p.vy*move
            return p.age < p.ttl ? p : nil
        }
        let nowT = now.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy:1000)
        if power > 0.025 { lastShot = nowT }
        afterglow = max(0, 1 - (nowT - lastShot) / 1.1)
        guard power > 0.025, size.width > 0, size.height > 0 else { return }
        let aim = target(size); let layout = placement(size,aim:aim); let t = now.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy:1000)
        var start = front ? aim : CGPoint(x:size.width*0.5,y:size.height*0.60)
        if creature != 0 { let m = CreatureMesh.muzzle(kind:creature,flip:layout.flip,time:t,power:Double(power)); start=CGPoint(x:layout.x+m.x*layout.scale,y:layout.y+m.y*layout.scale) }
        let strength=CGFloat(power)
        for _ in 0..<MagicMath.spawnCount(power:power,live:particles.count) {
            let spread: CGFloat = effect == .fire ? 75 : 125
            let speed: CGFloat = effect == .fire ? 260 : 150
            let flight:Double? = front ? nil : 0.34
            let jitter = CGFloat.random(in:-12...12)
            let vx = flight.map { MagicMath.flightVelocity(from:start.x,to:aim.x+jitter,seconds:$0) } ?? CGFloat.random(in:-spread...spread)*strength
            let vy = flight.map { MagicMath.flightVelocity(from:start.y,to:aim.y+jitter,seconds:$0) } ?? -(speed+CGFloat.random(in:0...100))*max(0.35,strength)
            let rr: CGFloat = effect == .fire ? CGFloat.random(in:7...15)*(0.6+strength) : (effect == .bubble ? CGFloat.random(in:7...19)*(0.7+strength) : CGFloat.random(in:6...17)*(0.65+strength))
            let ttl: Double = effect == .fire ? Double.random(in:0.48...0.78) : (effect == .bubble ? Double.random(in:1.1...2.1) : Double.random(in:0.55...1.15))
            particles.append(Particle(kind:effect,x:start.x,y:start.y,vx:vx,vy:vy,radius:rr,ttl:ttl,spin:Double.random(in:0...6.28),flight:flight,seed:Double.random(in:0...100)))
        }
    }
    func target(_ size:CGSize)->CGPoint {
        if let m=mouth, ProcessInfo.processInfo.systemUptime-m.time<0.45, let (x,y)=MagicMath.aspectFill(x:m.point.x,y:m.point.y,iw:m.imageSize.width,ih:m.imageSize.height,w:size.width,h:size.height), x>=0, y>=0, x<=size.width, y<=size.height { return CGPoint(x:x,y:y) }
        return CGPoint(x:origin.x*size.width,y:origin.y*size.height)
    }
    func placement(_ size:CGSize,aim:CGPoint)->(x:CGFloat,y:CGFloat,scale:CGFloat,flip:Bool) { let flip=aim.x<size.width*0.5; return (size.width*(flip ? 0.78:0.22),size.height*0.49,min(size.width,size.height)*0.155,flip) }
    func draw(_ ctx:GraphicsContext,size:CGSize,now:Date) {
                    if creature != 0 {
                        let l=placement(size,aim:target(size)), t=now.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy:1000)
                        let shadow=Path(ellipseIn:CGRect(x:l.x-l.scale*0.9,y:l.y+l.scale*0.85,width:l.scale*1.8,height:l.scale*0.28))
                        ctx.fill(shadow,with:.radialGradient(Gradient(colors:[.black.opacity(0.34),.clear]),center:CGPoint(x:l.x,y:l.y+l.scale*0.99),startRadius:0,endRadius:l.scale*0.9))
                        for face in CreatureMesh.frame(kind:creature,flip:l.flip,time:t,power:Double(power),afterglow:afterglow,overlay:true) {
                            var path=Path(); path.move(to:CGPoint(x:l.x+face.a.x*l.scale,y:l.y+face.a.y*l.scale)); path.addLine(to:CGPoint(x:l.x+face.b.x*l.scale,y:l.y+face.b.y*l.scale)); path.addLine(to:CGPoint(x:l.x+face.c.x*l.scale,y:l.y+face.c.y*l.scale)); path.closeSubpath()
                            let (r,g,b)=MediaMath.litColor(face.color,shade:face.shade,power:Double(power),fire:effect == .fire); ctx.fill(path,with:.color(Color(red:r,green:g,blue:b)))
                        }
                    }
                    for p in particles {
                        let f=p.age/p.ttl, a=max(0,1-f), r=p.radius*(p.kind == .fire ? (1+f*1.6) : (0.7+f*0.7))
                        let x=p.x, y=p.y, center=CGPoint(x:x,y:y), rect=CGRect(x:x-r,y:y-r,width:r*2,height:r*2)
                        let circle=Path(ellipseIn:rect)
                        switch p.kind {
                        case .bubble:
                            ctx.fill(circle,with:.radialGradient(Gradient(colors:[.clear,.cyan.opacity(a*0.1),.pink.opacity(a*0.35)]),center:center,startRadius:0,endRadius:r))
                            ctx.stroke(circle,with:.linearGradient(Gradient(colors:[.white.opacity(a),.pink.opacity(a),.cyan.opacity(a)]),startPoint:CGPoint(x:x-r,y:y-r),endPoint:CGPoint(x:x+r,y:y+r)),lineWidth:1.8)
                            ctx.fill(Path(ellipseIn:CGRect(x:x-r*0.55,y:y-r*0.6,width:r*0.6,height:r*0.22)),with:.color(.white.opacity(a)))
                        case .fire:
                            ctx.fill(circle,with:.radialGradient(Gradient(colors:[.white.opacity(a),.yellow.opacity(a),.orange.opacity(a*0.8),.red.opacity(0)]),center:center,startRadius:0,endRadius:r))
                        case .wind:
                            var path=Path(); path.move(to:CGPoint(x:x-r*2,y:y+r)); path.addQuadCurve(to:CGPoint(x:x+r*2,y:y-r),control:CGPoint(x:x,y:y-r*2))
                            ctx.stroke(path,with:.color(.cyan.opacity(a*0.25)),style:StrokeStyle(lineWidth:6,lineCap:.round)); ctx.stroke(path,with:.color(.white.opacity(a)),style:StrokeStyle(lineWidth:1.7,lineCap:.round))
                        case .ice:
                            var path=Path(); for i in 0..<6 { let angle=Double(i)*Double.pi/3+p.spin; path.move(to:center); path.addLine(to:CGPoint(x:x+cos(angle)*r,y:y+sin(angle)*r)) }
                            ctx.stroke(path,with:.color(.cyan.opacity(a)),lineWidth:3); ctx.stroke(path,with:.color(.white.opacity(a)),lineWidth:1)
                        case .water:
                            let drop=Path(ellipseIn:CGRect(x:x-r*0.55,y:y-r,width:r*1.1,height:r*2))
                            ctx.fill(drop,with:.radialGradient(Gradient(colors:[.white.opacity(a),.cyan.opacity(a*0.8),.blue.opacity(a*0.25)]),center:CGPoint(x:x-r*0.2,y:y-r*0.35),startRadius:0,endRadius:r*1.4))
                        case .petals:
                            var local=ctx; local.translateBy(x:x,y:y); local.rotate(by:.radians(p.spin+f*5)); let petal=Path(ellipseIn:CGRect(x:-r*0.45,y:-r,width:r*0.9,height:r*2)); local.fill(petal,with:.linearGradient(Gradient(colors:[.white.opacity(a),.pink.opacity(a)]),startPoint:CGPoint(x:0,y:-r),endPoint:CGPoint(x:0,y:r)))
                        }
                    }
    }
    var body: some View {
        GeometryReader { geo in
            TimelineView(.animation(minimumInterval:1.0/30)) { timeline in
                Canvas { ctx,size in draw(ctx,size:size,now:timeline.date) }.onChange(of:timeline.date) { date in
                    step(date,size:geo.size)
                    let now=ProcessInfo.processInfo.systemUptime
                    if phase == .active,capture.cameraStatus.isEmpty,capture.media.wantsFrame(now),let camera=capture.cameraImage(),geo.size.width>0,geo.size.height>0 {
                        let renderer=ImageRenderer(content:Canvas { ctx,size in draw(ctx,size:size,now:date) }.frame(width:geo.size.width,height:geo.size.height))
                        renderer.scale=capture.media.recording ? 1 : min(1080/geo.size.width,1920/geo.size.height)
                        if let overlay=renderer.uiImage {capture.media.ingest(camera:camera,overlay:overlay,viewSize:geo.size,now:now)}
                    }
                }
                .onChange(of:creature) { _ in particles.removeAll() }
            }
        }
    }
}
