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

/// No.030: the App Store screenshots are taken on the simulator, which has no camera, so the
/// screens would carry the "camera unavailable" line a device never shows. A Debug launch with
/// `-storeShots` leaves that line out; the shipping build never reaches this code.
enum StoreShotFixture {
    /// No.034: one debug gate for the whole fixture (the No.025-B contract allows only the
    /// render-lab launch to carry a debug-only gate in this file). Release launches read no arguments.
    private static let args:[String] = {
        #if DEBUG
        return CommandLine.arguments
        #else
        return []
        #endif
    }()
    static let on:Bool = args.contains("-storeShots")
    /// No.031: the store set also shows the whole control panel and the settings screen, which is
    /// where the microphone rows used to be. Both are Debug launches of the shipping screens.
    static let fullPanel: Bool = args.contains("-storeShotsFull")
    static let settingsSheet: Bool = args.contains("-settingsSheet")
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
    /// No.031: the front camera casts while the mouth is open. A player who would rather cast only
    /// with the button keeps this off; it is also in the LIVE panel's tracking settings.
    @AppStorage("magic.mouth") private var mouthCast = true
    @State private var touch = false
    // No.025: the flame's size (-1 = automatic: the dragon keeps the No.024 plume, the T-Rex is
    // one step larger). Choosing 小/標準/大 stores the explicit level.
    @AppStorage("magic.flame") private var flameLevel = FlameStyle.auto
    // No.038: 魔法の迫力 (50%–200%, default MAX) and モデル調整 (size 0.4×–2.5×, pitch -45°…+45°,
    // yaw 360°). Persisted and shared with AR MAGIC.
    @AppStorage("magic.vfxPower") private var vfxPower = MagicVfxCore.scaleDefault
    @AppStorage("magic.modelScale") private var modelScale = MagicModelAdjust.scaleDefault
    @AppStorage("magic.modelPitch") private var modelPitch = MagicModelAdjust.pitchDefault
    @AppStorage("magic.modelYaw") private var modelYaw = 0.0
    // No.041: 顔の向き (head / neck turn) shared with AR MAGIC, the 体の向き / 顔の向き drag switch,
    // and the live pinch / drag gesture state.
    @AppStorage("magic.headYaw") private var headYaw = 0.0
    @AppStorage("magic.headPitch") private var headPitch = 0.0
    // No.044: 自動モード (natural head motion + timed casts). 手動モード stays the default and keeps
    // every existing gesture, slider, pinch and hold-cast control unchanged.
    @AppStorage("magic.autoMode") private var autoMode = false
    @AppStorage("magic.autoTiming") private var autoTiming = AutoShowCore.defaultTiming
    @State private var autoStart: Double = ProcessInfo.processInfo.systemUptime
    @State private var autoFireStart: Double = ProcessInfo.processInfo.systemUptime + AutoShowCore.fireLead
    @State private var adjustMode = 0
    @State private var liveDragging = false
    @State private var dragStartYaw = 0.0
    @State private var dragStartPitch = 0.0
    @State private var dragStartHeadYaw = 0.0
    @State private var dragStartHeadPitch = 0.0
    @State private var pinchActive = false
    @State private var pinchStartScale = 1.0
    @State private var suppressTap = false
    /// No.046: 長押しドラッグで恐竜・ドラゴンの位置を移動 (LIVE). `liveOffset` is in view points from
    /// the framed position; `moveStartOffset` / `moveAnchor` remember where the grab began so the
    /// creature does not jump when the 0.40 s hold is recognised; `longPressWork` is the hold timer.
    @State private var liveOffset = CGPoint.zero
    @State private var liveMoving = false
    @State private var moveStartOffset = CGPoint.zero
    @State private var moveAnchor = CGSize.zero
    @State private var liveTranslation = CGSize.zero
    @State private var longPressWork: DispatchWorkItem?
    /// No.044: open by default so the bold モデル調整 header is not a closed, easy-to-miss line.
    @State private var modelPanelOpen = true
    @State private var autoTrack = true
    @State private var origin = CGPoint(x:0.5,y:0.32)
    @State private var creature = 0
    @State private var creatureChoice = 2
    @State private var proSheet = false
    @State private var advanced = false
    @State private var showAR = false
    @State private var arOpening = false
    @State private var displayMode = 0 // 0 full, 1 essential controls, 2 viewing
    @State private var customImage:UIImage?
    @State private var customAnchor=CGPoint(x:0.5,y:0.35)
    @State private var customScale=0.65
    @State private var customRevision=UUID()
    @State private var importGeneration=UUID()
    @State private var customPicker=false
    @State private var customMessage=""
    /// No.049: 読み込み中 meter for the MY MAGIC CREATURE import — read → decode → scene build.
    /// `customLoadProgress` drives the bar (0…1) and the phase caption; `customLoadIs3D` picks the
    /// "3Dモデルを解析中…" caption for a GLB (an image skips straight to シーンを準備中…).
    @State private var customLoading=false
    @State private var customLoadProgress=0.0
    @State private var customLoadIs3D=true
    /// No.050: the meter stays up at least `loadingMinimumVisible` seconds so a fast import is
    /// actually readable — on the 18:05 Build 33 recording the Ashwing GLB finished in ~0.15 s and
    /// the card showed for 2 frames (67 ms) only, so it read as "no meter at all".
    static let loadingMinimumVisible:Double = 0.55
    @State private var customLoadShownAt:Double=0
    @State private var customLoadHideWork:DispatchWorkItem?
    @State private var customIssue:CustomCreatureIssue?
    /// No.053: the import finished but its 3D stage never came up on screen (the watchdog in
    /// `onMain` checks `stage.placeCustomNow()` shortly after a 3D import). Shown at the top of
    /// the LIVE screen instead of a silent camera view.
    @State private var customStageFailed=false
    @State private var customScene:SCNScene?
    @State private var customBytes:Data?
    @State private var customXYZ=[0.5,0.65,0.5]
    /// No.026-E: the imported character can be turned to face the camera; saved with the model.
    @State private var customYaw=0.0
    /// No.025: the flame's size, next to the cast control in both panel modes, and only while
    /// 炎 is the magic in hand.
    /// No.044: the same 小/標準/大 now sizes every spell — 炎 keeps the 炎の大きさ label, and the
    /// other five show 魔法の大きさ (one stored value: magic.flame).
    @ViewBuilder private var flamePicker: some View {
        if effect == .fire {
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
    /// No.030: the App Store screens run on a simulator, which has no camera, so the LIVE screen
    /// would show the cast and save controls disabled and the "camera unavailable" note. In the
    /// store-shot fixture those read as they do on a phone that has a camera.
    private var cameraOK: Bool { StoreShotFixture.on || capture.cameraStatus.isEmpty }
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
            // No.028-C: the mirror follows the camera the preview really shows, not the tap.
            CameraPreview(session:capture.previewSession,front:capture.previewFront).ignoresSafeArea()
            CreatureStageView(handle:stage,kind:creature,customScene:customScene,customAnchor:customXYZ,customYaw:customYaw,modelScale:modelScale,modelPitch:modelPitch,modelYaw:modelYaw,panelOpen:displayMode != 2).ignoresSafeArea().allowsHitTesting(false)
            GeometryReader { geo in
                MagicParticles(capture:capture, stage:stage, effect:labEffect ?? effect, power:labEffect != nil ? 0.8 : max(touch ? 0.75 : 0,capture.power), origin:origin, mouth: autoTrack ? capture.mouth : nil, front:labEffect != nil ? true : capture.front, creature:creature,touch:touch,labFixture:labEffect != nil,customImage:customImage,customAnchor:customAnchor,customScale:customScale,custom3D:customScene != nil,flameSize:flameLevel,vfxScale:vfxPower,modelScale:modelScale,modelPitch:modelPitch,autoMode:autoMode,autoTiming:autoTiming,autoStart:autoStart,autoFireStart:autoFireStart).id("\(capture.front)-\(customRevision)")
                    .allowsHitTesting(false)
                Color.clear.contentShape(Rectangle()).gesture(DragGesture(minimumDistance:0).onChanged { value in
                    if customScene != nil {
                        // No.050: a pinch resizes the imported model as well (same direct-hand gesture
                        // as the built-in dragon / T-Rex) — while two fingers pinch, the one-finger
                        // drag must not turn the model or move the mouth anchor, and must not arm the 長押し.
                        if pinchActive || suppressTap { suppressTap=true; return }
                        // No.049: the imported model gets the same 0.40 s 長押しドラッグ move as the
                        // built-in creature: a still hold grabs it (liveMoving) and the drag moves it
                        // through LiveStageMove.offset.
                        // No.051: the one-finger drag TURNS the imported model's body exactly like the
                        // built-in dragon / T-Rex (shared modelYaw / modelPitch → applyCustomAdjust),
                        // replacing Build 33/34's mouth-anchor scrub — on the 19:29 Build 34 recording
                        // the finger drag only scrubbed the anchor across the body, so
                        // 「向きは変えれませんでした」 and the cast came from wherever the ring ended up.
                        // A plain tap (release without moving) still sets the mouth anchor below.
                        liveTranslation = value.translation
                        if liveMoving {
                            let moved = LiveStageMove.offset(startX: Double(moveStartOffset.x), startY: Double(moveStartOffset.y),
                                                             translationX: Double(value.translation.width), translationY: Double(value.translation.height),
                                                             anchorX: Double(moveAnchor.width), anchorY: Double(moveAnchor.height),
                                                             viewWidth: Double(geo.size.width), viewHeight: Double(geo.size.height))
                            liveOffset = CGPoint(x: moved.x, y: moved.y)
                            return
                        }
                        let tx=Double(value.translation.width), ty=Double(value.translation.height)
                        if hypot(tx,ty) > LiveStageMove.dragThresholdPoints {
                            cancelLongPress()
                            if !liveDragging {
                                liveDragging=true
                                dragStartYaw=modelYaw;dragStartPitch=modelPitch
                            }
                            if liveDragging {
                                modelYaw=MagicModelAdjust.dragYaw(startYawDeg:dragStartYaw,deltaX:tx)
                                modelPitch=MagicModelAdjust.dragPitch(startPitchDeg:dragStartPitch,deltaY:ty)
                            }
                        } else if !capture.media.busy {
                            armLongPress()
                        }
                        return
                    }
                    if let image=customImage {
                        if !capture.media.busy,let r=CustomImageLayout.rect(viewW:Double(geo.size.width),viewH:Double(geo.size.height),imageW:Double(image.size.width),imageH:Double(image.size.height),scale:customScale),let uv=CustomImageLayout.uv(r,x:Double(value.location.x),y:Double(value.location.y)){customAnchor=CGPoint(x:uv[0],y:uv[1])}
                        return
                    }
                    // No.041: pinch = size; a one-finger drag ≥ 10 pt turns the body (体の向き) or the
                    // head / neck (顔の向き). A plain tap still sets the aim point below on release.
                    if pinchActive || suppressTap { suppressTap=true; return }
                    // No.046: 長押し（0.40秒）＋ドラッグで恐竜・ドラゴンの画面上の位置を移動.
                    // A hold that stayed still is grabbed by `armLongPress` (light haptic) and then
                    // follows the finger; a move of 10 pt before that is the No.041 rotate drag.
                    liveTranslation = value.translation
                    if liveMoving {
                        let moved = LiveStageMove.offset(startX: Double(moveStartOffset.x), startY: Double(moveStartOffset.y),
                                                         translationX: Double(value.translation.width), translationY: Double(value.translation.height),
                                                         anchorX: Double(moveAnchor.width), anchorY: Double(moveAnchor.height),
                                                         viewWidth: Double(geo.size.width), viewHeight: Double(geo.size.height))
                        liveOffset = CGPoint(x: moved.x, y: moved.y)
                        return
                    }
                    if creature != 0 {
                        let tx=Double(value.translation.width), ty=Double(value.translation.height)
                        if !liveDragging && hypot(tx,ty) > 10 {
                            liveDragging=true
                            cancelLongPress()
                            dragStartYaw=modelYaw;dragStartPitch=modelPitch
                            dragStartHeadYaw=headYaw;dragStartHeadPitch=headPitch
                        }
                        if liveDragging {
                            if adjustMode == 1 {
                                headYaw=MagicModelAdjust.headDragYaw(startDeg:dragStartHeadYaw,deltaX:tx)
                                headPitch=MagicModelAdjust.headDragPitch(startDeg:dragStartHeadPitch,deltaY:ty)
                            } else {
                                modelYaw=MagicModelAdjust.dragYaw(startYawDeg:dragStartYaw,deltaX:tx)
                                modelPitch=MagicModelAdjust.dragPitch(startPitchDeg:dragStartPitch,deltaY:ty)
                            }
                            return
                        }
                        armLongPress()
                    }
                }.onEnded { value in
                    cancelLongPress()
                    let manipulated=liveDragging || pinchActive || suppressTap
                    let didManipulate = manipulated || liveMoving
                    liveDragging=false;liveMoving=false;suppressTap=false
                    if customScene != nil {
                        // No.049: a tap on the imported model (no hold-move, no rotate drag) sets the
                        // mouth anchor to exactly the surface point under the finger.
                        let travel=hypot(Double(value.translation.width),Double(value.translation.height))
                        if !didManipulate,travel <= LiveStageMove.dragThresholdPoints,!capture.media.busy,
                           let anchor=stage.customAnchor(at:value.location){
                            customXYZ=anchor
                            capture.haptics.play(.panelToggle)
                        }
                        return
                    }
                    guard customScene == nil,customImage == nil,!didManipulate else{ return }
                    if autoTrack && capture.selectFace(at:value.location,in:geo.size) { return }
                    autoTrack = false
                    origin = CGPoint(x:max(0,min(1,value.location.x/max(1,geo.size.width))),y:max(0,min(1,value.location.y/max(1,geo.size.height))))
                }).simultaneousGesture(MagnificationGesture().onChanged { value in
                    // No.041: pinch resizes the 3D creature (same shared 大きさ value as the slider).
                    // No.050: the imported MY MAGIC CREATURE model takes the same pinch: `modelScale`
                    // feeds `applyCustomStage`, which re-scales the rig from its feet (shadow and
                    // mouth anchor follow). The custom image keeps its own 大きさ slider.
                    guard customImage == nil,(creature != 0 || customScene != nil),!capture.media.busy else{ return }
                    // No.046: a second finger while the creature is being moved (liveMoving) does not
                    // pinch; a pinch that starts first cancels the pending 長押し so the two never mix.
                    guard !liveMoving else { return }
                    if !pinchActive { pinchActive=true;pinchStartScale=modelScale;cancelLongPress() }
                    modelScale=MagicModelAdjust.liveScale(pinchStartScale*Double(value))
                }.onEnded { _ in pinchActive=false })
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
                    Button { guard !capture.media.busy else{return}; touch=false;autoTrack = true; origin = capture.front ? CGPoint(x:0.5,y:0.32) : CGPoint(x:0.5,y:0.42); capture.sfx.ui("ui_switch_camera");capture.haptics.play(.cameraSwitch);capture.switchCamera() } label: { Image(systemName:"camera.rotate").font(.title2).frame(width:48,height:48) }.accessibilityLabel(tr("カメラ切替"))
                }.padding(12).glassPanel(18) }
                if displayMode == 0 && !capture.cameraStatus.isEmpty && !StoreShotFixture.on { Text(capture.cameraStatus).font(.caption).padding(8).background(.black.opacity(0.8),in:Capsule()) }
                // No.049: the built-in 3D model is parsed on a worker on first switch (the 2D fallback
                // draws meanwhile). A small pill says it is loading and leaves the fallback visible.
                if creature != 0 && customScene == nil && !stage.ready && !customLoading {
                    HStack(spacing:6) {
                        ProgressView().controlSize(.small).tint(.white)
                        Text(tr("3Dモデルを準備中…")).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                    }.padding(.horizontal,12).padding(.vertical,6).background(.black.opacity(0.72),in:Capsule())
                }
                Spacer()
                HStack(spacing:8) {
                    Spacer()
                    // No.041: 体の向き / 顔の向き switch for the one-finger drag (hidden in viewing mode
                    // and while no 3D creature or an imported custom model is on stage).
                    // No.046: once the creature has been moved by 長押しドラッグ, a compact round
                    // 位置を戻す button (viewfinder icon, accessibility label — no text to overflow in
                    // any of the 12 languages at AX1) appears beside the 体 / 顔 pill.
                    if displayMode != 2 && (creature != 0 || customScene != nil) && liveOffset != .zero {
                        Button { liveOffset = .zero; capture.haptics.play(.panelToggle) } label: {
                            Image(systemName: "viewfinder").frame(width: 44, height: 44).background(.black.opacity(0.72), in: Circle())
                        }.accessibilityLabel(tr("位置を戻す"))
                    }
                    if displayMode != 2 && creature != 0 && customScene == nil { AdjustModePill(mode:$adjustMode) }
                    // No.045: in 👀 viewing mode (displayMode == 2) small 魔法 / 写真 / 動画 buttons sit in
                    // one compact row beside the eye button, so casting and capturing stay one thumb away
                    // without bringing the settings panel back over the cast.
                    if displayMode == 2 {
                        ViewingModeControls(held:$touch,
                            castEnabled:cameraOK && phase == .active && !showAR,
                            cameraReady:cameraOK,
                            recording:capture.media.recording,
                            busy:capture.media.busy,
                            onPhoto:{ capture.media.requestPhoto() },
                            onVideo:{ if capture.media.recording { capture.media.stop() } else { capture.media.start() } })
                    }
                    Button {
                        guard !capture.media.busy else { return }
                        touch = false
                        displayMode = (displayMode + 1) % 3
                        capture.haptics.play(.panelToggle)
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
                        flamePicker
                        AutoModeControls(autoMode:$autoMode,timing:$autoTiming,compact:true)
                        HoldCastButton(label:tr("魔法を放つ"),enabled:cameraOK && phase == .active && !showAR,held:$touch)
                        MediaControls(media:capture.media,cameraReady:cameraOK,cameraNote:capture.cameraStatus)
                    }.padding(10).settingsGlassPanel(16)
                }
                if displayMode == 2 && capture.media.recording {
                    Button(tr("録画停止")) { capture.media.stop() }.buttonStyle(.borderedProminent)
                }
                if displayMode == 0 {
                ScrollView { VStack(spacing:10) {
                    DisclosureGroup(tr("追跡設定"),isExpanded:$advanced) {
                    Toggle(capture.front ? tr("口元自動追跡") : tr("相手の顔を自動追跡"), isOn:$autoTrack).font(.caption)
                    Toggle(tr("口を開けて発射（インカメラ）"),isOn:$mouthCast).font(.caption).onChange(of:mouthCast){ capture.setMouthCast($0) }
                    }.font(.caption)
                    HStack { Toggle(tr("3D合成"),isOn:Binding(get:{creature != 0},set:{ on in creature = on ? MagicEditionAccess.creature(creatureChoice) : 0 })).font(.caption).onChange(of:creature){_ in capture.haptics.play(.creatureToggle)}; if creature != 0 { Picker(tr("キャラ"),selection:$creatureChoice) { Text(tr("🐉 ドラゴン")).tag(1); Text(tr("🦖 恐竜")).tag(2) }.pickerStyle(.segmented).onChange(of:creatureChoice){choice in
                        // 1.0.1: both the dragon and the T-Rex are free.
                        creature = MagicEditionAccess.creature(choice); capture.haptics.play(.creatureToggle) } } }
                    // No.035: the import panel reads at a glance — headline title, large left-aligned
                    // description card, and real filled buttons instead of caption-sized text.
                    DisclosureGroup {
                        customCreaturePanel
                    } label: {
                        HStack(alignment:.firstTextBaseline,spacing:8) {
                            Image(systemName:"cube.transparent").font(.headline.weight(.semibold)).accessibilityHidden(true)
                            Text(tr("MY MAGIC CREATURE（持ち込み3D）")).font(.headline.weight(.semibold)).multilineTextAlignment(.leading).fixedSize(horizontal:false,vertical:true)
                        }
                    }
                    LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:6),count:3),spacing:6) { ForEach(Array(Magic.allCases.enumerated()),id:\.element) { item in
                        let m=item.element; let index=item.offset; let unlocked=MagicEditionAccess.magic(index)
                        let chosen = effect == m
                        Button { if unlocked { capture.sfx.ui("ui_tap");capture.haptics.play(.magicSelect);effect=m } else { touch=false;proSheet=true } } label: { VStack(spacing:2) { Text(tr(m.rawValue)).font(.subheadline.weight(chosen ? .semibold : .regular)).multilineTextAlignment(.center).minimumScaleFactor(0.75); if !unlocked { Text("PRO").font(.system(size:9,weight:.bold)).opacity(0.85) } }.frame(maxWidth:.infinity,minHeight:48).background(chosen ? AnyShapeStyle(m.accent.opacity(0.85)) : AnyShapeStyle(Color.white.opacity(unlocked ? 0.10 : 0.05)),in:RoundedRectangle(cornerRadius:12,style:.continuous)).overlay(RoundedRectangle(cornerRadius:12,style:.continuous).stroke(chosen ? Color.white.opacity(0.55) : Color.white.opacity(0.12),lineWidth:1)).shadow(color:chosen ? m.accent.opacity(0.55) : .clear,radius:8) }
                    }}.animation(.easeOut(duration:0.16),value:effect)
                    flamePicker
                    VfxPowerControl(value:$vfxPower, compact:false)
                    AutoModeControls(autoMode:$autoMode,timing:$autoTiming,compact:false)
                    DisclosureGroup(tr("モデル調整"),isExpanded:$modelPanelOpen) {
                        ModelAdjustControls(scale:$modelScale,pitch:$modelPitch,yaw:$modelYaw,showYaw:true,scaleRange:MagicModelAdjust.scaleMin...MagicModelAdjust.scaleMax)
                        HeadAdjustControls(yaw:$headYaw,pitch:$headPitch)
                        // No.046: 長押しドラッグで位置を移動 + 位置を戻す (reset to the centre).
                        HStack(spacing: 8) {
                            Image(systemName: "hand.draw.fill").font(.caption).accessibilityHidden(true)
                            Text(tr("長押しドラッグで位置を移動")).font(.caption2).lineLimit(2).minimumScaleFactor(0.7).fixedSize(horizontal:false,vertical:true)
                            Spacer(minLength: 4)
                            Button(tr("位置を戻す")) { liveOffset = .zero; capture.haptics.play(.panelToggle) }
                                .font(.caption2.weight(.semibold))
                                .lineLimit(1).minimumScaleFactor(0.7)
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .background(Color.white.opacity(liveOffset == .zero ? 0.08 : 0.18), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .disabled(liveOffset == .zero)
                                .accessibilityLabel(tr("位置を戻す"))
                        }
                    }.disclosureGroupStyle(ModelAdjustDisclosureStyle())
                    HoldCastButton(label:tr("魔法を放つ"),enabled:cameraOK && phase == .active && !showAR && !arOpening,held:$touch)
                    MediaControls(media:capture.media,cameraReady:cameraOK,cameraNote:capture.cameraStatus)
                    if advanced {Text(tr("画面タッチで手動指定・顔追跡は再ON可能")).font(.caption2)}
                }.padding(12) }.frame(maxHeight: UIScreen.main.bounds.height*CGFloat(SettingsPanelLayout.maxHeightFactor)).fixedSize(horizontal:false,vertical:true).settingsGlassPanel(CGFloat(SettingsPanelLayout.cornerRadius))
                }
            }.padding(12).foregroundStyle(.white)
            // No.049: 読み込み中 meter — visible at a glance while a GLB / image is read, decoded and
            // built into the live stage. Non-interactive (`allowsHitTesting(false)`) so it never
            // blocks a gesture, and it disappears the moment the import succeeds or fails.
            if customLoading {
                VStack(spacing:10) {
                    HStack(spacing:8) {
                        ProgressView().controlSize(.small).tint(.white)
                        Text(tr("読み込み中…")).font(.headline.bold()).lineLimit(1).minimumScaleFactor(0.75)
                        Spacer(minLength:4)
                        Text("\(Int((min(1,max(0,customLoadProgress))*100).rounded()))%").font(.subheadline.monospacedDigit()).lineLimit(1)
                    }
                    ProgressView(value: min(1,max(0,customLoadProgress))).tint(.orange)
                        .accessibilityLabel(tr("読み込み中…"))
                    Text(tr(customLoadStepKey)).font(.caption.weight(.semibold)).lineLimit(2).minimumScaleFactor(0.75).fixedSize(horizontal:false,vertical:true)
                    Text(tr("端末内で処理中・外部には送信しません")).font(.caption2).foregroundStyle(.white.opacity(0.80)).multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true)
                }
                .padding(16)
                .frame(maxWidth:300)
                .background(.black.opacity(0.82),in:RoundedRectangle(cornerRadius:18,style:.continuous))
                .overlay(RoundedRectangle(cornerRadius:18,style:.continuous).stroke(Color.white.opacity(0.24),lineWidth:1))
                .allowsHitTesting(false)
                // No.050: the meter is the topmost layer of the LIVE screen — above the header, the
                // panel and the 👀 button row, at the centre of the screen (already the ZStack centre).
                .zIndex(100)
                .accessibilityElement(children:.combine)
                .accessibilityLabel(tr("読み込み中…"))
            }
            // No.053: a failed import (or a 3D stage that could not be placed) must never be
            // silent. The panel note lives below the 40%-capped scroll fold, so on the 20:43
            // Build 36 recording a whole import read as "nothing happened". This banner sits at
            // the top of the LIVE screen, above every other layer, and is not tappable.
            if !customLoading, let banner = customErrorText {
                VStack {
                    HStack(alignment:.top,spacing:8) {
                        Image(systemName:"exclamationmark.triangle.fill").font(.subheadline.weight(.bold)).accessibilityHidden(true)
                        Text(banner).font(.subheadline.weight(.semibold)).multilineTextAlignment(.leading).fixedSize(horizontal:false,vertical:true)
                        Spacer(minLength:0)
                    }
                    .foregroundStyle(.black)
                    .padding(.horizontal,12).padding(.vertical,10)
                    .background(Color.orange.opacity(0.95),in:RoundedRectangle(cornerRadius:14,style:.continuous))
                    .padding(.horizontal,20)
                    Spacer(minLength:0)
                }
                .padding(.top,84)
                .zIndex(110)
                .allowsHitTesting(false)
                .accessibilityElement(children:.combine)
                .accessibilityLabel(banner)
            }
        }.preferredColorScheme(.dark)
        .fullScreenCover(isPresented:$showAR,onDismiss:{ if phase == .active { capture.resumeAfterAR() } }) { ARPlacementScreen(capture:capture) }
        .sheet(isPresented:$proSheet){ ProScreen() }
        .fileImporter(isPresented:$customPicker,allowedContentTypes:[.png,.jpeg,UTType(filenameExtension:"glb") ?? .data]) { result in
            guard !capture.media.busy else{return}
            do {
                let url=try result.get()
                importURL(url,glb:url.pathExtension.lowercased()=="glb")
            }catch {customIssue = .corruptContainer;customMessage=""}
        }
        .onChange(of:creature){value in liveOffset = .zero; if value != 0 {invalidateImport();customImage=nil;customScene=nil;customBytes=nil;customRevision=UUID()}
            // No.028: a 3D creature already costs a SceneKit pass per frame; the face pass drops
            // to 6 Hz so the camera keeps its headroom on older phones.
            capture.setAnalysisRate(value != 0 ? 6 : 10)
        }
        .onAppear {
            if initialCreature != 0 { creatureChoice = initialCreature; creature = MagicEditionAccess.creature(initialCreature) }
            if forceCast { touch = true }
            // 1.0.1: all six magics are free; this only guards against a magic removed in a
            // future version staying selected.
            if !MagicEditionAccess.magic(Magic.allCases.firstIndex(of: effect) ?? 0) { effect = .bubble }
            if CommandLine.arguments.contains("-proSheet") { proSheet = true }
            // No.025: the render lab keeps the compact cast panel, so the capture shows the flame
            // size control next to the cast button (it used to hide every control).
            if let labEffect {effect=labEffect;displayMode=1}
            if StoreShotFixture.fullPanel { displayMode = 0 }
            runImportSmokeTest()
            capture.runMediaSmokeIfRequested()
            // No.029: the lab import waits one turn. The `-stage` launch also sets `creature`,
            // whose `onChange` clears the imported asset; starting the import in the same tick
            // meant its result was discarded and the CI capture showed the built-in creature.
            if let path=CustomCreatureLab.path {
                DispatchQueue.main.asyncAfter(deadline:.now()+1.0) { importLabFile(path) }
            }
            capture.setAnalysisRate(creature != 0 ? 6 : 10)
            if phase == .active && !showAR && !arOpening { capture.setMouthCast(mouthCast);capture.start() }
            stage.setHead(yaw:headYaw,pitch:headPitch)
            stage.setStageOffset(x:Double(liveOffset.x),y:Double(liveOffset.y))
            if autoMode { let now=ProcessInfo.processInfo.systemUptime; autoStart=now; autoFireStart=now+AutoShowCore.fireLead }
        }
        .onChange(of:headYaw){ value in stage.setHead(yaw:value,pitch:headPitch) }
        .onChange(of:headPitch){ value in stage.setHead(yaw:headYaw,pitch:value) }
        // No.046: the long-press offset moves the SceneKit root, so the mouth ray, light, shadow and
        // photo/video snapshots follow the creature to its new place on screen.
        .onChange(of:liveOffset){ value in stage.setStageOffset(x:Double(value.x),y:Double(value.y)) }
        // No.044: 自動モード clock — restart the natural motion when it turns on and restart the
        // cast cycle on a timing change or when a recording begins (first cast ≈ 0.55 s in).
        .onChange(of:autoMode){ _ in let now=ProcessInfo.processInfo.systemUptime; autoStart=now; autoFireStart=now+AutoShowCore.fireLead }
        .onChange(of:autoTiming){ _ in autoFireStart=ProcessInfo.processInfo.systemUptime+AutoShowCore.fireLead }
        .onChange(of:capture.media.recording){ rec in if rec && autoMode { autoFireStart=ProcessInfo.processInfo.systemUptime+AutoShowCore.fireLead } }
        .onDisappear { invalidateImport(); if !showAR && !arOpening {capture.stop()}; touch=false }
        .onChange(of:phase) { p in guard !showAR && !arOpening else {return}; if p == .active { capture.start() } else { capture.stop(); touch=false } }
    }
    // No.046: 長押しでつかむ. The hold timer starts once per touch; when it fires and the finger has
    // not become a rotate drag (10 pt) or a pinch, the creature is grabbed with a light haptic and
    // every following movement moves its screen position (liveOffset → CreatureStage setStageOffset).
    private func armLongPress() {
        // No.046: built-in T-Rex / dragon. No.049: the imported MY MAGIC CREATURE model too.
        guard longPressWork == nil, !liveDragging, !pinchActive, !suppressTap, creature != 0 || customScene != nil else { return }
        let work = DispatchWorkItem {
            guard !liveDragging, !pinchActive, !suppressTap, !liveMoving, creature != 0 || customScene != nil else { return }
            liveMoving = true
            moveStartOffset = liveOffset
            moveAnchor = liveTranslation
            capture.haptics.play(.panelToggle)
        }
        longPressWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + LiveStageMove.longPressSeconds, execute: work)
    }
    private func cancelLongPress() {
        longPressWork?.cancel()
        longPressWork = nil
    }
    // No.049: phase caption under the loading bar (the catalog holds all three in 12 languages).
    private var customLoadStepKey:String {
        if customLoadProgress < 0.30 { return "ファイルを読み込み中…" }
        if customLoadIs3D && customLoadProgress < 0.75 { return "3Dモデルを解析中…" }
        return "シーンを準備中…"
    }
    // No.049: progress from the import workers (main thread, only while this token is current).
    private func loadProgress(_ token:UUID,_ value:Double) {
        DispatchQueue.main.async {
            guard token == self.importGeneration else { return }
            self.customLoading = true
            self.customLoadProgress = value
        }
    }
    private func finishLoading() {
        // No.050: keep the card up for a readable minimum even when the decode is instant; a new
        // import cancels the pending hide (beginImport).
        customLoadHideWork?.cancel();customLoadHideWork=nil
        let elapsed=ProcessInfo.processInfo.systemUptime-customLoadShownAt
        let hold=max(0,MagicScreen.loadingMinimumVisible-elapsed)
        if customLoading,hold>0.001 {
            let work=DispatchWorkItem { customLoading=false;customLoadProgress=0 }
            customLoadHideWork=work
            DispatchQueue.main.asyncAfter(deadline:.now()+hold,execute:work)
            return
        }
        customLoading = false
        customLoadProgress = 0
    }
    // No.025-B: the importer is part of the shipping screen. Reading, validating and building the
    // SceneKit scene all happen off the main thread (a 30 MB file would otherwise stall the live
    // camera), and the answer lands as either a reason from CustomCreatureIssue or a ready scene.
    // No.026-A: discard superseded worker results instead of replacing a newer selection.
    private func invalidateImport() {
        importGeneration=UUID()
        finishLoading()
        customStageFailed=false
        if customMessage == tr("読み込み中…") { customMessage="" }
    }
    private func beginImport()->UUID {
        let token=UUID();importGeneration=token
        customIssue=nil;customStageFailed=false;customMessage=tr("読み込み中…")
        customLoading=true;customLoadProgress=0.06
        customLoadShownAt=ProcessInfo.processInfo.systemUptime
        customLoadHideWork?.cancel();customLoadHideWork=nil
        return token
    }
    private func importURL(_ url:URL, glb:Bool) {
        guard !capture.media.busy else{return}
        customLoadIs3D=glb
        let token=beginImport()
        DispatchQueue.global(qos:.userInitiated).async {
            let bytes:Data
            do { bytes=try CustomImportFile.read(url,limit:(glb ? 30:15)*1024*1024) }
            catch CustomImportFile.Failure.tooLarge { self.onMain(.failure(.tooLarge),token:token);return }
            catch { self.onMain(.failure(.corruptContainer),token:token);return }
            self.loadProgress(token,0.32)
            self.importBytes(bytes,glb:glb,anchor:glb ? [0.5,0.65,0.5]:[0.5,0.35,0],scale:0.65,token:token)
        }
    }
    private func applyCustom(_ saved:CustomSavedAsset) {
        guard saved.valid,!capture.media.busy else{return}
        customLoadIs3D=saved.glb
        let token=beginImport()
        DispatchQueue.global(qos:.userInitiated).async {
            self.importBytes(saved.bytes,glb:saved.glb,anchor:saved.anchor,scale:saved.scale,yaw:saved.yaw ?? 0,token:token)
        }
    }
    private func importBytes(_ bytes:Data, glb:Bool, anchor:[Double], scale:Double, yaw:Double=0, token:UUID) {
        loadProgress(token,0.45)
        if glb {
            // No.026-E: one decode answers both "is it supported?" and "what geometry?"; the
            // scene is built from the validated numbers instead of decoding the file twice.
            do {
                let mesh=try CustomStaticMesh.decode(bytes)
                loadProgress(token,0.72)
                guard let scene=CustomImportRender.scene(mesh) else{onMain(.failure(.malformed),token:token);return}
                loadProgress(token,0.90)
                // No.049: start with the model's own mouth when its geometry names one (a rigged
                // breath / mouth socket, or the front-most point of the central band for a static
                // mesh) instead of the bounding-box centre that put the fire on the chest.
                let mouth=mesh.mouthAnchor ?? anchor
                onMain(.success((scene,nil,bytes,mouth,scale,yaw)),token:token)
            } catch let error as CustomStaticMesh.Failure {
                if case .issue(let issue)=error { onMain(.failure(issue),token:token) }
                else { onMain(.failure(.malformed),token:token) }
            } catch { onMain(.failure(.malformed),token:token) }
        }else{
            loadProgress(token,0.62)
            guard let image=CustomImportRender.image(bytes) else{onMain(.failure(.imageUnsupported),token:token);return}
            loadProgress(token,0.90)
            onMain(.success((nil,image,bytes,anchor,scale,0)),token:token)
        }
    }
    private func onMain(_ result:Result<(SCNScene?,UIImage?,Data,[Double],Double,Double),CustomCreatureIssue>,token:UUID) {
        DispatchQueue.main.async {
            guard token == self.importGeneration else{return}
            guard !self.capture.media.busy else{self.customMessage="";self.finishLoading();self.customStageFailed=true;return}
            self.finishLoading()
            switch result {
            case .failure(let issue): self.customIssue=issue;self.customMessage=""
            case .success(let value):
                let (scene,image,bytes,anchor,scale,yaw)=value
                self.touch=false;self.creature=0
                if let scene {
                    self.customImage=nil;self.customScene=scene;self.customXYZ=anchor;self.customYaw=yaw
                    // No.049: a newly placed model starts where it is framed, not where the previous
                    // one was dragged to.
                    self.liveOffset = .zero
                    // No.047: a newly loaded GLB starts square-on at standard size. The shared
                    // モデル調整 values (左右の向き / 上下の向き / 大きさ) are kept from the built-in
                    // creature or AR, so a stored yaw/pitch/scale made the imported model arrive
                    // turned and off-size instead of facing the camera as imported.
                    self.modelScale=MagicModelAdjust.scaleDefault;self.modelPitch=MagicModelAdjust.pitchDefault;self.modelYaw=0
                    self.customMessage=tr("3Dを読み込みました。口の位置を表面タップで指定できます")
                    self.customStageFailed=false
                    // No.053: watchdog — confirm that the imported stage really is placed on
                    // screen. SwiftUI can rebuild the stage view around the import, so this
                    // places (or re-adopts) the scene once more and, if the model still cannot be
                    // shown, puts 「3Dを表示できませんでした」 on screen instead of going silent.
                    DispatchQueue.main.asyncAfter(deadline:.now()+0.45) {
                        guard self.customScene === scene else{return}
                        if self.stage.placeCustomNow() { self.customStageFailed=false;return }
                        self.stage.adoptCustomNow(scene)
                        if !self.stage.placeCustomNow() { self.customStageFailed=true }
                    }
                }
                else if let image { self.customScene=nil;self.customImage=image;self.customAnchor=CGPoint(x:anchor[0],y:anchor[1]);self.customMessage=tr("画像を読み込みました。口の位置をタップしてください");self.customStageFailed=false }
                self.customIssue=nil;self.customBytes=bytes;self.customScale=scale;self.customRevision=UUID()
            }
        }
    }
    /// No.053: what the top banner shows — the importer's reason, or the stage watchdog's verdict.
    private var customErrorText:String? {
        if let issue=customIssue { return tr(issue.message) }
        if customStageFailed { return tr("3Dを表示できませんでした") }
        return nil
    }
    /// No.025-B: every `-stage` launch (the CI render) also pushes the bundled import fixture
    /// through the shipped importer and logs the result, so the simulator log proves the release
    /// decode + SceneKit scene build on iOS even though the capture itself shows the built-in
    /// creature. It never changes what is on screen.
    private func runImportSmokeTest() {
        guard CommandLine.arguments.contains("-stage") else{return}
        let bundle=Bundle.main
        guard let url=bundle.url(forResource:"custom-lab",withExtension:"glb",subdirectory:"models")
                ?? bundle.url(forResource:"custom-lab",withExtension:"glb"),
              let bytes=try? CustomImportFile.read(url,limit:30*1024*1024) else{NSLog("CUSTOM_IMPORT missing");return}
        if let issue=CustomCreaturePreflight.diagnose(bytes){NSLog("CUSTOM_IMPORT rejected %@",issue.rawValue);return}
        guard let mesh=try? CustomStaticMesh.decode(bytes) else{NSLog("CUSTOM_IMPORT decode failed");return}
        let scene=CustomImportRender.scene(mesh)
        NSLog("CUSTOM_IMPORT ok bytes=%d vertices=%d triangles=%d scene=%d",bytes.count,mesh.positions.count/3,mesh.indices.count/3,scene != nil ? 1:0)
    }
    private func removeCustom(){invalidateImport();customImage=nil;customScene=nil;customBytes=nil;customYaw=0;customRevision=UUID();customIssue=nil;customStageFailed=false;customMessage=tr("取り除きました");liveOffset = .zero}
    private func saveCustom(){
        guard let bytes=customBytes else{return}
        do{let is3D=customScene != nil
            try CustomSavedAsset(bytes:bytes,glb:is3D,anchor:is3D ? customXYZ:[Double(customAnchor.x),Double(customAnchor.y),0],scale:customScale,yaw:is3D ? customYaw:nil).save()
            customIssue=nil;customMessage=tr("保存しました")
        }catch{customIssue=nil;customMessage=tr("保存に失敗しました")}
    }
    private func loadCustom(){do{applyCustom(try CustomSavedAsset.load())}catch{customIssue=nil;customMessage=tr("保存されたキャラクターはありません")}}
    private func deleteCustom(){invalidateImport();do{try CustomSavedAsset.delete();customIssue=nil;customMessage=tr("保存を削除しました")}catch{customIssue=nil;customMessage=tr("削除に失敗しました")}}
    /// CI capture only: a file placed in this app's own container, read through the same bounded
    /// importer and rendered by the same release path. Paths outside the container are ignored.
    private func importLabFile(_ path:String) {
        let url=URL(fileURLWithPath:path).standardizedFileURL
        guard url.path.hasPrefix(URL(fileURLWithPath:NSHomeDirectory()).standardizedFileURL.path) else{
            NSLog("CUSTOM_LAB rejected path outside the container")
            return
        }
        guard let bytes=try? CustomImportFile.read(url,limit:30*1024*1024) else{
            NSLog("CUSTOM_LAB unreadable")
            return
        }
        do { _=try CustomStaticMesh.decode(bytes) }
        catch let error as CustomStaticMesh.Failure { if case .issue(let issue)=error{customIssue=issue;NSLog("CUSTOM_LAB issue %@",issue.rawValue)};return }
        catch { customIssue = .malformed; return }
        NSLog("CUSTOM_LAB applying %@ bytes=%d",url.lastPathComponent,bytes.count)
        applyCustom(CustomSavedAsset(bytes:bytes,glb:true,anchor:[0.5,0.65,0.5],scale:0.65))
        touch=true
    }
}

