"""No.045 source contract: AR MAGIC!! — Build 29.

Device feedback on Build 28 (2026-12-25, two screen recordings + IMG_5234):
1. 吐息延長 (「自動モードにした時の魔法出してる秒数をもう少しだけ長くしてください、短過ぎ」):
   the 0.95 s auto exhale was too short. AutoShowCore now exhales 1.75 s for 3秒ごと and 2.45 s
   for 5秒ごと, keeps the head aimed through the whole plume (settle over the last 0.55 s) and
   keeps the natural look-around gap before the next windup (0.70 s / 2.00 s). Intervals stay
   3 s / 5 s, fireLead 0.55 s, castLevel 0.82, 手動 timing still never auto-fires.
2. コンパクト半透明パネル (「設定画面のせいで、魔法の設定具合がわからない」):
   the full settings panel on LIVE and AR is capped at 40% of the screen height (was 58% / 62%),
   so the creature, mouth tip and spell stay visible while 魔法の迫力 / 魔法の大きさ / モデル調整
   are dragged (scrollable), and its blurred glass is drawn at 70% opacity (still readable).
3. 👀近くの小ボタン (「👀だけの待機にした時に、近くに魔法ボタンと、写真、動画撮影のボタンが
   小さくあった方が良いです」):
   in viewing mode (displayMode == 2) a compact row of round 40 pt buttons sits beside the eye
   button on LIVE and AR: ① 魔法 (long press / tap keeps casting 0.8 s), ② 写真, ③ 動画 (start /
   stop; red filled with a white stop square and glow while recording). The buttons are SwiftUI
   siblings of the camera / AR view, never part of a photo or video frame.
4. Regressions kept: No.040 fire guard, No.041 AR post-placement UI + hand control, No.042/0824191
   direction + fallback, No.043 mouth tip + natural fire palette, No.044 bold モデル調整 header /
   自動モード / 魔法の大きさ, T-set 🌐 言語 (Language), 12-language labels, Build 29 bump.
"""
import json
import sys
from pathlib import Path

root = Path(__file__).resolve().parents[1]
ios = root / 'ios/BlowMagic'
android = root / 'android/app/src/main/java/jp/signlink/blowmagic'

core = (ios / 'MagicVfxCore.swift').read_text()
magic = (ios / 'MagicScreen.swift').read_text()
ar = (ios / 'ARPlacement.swift').read_text()
capture = (ios / 'Capture.swift').read_text()
app = (ios / 'BlowMagicApp.swift').read_text()
kotlin = (android / 'MainActivity.kt').read_text()
catalog = json.loads((root / 'localization/catalog.json').read_text())
run_no007 = (root / 'tests/run-no007.sh').read_text()
vfx_test = (root / 'tests/vfx/main.swift').read_text()
project = (root / 'ios/project.yml').read_text()
pbx = (root / 'ios/BlowMagic.xcodeproj/project.pbxproj').read_text()

