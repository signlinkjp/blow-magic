import SwiftUI
import ARKit
import SceneKit
import AVFoundation
import Vision
import os
import simd

// Separate experimental world-placement mode. Normal Capture is stopped before entry.
struct ARPlacementScreen: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @ObservedObject var capture:Capture
    @StateObject private var arMedia=MagicMedia()
    var backTitle=tr("〈 通常カメラ")
    @State private var effect=2
    @State private var touch=false
    @State private var placed=false
    @State private var screenVisible=false
    @State private var faceMode=false
    @State private var targetReady=false
    @State private var faceBoxes:[ARFaceTarget]=[]
    @State private var selectedFace:ARFaceTarget?
    @State private var displayMode = 0 // 0 full, 1 essential controls, 2 viewing
    @State private var kind = 2
    @State private var proSheet=false
    // No.038: モデル調整 + 魔法の迫力 are persisted and shared with LIVE MAGIC.
    @AppStorage("magic.modelScale") private var scale = MagicModelAdjust.scaleDefault
    @AppStorage("magic.modelPitch") private var pitch = MagicModelAdjust.pitchDefault
    @AppStorage("magic.modelYaw") private var yaw = 0.0
    @AppStorage("magic.vfxPower") private var vfxPower = MagicVfxCore.scaleDefault
    // No.039: the same 炎の大きさ setting as LIVE MAGIC (小/標準/大, T-Rex 1.8× base) so the AR
    // flame is the same size as the LIVE flame for the same creature.
    @AppStorage("magic.flame") private var flameLevel = FlameStyle.auto
    // No.041: 顔の向き (head / neck turn) and the 体の向き / 顔の向き drag switch, shared with LIVE
    // MAGIC. `toast` shows only short-lived status lines after placement (never the placed message).
    @AppStorage("magic.headYaw") private var headYaw = 0.0
    @AppStorage("magic.headPitch") private var headPitch = 0.0
    // No.044: 自動モード (natural head motion + timed casts); 手動モード is the default and keeps
    // every existing AR gesture / slider / hold-cast control unchanged.
    @AppStorage("magic.autoMode") private var autoMode = false
    @AppStorage("magic.autoTiming") private var autoTiming = AutoShowCore.defaultTiming
    @State private var adjustMode = 0
    @State private var toast = ""
    @State private var toastSerial = 0
    @State private var reset = 0
    @State private var quickPlace = 0
    // No.039: open by default so 大きさ / 上下の向き / 左右の向き are visible right after placing
    // (Build 22 hid them behind the closed モデル調整 group and the direction control was missed).
    @State private var modelPanelOpen = true
    @State private var status = tr("画面をタップして目の前に配置")
    /// No.044: 魔法の大きさ（太さ） — the 小/標準/大 control now sizes every spell, like LIVE.
    /// 炎 keeps the 炎の大きさ label; both write the shared `magic.flame` value.
    @ViewBuilder private var spellSizePicker: some View {
        if effect == 2 {
            VStack(alignment:.leading,spacing:2) {
                Text(tr("炎の大きさ")).font(.caption).lineLimit(1).minimumScaleFactor(0.8)
                Picker(tr("炎の大きさ"),selection:Binding(get:{FlameStyle.shown(flameLevel)},set:{flameLevel=$0})) {
                    Text(tr("小")).tag(0); Text(tr("標準")).tag(1); Text(tr("大")).tag(2)
                }.pickerStyle(.segmented).accessibilityLabel(tr("炎の大きさ"))
            }
        } else {
            VStack(alignment:.leading,spacing:2) {
                Text(tr("魔法の大きさ")).font(.caption).lineLimit(1).minimumScaleFactor(0.8)
                Picker(tr("魔法の大きさ"),selection:Binding(get:{FlameStyle.shown(flameLevel)},set:{flameLevel=$0})) {
                    Text(tr("小")).tag(0); Text(tr("標準")).tag(1); Text(tr("大")).tag(2)
                }.pickerStyle(.segmented).accessibilityLabel(tr("魔法の大きさ"))
            }
        }
    }
    @State private var allowed = AVCaptureDevice.authorizationStatus(for:.video) == .authorized
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if ARWorldTrackingConfiguration.isSupported && allowed {
                WorldScene(media:arMedia,sound:capture.sfx,touch:touch,kind:kind, scale:$scale, pitch:$pitch, yaw:$yaw, reset:reset, effect:effect, input:Double(touch ? 0.75:0), active:phase == .active, faceMode:faceMode, status:$status, placed:$placed, targetReady:$targetReady, faceBoxes:$faceBoxes, selectedFace:$selectedFace, vfxPower:vfxPower, quickPlace:quickPlace, flame:FlameStyle.scale(level:flameLevel, creature:kind), adjustMode:adjustMode, headYaw:$headYaw, headPitch:$headPitch, autoMode:autoMode, autoTiming:autoTiming, recording:arMedia.recording, flameLevel:flameLevel)
                    .ignoresSafeArea()
                if displayMode != 2 { GeometryReader { geo in
                    ForEach(Array(faceBoxes.enumerated()),id:\.offset){item in
                        let f=item.element, chosen=selectedFace==item.element
                        RoundedRectangle(cornerRadius:8).stroke(chosen ? Color.green:Color.white.opacity(0.8),lineWidth:chosen ? 3:1.5).frame(width:CGFloat(f.w)*geo.size.width,height:CGFloat(f.h)*geo.size.height).position(x:CGFloat(f.x)*geo.size.width,y:CGFloat(f.y)*geo.size.height)
                    }
                }.ignoresSafeArea().allowsHitTesting(false) }
            } else {
                Text(tr("AR非対応またはカメラ許可がありません。\n戻るボタンで前の画面へ戻ってください。")).multilineTextAlignment(.center).padding()
            }
            VStack(spacing:8) {
                if displayMode != 2 {
                    // No.041: after placing, the big top band (〈 通常カメラ / AR MAGIC / 配置を戻す /
                    // 配置しました。長押しで発射) is gone. Only the small back capsule stays top-left;
                    // 配置を戻す is the round arrow button beside the eye icon below.
                    HStack(alignment:.center) {
                        Button(backTitle) { screenVisible=false;touch=false;arMedia.stop();dismiss() }
                            .font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
                            .padding(.horizontal,12).frame(minHeight:44)
                            .background(.black.opacity(0.72),in:Capsule())
                            .disabled(arMedia.busy)
                        Spacer(minLength:8)
                        if !placed { Text("AR MAGIC").font(.headline) }
                    }
                    // No.038: no floor scan — place right in front of the camera with one tap or this button.
                    if !placed {
                        VStack(spacing:6) {
                            Button { touch=false;quickPlace += 1 } label: {
                                Text(tr("ここに置く")).font(.headline).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.75).frame(maxWidth:.infinity,minHeight:44)
                            }.buttonStyle(.borderedProminent).disabled(phase != .active || arMedia.busy || !ARWorldTrackingConfiguration.isSupported || !allowed)
                            Text(status).font(.caption).multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true).frame(maxWidth:.infinity)
                        }.padding(10).background(.black.opacity(0.76),in:RoundedRectangle(cornerRadius:14))
                    } else if !toast.isEmpty {
                        // Short-lived status pill (顔を認識中です etc.); never the placed message.
                        Text(toast).font(.caption2).multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true)
                            .padding(.horizontal,12).padding(.vertical,6)
                            .background(.black.opacity(0.72),in:Capsule())
                    }
                }
                Spacer(minLength:12)
                HStack(spacing:8) {
                    Spacer()
                    // No.041: 体の向き / 顔の向き switch + round 配置を戻す button beside the eye icon.
                    if placed && displayMode != 2 { AdjustModePill(mode:$adjustMode) }
                    if placed && displayMode != 2 {
                        Button { touch=false;faceMode=false;reset += 1 } label: {
                            Image(systemName:"arrow.uturn.backward").font(.system(size:17,weight:.semibold))
                                .frame(width:44,height:44)
                                .background(.black.opacity(0.72),in:Circle())
                        }
                        .accessibilityLabel(tr("配置を戻す"))
                        .disabled(arMedia.busy)
                    }
                    // No.045: 👀 viewing mode (displayMode == 2) — small 魔法 / 写真 / 動画 buttons in one
                    // compact row beside the eye button (ARSCNView.snapshot() never includes this overlay).
                    if displayMode == 2 {
                        ViewingModeControls(held:$touch,
                            castEnabled:placed && (!faceMode || targetReady) && phase == .active,
                            cameraReady:placed && phase == .active,
                            recording:arMedia.recording,
                            busy:arMedia.busy,
                            onPhoto:{ arMedia.requestPhoto() },
                            onVideo:{ if arMedia.recording { arMedia.stop() } else { arMedia.start() } })
                    }
                    Button {
                        guard !arMedia.busy else { return }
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
                        VfxPowerControl(value:$vfxPower, compact:true)
                        spellSizePicker
                        AutoModeControls(autoMode:$autoMode,timing:$autoTiming,compact:true)
                        HoldCastButton(label:!placed ? tr("タップで配置"):faceMode && !targetReady ? tr("顔をタップして選択"):tr("魔法を放つ（長押し）"),enabled:placed && (!faceMode || targetReady) && phase == .active,held:$touch)
                        MediaControls(media:arMedia,cameraReady:placed && phase == .active,cameraNote:placed ? capture.cameraStatus : tr("タップで配置"))
                    }.padding(10).settingsGlassPanel(16)
                }
                if displayMode == 2 && arMedia.recording {
                    Button(tr("録画停止")) { arMedia.stop() }.buttonStyle(.borderedProminent)
                }
                if displayMode == 0 {
                ScrollView { VStack(spacing:8) {
                    Picker(tr("キャラクター"),selection:$kind){ Text(tr("🐉 ドラゴン")).tag(1); Text(tr("🦖 恐竜")).tag(2) }.pickerStyle(.segmented)
                        // 1.0.1: both the dragon and the T-Rex are free.
                    HStack { Toggle(tr("人物を狙う"),isOn:$faceMode).font(.subheadline).disabled(!placed);Spacer();Text(faceMode ? (targetReady ? tr("追跡中"):tr("顔をタップ")) : tr("自由方向")).font(.caption) }
                    VfxPowerControl(value:$vfxPower, compact:false)
                    spellSizePicker
                    AutoModeControls(autoMode:$autoMode,timing:$autoTiming,compact:false)
                    DisclosureGroup(tr("モデル調整"),isExpanded:$modelPanelOpen) {
                        VStack(alignment:.leading,spacing:8) {
                            ModelAdjustControls(scale:$scale,pitch:$pitch,yaw:$yaw,showYaw:true,scaleRange:0.1...5,yawEnabled:!faceMode)
                                .disabled(arMedia.busy)
                            HeadAdjustControls(yaw:$headYaw,pitch:$headPitch)
                                .disabled(arMedia.busy)
                            Button(tr("リセット")) { scale=1; pitch=0; yaw=0 }.disabled(arMedia.busy)
                        }
                    }.disclosureGroupStyle(ModelAdjustDisclosureStyle())
                    LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:3),spacing:5) {
                        ForEach(Array(Magic.allCases.enumerated()),id:\.offset) { item in
                            let unlocked=MagicEditionAccess.magic(item.offset)
                            Button { if unlocked { capture.sfx.ui("ui_tap");effect=item.offset } else { touch=false;proSheet=true } } label:{VStack(spacing:1){ Text(tr(item.element.rawValue)).font(.subheadline).multilineTextAlignment(.center).minimumScaleFactor(0.75); if !unlocked { Text("PRO").font(.system(size:9,weight:.bold)).opacity(0.85) } }.frame(maxWidth:.infinity,minHeight:44).background(effect==item.offset ? Color.teal:Color.white.opacity(unlocked ? 0.12:0.05),in:RoundedRectangle(cornerRadius:9))}
                            .buttonStyle(.plain).accessibilityAddTraits(effect==item.offset ? .isSelected:[])
                        }
                    }
                    HoldCastButton(label:!placed ? tr("タップで配置"):faceMode && !targetReady ? tr("顔をタップして選択"):tr("魔法を放つ（長押し）"),enabled:placed && (!faceMode || targetReady) && phase == .active,held:$touch)
                    MediaControls(media:arMedia,cameraReady:placed && phase == .active,cameraNote:placed ? capture.cameraStatus : tr("タップで配置"))
                    HStack { Button(tr("配置を戻す")) { touch=false;faceMode=false;reset += 1 }.disabled(arMedia.busy); Spacer(); Text(tr("最大15秒・音声つき")).font(.caption2) }
                }.padding(12) }.frame(maxHeight:UIScreen.main.bounds.height*CGFloat(SettingsPanelLayout.maxHeightFactor)).fixedSize(horizontal:false,vertical:true).settingsGlassPanel(16)
                }
            }.padding(12).buttonStyle(.bordered)
        }.foregroundStyle(.white).preferredColorScheme(.dark)
        .sheet(isPresented:$proSheet){ ProScreen() }
        .onAppear {
            screenVisible=true;kind=MagicEditionAccess.creature(kind)
            if kind == 0 { kind = 2 }
            if !MagicEditionAccess.magic(effect) { effect = 1 }
            arMedia.onSound={[weak capture] name in capture?.sfx.ui(name)}
            arMedia.sfx=capture.sfx
            if phase == .active && ARWorldTrackingConfiguration.isSupported && allowed {capture.startAudioOnly()}
            if AVCaptureDevice.authorizationStatus(for:.video) == .notDetermined {
                AVCaptureDevice.requestAccess(for:.video) { ok in DispatchQueue.main.async { guard screenVisible else{return};allowed=ok;if ok && phase == .active && ARWorldTrackingConfiguration.isSupported {capture.startAudioOnly()} } }
            }
        }
        .onDisappear { screenVisible=false;touch=false;arMedia.stop() }
        .onChange(of:phase) { p in touch=false;if p == .active && ARWorldTrackingConfiguration.isSupported && allowed {capture.startAudioOnly()} else {arMedia.stop();capture.stop()} }
        .onChange(of:placed) {if !$0 {touch=false;toast=""}}
        .onChange(of:targetReady) {if !$0 && faceMode {touch=false}}
        .onChange(of:faceMode) {_ in touch=false;targetReady=false}
        // No.041: after placement "配置しました。長押しで発射" is no longer shown; other status lines
        // (顔を認識中です etc.) appear as a short-lived pill and fade out again.
        .onChange(of:status) { value in
            guard placed else { return }
            if value == tr("配置しました。長押しで発射") { toast=""; return }
            toast = value
            toastSerial += 1
            let serial = toastSerial
            DispatchQueue.main.asyncAfter(deadline:.now()+2.4) { if toastSerial == serial { toast="" } }
        }
    }
}