// MARK: - No.035 large-type MY MAGIC CREATURE panel

/// No.035: the LIVE panel's importer used to be caption/caption2 lines centered in the
/// DisclosureGroup, with the file picker and the save / load / delete controls indistinguishable
/// from plain text. Each action is now its own button: at least 52 pt tall, a filled or outlined
/// plate, a headline font, a full-width tap area, and a vertical layout that does not squeeze at
/// 特大 Dynamic Type (labels wrap, nothing is scaled down to fit).
private extension MagicScreen {
    @ViewBuilder var customCreaturePanel: some View {
        if MagicEditionAccess.custom {
            VStack(alignment:.leading,spacing:12) {
                customCreatureIntroCard
                Button { touch=false;customPicker=true } label: {
                    customCreatureButtonLabel(tr("ファイルを選ぶ（GLB / PNG / JPEG）"),icon:"folder.fill")
                }
                .buttonStyle(CustomCreatureButtonStyle(kind:.primary))
                .disabled(capture.media.busy)
                if let issue=customIssue { customCreatureNote(tr(issue.message),tint:.orange) }
                if !customMessage.isEmpty { customCreatureNote(customMessage,tint:.white) }
                if customImage != nil { customCreatureImageAdjust }
                if customScene != nil { customCreatureSceneAdjust }
                customCreatureStoreButtons
            }
            .padding(.top,6)
            .frame(maxWidth:.infinity,alignment:.leading)
        } else {
            VStack(alignment:.leading,spacing:12) {
                customCreatureIntroText(tr("MY MAGIC CREATUREはPROで使えます。手持ちのGLBや画像を読み込み、口から魔法を放たせられます。"))
                Button { touch=false;proSheet=true } label: {
                    customCreatureButtonLabel(tr("PROで解放する"),icon:"lock.open.fill")
                }
                .buttonStyle(CustomCreatureButtonStyle(kind:.primary))
                .disabled(capture.media.busy)
            }
            .padding(.top,6)
            .frame(maxWidth:.infinity,alignment:.leading)
        }
    }

