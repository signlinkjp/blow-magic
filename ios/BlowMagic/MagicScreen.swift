import SwiftUI
import UIKit
import SceneKit
import UniformTypeIdentifiers

extension MagicScreen {
    /// Used by the No.022-B render workflow: `-stage trex|dragon -stageCast` opens LIVE MAGIC with
    /// the real 3D creature already on, optionally holding the breath so a screenshot shows it.
    static func launchConfiguration() -> (kind: Int, cast: Bool)? {
        let args = CommandLine.arguments
        guard let index = args.firstIndex(of: "-stage") else { return nil }
        let value = index + 1 < args.count ? args[index + 1] : "trex"
        if _isDebugAssertConfiguration(),value=="none" {return (0,false)}
        return (value == "dragon" ? 1 : 2, args.contains("-stageCast"))
    }
}

enum Magic: String, CaseIterable { case wind="🌪️ 風", bubble="🫧 泡", fire="🔥 炎", ice="🧊 氷", water="💧 水", petals="🌸 花" }

struct MagicScreen: View {
    @StateObject private var capture = Capture()
    @StateObject private var stage = CreatureStageHandle()
    var initialCreature: Int = 0
    var forceCast: Bool = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var effect: Magic = .bubble
    @AppStorage("magic.mic") private var mic = true
    @State private var touch = false
    @AppStorage("magic.sensitivity") private var sensitivity = 1.0
    @State private var autoTrack = true
    @State private var origin = CGPoint(x:0.5,y:0.32)
    @State private var creature = 0
    @State private var creatureChoice = 1
    @State private var advanced = false
    @State private var showAR = false
    @State private var arOpening = false
    @State private var displayMode = 0 // 0 full, 1 essential controls, 2 viewing
    @State private var customImage:UIImage?
    @State private var customAnchor=CGPoint(x:0.5,y:0.35)
    @State private var customScale=0.65
    @State private var customRevision=UUID()
    @State private var customPicker=false
    @State private var customMessage=""
    @State private var customScene:SCNScene?
    @State private var customBytes:Data?
    @State private var customXYZ=[0.5,0.65,0.5]
    private var labEffect: Magic? {
        guard _isDebugAssertConfiguration() else { return nil }
        if let arg=ProcessInfo.processInfo.environment["BLOW_MAGIC_LAB_EFFECT"],let i=Int(arg),Magic.allCases.indices.contains(i) { return Magic.allCases[i] }
        // No.023-G: the CI render workflow launches `-stage trex|dragon -stageCast` and nothing else,
        // so a cast capture used to show the default bubble. The cast shot is the flame shot, so a
        // stage launch without an explicit effect asks for 炎 (index 2) here, in the app, and the
        // workflow file itself stays untouched.
        if MagicScreen.launchConfiguration()?.cast == true { return .fire }
        return nil
    }
    var body: some View {
        ZStack {
            CameraPreview(session:capture.session,front:capture.front).ignoresSafeArea()
            CreatureStageView(handle:stage,kind:creature,customScene:customScene,customAnchor:customXYZ).ignoresSafeArea().allowsHitTesting(false)
            GeometryReader { geo in
                MagicParticles(capture:capture, stage:stage, effect:labEffect ?? effect, power:labEffect != nil ? 0.8 : max(touch ? 0.75 : 0,capture.power), origin:origin, mouth: autoTrack ? capture.mouth : nil, front:labEffect != nil ? true : capture.front, creature:creature,touch:touch,labFixture:labEffect != nil,customImage:customImage,customAnchor:customAnchor,customScale:customScale,custom3D:customScene != nil).id("\(capture.front)-\(customRevision)")
                    .allowsHitTesting(false)
                Color.clear.contentShape(Rectangle()).gesture(DragGesture(minimumDistance:0).onChanged { value in
                    if customScene != nil {
                        if !capture.media.busy,let anchor=stage.customAnchor(at:value.location){customXYZ=anchor}
                        return
                    }
                    if let image=customImage {
                        if !capture.media.busy,let r=CustomImageLayout.rect(viewW:Double(geo.size.width),viewH:Double(geo.size.height),imageW:Double(image.size.width),imageH:Double(image.size.height),scale:customScale),let uv=CustomImageLayout.uv(r,x:Double(value.location.x),y:Double(value.location.y)){customAnchor=CGPoint(x:uv[0],y:uv[1])}
                        return
                    }
                    if autoTrack && capture.selectFace(at:value.location,in:geo.size) { return }
                    autoTrack = false
                    origin = CGPoint(x:max(0,min(1,value.location.x/max(1,geo.size.width))),y:max(0,min(1,value.location.y/max(1,geo.size.height))))
                })
            }
            .ignoresSafeArea()
            VStack(spacing:12) {
                if displayMode != 2 { HStack {
                    Button {guard !capture.media.busy,!arOpening else{return};touch=false;capture.stop();dismiss()} label:{Image(systemName:"house").frame(width:44,height:44)}.accessibilityLabel(tr("ホームへ戻る"))
                    VStack(alignment:.leading) { Text("LIVE MAGIC").font(.headline.bold()).lineLimit(1).minimumScaleFactor(0.7); Text(tr("通常カメラ")).font(.caption) }
                    Spacer()
                    Button("AR") {
                        guard !capture.media.busy, !arOpening else { return }
                        arOpening = true;touch=false
                        capture.stop { showAR = true; arOpening = false }
                    }.disabled(capture.media.busy || arOpening).accessibilityLabel(tr("AR空間配置（試作）"))
                    Button { guard !capture.media.busy else{return}; touch=false;autoTrack = true; origin = capture.front ? CGPoint(x:0.5,y:0.32) : CGPoint(x:0.5,y:0.42); capture.sfx.ui("ui_switch_camera");capture.switchCamera() } label: { Image(systemName:"camera.rotate").font(.title2).frame(width:48,height:48) }.accessibilityLabel(tr("カメラ切替"))
                }.padding(12).background(.black.opacity(0.70),in:RoundedRectangle(cornerRadius:18)) }
                if displayMode == 0 && !capture.cameraStatus.isEmpty { Text(capture.cameraStatus).font(.caption).padding(8).background(.black.opacity(0.8),in:Capsule()) }
                Spacer()
                HStack {
                    Spacer()
                    Button {
                        guard !capture.media.busy else { return }
                        touch = false
                        displayMode = (displayMode + 1) % 3
                    } label: {
                        Image(systemName: displayMode == 2 ? "eye" : "eye.slash")
                            .frame(width: 44, height: 44)
                            .background(.black.opacity(0.72), in: Circle())
                    }
                    .accessibilityLabel(displayMode == 2 ? tr("操作パネルを表示") : tr("操作パネルを隠す"))
                }
                if displayMode == 1 {
                    VStack(spacing:6) {
                        HoldCastButton(label:tr("魔法を放つ"),enabled:capture.cameraStatus.isEmpty && phase == .active && !showAR,held:$touch)
                        MediaControls(media:capture.media,cameraReady:capture.cameraStatus.isEmpty)
                    }.padding(10).background(.black.opacity(0.78),in:RoundedRectangle(cornerRadius:16))
                }
                if displayMode == 2 && capture.media.recording {
                    Button(tr("録画停止")) { capture.media.stop() }.buttonStyle(.borderedProminent)
                }
                if displayMode == 0 {
                ScrollView { VStack(spacing:10) {
                    HStack { Text(capture.micStatus).font(.caption); Spacer(); Toggle(tr("息検知"),isOn:$mic).labelsHidden().onChange(of:mic){ capture.setMic($0) } }
                    ProgressView(value:Double(max(touch ? 0.75 : 0,capture.power))).tint(.mint).accessibilityLabel(tr("息の強さ"))
                    DisclosureGroup(tr("感度・追跡設定"),isExpanded:$advanced) {
                    HStack { Text(tr("感度")).font(.caption); Slider(value:$sensitivity,in:0.5...2).onChange(of:sensitivity){ capture.setSensitivity(Float($0)) } }
                    Toggle(capture.front ? tr("口元自動追跡") : tr("相手の顔を自動追跡"), isOn:$autoTrack).font(.caption)
                    }.font(.caption)
                    HStack { Toggle(tr("3D合成"),isOn:Binding(get:{creature != 0},set:{creature = $0 ? MagicEditionAccess.creature(creatureChoice) : 0})).font(.caption); if creature != 0 { Picker(tr("キャラ"),selection:$creatureChoice) { Text(tr("🐉 ドラゴン")).tag(1); if MagicEditionAccess.pro {Text(tr("🦖 恐竜")).tag(2)} }.pickerStyle(.segmented).onChange(of:creatureChoice){creature=MagicEditionAccess.creature($0)} } }
                    #if DEBUG
                    DisclosureGroup("MY MAGIC CREATURE • Preview") {
                        Button("PNG / JPEG / GLB") {touch=false;customPicker=true}.disabled(capture.media.busy)
                        if customImage != nil {
                            Text("Tap the mouth on your image").font(.caption)
                            Slider(value:$customScale,in:0.2...0.85).disabled(capture.media.busy).accessibilityLabel("Image scale")
                            Text("Anchor: \(Int(customAnchor.x*100))%, \(Int(customAnchor.y*100))%").font(.caption)
                            Button("Remove image"){customImage=nil;customBytes=nil;customRevision=UUID();customMessage=""}.disabled(capture.media.busy)
                        }
                        if customScene != nil {
                            Text("Tap model surface or adjust X / Y / Z").font(.caption)
                            ForEach(0..<3,id:\.self){i in
                                HStack{Text(["X","Y","Z"][i]);Slider(value:Binding(get:{customXYZ[i]},set:{customXYZ[i]=$0}),in:0...1).disabled(capture.media.busy)}
                            }
                            Button("Remove 3D"){customScene=nil;customBytes=nil;customRevision=UUID()}.disabled(capture.media.busy)
                        }
                        HStack{
                            Button("Save"){guard let bytes=customBytes else{return};do{
                                let is3D=customScene != nil
                                try CustomSavedAsset(bytes:bytes,glb:is3D,anchor:is3D ? customXYZ:[Double(customAnchor.x),Double(customAnchor.y),0],scale:customScale).save()
                                customMessage="Saved locally"
                            }catch{customMessage="Save failed"}}.disabled(capture.media.busy || customBytes==nil || (customScene==nil && customImage==nil))
                            Button("Load"){do{let saved=try CustomSavedAsset.load();applyCustom(saved)}catch{customMessage="No valid saved character"}}.disabled(capture.media.busy)
                            Button("Delete saved"){do{try CustomSavedAsset.delete();customMessage="Saved character deleted"}catch{customMessage="Delete failed"}}.disabled(capture.media.busy)
                        }
                        if !customMessage.isEmpty{Text(customMessage).font(.caption)}
                    }.font(.caption)
                    #endif
                    LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:6),count:3),spacing:6) { ForEach(Magic.allCases,id:\.self) { m in
                        Button { capture.sfx.ui("ui_tap");effect=m } label: { Text(tr(m.rawValue)).font(.subheadline).multilineTextAlignment(.center).minimumScaleFactor(0.75).frame(maxWidth:.infinity,minHeight:48).background(effect==m ? Color.teal : Color.white.opacity(0.14),in:RoundedRectangle(cornerRadius:12)) }
                    }}
                    HoldCastButton(label:tr("魔法を放つ"),enabled:capture.cameraStatus.isEmpty && phase == .active && !showAR && !arOpening,held:$touch)
                    MediaControls(media:capture.media,cameraReady:capture.cameraStatus.isEmpty)
                    if advanced {Text(tr("画面タッチで手動指定・顔追跡は再ON可能")).font(.caption2)}
                }.padding(12) }.frame(maxHeight: UIScreen.main.bounds.height*0.58).fixedSize(horizontal:false,vertical:true).background(.black.opacity(0.78),in:RoundedRectangle(cornerRadius:20))
                }
            }.padding(12).foregroundStyle(.white)
        }.preferredColorScheme(.dark)
        .fullScreenCover(isPresented:$showAR,onDismiss:{ if phase == .active { capture.start() } }) { ARPlacementScreen(capture:capture,mic:$mic,sensitivity:$sensitivity) }
        #if DEBUG
        .fileImporter(isPresented:$customPicker,allowedContentTypes:[.png,.jpeg,UTType(filenameExtension:"glb") ?? .data]) { result in
            guard !capture.media.busy else{return}
            do {
                let url=try result.get()
                let isGLB=url.pathExtension.lowercased()=="glb"
                let bytes=try CustomImportLab.read(url,limit:(isGLB ? 30:15)*1024*1024)
                applyCustom(CustomSavedAsset(bytes:bytes,glb:isGLB,anchor:isGLB ? [0.5,0.65,0.5]:[0.5,0.35,0],scale:0.65))
            }catch{customMessage="File not imported"}
        }
        #endif
        .onChange(of:creature){value in if value != 0 {customImage=nil;customScene=nil;customBytes=nil;customRevision=UUID()}}
        .onAppear {
            if initialCreature != 0 { creature = initialCreature; creatureChoice = initialCreature }
            if forceCast { touch = true }
            if let labEffect {effect=labEffect;displayMode=2}
            if phase == .active && !showAR && !arOpening { capture.setMic(mic);capture.setSensitivity(Float(sensitivity));capture.start() }
        }
        .onDisappear { if !showAR && !arOpening {capture.stop()}; touch=false }
        .onChange(of:phase) { p in guard !showAR && !arOpening else {return}; if p == .active { capture.start() } else { capture.stop(); touch=false } }
    }
    #if DEBUG
    private func applyCustom(_ saved:CustomSavedAsset) {
        guard saved.valid,!capture.media.busy else{return}
        if saved.glb {
            guard let scene=CustomImportLab.scene(saved.bytes) else{customMessage="Unsupported GLB profile";return}
            touch=false;creature=0;customImage=nil;customScene=scene;customXYZ=saved.anchor
            customMessage="Static 3D ready • tap surface"
        }else{
            guard let image=CustomImportLab.image(saved.bytes) else{customMessage="Unsupported image";return}
            touch=false;creature=0;customScene=nil;customImage=image;customAnchor=CGPoint(x:saved.anchor[0],y:saved.anchor[1])
            customMessage="Image ready • tap mouth"
        }
        customBytes=saved.bytes;customScale=saved.scale;customRevision=UUID()
    }
    #endif
}