private struct WorldScene: UIViewRepresentable {
    let media:MagicMedia
    let sound:MagicAudio
    let touch:Bool
    let kind:Int
    @Binding var scale:Double
    @Binding var pitch:Double
    @Binding var yaw:Double
    let reset:Int
    let effect:Int
    let input:Double
    let active:Bool
    let faceMode:Bool
    @Binding var status:String
    @Binding var placed:Bool
    @Binding var targetReady:Bool
    @Binding var faceBoxes:[ARFaceTarget]
    @Binding var selectedFace:ARFaceTarget?
    let vfxPower:Double
    let quickPlace:Int
    let flame:Double
    // No.041: 体の向き (0) / 顔の向き (1) for the one-finger drag, and the shared head / neck offset.
    let adjustMode:Int
    @Binding var headYaw:Double
    @Binding var headPitch:Double
    // No.044: 自動モード (natural head motion + timed casts) and whether a recording is running.
    let autoMode:Bool
    let autoTiming:Int
    let recording:Bool
    /// No.044: 魔法の大きさ（太さ） level for the other five spells (shared `magic.flame`).
    let flameLevel:Int
    func makeCoordinator()->Coordinator { Coordinator(self) }
    func makeUIView(context:Context)->ARSCNView {
        let view=ARSCNView(frame:.zero)
        view.scene=SCNScene()
        view.automaticallyUpdatesLighting=true
        view.autoenablesDefaultLighting=true
        view.delegate=context.coordinator
        view.session.delegate=context.coordinator
        view.addGestureRecognizer(UITapGestureRecognizer(target:context.coordinator,action:#selector(Coordinator.place(_:))))
        let pinch=UIPinchGestureRecognizer(target:context.coordinator,action:#selector(Coordinator.resize(_:)))
        let rotate=UIRotationGestureRecognizer(target:context.coordinator,action:#selector(Coordinator.turn(_:)))
        let pan=UIPanGestureRecognizer(target:context.coordinator,action:#selector(Coordinator.move(_:)))
        pan.maximumNumberOfTouches=1
        for gesture in [pinch as UIGestureRecognizer,rotate,pan] {
            gesture.delegate=context.coordinator;view.addGestureRecognizer(gesture)
        }
        context.coordinator.view=view
        view.preferredFramesPerSecond=60
        return view
    }
    func updateUIView(_ view:ARSCNView,context:Context) {
        let c=context.coordinator
        let changed=c.parent.faceMode != faceMode
        c.parent=self
        if changed {c.resetTarget()}
        if active && !c.running {
            let config=ARWorldTrackingConfiguration()
            // No.038: floor detection is gone. No planeDetection scan, no waiting for a horizontal
            // plane: the creature is placed straight in front of the camera on tap.
            config.isLightEstimationEnabled=true
            view.session.run(config)
            c.running=true
            if c.content != nil {c.startTimer()}
        } else if !active && c.running {
            view.session.pause(); c.running=false;c.placementGeneration+=1;c.stopTimer();c.suspend()
        }
        if reset != c.lastReset { c.clear(); c.lastReset=reset }
        if quickPlace != c.lastQuickPlace { c.lastQuickPlace=quickPlace; c.placeInFront() }
    }
    static func dismantleUIView(_ view:ARSCNView,coordinator:Coordinator) {
        view.session.pause(); view.delegate=nil; view.session.delegate=nil
        coordinator.parent.media.stop();coordinator.running=false;coordinator.timer?.invalidate();coordinator.timer=nil;coordinator.suspend()
    }
    final class Coordinator:NSObject,ARSCNViewDelegate,ARSessionDelegate,UIGestureRecognizerDelegate {
        var parent:WorldScene
        weak var view:ARSCNView?
        var running=false
        var lastReset=0
        var lastQuickPlace=0
        var placementGeneration=0
        var anchor:ARAnchor?
        var content:SCNNode?
        var renderedKind=0
        var timer:Timer?
        var frameInterval=1.0/25
        var frameCost=0.0
        #if DEBUG || BLOWMAGIC_INTERNAL_METRICS
        let devMetrics=ARDevMetrics()
        #endif
        var lastCameraTimestamp=0.0
        var cameraPeriod=0.0
        var fastCameraFrames=0
        var simulation=WorldMagicCore()
        var bounds=WorldMagicCore.Bounds(kind:1)
        var meshNode:SCNNode?
        var worldCreature:CreatureStageController?
        // No.037: the layered SceneKit fire / wind / water rig (nil until a handled effect is cast).
        var magicVfx:ARMagicVfxRig?
        var particleNodes:[Int:SCNNode]=[:]
        var particleShapes:[Int:SCNGeometry]=[:]
        // Recycle detached particles; the six effect geometries are shared.
        var particlePool:[SCNNode]=[]
        var suspended=true
        var lastTick=0.0
        // No.044: 自動モード clocks (uptime seconds). autoFireStart is pushed to now + fireLead when
        // auto mode turns on, the interval changes or a recording starts, so the first cast lands
        // about half a second into the clip.
        var autoModeActive=false
        var autoStart=0.0
        var autoFireStart=0.0
        var lastAutoTiming = -1
        var recordingActive=false
        private var filteredARLight=1.0
        var lastScale=1.0,lastYaw=0.0
        var aimYaw=0.0
        var target=ARTargetLock()
        var faces:[ARFaceTarget]=[]
        var lastFaces = -Double.infinity
        var faceBusy=false
        var faceGeneration=0
        let faceQueue=DispatchQueue(label:"magic.ar.faces",qos:.userInitiated)
        init(_ parent:WorldScene){self.parent=parent;DispatchQueue.global(qos:.userInitiated).async{ARMagicTextures.warm()}}
        func message(_ value:String){DispatchQueue.main.async { [weak self] in self?.parent.status=value }}
        func startTimer(){guard running,content != nil,timer==nil else{return};timer=Timer.scheduledTimer(withTimeInterval:frameInterval,repeats:true){[weak self] _ in self?.refresh()}}
        func updateFrameBudget(_ started:Double){
            let cost=ProcessInfo.processInfo.systemUptime-started
            frameCost=frameCost==0 ? cost : frameCost*0.9+cost*0.1
            let thermal=ProcessInfo.processInfo.thermalState
            let idle=simulation.power<0.025 && simulation.particles.isEmpty && !parent.touch && !parent.faceMode && !parent.media.recording
            let desired=ARRenderCadence.interval(cost:frameCost,cameraPeriod:fastCameraFrames>=8 ? cameraPeriod : 0,thermalLimited:thermal == .serious || thermal == .critical,idle:idle)
            if abs(desired-frameInterval)>0.001 {
                frameInterval=desired
                view?.preferredFramesPerSecond=Int((1.0/desired).rounded())
                stopTimer();startTimer()
            }
        }
        func stopTimer(){timer?.invalidate();timer=nil}
        func resetTarget(){faceGeneration+=1;target.clear();faces=[];lastFaces = -Double.infinity;simulation.cancelEmission();publishTarget(ready:false)}
        func publishTarget(ready:Bool){let boxes=faces,selected=target.selected;DispatchQueue.main.async{[weak self] in guard let self=self else{return};if self.parent.faceBoxes != boxes {self.parent.faceBoxes=boxes};if self.parent.selectedFace != selected {self.parent.selectedFace=selected};if self.parent.targetReady != ready {self.parent.targetReady=ready}}}
        func suspend(){guard !suspended || parent.media.recording || parent.placed else{return};suspended=true;parent.sound.cancel(mode:"ar");if parent.media.recording {parent.media.stop()};if target.selected != nil || !faces.isEmpty {resetTarget()};simulation.clear();lastTick=0;filteredARLight=1.0;fastCameraFrames=0;lastCameraTimestamp=0;particleNodes.values.forEach{$0.removeFromParentNode()};particleNodes.removeAll();magicVfx?.detach();magicVfx=nil;content?.isHidden=true;setPlaced(false)
            #if DEBUG || BLOWMAGIC_INTERNAL_METRICS
            devMetrics.reset()
            #endif
        }
        func setPlaced(_ value:Bool){if parent.placed != value {parent.placed=value}}
        func clear(){
            placementGeneration+=1
            stopTimer()
            if let anchor=anchor {view?.session.remove(anchor:anchor)}
            magicVfx=nil
            suspend();content?.removeFromParentNode(); content=nil; anchor=nil; renderedKind=0;meshNode=nil;worldCreature=nil
            message(tr("画面をタップして目の前に配置"))
        }
        func gestureRecognizer(_ gestureRecognizer:UIGestureRecognizer,shouldRecognizeSimultaneouslyWith otherGestureRecognizer:UIGestureRecognizer)->Bool {
            (gestureRecognizer is UIPinchGestureRecognizer && otherGestureRecognizer is UIRotationGestureRecognizer) ||
            (gestureRecognizer is UIRotationGestureRecognizer && otherGestureRecognizer is UIPinchGestureRecognizer)
        }
        func gestureRecognizerShouldBegin(_ gestureRecognizer:UIGestureRecognizer)->Bool {
            guard running,content != nil,parent.placed,!parent.media.busy else{return false}
            if gestureRecognizer is UIPinchGestureRecognizer { return true }
            // No.041: in 顔の向き the one-finger drag turns the head / neck even while 人物を狙う
            // owns the body yaw; 体の向き drag and the two-finger turn stay off in 人物を狙う.
            if parent.adjustMode == 1 { return gestureRecognizer is UIPanGestureRecognizer }
            return !parent.faceMode
        }
        @objc func resize(_ gesture:UIPinchGestureRecognizer){
            guard running,parent.placed,!parent.media.busy else{return}
            if gesture.state == .changed {
                parent.scale=ARPlacementPolicy.userScale(parent.scale*Double(gesture.scale))
                gesture.scale=1
            }
        }
        @objc func turn(_ gesture:UIRotationGestureRecognizer){
            guard running,parent.placed,!parent.media.busy,!parent.faceMode else{return}
            if gesture.state == .changed {
                parent.yaw=ARPlacementPolicy.wrapYaw(parent.yaw+Double(gesture.rotation)*180/Double.pi)
                gesture.rotation=0
            }
        }
        // No.039: one-finger drag turns the creature (horizontal = 左右の向き, vertical = 上下の向き)
        // in 自由方向; Build 22 re-placed it in front of the camera on release, so dragging never
        // changed the direction. Re-placing is still 配置を戻す → タップ / ここに置く.
        // No.041: the same drag turns the head / neck (顔の向き) when the switch pill is on 顔の向き.
        var dragStartYaw=0.0
        var dragStartPitch=0.0
        var dragStartHeadYaw=0.0
        var dragStartHeadPitch=0.0
        @objc func move(_ gesture:UIPanGestureRecognizer){
            guard running,parent.placed,!parent.media.busy else{return}
            let head=parent.adjustMode == 1
            if !head && parent.faceMode {return}
            switch gesture.state {
            case .began:
                dragStartYaw=parent.yaw;dragStartPitch=parent.pitch
                dragStartHeadYaw=parent.headYaw;dragStartHeadPitch=parent.headPitch
            case .changed:
                let t=gesture.translation(in:view)
                if head {
                    parent.headYaw=MagicModelAdjust.headDragYaw(startDeg:dragStartHeadYaw,deltaX:Double(t.x))
                    parent.headPitch=MagicModelAdjust.headDragPitch(startDeg:dragStartHeadPitch,deltaY:Double(t.y))
                } else {
                    parent.yaw=MagicModelAdjust.dragYaw(startYawDeg:dragStartYaw,deltaX:Double(t.x))
                    parent.pitch=MagicModelAdjust.dragPitch(startPitchDeg:dragStartPitch,deltaY:Double(t.y))
                }
            default: break
            }
        }
        @objc func place(_ gesture:UITapGestureRecognizer){
            guard running, let view=view else {return}
            let point=gesture.location(in:view)
            if parent.media.busy && !parent.faceMode {return}
            if parent.faceMode && content != nil {
                let now=ProcessInfo.processInfo.systemUptime
                guard now-lastFaces<=0.5,view.bounds.width>0,view.bounds.height>0 else{resetTarget();message(tr("顔を認識中です"));return}
                simulation.cancelEmission()
                if target.select(faces,x:Double(point.x/view.bounds.width),y:Double(point.y/view.bounds.height),now:now){message(tr("人物を選択しました")) }else{message(tr("顔の枠を1つタップしてください"))}
                return
            }
            // No.038: tap anywhere on the camera view places immediately in front of the camera.
            if content == nil { placeInFront() }
        }
        /// No.038: instant front placement — no plane detection, no raycast, no waiting.
        /// The anchor sits 1.35 m ahead of the camera on a virtual floor (1.25 m below the lens)
        /// and faces the user. Scale, pitch and yaw keep working on the placed model, and the
        /// VFX rig / mouth light are children of the content node so magic follows them.
        func placeInFront(){
            guard running,let view=view,!parent.media.busy else{return}
            guard let frame=view.session.currentFrame,case .normal=frame.camera.trackingState else{message(tr("カメラ準備中"));return}
            if parent.faceMode { return }
            resetTarget()
            if anchor != nil || content != nil {
                clear()
            }
            let cam=frame.camera.transform
            let cx=Double(cam.columns.3.x),cy=Double(cam.columns.3.y),cz=Double(cam.columns.3.z)
            let fx=Double(-cam.columns.2.x),fz=Double(-cam.columns.2.z)
            let p=ARPlacementPolicy.frontPoint(cameraX:cx,cameraY:cy,cameraZ:cz,forwardX:fx,forwardZ:fz)
            let yawRad=ARPlacementPolicy.frontYaw(placeX:p.x,placeZ:p.z,cameraX:cx,cameraZ:cz)
            let q=simd_quatf(angle:Float(yawRad),axis:SIMD3<Float>(0,1,0))
            var transform=simd_float4x4(q)
            transform.columns.3=SIMD4<Float>(Float(p.x),Float(p.y),Float(p.z),1)
            let next=ARAnchor(transform:transform)
            anchor=next;view.session.add(anchor:next)
            message(tr("配置しました。長押しで発射"))
        }
        func renderer(_ renderer:SCNSceneRenderer,didAdd node:SCNNode,for anchor:ARAnchor){
            DispatchQueue.main.async { [weak self, weak node] in
                guard let self=self, let node=node, self.anchor?.identifier==anchor.identifier else{return}
                let content=SCNNode();node.addChildNode(content);self.content=content;self.startTimer();self.refresh()
            }
        }
        func scanFaces(_ frame:ARFrame,view:ARSCNView,now:Double){
            guard !faceBusy,now-lastFaces>=0.14,view.bounds.width>0,view.bounds.height>0 else{return}
            faceBusy=true;let generation=faceGeneration
            let image=frame.capturedImage, intr=frame.camera.intrinsics, pose=frame.camera.transform
            let iw=Double(CVPixelBufferGetWidth(image)),ih=Double(CVPixelBufferGetHeight(image))
            let transform=frame.displayTransform(for:.portrait,viewportSize:view.bounds.size)
            faceQueue.async{[weak self] in
                let request=VNDetectFaceRectanglesRequest()
                let handler=VNImageRequestHandler(cvPixelBuffer:image,orientation:.right,options:[:])
                let observations=(try? handler.perform([request])) != nil ? (request.results ?? []):[]
                let result:[ARFaceTarget]=observations.compactMap{obs in
                    let b=obs.boundingBox
                    let corners=[CGPoint(x:b.minX,y:1-b.minY),CGPoint(x:b.maxX,y:1-b.minY),CGPoint(x:b.minX,y:1-b.maxY),CGPoint(x:b.maxX,y:1-b.maxY)]
                    let raw=corners.map{CGPoint(x:$0.y,y:1-$0.x)};let screen=raw.map{$0.applying(transform)}
                    guard let minX=screen.map({$0.x}).min(),let maxX=screen.map({$0.x}).max(),let minY=screen.map({$0.y}).min(),let maxY=screen.map({$0.y}).max() else{return nil}
                    let x=Double((minX+maxX)/2),y=Double((minY+maxY)/2),w=Double(maxX-minX),h=Double(maxY-minY)
                    guard x>=0,x<=1,y>=0,y<=1,w>0.015,h>0.015 else{return nil}
                    let px=Double(1-b.midY)*iw,py=Double(1-b.midX)*ih
                    let fx=Double(intr.columns.0.x),fy=Double(intr.columns.1.y),cx=Double(intr.columns.2.x),cy=Double(intr.columns.2.y)
                    guard fx>0,fy>0 else{return nil}
                    let extent=max(Double(b.width)*ih,Double(b.height)*iw)
                    let depth=min(8,max(0.45,0.20*max(fx,fy)/max(1,extent)))
                    let p=pose*SIMD4<Float>(Float((px-cx)/fx*depth),Float(-(py-cy)/fy*depth),Float(-depth),1)
                    return ARFaceTarget(x:x,y:y,w:w,h:h,wx:Double(p.x),wy:Double(p.y),wz:Double(p.z))
                }
                DispatchQueue.main.async{[weak self] in guard let self=self else{return};self.faceBusy=false;guard self.running,self.parent.faceMode,self.faceGeneration==generation else{return};self.faces=result;self.lastFaces=now;self.target.update(result,now:now)}
            }
        }
        func refresh(){
            guard running,let content=content,let frame=view?.session.currentFrame,case .normal=frame.camera.trackingState else {suspend();return}
            let frameStart=ProcessInfo.processInfo.systemUptime
            defer {updateFrameBudget(frameStart)}
            #if DEBUG || BLOWMAGIC_INTERNAL_METRICS
            devMetrics.frame(now:frameStart,targetFPS:Int((1.0/frameInterval).rounded()))
            #endif
            if frame.timestamp>0,frame.timestamp != lastCameraTimestamp {
                if lastCameraTimestamp>0 {
                    cameraPeriod=frame.timestamp-lastCameraTimestamp
                    fastCameraFrames=(0.010...0.022).contains(cameraPeriod) ? min(12,fastCameraFrames+1) : 0
                }
                lastCameraTimestamp=frame.timestamp
            }
            suspended=false;content.isHidden=false;setPlaced(true)
            let now=ProcessInfo.processInfo.systemUptime,dt=lastTick==0 ? 1.0/24:now-lastTick;lastTick=now
            if renderedKind != parent.kind {
                content.childNodes.forEach{$0.removeFromParentNode()};particleNodes.removeAll()
                magicVfx=nil
                simulation.clear();bounds=WorldMagicCore.Bounds(kind:parent.kind)
                let node=SCNNode();content.addChildNode(node);meshNode=node;renderedKind=parent.kind
                worldCreature=nil
                // No.026-D: the qualified skinned PBR model is part of the shipping AR screen, not a
                // debug extra. It stays best-effort: when the model or its measured rig is missing,
                // the refresh below keeps drawing the procedural mesh (the fallback stays).
                if let view=view {
                    let spec=renderedKind==2 ? CreatureLabSpec.trex : CreatureLabSpec.fireDragon
                    if let (model,_)=CreatureStageAssets.load(spec:spec) {
                        let pose=CreatureLabPose(model:model,spec:spec)
                        if pose.headNode != nil && pose.jawNode != nil {
                            let detail=CreatureStageController(model:model,pose:pose,spec:spec,sceneView:view,worldMode:true)
                            detail.attachWorld(to:node);worldCreature=detail
                            view.scene.lightingEnvironment.contents=CreatureStageLighting.environmentImage()
                            view.scene.lightingEnvironment.intensity=1.25
                            NSLog("AR_WORLD_CREATURE ok kind=%d",renderedKind)
                        } else { NSLog("AR_WORLD_CREATURE fallback kind=%d reason=rig",renderedKind) }
                    } else { NSLog("AR_WORLD_CREATURE fallback kind=%d reason=model",renderedKind) }
                } else { NSLog("AR_WORLD_CREATURE fallback kind=%d reason=no-view",renderedKind) }
            }
            // No.026-C: smooth real scene illumination for the qualified PBR world model.
            if worldCreature != nil,let view=view {
                let measured=frame.lightEstimate.map{Double($0.ambientIntensity)/1000.0} ?? 1.0
                let target=measured.isFinite ? min(1.4,max(0.45,measured)) : 1.0
                filteredARLight += (target-filteredARLight)*(1-exp(-min(0.1,max(0,dt))*5))
                view.scene.lightingEnvironment.intensity=CGFloat(1.25*filteredARLight)
            }
            if abs(lastScale-parent.scale)>0.0001 || abs(lastYaw-parent.yaw)>0.0001 {
                simulation.clear();particleNodes.values.forEach{$0.removeFromParentNode()};particleNodes.removeAll()
                lastScale=parent.scale;lastYaw=parent.yaw
            }
            var ready=true
            if parent.faceMode,let view=view,let anchor=anchor {
                scanFaces(frame,view:view,now:now)
                if now-lastFaces>0.5 {faces=[];target.clear()}
                if let face=target.fresh(now) {
                    let p=simd_inverse(anchor.transform)*SIMD4<Float>(Float(face.wx),Float(face.wy),Float(face.wz),1)
                    let desired=atan2(-Double(p.z),Double(p.x))
                    aimYaw=ARTargetLock.turn(aimYaw,desired,dt:dt)
                    ready=hypot(Double(p.x),Double(p.z))>0.15 && abs(ARTargetLock.delta(aimYaw,desired))<0.30
                }else{ready=false}
                publishTarget(ready:ready)
                if !ready {simulation.cancelEmission()}
            }else{aimYaw=MagicModelAdjust.freeAimYaw(faceMode:parent.faceMode,trackedYaw:aimYaw,sliderYawDeg:parent.yaw);ready=true}
            // No.044: 自動モード — natural head motion plus 手動 / 3秒ごと / 5秒ごと timed casts.
            if parent.autoMode != autoModeActive { autoModeActive=parent.autoMode; if autoModeActive { autoStart=now; autoFireStart=now+AutoShowCore.fireLead; lastAutoTiming=parent.autoTiming } }
            if parent.autoMode && parent.autoTiming != lastAutoTiming { lastAutoTiming=parent.autoTiming; autoFireStart=now+AutoShowCore.fireLead }
            if parent.recording != recordingActive { recordingActive=parent.recording; if recordingActive && parent.autoMode { autoFireStart=now+AutoShowCore.fireLead } }
            let autoCue = parent.autoMode ? AutoShowCore.cue(time: now-autoStart, fireTime: now-autoFireStart, timing: parent.autoTiming) : AutoShowCore.Cue()
            let input=ready ? max(parent.input, autoCue.power):0
            // No.041: the placed creature's head / neck follows the 顔の向き drag / slider.
            if let detail=worldCreature { detail.setHeadAdjust(yaw:parent.headYaw,pitch:parent.headPitch) }
            worldCreature?.setAutoPose(yaw:autoCue.headYaw,pitch:autoCue.headPitch)
            var origin:CreatureMesh.V?=nil
            if let detail=worldCreature,let p=detail.updateWorld(time:simulation.time,power:simulation.power,effect:parent.effect,vfxScale:parent.vfxPower),
               p.x.isFinite,p.y.isFinite,p.z.isFinite {
                origin=CreatureMesh.V(x:Double(p.x),y:Double(p.y),z:Double(p.z))
            }
            simulation.step(dt:dt,input:input,kind:renderedKind,effect:parent.effect,bounds:bounds,tracking:true,aimYaw:aimYaw,mouthOverride:origin)
            // No.037: fire, wind and water draw as layered SceneKit particle systems at the mouth
            // (ARMagicVfxRig); bubble, ice and petals keep the sphere nodes below.
            let vfxOwned=MagicVfxCore.handles(parent.effect)
            if vfxOwned,magicVfx == nil {let rig=ARMagicVfxRig();rig.attach(to:content);magicVfx=rig}
            if let vfx=magicVfx {
                let m=origin ?? bounds.local(CreatureMesh.muzzleLocal(kind:renderedKind,time:simulation.time,power:simulation.power,afterglow:simulation.afterglow))
                vfx.setSizeLevel(parent.flameLevel)
                vfx.update(power:vfxOwned ? simulation.power:0,effect:vfxOwned ? parent.effect:-1,origin:SCNVector3(Float(m.x),Float(m.y),Float(m.z)),scale:parent.vfxPower,flame:parent.flame)
                // No.041: the plume leaves along the head's aim direction (顔の向き), not the body +X.
                let aimPair = worldCreature?.worldAim ?? (x:1.0,y:0.0,z:0.0)
                let emit = MagicModelAdjust.arEmitterAim(directionX:aimPair.x,directionY:aimPair.y,directionZ:aimPair.z)
                vfx.setAim(yawRadians:emit.yawRadians,pitchDeg:emit.pitchDeg)
            }
            parent.sound.update(mode:"ar",effect:parent.effect,kind:renderedKind,power:Float(simulation.power),ready:ready)
            let scale=Float(ARPlacementPolicy.scale(kind:renderedKind,userScale:parent.scale))
            // No.039: presence gain so 大きさ 1.00× is at least the 1.0.2 floor-tap size
            // (see ARPlacementPolicy.frontApparentSize / legacyApparentSize).
            let presence=Float(ARPlacementPolicy.frontPresence)
            content.scale=SCNVector3(scale*presence,scale*presence,scale*presence)
            // No.039: yaw around Y then pitch around the creature's local Z (forward +X → +Y up),
            // built from the shared, unit-tested quaternion (MagicModelAdjust.arOrientation).
            // The mouth rig, its light and the whole creature tilt with the sliders and the drag.
            let q=MagicModelAdjust.arOrientation(yawRadians:aimYaw,pitchDeg:parent.pitch)
            content.simdOrientation=simd_quatf(ix:Float(q.x),iy:Float(q.y),iz:Float(q.z),r:Float(q.w))
            if worldCreature==nil {meshNode?.geometry=Self.model(renderedKind,time:simulation.time,power:simulation.power,afterglow:simulation.afterglow,bounds:bounds).geometry}
            let alive=Set(simulation.particles.map{$0.id})
            for id in Array(particleNodes.keys) where !alive.contains(id) {
                if let node=particleNodes.removeValue(forKey:id) {node.removeFromParentNode();if particlePool.count<96 {particlePool.append(node)}}
            }
            if !vfxOwned { for p in simulation.particles {
                let node:SCNNode
                if let old=particleNodes[p.id] {node=old} else {
                    let shape:SCNGeometry
                    if let cached=particleShapes[p.effect]{shape=cached}else{
                        let sphere=SCNSphere(radius:1);sphere.segmentCount=8
                        let mat=SCNMaterial(),rgb=WorldMagicCore.color(p.effect)
                        let color=UIColor(red:rgb.0,green:rgb.1,blue:rgb.2,alpha:1)
                        mat.diffuse.contents=color;mat.emission.contents=color;mat.lightingModel = .constant;mat.writesToDepthBuffer=false
                        sphere.materials=[mat];particleShapes[p.effect]=sphere;shape=sphere
                    }
                    node=particlePool.popLast() ?? SCNNode()
                    node.geometry=shape;content.addChildNode(node);particleNodes[p.id]=node
                }
                let v=p.position(relativeTo:aimYaw), radius=Float(p.radius*(p.effect==2 ? 1+p.age:1))
                node.position=SCNVector3(Float(v.x),Float(v.y),Float(v.z))
                node.scale=SCNVector3(radius*(p.effect==0 ? 2.4:1),radius,radius)
                node.opacity=CGFloat(p.opacity*(p.effect==1 ? 0.58:0.9))
            } }
            // ARSCNView only: SwiftUI controls and face boxes are separate siblings.
            if let view=view,frame.timestamp>0,parent.media.wantsFrame(now),view.bounds.width>0,view.bounds.height>0 {
                let image=view.snapshot()
                parent.media.ingestComposite(image,viewSize:view.bounds.size,now:now)
            }
        }
        func session(_ session:ARSession,didFailWithError error:Error){message(tr("ARを開始できません。通常カメラに戻ってください"));DispatchQueue.main.async{[weak self] in self?.running=false;self?.stopTimer();self?.suspend()}}
        func sessionWasInterrupted(_ session:ARSession){message(tr("ARが中断されました"));DispatchQueue.main.async{[weak self] in self?.resetTarget();self?.suspend()}}
        func sessionInterruptionEnded(_ session:ARSession){message(tr("画面をタップして目の前に配置"));DispatchQueue.main.async{[weak self] in self?.clear()}}
        private static let meshMaterial:SCNMaterial={let m=SCNMaterial();m.diffuse.contents=UIColor.white;m.isDoubleSided=true;m.lightingModel = .lambert;return m}()
        static func model(_ kind:Int,time:Double,power:Double,afterglow:Double,bounds:WorldMagicCore.Bounds)->SCNNode {
            let faces=CreatureMesh.pose(kind:kind,time:time)+CreatureMesh.mouth(kind,time:time,power:power,afterglow:afterglow)+CreatureMesh.eyelids(kind,time:time)
            guard !faces.isEmpty else{return SCNNode()}
            var vertices=[SCNVector3]();vertices.reserveCapacity(faces.count*3)
            var rgba=[Float]();rgba.reserveCapacity(faces.count*12)
            var normals=[SCNVector3]();normals.reserveCapacity(faces.count*3)
            for face in faces {
                let a0=bounds.local(CreatureMesh.transform(kind,face.a,face.part,face.jaw,time,power,afterglow))
                let b0=bounds.local(CreatureMesh.transform(kind,face.b,face.part,face.jaw,time,power,afterglow))
                let c0=bounds.local(CreatureMesh.transform(kind,face.c,face.part,face.jaw,time,power,afterglow))
                let a=SCNVector3(Float(a0.x),Float(a0.y),Float(a0.z))
                let b=SCNVector3(Float(b0.x),Float(b0.y),Float(b0.z))
                let c=SCNVector3(Float(c0.x),Float(c0.y),Float(c0.z))
                vertices.append(a);vertices.append(b);vertices.append(c)
                let u=SCNVector3(b.x-a.x,b.y-a.y,b.z-a.z),v=SCNVector3(c.x-a.x,c.y-a.y,c.z-a.z)
                let x=u.y*v.z-u.z*v.y,y=u.z*v.x-u.x*v.z,z=u.x*v.y-u.y*v.x
                let length=max(Float(0.00001),sqrt(x*x+y*y+z*z))
                let normal=SCNVector3(x/length,y/length,z/length)
                let red=Float((face.color>>16)&255)/255
                let green=Float((face.color>>8)&255)/255
                let blue=Float(face.color&255)/255
                for _ in 0..<3 { normals.append(normal);rgba.append(red);rgba.append(green);rgba.append(blue);rgba.append(1) }
            }
            let color=rgba.withUnsafeBufferPointer{ Data(buffer:$0) }
            let colors=SCNGeometrySource(data:color,semantic:.color,vectorCount:vertices.count,usesFloatComponents:true,componentsPerVector:4,bytesPerComponent:4,dataOffset:0,dataStride:16)
            let indices=(0..<vertices.count).map{UInt32($0)}
            let indexData=indices.withUnsafeBufferPointer{Data(buffer:$0)}
            let element=SCNGeometryElement(data:indexData,primitiveType:.triangles,primitiveCount:faces.count,bytesPerIndex:4)
            let geometry=SCNGeometry(sources:[SCNGeometrySource(vertices:vertices),SCNGeometrySource(normals:normals),colors],elements:[element])
            geometry.materials=[meshMaterial]
            return SCNNode(geometry:geometry)
        }
    }
}

#if DEBUG || BLOWMAGIC_INTERNAL_METRICS
// Developer console and, for internal TestFlight builds, the device unified log
// (subsystem jp.signlink.BlowMagic, category BlowMagicDev) plus a local text file in
// Documents that only internal builds expose through the Files app.
// No persistent telemetry beyond that file, no network requests, no customer UI.
private final class ARDevMetrics {
    private let log=Logger(subsystem:"jp.signlink.BlowMagic",category:"BlowMagicDev")
    private static var metricsFileAllowed:Bool{
        #if BLOWMAGIC_INTERNAL_METRICS
        true
        #else
        false
        #endif
    }
    private let file:URL?=ARDevMetrics.metricsFileAllowed ? FileManager.default.urls(for:.documentDirectory,in:.userDomainMask).first?.appendingPathComponent("BlowMagicDevMetrics.txt") : nil
    private var started=0.0
    private var previous=0.0
    private var frames=0
    private var worstGap=0.0
    private var batteryStart:Float = -1
    init(){
        UIDevice.current.isBatteryMonitoringEnabled=true
    }
    private func store(_ line:String){
        guard let file=file else{return}
        let attributes=try? FileManager.default.attributesOfItem(atPath:file.path)
        if let size=attributes?[.size] as? NSNumber,size.intValue>524288 { try? FileManager.default.removeItem(at:file) }
        let data=(line+"\n").data(using:.utf8)!
        if let handle=try? FileHandle(forWritingTo:file){
            handle.seekToEndOfFile();handle.write(data);try? handle.close()
        }else{
            try? data.write(to:file)
        }
    }
    func reset(){started=0;previous=0;frames=0;worstGap=0;batteryStart = -1}
    func frame(now:Double,targetFPS:Int){
        if started==0 {started=now;previous=now;batteryStart=UIDevice.current.batteryLevel;return}
        worstGap=max(worstGap,now-previous);previous=now;frames+=1
        let elapsed=now-started
        guard elapsed>=5 else{return}
        var info=mach_task_basic_info()
        var count=mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size/MemoryLayout<natural_t>.size)
        let result=withUnsafeMutablePointer(to:&info){pointer in
            pointer.withMemoryRebound(to:integer_t.self,capacity:Int(count)){
                task_info(mach_task_self_,task_flavor_t(MACH_TASK_BASIC_INFO),$0,&count)
            }
        }
        let memory=result==KERN_SUCCESS ? String(info.resident_size/1024) : "unknown"
        let battery=UIDevice.current.batteryLevel
        let delta=battery>=0 && batteryStart>=0 ? String(format:"%.1f",(battery-batteryStart)*100) : "unknown"
        let line=String(format:"BlowMagicDev AR fps=%.1f minInstantFps=%.1f targetFps=%d memoryKiB=%@ thermal=%@ batteryDeltaPercent=%@ windowSec=%.1f",Double(frames)/elapsed,1/max(worstGap,0.00001),targetFPS,memory,String(describing:ProcessInfo.processInfo.thermalState),delta,elapsed)
        print(line)
        log.notice("\(line, privacy: .public)")
        store(line)
        started=now;frames=0;worstGap=0;batteryStart=battery
    }
}
#endif