    var customCreatureIntroCard: some View {
        VStack(alignment:.leading,spacing:8) {
            HStack(alignment:.top,spacing:8) {
                Image(systemName:"iphone").font(.subheadline.weight(.semibold)).foregroundStyle(.mint).accessibilityHidden(true)
                Text(tr("端末内のGLB・PNG・JPEGを読み込みます。外部に送信しません。"))
                    .font(.subheadline.weight(.semibold))
                    .fixedSize(horizontal:false,vertical:true)
                    .frame(maxWidth:.infinity,alignment:.leading)
            }
            Text(tr("対応：GLB（30MBまで）。静的・骨格付き・アニメーション付き・複数パーツに対応。アニメーションは先頭フレームのポーズで表示します。テクスチャは埋め込みPNG（各2048pxまで）。"))
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.92))
                .lineSpacing(4)
                .fixedSize(horizontal:false,vertical:true)
                .frame(maxWidth:.infinity,alignment:.leading)
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth:.infinity,alignment:.leading)
        .customCreatureCard()
    }

    var customCreatureImageAdjust: some View {
        VStack(alignment:.leading,spacing:10) {
            HStack(alignment:.top,spacing:8) {
                Image(systemName:"hand.tap.fill").font(.subheadline.weight(.semibold)).foregroundStyle(.yellow).accessibilityHidden(true)
                Text(tr("画像の口の位置をタップしてください"))
                    .font(.subheadline.weight(.semibold))
                    .fixedSize(horizontal:false,vertical:true)
                    .frame(maxWidth:.infinity,alignment:.leading)
            }
            VStack(alignment:.leading,spacing:2) {
                Text(tr("大きさ")).font(.subheadline.weight(.semibold))
                Slider(value:$customScale,in:0.2...0.85).disabled(capture.media.busy).accessibilityLabel(tr("大きさ"))
                Text("\(Int(customAnchor.x*100))%, \(Int(customAnchor.y*100))%")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.8))
            }
            Button { removeCustom() } label: {
                customCreatureButtonLabel(tr("このキャラクターを取り除く"),icon:"xmark.circle.fill")
            }
            .buttonStyle(CustomCreatureButtonStyle(kind:.destructive))
            .disabled(capture.media.busy)
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth:.infinity,alignment:.leading)
        .customCreatureCard()
    }

    var customCreatureSceneAdjust: some View {
        VStack(alignment:.leading,spacing:10) {
            HStack(alignment:.top,spacing:8) {
                Image(systemName:"hand.tap.fill").font(.subheadline.weight(.semibold)).foregroundStyle(.yellow).accessibilityHidden(true)
                Text(tr("表面をタップするか X / Y / Z で口の位置を調整"))
                    .font(.subheadline.weight(.semibold))
                    .fixedSize(horizontal:false,vertical:true)
                    .frame(maxWidth:.infinity,alignment:.leading)
            }
            ForEach(0..<3,id:\.self) { i in
                HStack(spacing:8) {
                    Text(["X","Y","Z"][i]).font(.subheadline.weight(.bold)).frame(minWidth:20,alignment:.leading)
                    Slider(value:Binding(get:{customXYZ[i]},set:{customXYZ[i]=$0}),in:0...1)
                        .disabled(capture.media.busy)
                        .accessibilityLabel(["X","Y","Z"][i])
                }
            }
            VStack(alignment:.leading,spacing:2) {
                HStack {
                    Text(tr("向き")).font(.subheadline.weight(.semibold))
                    Spacer(minLength:8)
                    Text("\(Int(customYaw.rounded()))°")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.8))
                }
                Slider(value:$customYaw,in:-180...180,step:1).disabled(capture.media.busy).accessibilityLabel(tr("向き"))
            }
            Button { removeCustom() } label: {
                customCreatureButtonLabel(tr("このキャラクターを取り除く"),icon:"xmark.circle.fill")
            }
            .buttonStyle(CustomCreatureButtonStyle(kind:.destructive))
            .disabled(capture.media.busy)
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth:.infinity,alignment:.leading)
        .customCreatureCard()
    }

    var customCreatureStoreButtons: some View {
        VStack(spacing:10) {
            Button { saveCustom() } label: {
                customCreatureButtonLabel(tr("端末に保存"),icon:"square.and.arrow.down.fill")
            }
            .buttonStyle(CustomCreatureButtonStyle(kind:.save))
            .disabled(capture.media.busy || customBytes==nil || (customScene==nil && customImage==nil))
            Button { loadCustom() } label: {
                customCreatureButtonLabel(tr("呼び出す"),icon:"arrow.down.doc.fill")
            }
            .buttonStyle(CustomCreatureButtonStyle(kind:.secondary))
            .disabled(capture.media.busy)
            Button { deleteCustom() } label: {
                customCreatureButtonLabel(tr("保存を削除"),icon:"trash.fill")
            }
            .buttonStyle(CustomCreatureButtonStyle(kind:.destructive))
            .disabled(capture.media.busy)
        }
    }

    func customCreatureNote(_ text:String,tint:Color) -> some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(tint)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal:false,vertical:true)
            .frame(maxWidth:.infinity,alignment:.leading)
            .padding(12)
            .background(tint.opacity(0.16),in:RoundedRectangle(cornerRadius:12,style:.continuous))
    }

    func customCreatureIntroText(_ text:String) -> some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .lineSpacing(3)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal:false,vertical:true)
            .frame(maxWidth:.infinity,alignment:.leading)
            .customCreatureCard()
    }
}