struct MediaControls: View {
    @ObservedObject var media:MagicMedia
    let cameraReady:Bool
    var body:some View {
        VStack(spacing:4){
            HStack {
                Button {media.requestPhoto()} label:{Label(tr("写真"),systemImage:"camera").frame(maxWidth:.infinity,minHeight:44)}.disabled(media.busy || !cameraReady)
                Button {if media.recording {media.stop()} else {media.start()}} label:{Label(media.recording ? tr("録画停止") : (MagicEditionAccess.video ? tr("動画") : tr("動画")+" PRO"),systemImage:media.recording ? "stop.circle.fill" : "record.circle").frame(maxWidth:.infinity,minHeight:44)}.disabled(!media.recording && (media.busy || !cameraReady || !MagicEditionAccess.video))
            }.buttonStyle(.borderedProminent)
            Text(media.status).font(.caption)
        }
    }
}

struct MagicParticles: View {
    let capture:Capture
    @ObservedObject var stage:CreatureStageHandle
    let effect: Magic; let power: Float; let origin: CGPoint; let mouth: MouthSample?; let front:Bool; let creature:Int; let touch:Bool
    var labFixture:Bool = false
    var customImage:UIImage?=nil
    var customAnchor=CGPoint(x:0.5,y:0.35)
    var customScale=0.65
    var custom3D=false
    private func customRect(_ size:CGSize)->CGRect? {
        guard let img=customImage,let r=CustomImageLayout.rect(viewW:Double(size.width),viewH:Double(size.height),imageW:Double(img.size.width),imageH:Double(img.size.height),scale:customScale) else{return nil}
        return CGRect(x:r[0],y:r[1],width:r[2],height:r[3])
    }
    @Environment(\.scenePhase) private var phase
    @State private var particles: [Particle] = []
    @State private var last: Date?
    @State private var emissionCarry: Double = 0
    @State private var batchRenderer:MagicBatchRenderer?
    @State private var batchFrame:UIImage?
    @State private var batchAttempted=false
    @State private var batchFailed=false
    private var batchRequested:Bool { _isDebugAssertConfiguration() && ProcessInfo.processInfo.environment["BLOW_MAGIC_BATCH"] == "1" }
    private func renderBatch(size:CGSize)->UIImage? {
        let info=ProcessInfo.processInfo
        guard batchRequested,!batchFailed,!particles.isEmpty,(!info.isLowPowerModeEnabled && (info.thermalState == .nominal || info.thermalState == .fair)) else{return nil}
        if !batchAttempted {batchAttempted=true;batchRenderer=MagicBatchRenderer()}
        let result=batchRenderer?.render(particles.map{p in
            let f=p.age/p.ttl,r=p.radius*(p.kind == .fire ? CGFloat(1+f*1.6) : CGFloat(0.7+f*0.7))
            return MagicBatchRenderer.Particle(x:Float(p.x),y:Float(p.y),extent:Float(max(2,r*1.55)),kind:Float(Magic.allCases.firstIndex(of:p.kind) ?? 0),phase:Float(p.spin+p.age*5),opacity:Float(max(0,1-f)))
        },size:size)
        if result==nil {batchFailed=true;batchRenderer=nil;NSLog("MAGIC_BATCH_FALLBACK backend=metal")}
        return result
    }
    @State private var afterglow: Double = 0
    @State private var lastShot: Double = -10
    struct Particle { let kind: Magic; var x: CGFloat; var y: CGFloat; var vx: CGFloat; var vy: CGFloat; let radius: CGFloat; var age: Double = 0; let ttl: Double; let spin: Double; var flight:Double? = nil; var seed: Double = 0 }
    func step(_ now: Date, size: CGSize) {
        guard phase == .active else { stage.setPower(0); particles.removeAll(); last=nil; emissionCarry=0; lastShot = -10; afterglow = 0; return }
        let dt = min(0.05,max(0,now.timeIntervalSince(last ?? now))); last = now
        particles = particles.compactMap { original in
            var p = original; let move = CGFloat(p.flight.map { MagicMath.flightStep(age:p.age,dt:dt,seconds:$0) } ?? dt)
            if p.flight == nil {
                let gravity: CGFloat
                switch p.kind { case .wind: gravity = -15; case .bubble: gravity = -22; case .fire: gravity = -95; case .ice: gravity = 120; case .water: gravity = 310; case .petals: gravity = 65 }
                p.vy += gravity * move
                if p.kind == .petals || p.kind == .wind { p.vx += CGFloat(sin(p.age*8+p.seed))*36*move }
            }
            p.age += dt; p.x += p.vx*move; p.y += p.vy*move
            return p.age < p.ttl ? p : nil
        }
        let nowT = ProcessInfo.processInfo.systemUptime
        if power > 0.025 { lastShot = nowT }
        afterglow = min(1, max(0, 1 - (nowT - lastShot) / 1.1))
        capture.sfx.update(mode:"live",effect:Magic.allCases.firstIndex(of:effect) ?? 0,kind:creature,power:power,touch:touch,ready:size.width>0 && size.height>0 && capture.cameraStatus.isEmpty)
        stage.setEffect(Magic.allCases.firstIndex(of:effect) ?? 0)
        stage.setPower(capture.cameraStatus.isEmpty || labFixture ? power : 0)
        guard capture.cameraStatus.isEmpty || labFixture,power > 0.025, size.width > 0, size.height > 0 else { emissionCarry=0; return }
        let aim = target(size)
        let aimPoint:CGPoint? = mouth == nil ? nil : aim
        stage.setAim(aimPoint, in: size)
        let layout = placement(size,aim:aim); let t = now.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy:1000)
        var start = front ? aim : CGPoint(x:size.width*0.5,y:size.height*0.60)
        if creature != 0 {
            if stage.ready { start = stage.mouthPoint() ?? start }
            else { let m = CreatureMesh.muzzle(kind:creature,flip:layout.flip,time:t,power:Double(power),afterglow:afterglow); start=CGPoint(x:layout.x+CGFloat(m.x)*layout.scale,y:layout.y+CGFloat(m.y)*layout.scale) }
        }
        if custom3D {guard let mouth=stage.mouthPoint() else{return};start=mouth}
        if let r=customRect(size) {start=CGPoint(x:r.minX+r.width*customAnchor.x,y:r.minY+r.height*customAnchor.y)}
        let strength=CGFloat(power)
        var carry = emissionCarry
        let count = MagicMath.timedSpawn(power:power,live:particles.count,dt:dt,carry:&carry)
        emissionCarry = carry
        for _ in 0..<count {
            let spread: CGFloat
            let speed: CGFloat
            switch effect { case .wind: spread=145; speed=245; case .bubble: spread=110; speed=100; case .fire: spread=75; speed=260; case .ice: spread=95; speed=205; case .water: spread=70; speed=235; case .petals: spread=145; speed=125 }
            let flight:Double? = (front || customImage != nil || custom3D) ? nil : 0.34
            let jitter = CGFloat.random(in:-12...12)
            let vx: CGFloat = flight.map { CGFloat(MagicMath.flightVelocity(from:Double(start.x),to:Double(aim.x+jitter),seconds:$0)) } ?? CGFloat.random(in:-spread...spread)*strength
            let vy: CGFloat = flight.map { CGFloat(MagicMath.flightVelocity(from:Double(start.y),to:Double(aim.y+jitter),seconds:$0)) } ?? -(speed+CGFloat.random(in:0...100))*max(0.35,strength)
            let rr: CGFloat = effect == .fire ? CGFloat.random(in:7...15)*(0.6+strength) : (effect == .bubble ? CGFloat.random(in:7...19)*(0.7+strength) : CGFloat.random(in:6...17)*(0.65+strength))
            let ttl: Double = effect == .fire ? Double.random(in:0.48...0.78) : (effect == .bubble ? Double.random(in:1.1...2.1) : Double.random(in:0.55...1.15))
            particles.append(Particle(kind:effect,x:start.x,y:start.y,vx:vx,vy:vy,radius:rr,ttl:ttl,spin:Double.random(in:0...6.28),flight:flight,seed:Double.random(in:0...100)))
        }
    }
    func target(_ size:CGSize)->CGPoint {
        if let m=mouth, ProcessInfo.processInfo.systemUptime-m.time<0.45, let (x,y)=MagicMath.aspectFill(x:Double(m.point.x),y:Double(m.point.y),iw:Double(m.imageSize.width),ih:Double(m.imageSize.height),w:Double(size.width),h:Double(size.height)), x>=0, y>=0, x<=Double(size.width), y<=Double(size.height) { return CGPoint(x:x,y:y) }
        return CGPoint(x:origin.x*size.width,y:origin.y*size.height)
    }
    func placement(_ size:CGSize,aim:CGPoint)->(x:CGFloat,y:CGFloat,scale:CGFloat,flip:Bool) { let flip=aim.x<size.width*0.5; return (size.width*(flip ? 0.78:0.22),size.height*0.49,min(size.width,size.height)*0.155,flip) }
    func draw(_ ctx:GraphicsContext,size:CGSize,now:Date,gpuPreview:Bool=false,batch:UIImage?=nil,showAnchor:Bool=false) {
                    if creature != 0 && !stage.ready {
                        let l=placement(size,aim:target(size)), t=now.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy:1000)
                        let shadow=Path(ellipseIn:CGRect(x:l.x-l.scale*0.9,y:l.y+l.scale*0.85,width:l.scale*1.8,height:l.scale*0.28))
                        ctx.fill(shadow,with:.radialGradient(Gradient(colors:[.black.opacity(0.34),.clear]),center:CGPoint(x:l.x,y:l.y+l.scale*0.99),startRadius:0,endRadius:l.scale*0.9))
                        for face in CreatureMesh.frame(kind:creature,flip:l.flip,time:t,power:Double(power),afterglow:afterglow,overlay:true) {
                            var path=Path(); path.move(to:CGPoint(x:l.x+face.a.x*l.scale,y:l.y+face.a.y*l.scale)); path.addLine(to:CGPoint(x:l.x+face.b.x*l.scale,y:l.y+face.b.y*l.scale)); path.addLine(to:CGPoint(x:l.x+face.c.x*l.scale,y:l.y+face.c.y*l.scale)); path.closeSubpath()
                            let (r,g,b)=MediaMath.litColor(face.color,shade:face.shade,power:Double(power),fire:effect == .fire); ctx.fill(path,with:.color(Color(red:r,green:g,blue:b)))
                        }
                    }
                    if let image=customImage,let rect=customRect(size){ctx.draw(Image(uiImage:image),in:rect)}
                    if showAnchor && power<=0.025 {
                        let p:CGPoint? = custom3D ? stage.mouthPoint() : customRect(size).map{CGPoint(x:$0.minX+$0.width*customAnchor.x,y:$0.minY+$0.height*customAnchor.y)}
                        if let p {ctx.stroke(Path(ellipseIn:CGRect(x:p.x-8,y:p.y-8,width:16,height:16)),with:.color(.white),lineWidth:1.5)}
                    }
                    if let batch {ctx.draw(Image(uiImage:batch),in:CGRect(origin:.zero,size:size));return}
                    for p in particles {
                        let f=p.age/p.ttl, a=max(0,1-f), r=p.radius*(p.kind == .fire ? CGFloat(1+f*1.6) : CGFloat(0.7+f*0.7))
                        let x=p.x, y=p.y, center=CGPoint(x:x,y:y), rect=CGRect(x:x-r,y:y-r,width:r*2,height:r*2)
                        if #available(iOS 17.0, *), gpuPreview {
                            let extent=max(2,r*1.55)
                            let bounds=CGRect(x:x-extent,y:y-extent,width:extent*2,height:extent*2)
                            let kind=Float(Magic.allCases.firstIndex(of:p.kind) ?? 0)
                            let shader=ShaderLibrary.magicParticle(.float2(center),.float(Float(extent)),.float(kind),.float(Float(p.spin+p.age*5)),.float(Float(a)))
                            ctx.fill(Path(bounds),with:.shader(shader,bounds:bounds))
                            continue
                        }
                        let circle=Path(ellipseIn:rect)
                        switch p.kind {
                        case .fire:
                            // No.023-F: volumetric flame. A deep-orange shell, an amber body and a
                            // white-hot base overlap with drifting side lobes, so a cluster of puffs
                            // reads as one turbulent mass instead of flat tongues.
                            let flare=CGFloat(1+f*1.75)
                            let r=p.radius*flare
                            let rise=r*CGFloat(max(0,f-0.35))*0.9
                            let sway=CGFloat(sin(p.age*9+p.seed))*r*0.26
                            let outer=CGRect(x:x-r*1.05+sway*0.6,y:y-r*1.30-rise,width:r*2.1,height:r*2.55+rise)
                            ctx.fill(Path(ellipseIn:outer),with:.radialGradient(Gradient(colors:[.orange.opacity(a*0.18),.orange.opacity(a*0.34),.red.opacity(a*0.14),.clear]),center:CGPoint(x:x+sway*0.5,y:y-r*0.15),startRadius:r*0.10,endRadius:r*1.30))
                            let bodyRect=CGRect(x:x-r*0.78+sway*0.8,y:y-r*1.05-rise*0.5,width:r*1.56,height:r*2.05+rise*0.5)
                            ctx.fill(Path(ellipseIn:bodyRect),with:.radialGradient(Gradient(colors:[.yellow.opacity(a*0.90),.orange.opacity(a*0.70),.red.opacity(a*0.18),.clear]),center:CGPoint(x:x+sway,y:y-r*0.05),startRadius:0,endRadius:r*1.05))
                            let core=CGRect(x:x-r*0.34+sway*0.4,y:y-r*0.50,width:r*0.68,height:r*0.98)
                            ctx.fill(Path(ellipseIn:core),with:.radialGradient(Gradient(colors:[.white.opacity(a*0.97),.yellow.opacity(a*0.72),.clear]),center:CGPoint(x:x+sway*0.4,y:y-r*0.05),startRadius:0,endRadius:r*0.62))
                            let lobes:[(Double,Double,Double)] = [(-0.62,0.55,0.50),(0.58,0.48,0.40)]
                            for lobe in lobes {
                                let lr=r*CGFloat(lobe.1)*(0.9+0.2*abs(sin(p.age*7+p.seed+lobe.0*3)))
                                let lx=x+CGFloat(lobe.0)*r+sway*0.5
                                ctx.fill(Path(ellipseIn:CGRect(x:lx-lr,y:y-lr*1.20-rise*0.4,width:lr*2,height:lr*2.15)),with:.radialGradient(Gradient(colors:[.orange.opacity(a*lobe.2*0.85),.red.opacity(a*lobe.2*0.25),.clear]),center:CGPoint(x:lx,y:y-lr*0.25),startRadius:0,endRadius:lr))
                            }
                            for k in 0..<2 {
                                let kd=CGFloat(k)
                                let tipX=x+sway*(1.2+kd*0.5)+CGFloat(sin(p.age*13+p.seed+Double(kd)*2))*r*0.30
                                let tipY=y-r*(1.55+kd*0.35)-rise*0.6
                                var tongue=Path()
                                tongue.move(to:CGPoint(x:x-r*0.40+kd*r*0.14,y:y+r*0.45))
                                tongue.addQuadCurve(to:CGPoint(x:tipX,y:tipY),control:CGPoint(x:x-r*(0.75-kd*0.2)+sway,y:y-r*0.55))
                                tongue.addQuadCurve(to:CGPoint(x:x+r*0.34-kd*r*0.10,y:y+r*0.45),control:CGPoint(x:x+r*(0.70-kd*0.1)+sway,y:y-r*0.60))
                                tongue.closeSubpath()
                                ctx.fill(tongue,with:.linearGradient(Gradient(colors:[.red.opacity(a*0.08),.orange.opacity(a*0.40),.yellow.opacity(a*(0.76-kd*0.20)),.white.opacity(a*(0.52-kd*0.15))]),startPoint:CGPoint(x:x,y:y-r*(1.6+kd*0.3)),endPoint:CGPoint(x:x,y:y+r*0.4)))
                            }
                            if p.seed.truncatingRemainder(dividingBy:1) > 0.45 {
                                let er=p.radius*0.10+0.6
                                let ex=x+CGFloat(sin(p.age*17+p.seed))*r*0.7
                                let ey=y-r*(0.9+CGFloat(cos(p.age*11+p.seed))*0.7)-rise
                                ctx.fill(Path(ellipseIn:CGRect(x:ex-er,y:ey-er,width:er*2,height:er*2)),with:.color(Color(red:1,green:0.92,blue:0.62).opacity(a*(0.55+0.45*sin(p.age*40+p.seed)))))
                            }
                            if f > 0.40 {
                                let smokeR=p.radius*CGFloat(1.5+f*1.6), sa=(f-0.40)/0.60*(1-f)*0.55
                                ctx.fill(Path(ellipseIn:CGRect(x:x-smokeR+sway*1.6,y:y-smokeR*1.35-rise,width:smokeR*2,height:smokeR*2)),with:.radialGradient(Gradient(colors:[Color(white:0.42).opacity(sa),.clear]),center:CGPoint(x:x,y:y-smokeR*0.35),startRadius:0,endRadius:smokeR))
                            }
                        case .bubble:
                            let wobble=CGFloat(sin(p.age*7+p.seed))*p.radius*0.12
                            let bob=CGFloat(sin(p.age*4.3+p.seed*2))*p.radius*0.08
                            let bx=x+wobble, by=y+bob
                            let r=p.radius*CGFloat(0.75+f*0.65)
                            let circle=Path(ellipseIn:CGRect(x:bx-r,y:by-r,width:r*2,height:r*2))
                            ctx.fill(circle,with:.radialGradient(Gradient(colors:[.clear,.cyan.opacity(a*0.10),.pink.opacity(a*0.30),.clear]),center:CGPoint(x:bx,y:by),startRadius:r*0.2,endRadius:r))
                            ctx.stroke(circle,with:.linearGradient(Gradient(colors:[.white.opacity(a*0.95),.pink.opacity(a*0.55),.cyan.opacity(a*0.75),.white.opacity(a*0.9)]),startPoint:CGPoint(x:bx-r,y:by-r),endPoint:CGPoint(x:bx+r,y:by+r)),lineWidth:max(1.1,r*0.10))
                            ctx.fill(Path(ellipseIn:CGRect(x:bx-r*0.55,y:by-r*0.62,width:r*0.55,height:r*0.26)),with:.color(.white.opacity(a*0.9)))
                            ctx.fill(Path(ellipseIn:CGRect(x:bx+r*0.28,y:by+r*0.30,width:r*0.28,height:r*0.16)),with:.color(.white.opacity(a*0.35)))
                            // Thin-film secondary reflection; no opaque fill over the camera.
                            var film=Path()
                            film.addArc(center:CGPoint(x:bx,y:by),radius:r*0.84,startAngle:.degrees(105),endAngle:.degrees(205),clockwise:false)
                            ctx.stroke(film,with:.linearGradient(Gradient(colors:[.purple.opacity(a*0.55),.mint.opacity(a*0.65),.clear]),startPoint:CGPoint(x:bx-r,y:by+r),endPoint:CGPoint(x:bx+r,y:by-r)),style:StrokeStyle(lineWidth:max(0.7,r*0.055),lineCap:.round))
                            if f > 0.86 {   // pop
                                let pr=r*CGFloat(1+(f-0.86)*6), pa=(1-f)/0.14
                                ctx.stroke(Path(ellipseIn:CGRect(x:bx-pr,y:by-pr,width:pr*2,height:pr*2)),with:.color(.cyan.opacity(pa*0.7)),lineWidth:1.2)
                            }
                        case .wind:
                            let dir:CGFloat = p.vx >= 0 ? 1 : -1
                            let r=p.radius*CGFloat(0.9+f*0.9)
                            let phase=p.age*9+p.seed
                            for k in 0..<3 {
                                let off=CGFloat(k)*r*0.42
                                var path=Path()
                                let sx=x-r*2.2*dir+off*dir, sy=y+r-off*0.8
                                path.move(to:CGPoint(x:sx,y:sy))
                                path.addQuadCurve(to:CGPoint(x:x+r*2.2*dir+off*dir,y:y-r+off*0.8),control:CGPoint(x:x+CGFloat(sin(phase+Double(k)))*r*0.6,y:y-r*1.5+off))
                                ctx.stroke(path,with:.color(.cyan.opacity(a*0.18)),style:StrokeStyle(lineWidth:r*0.42,lineCap:.round))
                                ctx.stroke(path,with:.color(.white.opacity(a*0.85)),style:StrokeStyle(lineWidth:max(1,r*0.10),lineCap:.round))
                                if k == 1 {
                                    ctx.stroke(path,with:.color(.white.opacity(a*0.30)),style:StrokeStyle(lineWidth:max(0.8,r*0.055),lineCap:.round,dash:[r*0.32,r*0.2]))
                                }
                            }
                        case .ice:
                            var path=Path()
                            for i in 0..<6 {
                                let angle=Double(i)*Double.pi/3+p.spin
                                let dx=CGFloat(cos(angle)), dy=CGFloat(sin(angle))
                                path.move(to:center); path.addLine(to:CGPoint(x:x+dx*r,y:y+dy*r))
                                for side in [-1.0,1.0] {
                                    let branch=angle+Double.pi+side*Double.pi/4
                                    let joint=CGPoint(x:x+dx*r*0.67,y:y+dy*r*0.67)
                                    path.move(to:joint)
                                    path.addLine(to:CGPoint(x:joint.x+CGFloat(cos(branch))*r*0.32,y:joint.y+CGFloat(sin(branch))*r*0.32))
                                }
                            }
                            ctx.stroke(path,with:.color(.cyan.opacity(a*0.22)),lineWidth:5)
                            ctx.stroke(path,with:.color(.cyan.opacity(a)),lineWidth:3); ctx.stroke(path,with:.color(.white.opacity(a)),lineWidth:1)
                        case .water:
                            var drop=Path()
                            drop.move(to:CGPoint(x:x,y:y-r))
                            drop.addQuadCurve(to:CGPoint(x:x,y:y+r),control:CGPoint(x:x-r*1.15,y:y+r*0.7))
                            drop.addQuadCurve(to:CGPoint(x:x,y:y-r),control:CGPoint(x:x+r*1.15,y:y+r*0.7))
                            drop.closeSubpath()
                            ctx.fill(drop,with:.radialGradient(Gradient(colors:[.white.opacity(a),.cyan.opacity(a*0.8),.blue.opacity(a*0.25)]),center:CGPoint(x:x-r*0.2,y:y-r*0.35),startRadius:0,endRadius:r*1.4))
                        case .petals:
                            var local=ctx; local.translateBy(x:x,y:y); local.rotate(by:.radians(p.spin+f*5))
                            let w=r*CGFloat(0.30+0.24*abs(cos(p.age*5+p.seed)))
                            var petal=Path()
                            petal.move(to:CGPoint(x:0,y:r))
                            petal.addQuadCurve(to:CGPoint(x:0,y:-r*0.78),control:CGPoint(x:-w*1.8,y:-r*0.8))
                            petal.addQuadCurve(to:CGPoint(x:0,y:r),control:CGPoint(x:w*1.8,y:-r*0.8))
                            petal.closeSubpath()
                            local.fill(petal,with:.linearGradient(Gradient(colors:[.white.opacity(a),.pink.opacity(a),.red.opacity(a*0.72)]),startPoint:CGPoint(x:0,y:-r),endPoint:CGPoint(x:0,y:r)))
                            var vein=Path(); vein.move(to:CGPoint(x:0,y:r*0.78)); vein.addQuadCurve(to:CGPoint(x:0,y:-r*0.55),control:CGPoint(x:w*0.18,y:0))
                            local.stroke(vein,with:.color(.white.opacity(a*0.35)),lineWidth:max(0.5,r*0.045))
                        }
                    }
    }
    var body: some View {
        GeometryReader { geo in
            let active = power>0.025 || !particles.isEmpty || creature != 0 || custom3D || capture.media.busy
            let info = ProcessInfo.processInfo
            let highRate = !batchRequested && !capture.media.busy && !info.isLowPowerModeEnabled && (info.thermalState == .nominal || info.thermalState == .fair) && UIScreen.main.maximumFramesPerSecond >= 60
            TimelineView(.animation(minimumInterval:active ? (highRate ? 1.0/60 : 1.0/30) : 0.10,paused:phase != .active)) { timeline in
                Canvas { ctx,size in draw(ctx,size:size,now:timeline.date,gpuPreview: !batchRequested && _isDebugAssertConfiguration() && ProcessInfo.processInfo.environment["BLOW_MAGIC_GPU"] == "1" && (highRate || labFixture) && !capture.media.busy,batch:batchFrame,showAnchor:!capture.media.busy) }.onChange(of:timeline.date) { date in
                    step(date,size:geo.size)
                    let frame=renderBatch(size:geo.size)
                    batchFrame=frame
                    let now=ProcessInfo.processInfo.systemUptime
                    if phase == .active,capture.cameraStatus.isEmpty,capture.media.wantsFrame(now),let camera=capture.cameraImage(),geo.size.width>0,geo.size.height>0 {
                        let renderer=ImageRenderer(content:Canvas { ctx,size in draw(ctx,size:size,now:date,batch:frame) }.frame(width:geo.size.width,height:geo.size.height))
                        renderer.scale=capture.media.recording ? 1 : min(1080/geo.size.width,1920/geo.size.height)
                        if let canvas=renderer.uiImage {
                            let overlay:UIImage
                            if (creature != 0 || custom3D), let scene=stage.snapshot(size:geo.size) {
                                overlay=UIGraphicsImageRenderer(size:geo.size).image { _ in
                                    scene.draw(in:CGRect(origin:.zero,size:geo.size))
                                    canvas.draw(in:CGRect(origin:.zero,size:geo.size))
                                }
                            } else { overlay=canvas }
                            capture.media.ingest(camera:camera,overlay:overlay,viewSize:geo.size,now:now)
                        }
                    }
                }
                .onChange(of:creature) { _ in particles.removeAll(); batchFrame=nil; emissionCarry=0; lastShot = -10; afterglow = 0 }
                .onChange(of:phase) { value in if value != .active { stage.setPower(0); particles.removeAll(); batchFrame=nil; batchRenderer=nil; batchAttempted=false; batchFailed=false; last=nil; emissionCarry=0; lastShot = -10; afterglow=0 } }
            }
        }
    }
}


// GestureState resets on cancel as well as normal release; no persistent latch.
struct HoldCastButton:View {
    let label:String
    let enabled:Bool
    @Binding var held:Bool
    @GestureState private var pressing=false
    var body:some View{
        Text(label).font(.headline).multilineTextAlignment(.center).frame(maxWidth:.infinity,minHeight:48)
            .background(enabled ? (held ? Color.orange:Color.indigo):Color.gray,in:RoundedRectangle(cornerRadius:14))
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance:0).updating($pressing){_,state,_ in state=true},including:enabled ? .all:.none)
            .onChange(of:pressing){held=$0 && enabled}
            .onChange(of:enabled){if !$0{held=false}}
            .onDisappear{held=false}
            .accessibilityAddTraits(.isButton)
    }
}