checks = {
    # ---------------------------------------------------------------- 1. longer auto exhale
    'AutoShowCore: exhale 1.75 s (3秒ごと) / 2.45 s (5秒ごと) with a per-timing burstDuration':
        'static let burstSeconds: Double = 1.75' in core
        and 'static let burstSecondsLong: Double = 2.45' in core
        and 'static let settleSeconds: Double = 0.55' in core
        and 'static func burstDuration(timing raw: Int) -> Double {\n        timing(raw) == 5 ? burstSecondsLong : burstSeconds\n    }' in core
        and 'let burst = burstDuration(timing: rawTiming)' in core
        and 'let settleStart = max(strikeSeconds + holdSeconds, burst - settleSeconds)' in core
        and 'let settle = smoothstep(settleStart, burst, u)' in core
        and '* (1 - smoothstep(burst - 0.30, burst, u))' in core,
    'AutoShowCore keeps the cycle contract: 0.55 lead / 0.55 windup / 0.82 cast level / 3・5 s options':
        'static let fireLead: Double = 0.55' in core
        and 'static let windupSeconds: Double = 0.55' in core
        and 'static let castLevel: Double = 0.82' in core
        and 'static let timingOptions: [Int] = [0, 3, 5]' in core
        and 'let windStart = period - windupSeconds' in core
        and 'cue.power = castLevel * smoothstep(0, attackSeconds, u)' in core,
    'AutoShowCore no longer carries the 0.95 s Build 28 burst constant':
        'static let burstSeconds: Double = 0.95' not in core,
    'tests/vfx measure the longer exhale (3秒ごと 1.70–1.85 s, 5秒ごと 2.35–2.60 s) and continuity':
        all(tok in vfx_test for tok in (
            'AutoShowCore.burstSeconds == 1.75', 'AutoShowCore.burstSecondsLong == 2.45',
            'AutoShowCore.burstDuration(timing: 3) == 1.75', 'AutoShowCore.burstDuration(timing: 5) == 2.45',
            'func exhaleStats(timing: Int)', 'e3.burst >= 1.70 && e3.burst <= 1.85',
            'e5.burst >= 2.35 && e5.burst <= 2.60', 'e3.gap >= 0.5 && e5.gap >= 1.5',
            'head keeps aiming through the whole long exhale',
            '5秒ごと cycle is continuous (wrap included)')),
    'LIVE and AR still drive the auto cue from AutoShowCore.cue (no per-screen timing copy)':
        'let cue = autoMode ? AutoShowCore.cue(time: nowT - autoStart, fireTime: nowT - autoFireStart, timing: autoTiming) : AutoShowCore.Cue()' in magic
        and 'let autoCue = parent.autoMode ? AutoShowCore.cue(time: now-autoStart, fireTime: now-autoFireStart, timing: parent.autoTiming) : AutoShowCore.Cue()' in ar
        and 'AutoShowCore.cue' in magic and 'AutoShowCore.cue' in ar,

    # ---------------------------------------------------------------- 2. compact translucent panel
    'SettingsPanelLayout: 0.40 height cap (was 0.58 LIVE / 0.62 AR), 0.70 glass, 18 pt radius':
        'enum SettingsPanelLayout {' in core
        and 'static let maxHeightFactor: Double = 0.40' in core
        and 'static let previousLiveHeightFactor: Double = 0.58' in core
        and 'static let previousARHeightFactor: Double = 0.62' in core
        and 'static let glassOpacity: Double = 0.70' in core
        and 'static let cornerRadius: Double = 18' in core
        and 'static func maxHeight(screenHeight: Double) -> Double' in core
        and 'static var clearShare: Double { 1 - maxHeightFactor }' in core,
    'tests/vfx unit-test the panel cap / glass opacity and the eye-mode button size':
        all(tok in vfx_test for tok in (
            'SettingsPanelLayout.maxHeightFactor == 0.40',
            'SettingsPanelLayout.maxHeight(screenHeight: 852) - 340.8',
            'SettingsPanelLayout.glassOpacity >= 0.6 && SettingsPanelLayout.glassOpacity <= 0.8',
            'EyeModeControls.buttonSize == 40', 'EyeModeControls.tapCastSeconds == 0.8')),
    'LIVE full panel is capped by SettingsPanelLayout.maxHeightFactor and uses the lighter glass':
        'frame(maxHeight: UIScreen.main.bounds.height*CGFloat(SettingsPanelLayout.maxHeightFactor))' in magic
        and '.fixedSize(horizontal:false,vertical:true).settingsGlassPanel(CGFloat(SettingsPanelLayout.cornerRadius))' in magic
        and 'UIScreen.main.bounds.height*0.58' not in magic,
    'AR full panel is capped by the same height factor and uses the lighter glass':
        'frame(maxHeight:UIScreen.main.bounds.height*CGFloat(SettingsPanelLayout.maxHeightFactor))' in ar
        and '.fixedSize(horizontal:false,vertical:true).settingsGlassPanel(16)' in ar
        and 'UIScreen.main.bounds.height*0.62' not in ar,
    'the essential panels on both modes use the same lighter glass':
        magic.count('.padding(10).settingsGlassPanel(16)') == 1
        and ar.count('.padding(10).settingsGlassPanel(16)') == 1,
    'SettingsGlassPanel is blurred material drawn at glassOpacity with the hairline rim and soft shadow':
        'struct SettingsGlassPanel: ViewModifier' in magic
        and '.fill(.ultraThinMaterial)' in magic
        and '.opacity(SettingsPanelLayout.glassOpacity)' in magic
        and 'func settingsGlassPanel(_ radius: CGFloat = CGFloat(SettingsPanelLayout.cornerRadius)) -> some View' in magic
        and '.stroke(LinearGradient(colors: [Color.white.opacity(0.30), Color.white.opacity(0.06)]' in magic
        and '.shadow(color: .black.opacity(0.22), radius: 12, y: 4)' in magic,
    'the full panels stay scrollable so the key controls remain reachable under the cap':
        magic.count('ScrollView { VStack(spacing:10) {') == 1
        and ar.count('ScrollView { VStack(spacing:8) {') == 1,
    'LIVE keeps 魔法の大きさ / 魔法の迫力 / モデル調整 inside the capped full panel':
        all(tok in magic for tok in ('flamePicker', 'VfxPowerControl(value:$vfxPower, compact:false)',
                                      'DisclosureGroup(tr("モデル調整"),isExpanded:$modelPanelOpen)')),
    'AR keeps 魔法の迫力 / 魔法の大きさ / モデル調整 inside the capped full panel':
        all(tok in ar for tok in ('VfxPowerControl(value:$vfxPower, compact:false)', 'spellSizePicker',
                                  'DisclosureGroup(tr("モデル調整"),isExpanded:$modelPanelOpen)')),

    # ---------------------------------------------------------------- 3. 👀 viewing-mode mini buttons
    'EyeModeControls: 40 pt round buttons (38–42 pt), 8 pt spacing, 0.8 s tap cast, 8 pt record glow':
        'enum EyeModeControls {' in core
        and 'static let buttonSize: Double = 40' in core
        and 'static let spacing: Double = 8' in core
        and 'static let tapCastSeconds: Double = 0.8' in core
        and 'static let recordGlowRadius: Double = 8' in core,
    'ViewingModeControls: magic (sparkles) / photo (camera.fill) / video (record.circle → stop.fill)':
        'struct ViewingModeControls: View' in magic
        and 'Image(systemName: "sparkles")' in magic
        and 'Image(systemName: "camera.fill")' in magic
        and 'Image(systemName: recording ? "stop.fill" : "record.circle")' in magic
        and 'private let side = CGFloat(EyeModeControls.buttonSize)' in magic
        and 'HStack(spacing: CGFloat(EyeModeControls.spacing))' in magic,
    'magic button: long press casts while held, a short tap keeps the cast on for tapCastSeconds':
        'DragGesture(minimumDistance: 0).updating($pressing)' in magic
        and 'let remain = EyeModeControls.tapCastSeconds - (now - pressStart)' in magic
        and 'DispatchQueue.main.asyncAfter(deadline: .now() + remain, execute: work)' in magic
        and 'private func handlePress(_ down: Bool)' in magic,
    'video button is filled red with a white stop square and red glow while recording':
        '.background(recording ? Color.red : Color.black.opacity(0.72), in: Circle())' in magic
        and '.stroke(recording ? Color.white.opacity(0.95) : Color.white.opacity(0.16), lineWidth: recording ? 2 : 1)' in magic
        and '.shadow(color: Color.red.opacity(recording ? 0.8 : 0), radius: CGFloat(EyeModeControls.recordGlowRadius))' in magic,
    'buttons carry the existing 12-language accessibility labels (魔法を放つ / 写真 / 動画 / 録画停止)':
        'accessibilityLabel(tr("魔法を放つ"))' in magic
        and 'accessibilityLabel(tr("写真"))' in magic
        and 'accessibilityLabel(recording ? tr("録画停止") : tr("動画"))' in magic
        and all(k in catalog['strings'] and len(catalog['strings'][k]) == 12
                for k in ('魔法を放つ', '写真', '動画', '録画停止')),
    'LIVE shows the mini buttons only in viewing mode (displayMode == 2), beside the eye button':
        'if displayMode != 2 && creature != 0 && customScene == nil { AdjustModePill(mode:$adjustMode) }\n'
        '                    // No.045: in 👀 viewing mode (displayMode == 2) small 魔法 / 写真 / 動画 buttons sit in\n'
        '                    // one compact row beside the eye button, so casting and capturing stay one thumb away\n'
        '                    // without bringing the settings panel back over the cast.\n'
        '                    if displayMode == 2 {\n'
        '                        ViewingModeControls(held:$touch,' in magic
        and 'onPhoto:{ capture.media.requestPhoto() }' in magic
        and 'onVideo:{ if capture.media.recording { capture.media.stop() } else { capture.media.start() } })' in magic
        and 'if displayMode == 2 && capture.media.recording {\n                    Button(tr("録画停止")) { capture.media.stop() }.buttonStyle(.borderedProminent)\n                }' in magic,
    'AR shows the same mini buttons only in viewing mode (displayMode == 2), beside the eye button':
        'if displayMode == 2 {\n                        ViewingModeControls(held:$touch,' in ar
        and 'onPhoto:{ arMedia.requestPhoto() }' in ar
        and 'onVideo:{ if arMedia.recording { arMedia.stop() } else { arMedia.start() } })' in ar
        and 'if displayMode == 2 && arMedia.recording {\n                    Button(tr("録画停止")) { arMedia.stop() }.buttonStyle(.borderedProminent)\n                }' in ar
        and 'if placed && displayMode != 2 { AdjustModePill(mode:$adjustMode) }' in ar,
    'capture paths stay UI-free: LIVE composites camera + 3D + canvas only; AR captures ARSCNView alone':
        'func ingest(buffer:CVPixelBuffer,viewSize:CGSize,now:TimeInterval,layers:(CGSize)->[CGImage])' in capture
        and '// Only camera + effect layers are exported; no UI.' in capture
        and 'capture.media.ingest(buffer:buffer,viewSize:geo.size,now:now){ outSize in' in magic
        and '// ARSCNView only: SwiftUI controls and face boxes are separate siblings.' in ar
        and 'let image=view.snapshot()' in ar
        and 'parent.media.ingestComposite(image,viewSize:view.bounds.size,now:now)' in ar,

    # ---------------------------------------------------------------- 4. regressions kept
    'No.044 kept: bold モデル調整 header, 自動モード controls, 魔法の大きさ for all six spells':
        'struct ModelAdjustDisclosureStyle: DisclosureGroupStyle' in magic
        and 'DisclosureGroup(tr("モデル調整"),isExpanded:$modelPanelOpen)' in magic
        and 'DisclosureGroup(tr("モデル調整"),isExpanded:$modelPanelOpen)' in ar
        and magic.count('AutoModeControls(autoMode:$autoMode,timing:$autoTiming,compact:') == 2
        and ar.count('AutoModeControls(autoMode:$autoMode,timing:$autoTiming,compact:') == 2
        and 'enum SpellStyle {' in core
        and 'static func nonFireScale(level: Int, effect: Int) -> Double' in core,
    'No.040/041/042/043 guard tokens still in place':
        'static func fireLayerGain(effect: Int, name: String, scale rawScale: Double, flame rawFlame: Double) -> Double' in core
        and 'static let fireMaxSizeGain: Double = 1.70' in core
        and 'Image(systemName:"arrow.uturn.backward")' in ar
        and 'if let ray = stage.mouthRay()' in magic and 'axis = ray.direction' in magic
        and 'var start = front ? aim : CGPoint(x:size.width*0.5,y:size.height*0.60)' in magic
        and 'public static let mouthTipLowerShare: Double = 0.25' in (ios / 'CreatureLabPose.swift').read_text()
        and 'heat=(1.0, 0.99+(0.86-0.99)*t, 0.94+(0.46-0.94)*t)' in magic,
    'T-set 🌐 言語 (Language) label untouched on both platforms':
        'private var languageSettingLabel: String' in app
        and '🌐 \\(base) (Language)' in app
        and 'langLabel=tr("言語").let{b->if(b.equals("Language",true))"🌐 $b" else "🌐 $b (Language)"}' in kotlin,
    'No.045 contract is wired into run-no007.sh':
        'python3 tests/no045_build29_contract.py' in run_no007,
    'No.045 preview tooling ships in the repo':
        (root / 'tools/lab/ar_build29_ui_mock.js').exists()
        and (root / 'tools/lab/ar_build29_ui_sheets.py').exists()
        and (root / 'tools/lab/ar_build29_auto_preview.py').exists()
        and (root / 'tools/lab/auto_show_build29_dump.swift').exists(),
    'Build 31 version bump (1.0.3 / CURRENT_PROJECT_VERSION 31 in project.yml and pbxproj)':
        "MARKETING_VERSION: '1.0.3'" in project and "CURRENT_PROJECT_VERSION: '31'" in project
        and pbx.count('CURRENT_PROJECT_VERSION = 31') == 2
        and pbx.count('MARKETING_VERSION = 1.0.3') == 2,
}

failed = [name for name, ok in checks.items() if not ok]
for name, ok in checks.items():
    print(('PASS ' if ok else 'FAIL ') + name)
print(f'No.045 Build 29 (longer exhale / compact translucent panel / 👀 mini buttons) contract: '
      f'{len(checks) - len(failed)}/{len(checks)} PASS (source level)')
sys.exit(1 if failed else 0)