@ViewBuilder private func customCreatureButtonLabel(_ title:String,icon:String) -> some View {
    HStack(spacing:8) {
        Image(systemName:icon).accessibilityHidden(true)
        Text(title).multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true)
    }
}

/// No.035: filled / outlined action plates for the MY MAGIC CREATURE panel. The system styles
/// are kept for the other panels; these are the big tap targets the import flow needs.
struct CustomCreatureButtonStyle: ButtonStyle {
    enum Kind { case primary, save, secondary, destructive }
    let kind: Kind
    func makeBody(configuration:Configuration) -> some View {
        StyledBody(configuration:configuration,kind:kind)
    }
    private struct StyledBody: View {
        let configuration: ButtonStyleConfiguration
        let kind: Kind
        @Environment(\.isEnabled) private var enabled
        var body: some View {
            configuration.label
                .font(.headline.bold())
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal:false,vertical:true)
                .frame(maxWidth:.infinity,minHeight:52)
                .padding(.horizontal,14)
                .padding(.vertical,6)
                .background(fill,in:RoundedRectangle(cornerRadius:16,style:.continuous))
                .overlay(RoundedRectangle(cornerRadius:16,style:.continuous).stroke(stroke,lineWidth:1.2))
                .shadow(color:shadow,radius:8,y:3)
                .opacity(enabled ? 1 : 0.42)
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .animation(.easeOut(duration:0.12),value:configuration.isPressed)
        }
        private var fill: AnyShapeStyle {
            switch kind {
            case .primary: return AnyShapeStyle(LinearGradient(colors:[Color(red:0.08,green:0.50,blue:1.0),Color(red:0.32,green:0.28,blue:0.95)],startPoint:.topLeading,endPoint:.bottomTrailing))
            case .save: return AnyShapeStyle(LinearGradient(colors:[Color(red:0.02,green:0.60,blue:0.48),Color(red:0.02,green:0.46,blue:0.62)],startPoint:.topLeading,endPoint:.bottomTrailing))
            case .secondary: return AnyShapeStyle(Color.white.opacity(0.17))
            case .destructive: return AnyShapeStyle(Color.red.opacity(0.28))
            }
        }
        private var stroke: Color {
            switch kind {
            case .primary: return Color.white.opacity(0.35)
            case .save: return Color.white.opacity(0.32)
            case .secondary: return Color.white.opacity(0.42)
            case .destructive: return Color.red.opacity(0.85)
            }
        }
        private var shadow: Color {
            switch kind {
            case .primary: return Color.blue.opacity(0.35)
            case .save: return Color.green.opacity(0.28)
            case .secondary: return Color.black.opacity(0.18)
            case .destructive: return Color.black.opacity(0.18)
            }
        }
    }
}

private extension View {
    /// No.035: the translucent inner card the description and adjustment blocks sit in.
    func customCreatureCard() -> some View {
        self
            .padding(12)
            .frame(maxWidth:.infinity,alignment:.leading)
            .background(Color.white.opacity(0.08),in:RoundedRectangle(cornerRadius:14,style:.continuous))
            .overlay(RoundedRectangle(cornerRadius:14,style:.continuous).stroke(Color.white.opacity(0.16),lineWidth:1))
    }
}

struct MediaControls: View {
    @ObservedObject var media:MagicMedia
    let cameraReady:Bool
    /// No.029: the live camera's own note (「準備中」/「切替中」), so a starting camera no longer
    /// reads as an error while AR is working.
    var cameraNote:String = ""
    private var note:String {
        if cameraReady || media.busy { return media.status }
        return cameraNote.isEmpty ? tr("カメラを準備中") : cameraNote
    }
    var body:some View {
        VStack(spacing:4){
            HStack {
                Button {media.requestPhoto()} label:{Label(tr("写真"),systemImage:"camera").frame(maxWidth:.infinity,minHeight:44)}.disabled(media.busy || !cameraReady)
                Button {if media.recording {media.stop()} else {media.start()}} label:{Label(media.recording ? tr("録画停止") : tr("動画"),systemImage:media.recording ? "stop.circle.fill" : "record.circle").frame(maxWidth:.infinity,minHeight:44)}.disabled(!media.recording && (media.busy || !cameraReady || !MagicEditionAccess.video))
            }.buttonStyle(.borderedProminent)
            if let url=media.lastShareURL {
                ShareLink(item:url) { Label(tr("共有"),systemImage:"square.and.arrow.up").frame(maxWidth:.infinity,minHeight:44) }.disabled(media.busy)
            }
            Text(note).font(.caption)
        }
        // No.029: a save that worked is confirmed over the camera, and a save that cannot happen
        // until the user changes the app's Photos permission says so with a way to get there.
        .overlay(alignment:.top) {
            if let toast=media.toast {
                Text(toast)
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal,14).padding(.vertical,9)
                    .background(.black.opacity(0.82),in:Capsule())
                    .overlay(Capsule().stroke(Color.white.opacity(0.25),lineWidth:1))
                    .padding(.top,6)
                    .transition(.opacity)
                    .accessibilityAddTraits(.isStaticText)
            }
        }
        .alert(tr("写真の保存が許可されていません。設定アプリで許可してください。"), isPresented:Binding(get:{media.settingsHint != nil},set:{if !$0 {media.dismissSettingsHint()}})) {
            Button(tr("端末のアプリ設定を開く")){media.openSettings()}
            Button(tr("閉じる"),role:.cancel){media.dismissSettingsHint()}
        }
    }
}

// MARK: - No.038 魔法の迫力 & モデル調整 controls

/// 迫力 slider for all six spells: 50%–200%, default MAX (200%). Shared by LIVE MAGIC and AR
/// MAGIC; the value lives in `@AppStorage("magic.vfxPower")` so it survives relaunches.
/// `compact` keeps the essential panel to one slider row; the full panel adds the four preset
/// chips (控えめ / 標準 / 大 / MAX). Labels wrap/shrink instead of overflowing at 特大文字.
struct VfxPowerControl: View {
    @Binding var value: Double
    var compact: Bool = false
    private var shown: Double { MagicVfxCore.clampScale(value) }
    private var percent: Int { MagicVfxCore.percent(value) }
    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 2 : 6) {
            HStack(spacing: 6) {
                Text(tr("魔法の迫力")).font(.caption).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 4)
                Text("\(percent)%").font(.caption.monospacedDigit()).lineLimit(1)
            }
            Slider(value: Binding(get: { shown }, set: { value = MagicVfxCore.clampScale($0) }),
                   in: MagicVfxCore.scaleMin...MagicVfxCore.scaleMax, step: 0.05)
                .accessibilityLabel(tr("魔法の迫力"))
                .accessibilityValue("\(percent)%")
            if !compact {
                HStack(spacing: 4) {
                    ForEach(Array(MagicVfxCore.scalePresets.enumerated()), id: \.offset) { item in
                        let name = item.element.name; let preset = item.element.value
                        let selected = abs(shown - preset) < 0.001
                        Button { value = preset } label: {
                            Text(tr(name)).font(.caption2.weight(selected ? .bold : .regular))
                                .lineLimit(1).minimumScaleFactor(0.65)
                                .frame(maxWidth: .infinity, minHeight: 30)
                                .background(selected ? Color.white.opacity(0.28) : Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(selected ? Color.white.opacity(0.6) : Color.white.opacity(0.12), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
            }
        }
    }
}

/// モデル調整: size (0.4×–2.5× in LIVE, 0.1×–5× in AR), up/down pitch (-45°…+45°), and the
/// left/right 360° yaw. Compact sliders with a 0° reset beside each angle. All values are
/// persisted through @AppStorage bindings owned by the screen.
struct ModelAdjustControls: View {
    @Binding var scale: Double
    @Binding var pitch: Double
    @Binding var yaw: Double
    var showYaw: Bool = true
    var scaleRange: ClosedRange<Double> = MagicModelAdjust.scaleMin...MagicModelAdjust.scaleMax
    /// No.039: AR の「人物を狙う」中は左右の向きが顔追跡に任されるので、スライダーを無効にして
    /// 「効かないのに動く」見た目をなくす（上下の向きは追跡中もそのまま効く）。
    var yawEnabled: Bool = true
    private var shownScale: Double {
        guard scale.isFinite else { return MagicModelAdjust.scaleDefault }
        return min(scaleRange.upperBound, max(scaleRange.lowerBound, scale))
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(tr("大きさ")).font(.caption).lineLimit(1).minimumScaleFactor(0.7)
                    Spacer(minLength: 4)
                    Text(String(format: "%.2f×", shownScale)).font(.caption.monospacedDigit()).lineLimit(1)
                }
                Slider(value: Binding(get: { shownScale }, set: { scale = $0 }), in: scaleRange, step: 0.05)
                    .accessibilityLabel(tr("大きさ"))
                    .accessibilityValue(String(format: "%.2f×", shownScale))
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(tr("上下の向き")).font(.caption).lineLimit(1).minimumScaleFactor(0.7)
                    Spacer(minLength: 4)
                    Text("\(Int(MagicModelAdjust.pitch(pitch).rounded()))°").font(.caption.monospacedDigit()).lineLimit(1)
                    Button("0°") { pitch = 0 }.font(.caption2.weight(.semibold))
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .accessibilityLabel(tr("上下の向き") + " 0°")
                }
                Slider(value: Binding(get: { MagicModelAdjust.pitch(pitch) }, set: { pitch = $0 }),
                       in: MagicModelAdjust.pitchMin...MagicModelAdjust.pitchMax, step: 1)
                    .accessibilityLabel(tr("上下の向き"))
            }
            if showYaw {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(tr("左右の向き")).font(.caption).lineLimit(1).minimumScaleFactor(0.7)
                        Spacer(minLength: 4)
                        Text("\(Int(MagicModelAdjust.yaw(yaw).rounded()))°").font(.caption.monospacedDigit()).lineLimit(1)
                        Button("0°") { yaw = 0 }.font(.caption2.weight(.semibold))
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .accessibilityLabel(tr("左右の向き") + " 0°")
                    }
                    Slider(value: Binding(get: { MagicModelAdjust.yaw(yaw) }, set: { yaw = MagicModelAdjust.yaw($0) }),
                           in: MagicModelAdjust.yawMin...MagicModelAdjust.yawMax, step: 1)
                        .accessibilityLabel(tr("左右の向き"))
                }
                .disabled(!yawEnabled)
                .opacity(yawEnabled ? 1 : 0.45)
            }
        }
    }
}

/// No.041: 体の向き / 顔の向き switch for direct hand control on LIVE MAGIC and AR MAGIC.
/// The one-finger drag turns the body (yaw / pitch) or the head / neck (顔の左右・顔の上下) while
/// pinch keeps resizing in both modes. Compact capsule, same dark glass as the eye / reset buttons.
struct AdjustModePill: View {
    @Binding var mode: Int
    var body: some View {
        HStack(spacing: 4) {
            segment(tr("体"), icon: "figure.stand", tag: 0, label: tr("体の向き"))
            segment(tr("顔"), icon: "face.smiling", tag: 1, label: tr("顔の向き"))
        }
        .padding(4)
        .background(.black.opacity(0.72), in: Capsule())
    }
    private func segment(_ title: String, icon: String, tag: Int, label: String) -> some View {
        let selected = mode == tag
        return Button { mode = tag } label: {
            HStack(spacing: 4) {
                Image(systemName: icon).font(.caption)
                Text(title).font(.caption.weight(selected ? .bold : .regular)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .padding(.horizontal, 10)
            .frame(minHeight: 36)
            .background(selected ? Color.white.opacity(0.30) : Color.clear, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// No.041: 顔の向き sliders — the same head / neck offset a one-finger drag edits in 顔の向き
/// mode (shared `magic.headYaw` / `magic.headPitch`). Each row has a 0° button to face forward.
struct HeadAdjustControls: View {
    @Binding var yaw: Double
    @Binding var pitch: Double
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(tr("ドラッグで向き・ピンチで大きさ")).font(.caption2).opacity(0.85)
                .fixedSize(horizontal:false,vertical:true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(tr("顔の左右")).font(.caption).lineLimit(1).minimumScaleFactor(0.7)
                    Spacer(minLength: 4)
                    Text("\(Int(MagicModelAdjust.clampHeadYaw(yaw).rounded()))°").font(.caption.monospacedDigit()).lineLimit(1)
                    Button("0°") { yaw = 0 }.font(.caption2.weight(.semibold))
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .accessibilityLabel(tr("顔の左右") + " 0°")
                }
                Slider(value: Binding(get: { MagicModelAdjust.clampHeadYaw(yaw) }, set: { yaw = MagicModelAdjust.clampHeadYaw($0) }),
                       in: MagicModelAdjust.headYawMin...MagicModelAdjust.headYawMax, step: 1)
                    .accessibilityLabel(tr("顔の左右"))
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(tr("顔の上下")).font(.caption).lineLimit(1).minimumScaleFactor(0.7)
                    Spacer(minLength: 4)
                    Text("\(Int(MagicModelAdjust.clampHeadPitch(pitch).rounded()))°").font(.caption.monospacedDigit()).lineLimit(1)
                    Button("0°") { pitch = 0 }.font(.caption2.weight(.semibold))
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .accessibilityLabel(tr("顔の上下") + " 0°")
                }
                Slider(value: Binding(get: { MagicModelAdjust.clampHeadPitch(pitch) }, set: { pitch = MagicModelAdjust.clampHeadPitch($0) }),
                       in: MagicModelAdjust.headPitchMin...MagicModelAdjust.headPitchMax, step: 1)
                    .accessibilityLabel(tr("顔の上下"))
            }
        }
    }
}

// MARK: - No.044 自動モード & bold モデル調整 header

/// No.044: モデル調整 used to be a plain caption line inside the live panel
/// (「モデル調整が隠れててわかりづらいので、太字でアピールしてください」). The disclosure label is
/// now a bold, high-contrast header button — slider icon + heavy title + chevron, a 48 pt tap row
/// on a warm gradient plate with a white rim — while the DisclosureGroup call sites stay exactly
/// `DisclosureGroup(tr("モデル調整"), isExpanded: $modelPanelOpen)` on both LIVE and AR. The panel
/// body keeps its caption text; No.041's post-placement AR layout (small back capsule, round ↩,
/// pill, no top band) is untouched.
struct ModelAdjustDisclosureStyle: DisclosureGroupStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(.easeOut(duration: 0.18)) { configuration.isExpanded.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "slider.horizontal.3").font(.headline.weight(.heavy)).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        configuration.label
                            .font(.headline.weight(.heavy))
                            .lineLimit(2)
                            .minimumScaleFactor(0.7)
                            .multilineTextAlignment(.leading)
                        // No.046: 「モデル調整(指で直接可能首のみ推奨) をどこかに明記」 — a short
                        // subtitle under the bold header on LIVE and AR, in all 12 languages.
                        Text(tr("指で直接可能・首のみ推奨"))
                            .font(.caption2.weight(.semibold))
                            .opacity(0.95)
                            .lineLimit(2)
                            .minimumScaleFactor(0.6)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.down").font(.subheadline.weight(.heavy))
                        .rotationEffect(.degrees(configuration.isExpanded ? 180 : 0))
                        .accessibilityHidden(true)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                .background(
                    LinearGradient(colors: [Color(red: 1.0, green: 0.62, blue: 0.16), Color(red: 0.98, green: 0.32, blue: 0.52)],
                                   startPoint: .leading, endPoint: .trailing),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.white.opacity(0.78), lineWidth: 1.6))
                .shadow(color: Color.orange.opacity(0.42), radius: 8, y: 3)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(tr("モデル調整"))
            .accessibilityAddTraits(configuration.isExpanded ? .isSelected : [])
            .accessibilityHint(tr("タップで開く"))
            if configuration.isExpanded {
                configuration.content
                    .font(.caption)
                    .padding(.top, 2)
                    .transition(.opacity)
            }
        }
    }
}

/// No.044: 自動モード control shared by LIVE MAGIC and AR MAGIC. 手動モード (the default) leaves
/// every existing control exactly as it was. In 自動モード the creature looks around like a living
/// animal and, with 3秒ごと / 5秒ごと, casts by itself at that interval so the user only has to
/// press record; 手動 timing keeps the natural head motion and the hold-to-cast control.
/// `compact` is the single-row form for the essential capture panel.
struct AutoModeControls: View {
    @Binding var autoMode: Bool
    @Binding var timing: Int
    var compact: Bool = false
    private var shownTiming: Int { AutoShowCore.timing(timing) }
    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 4 : 8) {
            HStack(spacing: 8) {
                Image(systemName: "wand.and.stars").font(.subheadline.weight(.bold)).accessibilityHidden(true)
                Text(tr(autoMode ? "自動モード" : "手動モード"))
                    .font(.subheadline.weight(.bold))
                    .lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 4)
                Toggle(tr("自動モード"), isOn: $autoMode)
                    .labelsHidden()
                    .accessibilityLabel(tr("自動モード"))
            }
            if autoMode {
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("魔法のタイミング")).font(.caption).lineLimit(1).minimumScaleFactor(0.75)
                    Picker(tr("魔法のタイミング"), selection: Binding(get: { shownTiming }, set: { timing = AutoShowCore.timing($0) })) {
                        Text(tr("手動")).tag(0)
                        Text(tr("3秒ごと")).tag(3)
                        Text(tr("5秒ごと")).tag(5)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityLabel(tr("魔法のタイミング"))
                }
                if !compact {
                    Text(tr("自動で首を動かし、選んだ間隔で魔法を放ちます"))
                        .font(.caption2).opacity(0.88)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

struct MagicParticles: View {
    @ObservedObject var capture:Capture
    @ObservedObject var stage:CreatureStageHandle
    let effect: Magic; let power: Float; let origin: CGPoint; let mouth: MouthSample?; let front:Bool; let creature:Int; let touch:Bool
    var labFixture:Bool = false
    var customImage:UIImage?=nil
    var customAnchor=CGPoint(x:0.5,y:0.35)
    var customScale=0.65
    var custom3D=false
    /// No.025: 小/標準/大 (-1 = automatic for the chosen creature).
    var flameSize:Int = FlameStyle.auto
    /// No.038: 迫力 slider (0.5×–2.0×) and モデル調整 scale / pitch for the 2D fallback creature.
    var vfxScale:Double = MagicVfxCore.scaleDefault
    var modelScale:Double = MagicModelAdjust.scaleDefault
    var modelPitch:Double = MagicModelAdjust.pitchDefault
    /// No.044: 自動モード (natural head motion + timed casts). The defaults are 手動モード (zero cue).
    var autoMode:Bool = false
    var autoTiming:Int = AutoShowCore.manualTiming
    var autoStart:Double = 0
    var autoFireStart:Double = 0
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
    /// No.044: current 自動モード cue (zero in 手動モード) — head motion, timed cast power and the
    /// custom image tilt / breathing share it between `step` and `draw`.
    @State private var autoCue: AutoShowCore.Cue = .zero
    /// No.024: where the current cast is emitted, so the flame can be anchored to its source.
    @State private var castOrigin: CGPoint?
    @State private var castAxis: CGPoint?
    struct Particle { let kind: Magic; var x: CGFloat; var y: CGFloat; var vx: CGFloat; var vy: CGFloat; var radius: CGFloat; var age: Double = 0; let ttl: Double; let spin: Double; var flight:Double? = nil; var seed: Double = 0; var nozzle: Bool = false }
    func step(_ now: Date, size: CGSize) {
        guard phase == .active else { stage.setPower(0); particles.removeAll(); last=nil; emissionCarry=0; lastShot = -10; afterglow = 0; castOrigin=nil; stage.setAutoPose(yaw:0,pitch:0,bodyYaw:0,bodyPitch:0,breath:0); if autoCue != .zero { autoCue = .zero }; return }
        // No.026-B: only a valid source in this frame can illuminate the cast root.
        castOrigin=nil
        let dt = min(0.05,max(0,now.timeIntervalSince(last ?? now))); last = now
        let nowT = ProcessInfo.processInfo.systemUptime
        // No.044: 自動モード cue. In 手動モード it is zero and `power` is exactly self.power, so
        // every existing manual path below runs unchanged.
        let cue = autoMode ? AutoShowCore.cue(time: nowT - autoStart, fireTime: nowT - autoFireStart, timing: autoTiming) : AutoShowCore.Cue()
        if autoCue != cue { autoCue = cue }
        stage.setAutoPose(yaw:cue.headYaw,pitch:cue.headPitch,bodyYaw:cue.bodyYaw,bodyPitch:cue.bodyPitch,breath:cue.breath)
        let power: Float = autoMode ? max(self.power, Float(cue.power)) : self.power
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
        if power > 0.025 { lastShot = nowT }
        afterglow = min(1, max(0, 1 - (nowT - lastShot) / 1.1))
        // No.048: one mouth projection per tick (it used to run twice in step() and once more in draw()).
        // No.052: the projection only feeds the cast start now — the mouth marker ring is no longer drawn.
        let customSource: CGPoint? = custom3D ? stage.mouthPoint() : nil
        let sourceReady = !custom3D || customSource != nil
        capture.sfx.update(mode:"live",effect:Magic.allCases.firstIndex(of:effect) ?? 0,kind:creature,power:sourceReady ? power : 0,ready:sourceReady && size.width>0 && size.height>0 && capture.cameraStatus.isEmpty)
        // No.028-C: the same moment that makes the sound makes the buzz (T-set「バイブ」).
        capture.haptics.update(power:Double(sourceReady ? power : 0),touch:touch && sourceReady,ready:sourceReady && size.width>0 && size.height>0 && capture.cameraStatus.isEmpty)
        stage.setEffect(Magic.allCases.firstIndex(of:effect) ?? 0)
        stage.setPower(capture.cameraStatus.isEmpty || labFixture ? power : 0)
        guard capture.cameraStatus.isEmpty || labFixture,power > 0.025, size.width > 0, size.height > 0 else { emissionCarry=0; return }
        let aim = target(size)
        let aimPoint:CGPoint? = mouth == nil ? nil : aim
        stage.setAim(aimPoint, in: size)
        // No.029: the direction the mouth points, when a face with a nose has been seen in the
        // last half second. It is a unit vector in image space, so it maps onto the screen with
        // the same aspect-fill the mouth point uses.
        let mouthDirection: CGPoint? = {
            guard let m = mouth, ProcessInfo.processInfo.systemUptime - m.time < 0.45,
                  let d = m.direction, d.x.isFinite, d.y.isFinite,
                  d.x*d.x + d.y*d.y > 0.0001 else { return nil }
            return d
        }()
        let layout = placement(size,aim:aim); let t = now.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy:1000)
        var axis: CGPoint?
        var start = front ? aim : CGPoint(x:size.width*0.5,y:size.height*0.60)
        if creature != 0 {
            if stage.ready {
                // No.042: shoot where the mouth points. If the mouth projection is off-screen
                // (big 大きさ / a turned head), keep the pre-No.042 fallback start (aim point or
                // screen centre) and cast as before instead of dropping the whole cast.
                if let ray = stage.mouthRay() {
                    start = ray.point
                    axis = ray.direction
                    // No.046: 口先ノズル — a directional fire cast ignites a little in front of the
                    // mouth tip along the aim direction, so the flame leaves the lips, not the face.
                    if effect == .fire {
                        let pushed = FireNozzle.push(originX: Double(ray.point.x), originY: Double(ray.point.y),
                                                     dirX: Double(ray.direction.x), dirY: Double(ray.direction.y),
                                                     flame: FlameStyle.scale(level: flameSize, creature: creature))
                        start = CGPoint(x: pushed.x, y: pushed.y)
                    }
                }
            }
            else {
                // No.038: the 2D fallback creature follows the same モデル調整 size and pitch.
                let m = CreatureMesh.muzzle(kind:creature,flip:layout.flip,time:t,power:Double(power),afterglow:afterglow)
                let pitched = MagicModelAdjust.liveFallbackPoint(x:m.x,y:m.y,flip:layout.flip,pitchDeg:modelPitch)
                let pitch = MagicModelAdjust.pitch(modelPitch) * Double.pi / 180
                axis = CGPoint(x: CGFloat(cos(pitch)) * (layout.flip ? -1 : 1), y: CGFloat(-sin(pitch)))
                start=CGPoint(x:layout.x+CGFloat(pitched.x)*layout.scale,y:layout.y+CGFloat(pitched.y)*layout.scale)
            }
        }
        if custom3D {guard let mouth=customSource else{emissionCarry=0;return};start=mouth}
        // No.051: the imported model exhales like the built-in creature — from the mouth anchor
        // along the outward mouth ray (CustomMouthAim turns head-on into the Build 34 upward
        // plume). Fire ignites just in front of the anchor (口先ノズル, FireNozzle).
        if custom3D,customSource != nil,let ray=stage.mouthRay() {
            axis=ray.direction
            if effect == .fire {
                let pushed=FireNozzle.push(originX: Double(ray.point.x), originY: Double(ray.point.y),
                                           dirX: Double(ray.direction.x), dirY: Double(ray.direction.y),
                                           flame: FlameStyle.scale(level: flameSize, creature: creature))
                start=CGPoint(x: pushed.x, y: pushed.y)
            }
        }
        if let r=customRect(size) {
            let anchorPoint=CGPoint(x:r.minX+r.width*customAnchor.x,y:r.minY+r.height*customAnchor.y)
            // No.044: 自動モード still-image sway — the mouth anchor follows the breathing / tilt pose.
            start=autoMode ? tiltedPoint(anchorPoint,center:CGPoint(x:r.midX,y:r.midY),cue:cue) : anchorPoint
        }
        // No.024: the ignition point of this frame, drawn back as the anchored flame root.
        castAxis = customImage != nil ? nil : axis
        castOrigin = power > 0.025 ? start : nil
        let strength=CGFloat(power)
        // No.038: 魔法の迫力 slider affects the LIVE canvas too (size, density, speed, spread).
        let sizeMul=CGFloat(MagicVfxCore.sizeScale(vfxScale))
        // No.044: 魔法の大きさ（太さ） for the other five spells (1.0 for fire — the flame has its own
        // 炎の大きさ multiplier inside `draw` / `flame` above).
        let spellMul=CGFloat(SpellStyle.nonFireScale(level: flameSize, effect: Magic.allCases.firstIndex(of: effect) ?? 0))
        let speedMul=CGFloat(MagicVfxCore.speedScale(vfxScale))
        let spreadMul=CGFloat(MagicVfxCore.spreadScale(vfxScale))
        var carry = emissionCarry
        let count = MagicVfxCore.liveSpawn(power:power,live:particles.count,dt:dt,carry:&carry,scale:vfxScale)
        emissionCarry = carry
        for _ in 0..<count {
            let spread: CGFloat
            let speed: CGFloat
            switch effect { case .wind: spread=145; speed=245; case .bubble: spread=110; speed=100; case .fire: spread=75; speed=260; case .ice: spread=95; speed=205; case .water: spread=70; speed=235; case .petals: spread=145; speed=125 }
            let flight:Double? = (castAxis != nil || front || customImage != nil || custom3D) ? nil : 0.34
            let jitter = CGFloat.random(in:-12...12)
            let vx: CGFloat
            let vy: CGFloat
            if let d = castAxis {
                let angle = CGFloat.random(in: -0.15...0.15)
                let magnitude = (speed + CGFloat.random(in: 0...70)) * max(0.55, strength) * speedMul
                vx = (d.x*cos(angle) - d.y*sin(angle))*magnitude
                vy = (d.x*sin(angle) + d.y*cos(angle))*magnitude
            } else if let flight = flight {
                vx = CGFloat(MagicMath.flightVelocity(from:Double(start.x),to:Double(aim.x+jitter),seconds:flight))
                vy = CGFloat(MagicMath.flightVelocity(from:Double(start.y),to:Double(aim.y+jitter),seconds:flight))
            } else if let direction = mouthDirection {
                // No.029: throw it the way the face is turned, in a cone around that direction
                // rather than always straight up.
                let angle = atan2(direction.y, direction.x) + CGFloat.random(in:-0.30...0.30)
                let magnitude = (speed+CGFloat.random(in:0...70))*max(0.35,strength)*speedMul
                vx = cos(angle)*magnitude
                vy = sin(angle)*magnitude
            } else {
                vx = CGFloat.random(in:-spread...spread)*strength*spreadMul
                vy = -(speed+CGFloat.random(in:0...100))*max(0.35,strength)*speedMul
            }
            let rr: CGFloat = (effect == .fire ? CGFloat.random(in:7...15)*(0.6+strength) : (effect == .bubble ? CGFloat.random(in:7...19)*(0.7+strength) : CGFloat.random(in:6...17)*(0.65+strength)))*sizeMul*spellMul
            let ttl: Double = effect == .fire ? Double.random(in:0.48...0.78) : (effect == .bubble ? Double.random(in:1.1...2.1) : Double.random(in:0.55...1.15))
            particles.append(Particle(kind:effect,x:start.x,y:start.y,vx:vx,vy:vy,radius:rr,ttl:ttl,spin:Double.random(in:0...6.28),flight:flight,seed:Double.random(in:0...100),nozzle: effect == .fire && castAxis != nil))
        }
    }
    func target(_ size:CGSize)->CGPoint {
        if let m=mouth, ProcessInfo.processInfo.systemUptime-m.time<0.45, let (x,y)=MagicMath.aspectFill(x:Double(m.point.x),y:Double(m.point.y),iw:Double(m.imageSize.width),ih:Double(m.imageSize.height),w:Double(size.width),h:Double(size.height)), x>=0, y>=0, x<=Double(size.width), y<=Double(size.height) { return CGPoint(x:x,y:y) }
        return CGPoint(x:origin.x*size.width,y:origin.y*size.height)
    }
    /// No.044: rotate + scale a point around `center` by the 自動モード still-image pose.
    private func tiltedPoint(_ p: CGPoint, center: CGPoint, cue: AutoShowCore.Cue) -> CGPoint {
        let s = CGFloat(1 + AutoShowCore.imageBreathAmount * cue.breath)
        let a = CGFloat(cue.tilt * .pi / 180)
        let dx = (p.x - center.x) * s, dy = (p.y - center.y) * s
        return CGPoint(x: center.x + dx * cos(a) - dy * sin(a), y: center.y + dx * sin(a) + dy * cos(a))
    }
    func placement(_ size:CGSize,aim:CGPoint)->(x:CGFloat,y:CGFloat,scale:CGFloat,flip:Bool) { let flip=aim.x<size.width*0.5; return (size.width*(flip ? 0.78:0.22),size.height*0.49,min(size.width,size.height)*0.155*CGFloat(MagicModelAdjust.liveScale(modelScale)),flip) }
    func draw(_ ctx:GraphicsContext,size:CGSize,now:Date,gpuPreview:Bool=false,batch:UIImage?=nil) {
                    // No.044: 自動モード adds its timed cast pulse to the drawn flame (zero in 手動モード).
                    let power:Float = autoMode ? max(self.power,Float(autoCue.power)) : self.power
                    // No.025: one multiplier for the flame, from the shared FlameStyle table.
                    let flame=CGFloat(FlameStyle.scale(level:flameSize,creature:creature))
                    // No.038: opacity guard for the 迫力 slider (0.8× at MAX so big additive
                    // sprites keep their shape instead of blowing out to a white screen).
                    let vfxDim=MagicVfxCore.alphaScale(vfxScale)
                    if creature != 0 && !stage.ready {
                        let l=placement(size,aim:target(size)), t=now.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy:1000)
                        // No.026-D: a wide soft pool plus a darker core, so the software creature
                        // is planted on the camera image instead of floating over it.
                        let wide=Path(ellipseIn:CGRect(x:l.x-l.scale*1.05,y:l.y+l.scale*0.82,width:l.scale*2.1,height:l.scale*0.34))
                        ctx.fill(wide,with:.radialGradient(Gradient(colors:[.black.opacity(0.20),.clear]),center:CGPoint(x:l.x,y:l.y+l.scale*0.99),startRadius:0,endRadius:l.scale*1.05))
                        let core=Path(ellipseIn:CGRect(x:l.x-l.scale*0.52,y:l.y+l.scale*0.90,width:l.scale*1.04,height:l.scale*0.20))
                        ctx.fill(core,with:.radialGradient(Gradient(colors:[.black.opacity(0.30),.clear]),center:CGPoint(x:l.x,y:l.y+l.scale*1.00),startRadius:0,endRadius:l.scale*0.52))
                        let fp:(Double,Double)->CGPoint={ x,y in let p=MagicModelAdjust.liveFallbackPoint(x:x,y:y,flip:l.flip,pitchDeg:modelPitch); return CGPoint(x:l.x+CGFloat(p.x)*l.scale,y:l.y+CGFloat(p.y)*l.scale) }
                        for face in CreatureMesh.frame(kind:creature,flip:l.flip,time:t,power:Double(power),afterglow:afterglow,overlay:true) {
                            var path=Path(); path.move(to:fp(face.a.x,face.a.y)); path.addLine(to:fp(face.b.x,face.b.y)); path.addLine(to:fp(face.c.x,face.c.y)); path.closeSubpath()
                            let (r,g,b)=MediaMath.litColor(face.color,shade:face.shade,power:Double(power),fire:effect == .fire); ctx.fill(path,with:.color(Color(red:r,green:g,blue:b)))
                        }
                    }
                    if let image=customImage,let rect=customRect(size){
                        // No.044: 自動モード — a still image breathes (±2.5% scale) and sways gently (±2.5°).
                        if autoMode && (autoCue.breath != 0 || autoCue.tilt != 0) {
                            let c=CGPoint(x:rect.midX,y:rect.midY)
                            let s=CGFloat(1+AutoShowCore.imageBreathAmount*autoCue.breath)
                            var layer=ctx
                            layer.translateBy(x:c.x,y:c.y)
                            layer.rotate(by:.degrees(autoCue.tilt))
                            layer.scaleBy(x:s,y:s)
                            layer.translateBy(x:-c.x,y:-c.y)
                            layer.draw(Image(uiImage:image),in:rect)
                        } else { ctx.draw(Image(uiImage:image),in:rect) }
                    }
                    // No.052: the mouth marker (white ring + warm dot + pulsing halo on an imported
                    // 3D model, the 16 pt hairline ring on an imported image) is NOT drawn any more.
                    // On the 20:06 Build 35 recording the ring sat on the creature in normal view,
                    // in 👀 view and while recording (「真ん中の丸」). The mouth anchor itself is
                    // unchanged: a plain tap still sets it (customXYZ / customAnchor), the model's
                    // own snout anchor is still projected once per tick for the cast start, and the
                    // fire still leaves from it. Only the on-screen circle is gone.
                    if let batch {ctx.draw(Image(uiImage:batch),in:CGRect(origin:.zero,size:size));return}
                    // No.024: light spill. Every particle lays down an additive glow before the
                    // bodies, so a cast lights the camera image and the creature instead of
                    // sitting on top of them as flat stickers. One cached quad per particle.
                    var glow=ctx
                    glow.blendMode = .plusLighter
                    for p in particles {
                        guard let image=MagicSprites.glow(p.kind) else { continue }
                        let f=p.age/p.ttl, a=max(0,1-f)
                        // No.046: 口先ノズル — a directional fire particle glows small at the lips and
                        // reaches its full glow downstream (no face-sized halo at the root), and the
                        // halo is half its Build 29 radius (FireNozzle.glowScale) so it stays on the
                        // flame instead of blooming back over the face.
                        let nozzle = p.nozzle ? CGFloat(FireNozzle.emergence(Double(f))) : 1
                        let nozzleGlow = p.nozzle ? CGFloat(FireNozzle.glowScale) : 1
                        let gr=p.radius*nozzle*nozzleGlow*(p.kind == .fire ? CGFloat(2.15+f*2.3)*flame : CGFloat(1.5+f*1.5))
                        let gx=p.x, gy=p.y
                        if gx < -gr || gx > size.width + gr || gy < -gr || gy > size.height + gr { continue }
                        // No.026-D: fire keeps the strongest spill, ice a bright crystal halo, and the
                        // see-through materials (bubble/water/petals) only a trace, so a cast reads
                        // as its material instead of a uniform bright cloud.
                        let glowStrength:Double
                        switch p.kind {case .wind:glowStrength=0.14;case .bubble:glowStrength=0.09;case .fire:glowStrength=0.54;case .ice:glowStrength=0.34;case .water:glowStrength=0.09;case .petals:glowStrength=0.08}
                        let glowAlpha=a*a*glowStrength
                        guard glowAlpha >= 0.012 else { continue }
                        glow.opacity = glowAlpha * vfxDim
                        glow.draw(Image(decorative:image,scale:1),in:CGRect(x:gx-gr,y:gy-gr,width:gr*2,height:gr*2))
                    }
                    for p0 in particles {
                        var p = p0
                        // No.046: 口先ノズル — directional fire starts at rootRadius and fans out to
                        // its full size over the first widenEnd of its life; the plume body keeps
                        // its Build 29 size.
                        if p.nozzle { p.radius *= CGFloat(FireNozzle.emergence(Double(p.age / p.ttl))) }
                        let f=p.age/p.ttl, a=max(0,1-f)*vfxDim, r=p.radius*(p.kind == .fire ? CGFloat(1+f*1.6) : CGFloat(0.7+f*0.7))
                        let x=p.x, y=p.y, center=CGPoint(x:x,y:y), rect=CGRect(x:x-r,y:y-r,width:r*2,height:r*2)
                        // No.024: cull before any drawing work; the margin covers the sprite.
                        let margin = p.kind == .fire ? r*3*max(1,flame) : r*3
                        if rect.maxX < -margin || rect.minX > size.width + margin || rect.maxY < -margin || rect.minY > size.height + margin { continue }
                        if #available(iOS 17.0, *), gpuPreview {
                            let extent=max(2,r*1.55)
                            let bounds=CGRect(x:x-extent,y:y-extent,width:extent*2,height:extent*2)
                            let kind=Float(Magic.allCases.firstIndex(of:p.kind) ?? 0)
                            let shader=ShaderLibrary.magicParticle(.float2(center),.float(Float(extent)),.float(kind),.float(Float(p.spin+p.age*5)),.float(Float(a)))
                            ctx.fill(Path(bounds),with:.shader(shader,bounds:bounds))
                            continue
                        }
                        guard a >= 0.008 else { continue }
                        switch p.kind {
                        case .fire:
                            // No.024: the flame is a noise-torn sprite drawn additively. Overlapping
                            // puffs accumulate light, so a cast reads as one turbulent plume with a
                            // white-hot core and a torn tip instead of a stack of orange ellipses.
                            // One textured quad replaces seven per-particle gradient fills.
                            let flare=CGFloat(1+f*1.0)
                            let r=p.radius*flare*flame
                            let rise=r*CGFloat(max(0,f-0.30))*0.85
                            let sway=CGFloat(sin(p.age*9+p.seed))*r*0.30
                            if let puff=MagicSprites.firePuff(p.seed) {
                                var layer=ctx
                                layer.blendMode = .plusLighter
                                layer.opacity = pow(a,2.6)*0.86+0.06*a
                                layer.translateBy(x:x+sway*0.7,y:y-rise)
                                layer.rotate(by:.radians(p.spin+p.age*(p.vx >= 0 ? 2.1 : -2.1)))
                                let w=r*2.45, h=r*3.10
                                layer.draw(Image(decorative:puff,scale:1),in:CGRect(x:-w/2,y:-h*0.60,width:w,height:h))
                            }
                            if p.seed.truncatingRemainder(dividingBy:1) > 0.55 {
                                let er=p.radius*CGFloat(0.09+0.06*abs(sin(p.age*7+p.seed)))+0.5
                                let ex=x+CGFloat(sin(p.age*11+p.seed))*r*0.8
                                let ey=y-r*CGFloat(1.0+0.9*f)-rise
                                var ember=ctx
                                ember.blendMode = .plusLighter
                                ember.fill(Path(ellipseIn:CGRect(x:ex-er,y:ey-er,width:er*2,height:er*2)),with:.color(Color(red:1,green:0.90,blue:0.58).opacity(a*0.92)))
                            }
                            // No.026-D: a hot base flare roots the plume in the mouth instead of
                            // letting the first puffs float above it. It reuses the cached glow
                            // sprite, so no gradient is allocated per particle.
                            if f < 0.42, let flare=MagicSprites.glow(.fire) {
                                let fr=r*CGFloat(0.62-1.1*f)
                                var base=ctx
                                base.blendMode = .plusLighter
                                base.opacity = Double(1-f/0.42)*0.34
                                base.draw(Image(decorative:flare,scale:1),in:CGRect(x:x-fr,y:y+rise*0.35-fr,width:fr*2,height:fr*2))
                            }
                            if f > 0.42, let smoke=MagicSprites.smoke {
                                let smokeR=p.radius*CGFloat(1.5+f*1.8)
                                var layer=ctx
                                layer.opacity = (f-0.42)/0.58*(1-f)*0.5
                                layer.translateBy(x:x+sway*1.6,y:y-rise)
                                layer.draw(Image(decorative:smoke,scale:1),in:CGRect(x:-smokeR,y:-smokeR*1.2,width:smokeR*2,height:smokeR*2))
                            }
                        case .bubble:
                            let wobble=CGFloat(sin(p.age*7+p.seed))*p.radius*0.12
                            let bob=CGFloat(sin(p.age*4.3+p.seed*2))*p.radius*0.08
                            let bx=x+wobble, by=y+bob
                            let r=p.radius*CGFloat(0.75+f*0.65)
                            let circle=Path(ellipseIn:CGRect(x:bx-r,y:by-r,width:r*2,height:r*2))
                            // No.026-D: a thinner film (less body fill) keeps the camera visible
                            // through the bubble; the rim and the highlights carry the shape.
                            ctx.fill(circle,with:.radialGradient(Gradient(colors:[.clear,.cyan.opacity(a*0.06),.pink.opacity(a*0.15),.clear]),center:CGPoint(x:bx,y:by),startRadius:r*0.25,endRadius:r))
                            ctx.stroke(circle,with:.linearGradient(Gradient(colors:[.white.opacity(a*0.95),.pink.opacity(a*0.50),.cyan.opacity(a*0.70),.white.opacity(a*0.9)]),startPoint:CGPoint(x:bx-r,y:by-r),endPoint:CGPoint(x:bx+r,y:by+r)),lineWidth:max(0.9,r*0.085))
                            ctx.fill(Path(ellipseIn:CGRect(x:bx-r*0.55,y:by-r*0.62,width:r*0.55,height:r*0.26)),with:.color(.white.opacity(a*0.9)))
                            ctx.fill(Path(ellipseIn:CGRect(x:bx+r*0.28,y:by+r*0.30,width:r*0.28,height:r*0.16)),with:.color(.white.opacity(a*0.32)))
                            // Thin-film secondary reflection; no opaque fill over the camera.
                            var film=Path()
                            film.addArc(center:CGPoint(x:bx,y:by),radius:r*0.84,startAngle:.degrees(105),endAngle:.degrees(205),clockwise:false)
                            ctx.stroke(film,with:.linearGradient(Gradient(colors:[.purple.opacity(a*0.48),.mint.opacity(a*0.58),.clear]),startPoint:CGPoint(x:bx-r,y:by+r),endPoint:CGPoint(x:bx+r,y:by-r)),style:StrokeStyle(lineWidth:max(0.7,r*0.05),lineCap:.round))
                            // No.026-D: inner lens arc + bottom caustic = a soap film, not a disc.
                            var inner=Path()
                            inner.addArc(center:CGPoint(x:bx,y:by),radius:r*0.62,startAngle:.degrees(25),endAngle:.degrees(150),clockwise:false)
                            ctx.stroke(inner,with:.color(.white.opacity(a*0.16)),style:StrokeStyle(lineWidth:max(0.5,r*0.035),lineCap:.round))
                            ctx.fill(Path(ellipseIn:CGRect(x:bx+r*0.10,y:by+r*0.44,width:r*0.30,height:r*0.16)),with:.radialGradient(Gradient(colors:[.white.opacity(a*0.26),.clear]),center:CGPoint(x:bx+r*0.25,y:by+r*0.52),startRadius:0,endRadius:r*0.20))
                            if f > 0.86 {   // pop
                                let pr=r*CGFloat(1+(f-0.86)*6), pa=(1-f)/0.14
                                ctx.stroke(Path(ellipseIn:CGRect(x:bx-pr,y:by-pr,width:pr*2,height:pr*2)),with:.color(.cyan.opacity(pa*0.7)),lineWidth:1.2)
                            }
                        case .wind:
                            let dir:CGFloat = p.vx >= 0 ? 1 : -1
                            let r=p.radius*CGFloat(0.9+f*0.9)
                            let phase=p.age*9+p.seed
                            // No.026-D: length follows the cast speed and the strands fade at both
                            // ends, so a stronger breath is a longer, thinner, transparent gust.
                            let speed=CGFloat(min(1.5,max(0.45,abs(p.vx)/240)))
                            let len=r*(2.05+0.85*speed)
                            for k in 0..<3 {
                                let off=CGFloat(k)*r*0.40
                                var path=Path()
                                let sx=x-len*dir+off*dir, sy=y+r-off*0.7
                                let ex=x+len*dir+off*dir, ey=y-r+off*0.7
                                path.move(to:CGPoint(x:sx,y:sy))
                                path.addQuadCurve(to:CGPoint(x:ex,y:ey),control:CGPoint(x:x+CGFloat(sin(phase+Double(k)))*r*0.55,y:y-r*(1.35+0.22*CGFloat(k))+off))
                                ctx.stroke(path,with:.color(.cyan.opacity(a*0.09)),style:StrokeStyle(lineWidth:r*0.38,lineCap:.round))
                                ctx.stroke(path,with:.linearGradient(Gradient(colors:[.clear,.white.opacity(a*0.62),.cyan.opacity(a*0.30),.clear]),startPoint:CGPoint(x:sx,y:sy),endPoint:CGPoint(x:ex,y:ey)),style:StrokeStyle(lineWidth:max(0.7,r*0.085),lineCap:.round))
                                if k == 1 {
                                    ctx.stroke(path,with:.color(.white.opacity(a*0.24)),style:StrokeStyle(lineWidth:max(0.7,r*0.045),lineCap:.round,dash:[r*0.30,r*0.22]))
                                }
                            }
                            var tail=Path()
                            tail.move(to:CGPoint(x:x-len*1.55*dir,y:y+r*0.55))
                            tail.addQuadCurve(to:CGPoint(x:x+len*0.9*dir,y:y-r*0.5),control:CGPoint(x:x-len*0.30*dir,y:y-r*0.85))
                            ctx.stroke(tail,with:.linearGradient(Gradient(colors:[.clear,.white.opacity(a*0.16),.clear]),startPoint:CGPoint(x:x-len*1.55*dir,y:y+r*0.55),endPoint:CGPoint(x:x+len*0.9*dir,y:y-r*0.5)),style:StrokeStyle(lineWidth:max(0.5,r*0.05),lineCap:.round))
                        case .ice:
                            // No.026-D: a translucent faceted body under the six rays, with one
                            // polished gloss edge and a twinkling specular star, so the crystal has
                            // depth and a wet shine instead of six flat cyan lines.
                            var hexBody=Path()
                            for i in 0..<6 {
                                let angle=Double(i)*Double.pi/3+p.spin
                                let vx=x+CGFloat(cos(angle))*r*0.46, vy=y+CGFloat(sin(angle))*r*0.46
                                if i == 0 {hexBody.move(to:CGPoint(x:vx,y:vy))} else {hexBody.addLine(to:CGPoint(x:vx,y:vy))}
                            }
                            hexBody.closeSubpath()
                            ctx.fill(hexBody,with:.radialGradient(Gradient(colors:[Color(red:0.58,green:0.88,blue:1.0).opacity(a*0.30),Color(red:0.06,green:0.34,blue:0.86).opacity(a*0.12),.clear]),center:center,startRadius:0,endRadius:r*0.55))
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
                            ctx.stroke(path,with:.color(.cyan.opacity(a)),lineWidth:max(1,r*0.14)); ctx.stroke(path,with:.color(.white.opacity(a)),lineWidth:max(0.5,r*0.045))
                            let glossAngle=p.spin+2.1
                            let gloss=Double(max(0,sin(p.age*3.1+p.seed)))
                            if gloss > 0.05 {
                                var shine=Path()
                                shine.move(to:CGPoint(x:x+CGFloat(cos(glossAngle))*r*0.10,y:y+CGFloat(sin(glossAngle))*r*0.10))
                                shine.addLine(to:CGPoint(x:x+CGFloat(cos(glossAngle))*r*0.44,y:y+CGFloat(sin(glossAngle))*r*0.44))
                                ctx.stroke(shine,with:.color(.white.opacity(a*0.58*gloss)),style:StrokeStyle(lineWidth:max(0.5,r*0.06),lineCap:.round))
                            }
                            let glint=CGFloat(0.45+0.55*abs(sin(p.age*6+p.seed)))
                            ctx.fill(Path(ellipseIn:CGRect(x:x-r*0.12,y:y-r*0.12,width:r*0.24,height:r*0.24)),with:.color(.white.opacity(a*Double(glint))))
                            let twinkle=Double(max(0,sin(p.age*3.4+p.seed*1.7)))
                            if twinkle > 0.72 {
                                let s=r*CGFloat((twinkle-0.72)/0.28)*0.44
                                var star=Path()
                                star.move(to:CGPoint(x:x-s,y:y)); star.addLine(to:CGPoint(x:x,y:y-s*0.28)); star.addLine(to:CGPoint(x:x+s,y:y)); star.addLine(to:CGPoint(x:x,y:y+s*0.28)); star.closeSubpath()
                                ctx.fill(star,with:.color(.white.opacity(a*0.9)))
                            }
                        case .water:
                            // No.026-D: the drop stretches with its fall speed, keeps a clear body and
                            // a thin bright rim on the leading edge, so it reads as liquid.
                            let stretch=CGFloat(min(0.38,max(0,abs(p.vy)/1100)))
                            let dw=r*CGFloat(0.95-0.16*stretch), dh=r*CGFloat(1+0.40*stretch)
                            var drop=Path()
                            drop.move(to:CGPoint(x:x,y:y-dh))
                            drop.addQuadCurve(to:CGPoint(x:x,y:y+dh),control:CGPoint(x:x-dw*1.15,y:y+dh*0.7))
                            drop.addQuadCurve(to:CGPoint(x:x,y:y-dh),control:CGPoint(x:x+dw*1.15,y:y+dh*0.7))
                            drop.closeSubpath()
                            ctx.fill(drop,with:.radialGradient(Gradient(colors:[.white.opacity(a*0.78),.cyan.opacity(a*0.62),.blue.opacity(a*0.18)]),center:CGPoint(x:x-dw*0.2,y:y-dh*0.35),startRadius:0,endRadius:dh*1.3))
                            var wetRim=Path()
                            wetRim.addArc(center:CGPoint(x:x,y:y+dh*0.12),radius:dh*0.62,startAngle:.degrees(200),endAngle:.degrees(340),clockwise:false)
                            ctx.stroke(wetRim,with:.color(Color(red:0.84,green:1,blue:1).opacity(a*0.42)),style:StrokeStyle(lineWidth:max(0.5,dw*0.10),lineCap:.round))
                            // A small specular crescent gives the drop a curved wet surface.
                            var shine=Path(); shine.move(to:CGPoint(x:x-dw*0.16,y:y-dh*0.54)); shine.addQuadCurve(to:CGPoint(x:x-dw*0.36,y:y+dh*0.15),control:CGPoint(x:x-dw*0.49,y:y-dh*0.1))
                            ctx.stroke(shine,with:.color(.white.opacity(a*0.78)),style:StrokeStyle(lineWidth:max(0.6,dw*0.075),lineCap:.round))
                            ctx.fill(Path(ellipseIn:CGRect(x:x+dw*0.10,y:y+dh*0.40,width:dw*0.26,height:dw*0.20)),with:.color(.white.opacity(a*0.28)))
                        case .petals:
                            var local=ctx; local.translateBy(x:x,y:y); local.rotate(by:.radians(p.spin+f*5))
                            let w=r*CGFloat(0.20+0.34*abs(cos(p.age*5+p.seed)))
                            let warm=0.5+0.5*sin(p.seed)
                            var petal=Path()
                            petal.move(to:CGPoint(x:0,y:r))
                            petal.addQuadCurve(to:CGPoint(x:0,y:-r*0.78),control:CGPoint(x:-w*1.8,y:-r*0.8))
                            petal.addQuadCurve(to:CGPoint(x:0,y:r),control:CGPoint(x:w*1.8,y:-r*0.8))
                            petal.closeSubpath()
                            local.fill(petal,with:.linearGradient(Gradient(colors:[Color(red:1,green:0.92+0.05*warm,blue:0.95).opacity(a),.pink.opacity(a*0.90),.red.opacity(a*0.62)]),startPoint:CGPoint(x:-w,y:-r),endPoint:CGPoint(x:w,y:r)))
                            // No.026-D: one half folds away from the light, and the rim darkens with it.
                            var fold=Path()
                            fold.move(to:CGPoint(x:0,y:r*0.94))
                            fold.addQuadCurve(to:CGPoint(x:0,y:-r*0.64),control:CGPoint(x:w*0.95,y:0))
                            fold.addQuadCurve(to:CGPoint(x:0,y:r*0.94),control:CGPoint(x:w*0.32,y:r*0.12))
                            fold.closeSubpath()
                            local.fill(fold,with:.linearGradient(Gradient(colors:[Color(red:0.74,green:0.10,blue:0.32).opacity(a*0.42),Color(red:0.52,green:0.02,blue:0.20).opacity(a*0.20)]),startPoint:CGPoint(x:0,y:r),endPoint:CGPoint(x:w,y:-r*0.6)))
                            local.stroke(petal,with:.color(Color(red:0.60,green:0.04,blue:0.22).opacity(a*0.32)),lineWidth:max(0.5,r*0.035))
                            var vein=Path(); vein.move(to:CGPoint(x:0,y:r*0.78)); vein.addQuadCurve(to:CGPoint(x:0,y:-r*0.55),control:CGPoint(x:w*0.18,y:0))
                            local.stroke(vein,with:.color(.white.opacity(a*0.35)),lineWidth:max(0.5,r*0.045))
                            var sideVein=Path(); sideVein.move(to:CGPoint(x:0,y:r*0.30)); sideVein.addQuadCurve(to:CGPoint(x:w*0.62,y:-r*0.34),control:CGPoint(x:w*0.30,y:-r*0.02))
                            local.stroke(sideVein,with:.color(Color(red:1,green:0.80,blue:0.88).opacity(a*0.22)),lineWidth:max(0.4,r*0.030))
                        }
                    }
                    // No.024: the cast is anchored where it leaves the creature. A short ignition
                    // cone (three puffs along the exit direction for fire, a bright orb for the
                    // other five) keeps the plume connected to the mouth at every breath level.
                    if power > 0.05, let origin=castOrigin {
                        var layer=ctx
                        layer.blendMode = .plusLighter
                        let directional = castAxis != nil
                        // No.046: 口先ノズル — a directional fire cone is drawn at coneScale and grows
                        // from narrow (coneWidthRoot) at the lips to wide downstream, so the
                        // ignition sits in front of the mouth instead of covering the face.
                        let fireNozzle = effect == .fire && directional
                        let s=CGFloat(min(size.width,size.height))*0.042*(0.55+0.85*CGFloat(power))*(effect == .fire ? flame : 1)*(fireNozzle ? CGFloat(FireNozzle.coneScale) : 1)*CGFloat(MagicVfxCore.sizeScale(vfxScale))
                        // No.044: the ignition orb follows 魔法の大きさ for the other five spells too.
                        let cone=s*CGFloat(SpellStyle.nonFireScale(level: flameSize, effect: Magic.allCases.firstIndex(of: effect) ?? 0))
                        if effect == .fire, let puff=MagicSprites.firePuff(3.1) {
                            var layer = layer
                            if let d = castAxis {
                                layer.translateBy(x:origin.x,y:origin.y)
                                layer.rotate(by:.radians(Double(atan2(d.y,d.x)) + .pi/2))
                                layer.translateBy(x:-origin.x,y:-origin.y)
                            }
                            for k in 0..<3 {
                                let kd=CGFloat(k)
                                layer.opacity = 0.92-0.24*Double(kd)
                                let w = fireNozzle ? s*CGFloat(FireNozzle.coneWidthRoot + FireNozzle.coneWidthStep*Double(k)) : s*(1.0+0.5*kd)
                                let h = fireNozzle ? s*CGFloat(FireNozzle.coneHeightBase + FireNozzle.coneHeightStep*Double(k)) : s*(1.55+0.75*kd)
                                // No.043: with a cast direction the sprite's "up" maps to the aim, so
                                // y = origin.y - h seats the white-hot base at the mouth tip (origin) and the
                                // tongues leave the lips forward; the old centred rect spread ~0.5h of flame
                                // behind the origin, over the face. A free aim point (no creature) keeps the
                                // centred rect around the point.
                                let top = directional ? origin.y-h-kd*s*0.42 : origin.y-h*0.52-kd*s*0.42
                                layer.draw(Image(decorative:puff,scale:1),in:CGRect(x:origin.x-w/2,y:top,width:w,height:h))
                            }
                        }
                        if let image=MagicSprites.glow(effect) {
                            // No.026-D: the ignition orb follows the material too, so a bubble or a
                            // water drop does not get the flame's full white flash at the mouth.
                            layer.opacity = effect == .fire ? 0.55 : (effect == .ice ? 0.40 : (effect == .bubble || effect == .water ? 0.24 : 0.30))
                            layer.draw(Image(decorative:image,scale:1),in:CGRect(x:origin.x-cone*1.7,y:origin.y-cone*1.7,width:cone*3.4,height:cone*3.4))
                        }
                    }
    }
    var body: some View {
        GeometryReader { geo in
            let active = autoMode || power>0.025 || !particles.isEmpty || creature != 0 || custom3D || capture.media.busy
            let info = ProcessInfo.processInfo
            // No.025: a creature that is only standing there is drawn by SceneKit; the magic
            // canvas does not need 60 fps until something is actually cast (or captured).
            let moving = autoMode || power>0.025 || !particles.isEmpty || capture.media.busy
            let highRate = moving && !batchRequested && !capture.media.busy && !info.isLowPowerModeEnabled && (info.thermalState == .nominal || info.thermalState == .fair) && UIScreen.main.maximumFramesPerSecond >= 60
            TimelineView(.animation(minimumInterval:active ? (highRate ? 1.0/60 : 1.0/30) : 0.10,paused:phase != .active)) { timeline in
                Canvas { ctx,size in draw(ctx,size:size,now:timeline.date,gpuPreview: !batchRequested && _isDebugAssertConfiguration() && ProcessInfo.processInfo.environment["BLOW_MAGIC_GPU"] == "1" && (highRate || labFixture) && !capture.media.busy,batch:batchFrame) }.onChange(of:timeline.date) { date in
                    step(date,size:geo.size)
                    let frame=renderBatch(size:geo.size)
                    batchFrame=frame
                    let now=ProcessInfo.processInfo.systemUptime
                    if phase == .active,capture.cameraStatus.isEmpty,capture.media.wantsFrame(now),let buffer=capture.cameraBuffer(),geo.size.width>0,geo.size.height>0 {
                        // No.034: the overlay layers are rendered only for a frame the encoder took,
                        // straight at the output's own pixel size. The old path drew the 3D scene and
                        // the magic layer into a screen-scale UIGraphics bitmap that was then
                        // shrunk to 432x960 on the encode queue.
                        capture.media.ingest(buffer:buffer,viewSize:geo.size,now:now){ outSize in
                            var layers:[CGImage]=[]
                            if (creature != 0 || custom3D), let scene=stage.snapshot(size:outSize), let layer=scene.cgImage { layers.append(layer) }
                            // Nothing on the magic canvas at rest: skip the SwiftUI renderer entirely.
                            let empty=power <= 0.025 && particles.isEmpty && customImage == nil && (creature == 0 || stage.ready)
                            if !empty {
                                let renderer=ImageRenderer(content:Canvas { ctx,size in draw(ctx,size:size,now:date,batch:frame) }.frame(width:geo.size.width,height:geo.size.height))
                                renderer.scale=max(1,outSize.width/geo.size.width)
                                if let canvas=renderer.cgImage { layers.append(canvas) }
                            }
                            return layers
                        }
                    }
                }
                .onChange(of:creature) { _ in particles.removeAll(); batchFrame=nil; emissionCarry=0; lastShot = -10; afterglow = 0; castOrigin=nil }
                .onChange(of:phase) { value in if value != .active { stage.setPower(0); particles.removeAll(); batchFrame=nil; batchRenderer=nil; batchAttempted=false; batchFailed=false; last=nil; emissionCarry=0; lastShot = -10; afterglow=0; castOrigin=nil } }
            }
        }
    }
}


// No.024: one panel finish for the live HUD — a blurred material with a hairline highlight, so
// the controls sit on the camera image instead of on flat black rectangles.
struct GlassPanel: ViewModifier {
    var radius: CGFloat = 20
    func body(content: Content) -> some View {
        content
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
                .stroke(LinearGradient(colors: [Color.white.opacity(0.30), Color.white.opacity(0.06)],
                                      startPoint: .top, endPoint: .bottom), lineWidth: 1))
            .shadow(color: .black.opacity(0.38), radius: 18, y: 8)
    }
}

extension View {
    func glassPanel(_ radius: CGFloat = 20) -> some View { modifier(GlassPanel(radius: radius)) }
}

// No.045: lighter glass for the settings panels (full + essential) on LIVE MAGIC and AR MAGIC.
// The same blurred material and hairline rim as `GlassPanel`, but drawn at
// `SettingsPanelLayout.glassOpacity` with a softer shadow, so the creature and the cast behind
// the panel stay visible while 魔法の迫力 / 魔法の大きさ / モデル調整 are dragged
// (「設定画面のせいで、魔法の設定具合がわからない」).
struct SettingsGlassPanel: ViewModifier {
    var radius: CGFloat = CGFloat(SettingsPanelLayout.cornerRadius)
    func body(content: Content) -> some View {
        content
            .background(RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(.ultraThinMaterial)
                .opacity(SettingsPanelLayout.glassOpacity))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
                .stroke(LinearGradient(colors: [Color.white.opacity(0.30), Color.white.opacity(0.06)],
                                      startPoint: .top, endPoint: .bottom), lineWidth: 1))
            .shadow(color: .black.opacity(0.22), radius: 12, y: 4)
    }
}

extension View {
    func settingsGlassPanel(_ radius: CGFloat = CGFloat(SettingsPanelLayout.cornerRadius)) -> some View {
        modifier(SettingsGlassPanel(radius: radius))
    }
}

/// No.045: 👀 viewing-mode (displayMode == 2) mini controls beside the eye button.
/// 「👀だけの待機にした時に、近くに魔法ボタンと、写真、動画撮影のボタンが小さくあった方が良いです。」
/// One compact row of round 40 pt buttons directly beside the 44 pt eye button:
///   ① 魔法 — long press casts while held, a short tap keeps the cast on for
///     `EyeModeControls.tapCastSeconds`;  ② 写真 — saves a still;  ③ 動画 — starts / stops a recording,
///     filled red with a white stop square and glow while recording.
/// These SwiftUI buttons are not part of any capture: LIVE composites the camera buffer, the 3D
/// snapshot and the magic canvas only, and AR captures `ARSCNView.snapshot()` — never the overlay.
struct ViewingModeControls: View {
    @Binding var held: Bool
    let castEnabled: Bool
    let cameraReady: Bool
    let recording: Bool
    let busy: Bool
    let onPhoto: () -> Void
    let onVideo: () -> Void
    @GestureState private var pressing = false
    @State private var isDown = false
    @State private var pressStart: Double = 0
    @State private var releaseWork: DispatchWorkItem?
    private let side = CGFloat(EyeModeControls.buttonSize)
    private var castLit: Bool { isDown || pressing }

    var body: some View {
        HStack(spacing: CGFloat(EyeModeControls.spacing)) {
            castButton
            photoButton
            videoButton
        }
    }

    /// ① 魔法: 長押しで発射、タップでも `tapCastSeconds` だけ発射が続く。
    private var castButton: some View {
        Image(systemName: "sparkles")
            .font(.system(size: 17, weight: .semibold))
            .frame(width: side, height: side)
            .background(.black.opacity(0.72), in: Circle())
            .overlay(Circle().stroke(castLit ? Color.orange : Color.white.opacity(0.16), lineWidth: castLit ? 2 : 1))
            .shadow(color: Color.orange.opacity(castLit ? 0.55 : 0), radius: 8)
            .opacity(castEnabled ? 1 : 0.45)
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0).updating($pressing) { _, state, _ in state = true }, including: castEnabled ? .all : .none)
            .onChange(of: pressing) { down in handlePress(down) }
            .onDisappear { releaseWork?.cancel(); releaseWork = nil; if isDown { isDown = false; held = false } }
            .accessibilityLabel(tr("魔法を放つ"))
            .accessibilityAddTraits(.isButton)
    }

    /// ② 写真: 小さな丸ボタンで静止画を保存。
    private var photoButton: some View {
        Button { onPhoto() } label: {
            Image(systemName: "camera.fill")
                .font(.system(size: 16, weight: .semibold))
                .frame(width: side, height: side)
                .background(.black.opacity(0.72), in: Circle())
                .overlay(Circle().stroke(Color.white.opacity(0.16), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(busy || !cameraReady)
        .opacity(cameraReady && !busy ? 1 : 0.45)
        .accessibilityLabel(tr("写真"))
    }

    /// ③ 動画: 開始 / 停止。録画中は赤く点灯する。
    private var videoButton: some View {
        Button { onVideo() } label: {
            Image(systemName: recording ? "stop.fill" : "record.circle")
                .font(.system(size: 17, weight: .semibold))
                .frame(width: side, height: side)
                .foregroundStyle(.white)
                .background(recording ? Color.red : Color.black.opacity(0.72), in: Circle())
                .overlay(Circle().stroke(recording ? Color.white.opacity(0.95) : Color.white.opacity(0.16), lineWidth: recording ? 2 : 1))
                .shadow(color: Color.red.opacity(recording ? 0.8 : 0), radius: CGFloat(EyeModeControls.recordGlowRadius))
                .scaleEffect(recording ? 1.06 : 1)
                .animation(.easeOut(duration: 0.15), value: recording)
        }
        .buttonStyle(.plain)
        .disabled(!recording && (busy || !cameraReady || !MagicEditionAccess.video))
        .opacity(recording || (cameraReady && !busy) ? 1 : 0.45)
        .accessibilityLabel(recording ? tr("録画停止") : tr("動画"))
    }

    private func handlePress(_ down: Bool) {
        guard down != isDown else { return }
        isDown = down
        let now = ProcessInfo.processInfo.systemUptime
        releaseWork?.cancel(); releaseWork = nil
        if down {
            pressStart = now
            if castEnabled { held = true }
        } else if castEnabled {
            let remain = EyeModeControls.tapCastSeconds - (now - pressStart)
            if remain > 0 {
                let work = DispatchWorkItem { held = false }
                releaseWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + remain, execute: work)
            } else {
                held = false
            }
        } else {
            held = false
        }
    }
}

extension Magic {
    /// The colour a cast of this magic puts on screen; the HUD uses it for the selected tile and
    /// its shadow, so the control matches what the breath actually draws.
    var accent: Color {
        switch self {
        case .wind: return .cyan
        case .bubble: return .mint
        case .fire: return .orange
        case .ice: return .blue
        case .water: return .teal
        case .petals: return .pink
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
            .background(LinearGradient(colors: enabled ? (held ? [Color.orange, Color.red] : [Color.indigo, Color.purple]) : [Color.gray.opacity(0.55), Color.gray.opacity(0.35)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.white.opacity(held ? 0.55 : 0.22), lineWidth: 1))
            .shadow(color: (held ? Color.orange : Color.indigo).opacity(held ? 0.55 : 0.30), radius: held ? 18 : 8, y: held ? 6 : 3)
            .scaleEffect(held ? 1.015 : 1)
            .animation(.easeOut(duration: 0.15), value: held)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance:0).updating($pressing){_,state,_ in state=true},including:enabled ? .all:.none)
            .onChange(of:pressing){held=$0 && enabled}
            .onChange(of:enabled){if !$0{held=false}}
            .onDisappear{held=false}
            .accessibilityAddTraits(.isButton)
    }
}

// MARK: - No.025 flame size

/// How large the flame is drawn, as one shared table: iOS and Android read the same numbers and
/// `tests/no025_contract.py` fails if either side drifts.
///
/// The dragon keeps the No.024 plume at 標準 — that is the thickness the user asked to keep. The
/// T-Rex carries a 1.80 base, so even 小 is wider than the dragon's 標準 and 標準 is the
/// big, thick flame asked for on the device (its head is small in the frame, and the release read
/// as a candle). 大/小 stay inside the range that still passes the emitters.
enum FlameStyle {
    /// Stored value for "no explicit choice": the default for the creature in play.
    static let auto = -1
    static let steps: [Double] = [0.80, 1.00, 1.30]          // 小・標準・大
    static let bases: [Double] = [1.00, 1.00, 1.80]          // none, dragon, T-Rex
    static func enabled(_ level: Int) -> Int { level == 0 || level == 2 ? level : 1 }
    /// The level actually in force, so the picker shows what is being drawn. Automatic means 標準
    /// for both creatures; the T-Rex is larger only because of its base.
    static func shown(_ level: Int) -> Int { level == auto ? 1 : enabled(level) }
    static func scale(level: Int, creature: Int) -> Double {
        let base = creature >= 0 && creature < bases.count ? bases[creature] : 1.0
        return steps[shown(level)] * base
    }
}

// MARK: - No.024 cached particle sprites

/// Derived from the No.024 audit: the shipping canvas allocated a `Gradient` per particle per
/// frame and filled it with up to seven gradient ellipses, which is both why the release flame
/// read as a column of separate orange blobs and why a cast was expensive on the CPU. These
/// images are rendered once with CoreGraphics from deterministic value noise (nothing to ship,
/// nothing to download) and drawn as textured quads, so a puff keeps a torn organic silhouette
/// at one draw call.
enum MagicSprites {
    static let tile: CGFloat = 128
    private static let puffs: [CGImage] = (0..<3).compactMap { renderFirePuff(seed: Double($0)*3.7+0.4) }
    private static let glows: [CGImage?] = [
        renderGlow(0.55,0.88,1.00,0.42), renderGlow(0.70,0.92,1.00,0.40), renderGlow(1.00,0.56,0.16,0.50),
        renderGlow(0.42,0.84,1.00,0.46), renderGlow(0.22,0.62,1.00,0.46), renderGlow(1.00,0.46,0.70,0.42),
    ]
    static let smoke: CGImage? = renderSmoke()

    static func firePuff(_ seed: Double) -> CGImage? {
        guard !puffs.isEmpty else { return nil }
        let index = Int((abs(seed)*97).rounded(.down)) % puffs.count
        return puffs[index]
    }

    static func glow(_ kind: Magic) -> CGImage? {
        let index = Magic.allCases.firstIndex(of: kind) ?? 0
        return index < glows.count ? glows[index] : nil
    }

    // ------------------------------------------------------------------ noise

    private static func hash(_ x: Double, _ y: Double) -> Double {
        let v = sin(x*127.1+y*311.7)*43758.5453
        return v-floor(v)
    }

    private static func noise(_ x: Double, _ y: Double) -> Double {
        let ix=floor(x), iy=floor(y), fx=x-ix, fy=y-iy
        let ux=fx*fx*(3-2*fx), uy=fy*fy*(3-2*fy)
        let a=hash(ix,iy), b=hash(ix+1,iy), c=hash(ix,iy+1), d=hash(ix+1,iy+1)
        return (a*(1-ux)+b*ux)*(1-uy)+(c*(1-ux)+d*ux)*uy
    }

    private static func fbm(_ x: Double, _ y: Double) -> Double {
        0.56*noise(x,y)+0.28*noise(x*2.03+5.1,y*2.03+1.7)+0.16*noise(x*4.11+2.3,y*4.11+9.2)
    }

    // ------------------------------------------------------------------ pixels

    /// One 128 px RGBA image from a per-pixel function `(px, py) -> (r, g, b, a)`, with px/py in
    /// -0.5...0.5 and y pointing up. A per-pixel build keeps the three platforms on the same maths
    /// instead of on whatever a platform's drawing API happens to do.
    private static func makeImage(_ pixel: (Double, Double) -> (Double, Double, Double, Double)) -> CGImage? {
        let n = Int(tile)
        var bytes = [UInt8](repeating: 0, count: n*n*4)
        for y in 0..<n {
            for x in 0..<n {
                let px = (Double(x)+0.5-Double(n)/2)/Double(n)
                let py = (Double(n)/2-Double(y)-0.5)/Double(n)
                let (r,g,b,a) = pixel(px,py)
                let alpha = max(0,min(1,a))
                let i = (y*n+x)*4
                bytes[i]   = UInt8((max(0,min(1,r*a))*255).rounded())
                bytes[i+1] = UInt8((max(0,min(1,g*a))*255).rounded())
                bytes[i+2] = UInt8((max(0,min(1,b*a))*255).rounded())
                bytes[i+3] = UInt8((alpha*255).rounded())
            }
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: n, height: n, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: n*4,
                       space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    /// A single flame puff: a torn, soft-bodied tongue with a white-hot base, amber body and a
    /// smoke-dark tip. Alpha is intensity (it is drawn additively), not a solid silhouette, so
    /// overlapping puffs build one plume instead of a stack of discs.
    private static func renderFirePuff(seed: Double) -> CGImage? {
        makeImage { px, py in
            let angle = atan2(py,px)
            let ca = cos(angle), sa = sin(angle)
            let taper = 1.0-0.34*max(0,sa)                       // narrower toward the tip
            let lump = 0.78+0.44*fbm(ca*2.3+seed*3.1,sa*2.3+seed*1.7)
            let tear = 1.0+0.34*max(0,sa)*fbm(ca*5.1+seed*7.3,sa*5.1+seed*2.9)
            let rx = 0.26*taper*lump*tear
            let ry = 0.41*lump*(1.0+0.12*max(0,sa))
            let dy = py/max(ry,0.0001), dx = px/max(rx,0.0001)
            let norm = sqrt(dx*dx+dy*dy)
            let v = min(1,max(0,(py+0.41)/0.82))                 // 0 base, 1 tip
            let edge = pow(max(0,min(1,(1.02-norm)/0.62)),1.25)
            let mottle = 0.55+0.45*fbm(px*5.5+seed*2.3,py*5.5+seed*1.9)
            let fade = max(0,min(1,(1.02-v)/0.42))
            let alpha = edge*mottle*fade*0.92
            // Vertical heat ramp: white base, amber, orange, smoke-dark tip.
            let heat: (Double,Double,Double)
            if v < 0.30 {
                // No.043: this band used to run the red channel 1.0 → 0.0 while green stayed
                // 0.86-0.99, so the bottom of every puff was a fluorescent green (0.0, 0.86, 0.46)
                // — the "radioactive" green glow around the flame, worst in AR where the additive
                // sprites stack in mid-tones. Keep red at 1.0 like the amber band above it.
                let t=v/0.30
                heat=(1.0, 0.99+(0.86-0.99)*t, 0.94+(0.46-0.94)*t)
            } else if v < 0.62 {
                let t=(v-0.30)/0.32
                heat=(1.0, 0.86+(0.48-0.86)*t, 0.46+(0.09-0.46)*t)
            } else {
                let t=(v-0.62)/0.38
                heat=(1.0+(0.62-1.0)*t, 0.48+(0.16-0.48)*t, 0.09+(0.04-0.09)*t)
            }
            let coreR = sqrt((px*1.35)*(px*1.35)+(py+0.17)*(py+0.17))
            let core = pow(max(0,min(1,1.0-coreR/0.24)),2.2)
            let r=heat.0*(1-core)+1.00*core, g=heat.1*(1-core)+0.90*core, b=heat.2*(1-core)+0.58*core
            return (r,g,b,alpha)
        }
    }

    private static func renderGlow(_ red: Double, _ green: Double, _ blue: Double, _ core: Double) -> CGImage? {
        makeImage { px, py in
            let t = min(1,sqrt(px*px+py*py)/0.5)
            let a = core*pow(1-t,2.2)
            return (red,green,blue,a)
        }
    }

    /// Lumpy soot: seven offset soft discs, no opaque core. Drawn without the additive blend.
    private static func renderSmoke() -> CGImage? {
        makeImage { px, py in
            var a = 0.0
            for k in 0..<7 {
                let angle = Double(k)*0.9
                let cx = cos(angle)*(0.10+0.06*Double(k%3))
                let cy = sin(angle)*(0.10+0.05*Double(k%2))
                let radius = 0.16+0.03*Double(k%3)
                let dx=px-cx, dy=py-cy
                let d = sqrt(dx*dx+dy*dy)/radius
                a += 0.16*max(0,min(1,1-d))
            }
            return (0.40,0.40,0.40,min(1,a))
        }
    }
}
