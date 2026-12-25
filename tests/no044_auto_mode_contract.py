"""No.044 source contract: AR MAGIC!! — Build 28.

1. モデル調整を太字でアピール (「モデル調整が隠れててわかりづらいので、太字でアピールしてください」):
   a bold, high-contrast disclosure header (slider icon + heavy title + chevron, 48 pt row, warm
   gradient plate, white rim) on both LIVE and AR through a shared `ModelAdjustDisclosureStyle`,
   open by default on LIVE as well; the DisclosureGroup call sites and No.041's AR post-placement
   layout stay untouched.
2. 自動モード (「顔の左右、上下調節機能は維持しつつ、先祖返りもしないまま、自動モード(恐竜が自然な感じで
   首を動かす)も選択出来るようにしてください(魔法が出るタイミングも自動選択出来たら)...」
   「３秒ごと、５秒ごと選べるようにお願いします。」):
   manual mode (default) is unchanged; auto mode moves the head / neck naturally (look-around,
   windup → strike → exhale), casts itself on 手動 / 3秒ごと / 5秒ごと, starts the first cycle at
   the record button (fireLead 0.55 s), and works on LIVE + AR, T-Rex + dragon, boneless imported
   3D (whole-body sway + breathing swell) and imported still images (breathing scale + tilt).
3. 魔法の大きさ（太さ） for ALL six spells (「ARマジック、🔥だけ太さ調整出来るようになってるので、
   他の魔法も全部調節出来るようにしてください」): the flame-only 小/標準/大 control now sizes every
   spell on LIVE and AR; fire keeps its FlameStyle table (and No.040 guard) unchanged.
4. Regressions kept: No.040 fire guard, No.041 AR post-placement UI + hand control, No.042/0824191
   direction + off-screen fallback, No.043 mouth tip 0.75/0.25 + natural fire palette + green
   firePuff fix, T-set 🌐 言語 (Language), 12-language labels, Build 28 version bump.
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
stage = (ios / 'CreatureStage.swift').read_text()
vfx = (ios / 'ARMagicVfx.swift').read_text()
pose = (ios / 'CreatureLabPose.swift').read_text()
app = (ios / 'BlowMagicApp.swift').read_text()
kotlin = (android / 'MainActivity.kt').read_text()
rig_k = (android / 'CreatureLabRig.kt').read_text()
catalog = json.loads((root / 'localization/catalog.json').read_text())
run_no007 = (root / 'tests/run-no007.sh').read_text()
vfx_test = (root / 'tests/vfx/main.swift').read_text()
project = (root / 'ios/project.yml').read_text()
pbx = (root / 'ios/BlowMagic.xcodeproj/project.pbxproj').read_text()

checks = {
    # ---------------------------------------------------------------- 1. bold モデル調整 header
    'ModelAdjustDisclosureStyle is a bold, high-contrast header (heavy title, icon, chevron, 48 pt plate)':
        'struct ModelAdjustDisclosureStyle: DisclosureGroupStyle' in magic
        and 'configuration.label' in magic
        and '.font(.headline.weight(.heavy))' in magic
        and 'Image(systemName: "slider.horizontal.3")' in magic
        and 'minHeight: 48' in magic
        and 'LinearGradient(colors: [Color(red: 1.0, green: 0.62, blue: 0.16), Color(red: 0.98, green: 0.32, blue: 0.52)]' in magic
        and '.stroke(Color.white.opacity(0.78), lineWidth: 1.6)' in magic,
    'both LIVE and AR keep the モデル調整 DisclosureGroup and use the bold style':
        'DisclosureGroup(tr("モデル調整"),isExpanded:$modelPanelOpen)' in magic
        and 'DisclosureGroup(tr("モデル調整"),isExpanded:$modelPanelOpen)' in ar
        and magic.count('.disclosureGroupStyle(ModelAdjustDisclosureStyle())') == 1
        and ar.count('.disclosureGroupStyle(ModelAdjustDisclosureStyle())') == 1
        and 'ModelAdjustControls(scale:$modelScale,pitch:$modelPitch,yaw:$modelYaw,showYaw:true,scaleRange:MagicModelAdjust.scaleMin...MagicModelAdjust.scaleMax)' in magic
        and 'ModelAdjustControls(scale:$scale,pitch:$pitch,yaw:$yaw,showYaw:true,scaleRange:0.1...5,yawEnabled:!faceMode)' in ar
        and 'HeadAdjustControls(yaw:$headYaw,pitch:$headPitch)' in ar,
    'LIVE モデル調整 is open by default (no longer a closed, easy-to-miss line); AR stays expanded':
        '@State private var modelPanelOpen = true' in magic
        and '@State private var modelPanelOpen = true' in ar,

    # ---------------------------------------------------------------- 2. AutoShowCore (pure)
    'AutoShowCore lives in MagicVfxCore.swift with the storage keys and 手動 / 3 / 5 options':
        'enum AutoShowCore {' in core
        and 'static let storageMode = "magic.autoMode"' in core
        and 'static let storageTiming = "magic.autoTiming"' in core
        and 'static let manualTiming = 0' in core
        and 'static let timingOptions: [Int] = [0, 3, 5]' in core
        and 'static let defaultTiming = 3' in core,
    'AutoShowCore: fire lead / windup / burst / strike timing constants':
        'static let fireLead: Double = 0.55' in core
        and 'static let windupSeconds: Double = 0.55' in core
        and 'static let burstSeconds: Double = 1.75' in core
        and 'static let attackSeconds: Double = 0.12' in core
        and 'static let strikeSeconds: Double = 0.16' in core
        and 'static let castLevel: Double = 0.82' in core,
    'AutoShowCore: natural idle look-around, windup → strike → exhale, and the cue targets':
        all(tok in core for tok in (
            'static let idleYaw: Double = 15', 'static let idlePitch: Double = 3.5',
            'static let windupTurn: Double = -13', 'static let windupLift: Double = 5',
            'static let strikeTurn: Double = 7', 'static let strikeDrop: Double = 3',
            'static let bodyYaw: Double = 7', 'static let bodyPitch: Double = 2.4',
            'static let meshBreathAmount: Double = 0.02', 'static let imageBreathAmount: Double = 0.025',
            'static let imageTilt: Double = 2.5',
            'struct Cue: Equatable', 'var power: Double = 0', 'var headYaw: Double = 0', 'var headPitch: Double = 0',
            'var bodyYaw: Double = 0', 'var bodyPitch: Double = 0', 'var breath: Double = 0', 'var tilt: Double = 0',
            'static func cue(time: Double, fireTime: Double, timing rawTiming: Int) -> Cue',
            'let windStart = period - windupSeconds',
            'cue.power = castLevel * smoothstep(0, attackSeconds, u)',
            'static func timing(_ raw: Int) -> Int { timingOptions.contains(raw) ? raw : manualTiming }')),
    'MagicModelAdjust has the automatic head-cue helpers (clamped ±24/±12, 38% neck share)':
        'static let autoHeadYawLimit: Double = 24' in core
        and 'static let autoHeadPitchLimit: Double = 12' in core
        and 'static func autoHeadCue(yawDeg: Double, pitchDeg: Double)' in core
        and 'static func clampAutoCombined(_ value: Double, limit: Double) -> Double' in core,
    'AutoShowCore + SpellStyle are unit-tested in tests/vfx/main.swift':
        all(tok in vfx_test for tok in (
            'AutoShowCore.timing(3) == 3', 'AutoShowCore.timing(5) == 5', 'AutoShowCore.fireLead == 0.55',
            'burstStats(timing: 3, seconds: 12.0)', 'burstStats(timing: 5, seconds: 15.0)',
            'AutoShowCore.cue(time: t, fireTime: t, timing: 0)',
            'MagicModelAdjust.autoHeadCue(yawDeg: 40, pitchDeg: 30)',
            'SpellStyle.nonFireScale(level: 2, effect: 4) == 1.30',
            'SpellStyle.nonFireScale(level: 2, effect: 2) == 1.0')),

    # ---------------------------------------------------------------- 2b. LIVE wiring
    'LIVE: 自動モード state + AutoModeControls in both panel modes':
        '@AppStorage("magic.autoMode") private var autoMode = false' in magic
        and '@AppStorage("magic.autoTiming") private var autoTiming = AutoShowCore.defaultTiming' in magic
        and 'struct AutoModeControls: View' in magic
        and magic.count('AutoModeControls(autoMode:$autoMode,timing:$autoTiming,compact:') == 2
        and 'Text(tr(autoMode ? "自動モード" : "手動モード"))' in magic
        and 'Text(tr("手動")).tag(0)' in magic
        and 'Text(tr("3秒ごと")).tag(3)' in magic
        and 'Text(tr("5秒ごと")).tag(5)' in magic,
    'LIVE: the magic step computes the auto cue (zero in 手動モード) and adds its timed power':
        'autoMode:autoMode,autoTiming:autoTiming,autoStart:autoStart,autoFireStart:autoFireStart' in magic
        and 'let cue = autoMode ? AutoShowCore.cue(time: nowT - autoStart, fireTime: nowT - autoFireStart, timing: autoTiming) : AutoShowCore.Cue()' in magic
        and 'stage.setAutoPose(yaw:cue.headYaw,pitch:cue.headPitch,bodyYaw:cue.bodyYaw,bodyPitch:cue.bodyPitch,breath:cue.breath)' in magic
        and 'let power: Float = autoMode ? max(self.power, Float(cue.power)) : self.power' in magic
        and 'let power:Float = autoMode ? max(self.power,Float(autoCue.power)) : self.power' in magic,
    'LIVE: auto clock restarts when auto mode turns on, the timing changes, or a recording starts':
        '.onChange(of:autoMode){ _ in let now=ProcessInfo.processInfo.systemUptime; autoStart=now; autoFireStart=now+AutoShowCore.fireLead }' in magic
        and '.onChange(of:autoTiming){ _ in autoFireStart=ProcessInfo.processInfo.systemUptime+AutoShowCore.fireLead }' in magic
        and '.onChange(of:capture.media.recording){ rec in if rec && autoMode { autoFireStart=ProcessInfo.processInfo.systemUptime+AutoShowCore.fireLead } }' in magic,
    'LIVE: the canvas keeps animating in 自動モード (active / moving)':
        'let active = autoMode || power>0.025 || !particles.isEmpty || creature != 0 || custom3D || capture.media.busy' in magic
        and 'let moving = autoMode || power>0.025 || !particles.isEmpty || capture.media.busy' in magic,
    'LIVE: boneless imported 3D sways and breathes; still image breathes (±2.5%) and tilts (±2.5°)':
        'func setAutoPose(bodyYaw:Double,bodyPitch:Double,breath:Double)' in stage
        and 'let swell=Float(1+AutoShowCore.meshBreathAmount*autoBreath)' in stage
        and 'let totalYaw=MagicModelAdjust.liveYaw(custom: customYawValue, shared: modelYawValue)+autoBodyYaw' in stage
        and 'MagicModelAdjust.livePitchXDegrees(modelPitchValue+autoBodyPitch)' in stage
        and 'private func tiltedPoint(_ p: CGPoint, center: CGPoint, cue: AutoShowCore.Cue) -> CGPoint' in magic
        and 'start=autoMode ? tiltedPoint(anchorPoint,center:CGPoint(x:r.midX,y:r.midY),cue:cue) : anchorPoint' in magic
        and 'layer.rotate(by:.degrees(autoCue.tilt))' in magic
        and 'let s=CGFloat(1+AutoShowCore.imageBreathAmount*autoCue.breath)' in magic,
    'stage handle forwards the auto pose to the bone controller and the custom view':
        'func setAutoPose(yaw: Double, pitch: Double, bodyYaw: Double = 0, bodyPitch: Double = 0, breath: Double = 0)' in stage
        and 'controller?.setAutoPose(yaw: autoYaw, pitch: autoPitch)' in stage
        and 'customView?.setAutoPose(bodyYaw: autoBodyYaw, bodyPitch: autoBodyPitch, breath: autoBreath)' in stage
        and 'built.setAutoPose(yaw: self.handle.autoYaw, pitch: self.handle.autoPitch)' in stage,
    'bone creatures add the auto cue on top of tracking + manual 顔の向き (LIVE + AR)':
        'func setAutoPose(yaw: Double, pitch: Double)' in stage
        and 'cue.headYaw = state.headYaw + hc.headYaw + ac.headYaw' in stage
        and 'cue.headPitch = state.headPitch + hc.headPitch + ac.headPitch' in stage
        and 'cue.neckYaw = state.neckYaw + hc.neckYaw + ac.neckYaw' in stage
        and 'cue.neckPitch = state.neckPitch + hc.neckPitch + ac.neckPitch' in stage
        and 'stage.headYaw = MagicModelAdjust.clampAutoCombined(hc.headYaw + ac.headYaw, limit: MagicModelAdjust.autoCombinedYawLimit)' in stage
        and 'stage.headPitch = MagicModelAdjust.clampAutoCombined(hc.headPitch + ac.headPitch, limit: MagicModelAdjust.autoCombinedPitchLimit)' in stage
        and 'stage.neckYaw = MagicModelAdjust.clampAutoCombined(hc.neckYaw + ac.neckYaw, limit: MagicModelAdjust.autoCombinedNeckYawLimit)' in stage
        and 'stage.neckPitch = MagicModelAdjust.clampAutoCombined(hc.neckPitch + ac.neckPitch, limit: MagicModelAdjust.autoCombinedNeckPitchLimit)' in stage
        and 'if autoY != 0 || autoP != 0 {' in stage,

    # ---------------------------------------------------------------- 2c. AR wiring
    'AR: 自動モード state, controls (essential + full) and WorldScene plumbing':
        '@AppStorage("magic.autoMode") private var autoMode = false' in ar
        and '@AppStorage("magic.autoTiming") private var autoTiming = AutoShowCore.defaultTiming' in ar
        and ar.count('AutoModeControls(autoMode:$autoMode,timing:$autoTiming,compact:') == 2
        and 'autoMode:autoMode, autoTiming:autoTiming, recording:arMedia.recording, flameLevel:flameLevel' in ar
        and 'let autoMode:Bool' in ar and 'let autoTiming:Int' in ar and 'let recording:Bool' in ar,
    'AR: per-frame auto cue (windup → strike → exhale), restarted on auto on / timing / recording':
        'var autoModeActive=false' in ar and 'var autoStart=0.0' in ar and 'var autoFireStart=0.0' in ar
        and 'if parent.autoMode != autoModeActive { autoModeActive=parent.autoMode; if autoModeActive { autoStart=now; autoFireStart=now+AutoShowCore.fireLead; lastAutoTiming=parent.autoTiming } }' in ar
        and 'if parent.recording != recordingActive { recordingActive=parent.recording; if recordingActive && parent.autoMode { autoFireStart=now+AutoShowCore.fireLead } }' in ar
        and 'let autoCue = parent.autoMode ? AutoShowCore.cue(time: now-autoStart, fireTime: now-autoFireStart, timing: parent.autoTiming) : AutoShowCore.Cue()' in ar
        and 'let input=ready ? max(parent.input, autoCue.power):0' in ar
        and 'worldCreature?.setAutoPose(yaw:autoCue.headYaw,pitch:autoCue.headPitch)' in ar,

    # ---------------------------------------------------------------- 3. 魔法の大きさ for all six spells
    'SpellStyle: 小/標準/大 steps, fire never doubled, others take the step':
        'enum SpellStyle {' in core
        and 'static let steps: [Double] = [0.80, 1.00, 1.30]' in core
        and 'static func nonFireScale(level: Int, effect: Int) -> Double' in core
        and 'effect == 2 ? 1.0 : stepScale(level: level)' in core
        and 'static func scale(level: Int, effect: Int, flame: Double) -> Double' in core
        and 'effect == 2 ? flame : stepScale(level: level)' in core,
    'LIVE: the 小/標準/大 control shows for every spell (炎 = 炎の大きさ, other five = 魔法の大きさ)':
        'if effect == .fire {' in magic
        and 'Picker(tr("炎の大きさ")' in magic
        and 'Text(tr("小")).tag(0); Text(tr("標準")).tag(1); Text(tr("大")).tag(2)' in magic
        and magic.count('Text(tr("魔法の大きさ")).font(.caption)') >= 1
        and 'Picker(tr("魔法の大きさ"),selection:Binding(get:{FlameStyle.shown(flameLevel)},set:{flameLevel=$0}))' in magic,
    'LIVE: the other five spells take the step on spawn radius and ignition orb (fire unchanged)':
        'let spellMul=CGFloat(SpellStyle.nonFireScale(level: flameSize, effect: Magic.allCases.firstIndex(of: effect) ?? 0))' in magic
        and ')*sizeMul*spellMul' in magic
        and 'let cone=s*CGFloat(SpellStyle.nonFireScale(level: flameSize, effect: Magic.allCases.firstIndex(of: effect) ?? 0))' in magic
        and 'CGRect(x:origin.x-cone*1.7,y:origin.y-cone*1.7,width:cone*3.4,height:cone*3.4)' in magic
        and 'let flame=CGFloat(FlameStyle.scale(level:flameSize,creature:creature))' in magic
        and 'let r=p.radius*flare*flame' in magic,
    'AR: the 小/標準/大 picker is on the AR panel for every spell too (shared magic.flame)':
        '@AppStorage("magic.flame") private var flameLevel = FlameStyle.auto' in ar
        and 'private var spellSizePicker: some View' in ar
        and ar.count('spellSizePicker') >= 3
        and 'Picker(tr("魔法の大きさ"),selection:Binding(get:{FlameStyle.shown(flameLevel)},set:{flameLevel=$0}))' in ar
        and 'flame:FlameStyle.scale(level:flameLevel, creature:kind)' in ar,
    'AR rig: the other five spells take the nonFireScale step on particle size + size curves':
        'private var sizeLevel: Int = SpellStyle.auto' in vfx
        and 'func setSizeLevel(_ level: Int)' in vfx
        and 'vfx.setSizeLevel(parent.flameLevel)' in ar
        and 'let spell = SpellStyle.nonFireScale(level: sizeLevel, effect: item.effect)' in vfx
        and 'item.system.particleSize = spec.size * CGFloat(size * gain) * CGFloat(spell)' in vfx
        and 'spec.sizeCurve.map { $0 * CGFloat(size * gain) * CGFloat(spell) }' in vfx
        and 'let gain = MagicVfxCore.fireLayerGain(effect: item.effect, name: item.layer.name, scale: raw, flame: flame)' in vfx
        and 'item.system.particleSize = spec.size * CGFloat(size * gain)' in vfx
        and 'spec.sizeCurve.map { $0 * CGFloat(size * gain) }' in vfx,

    # ---------------------------------------------------------------- 4. regressions kept
    'No.040 fire coverage guard untouched (fire only, bounded)':
        'static func fireFlameGainLayer(_ effect: Int, _ name: String) -> Bool' in core
        and 'effect == 2 && (name == "flame" || name == "halo")' in core
        and 'static func fireLayerGain(effect: Int, name: String, scale rawScale: Double, flame rawFlame: Double) -> Double' in core
        and 'static let fireMaxSizeGain: Double = 1.70' in core
        and 'sizeScale(raw) * flame' not in core and 'size * flame' not in vfx,
    'No.041 AR post-placement UI + hand control untouched':
        'Label(tr("配置を戻す"),systemImage:"arrow.uturn.backward")' not in ar
        and 'Image(systemName:"arrow.uturn.backward")' in ar
        and 'if placed && displayMode != 2 { AdjustModePill(mode:$adjustMode) }' in ar
        and 'detail.setHeadAdjust(yaw:parent.headYaw,pitch:parent.headPitch)' in ar
        and 'detail.updateWorld(time:simulation.time,power:simulation.power,effect:parent.effect,vfxScale:parent.vfxPower)' in ar
        and 'vfx.update(power:vfxOwned ? simulation.power:0,effect:vfxOwned ? parent.effect:-1,origin:SCNVector3(Float(m.x),Float(m.y),Float(m.z)),scale:parent.vfxPower,flame:parent.flame)' in ar
        and 'stage.setHead(yaw:headYaw,pitch:headPitch)' in magic
        and '.onChange(of:headYaw){ value in stage.setHead(yaw:value,pitch:headPitch) }' in magic
        and '.onChange(of:headPitch){ value in stage.setHead(yaw:headYaw,pitch:value) }' in magic
        and 'stage.setPower(capture.cameraStatus.isEmpty || labFixture ? power : 0)' in magic
        and 'pose.update(time: seconds, breathPower: state.power, stage: cue)' in stage,
    'No.042 / 0824191 direction + off-screen fallback untouched':
        'guard let ray = stage.mouthRay() else' not in magic
        and 'if let ray = stage.mouthRay()' in magic and 'axis = ray.direction' in magic
        and 'var start = front ? aim : CGPoint(x:size.width*0.5,y:size.height*0.60)' in magic
        and 'mouthAxis = pose.aimWorld' in stage,
    'No.043 mouth tip 0.75/0.25 + natural fire palette + green firePuff fix untouched':
        'public static let mouthTipLowerShare: Double = 0.25' in pose
        and 'MOUTH_TIP_LOWER_SHARE = 0.25f' in rig_k
        and 'heat=(1.0, 0.99+(0.86-0.99)*t, 0.94+(0.46-0.94)*t)' in magic
        and 'colorRamp: [rgb(1.0, 0.96, 0.84), rgb(1.0, 0.80, 0.40), rgb(1.0, 0.56, 0.20), rgb(1.0, 0.72, 0.46)]' in vfx,
    'T-set 🌐 言語 (Language) label on both platforms untouched':
        'private var languageSettingLabel: String' in app
        and '🌐 \\(base) (Language)' in app
        and 'langLabel=tr("言語").let{b->if(b.equals("Language",true))"🌐 $b" else "🌐 $b (Language)"}' in kotlin,
    'No.044 labels exist in all 12 languages in the catalog, Swift and Kotlin copies':
        all(k in catalog['strings'] and len(catalog['strings'][k]) == 12 and catalog['strings'][k][0] == k
            for k in ('自動モード', '手動モード', '手動', '3秒ごと', '5秒ごと', '魔法のタイミング',
                      '自動で首を動かし、選んだ間隔で魔法を放ちます', 'タップで開く', '魔法の大きさ'))
        and all(k in app for k in ('"自動モード":', '"手動モード":', '"手動":', '"3秒ごと":', '"5秒ごと":',
                                   '"魔法のタイミング":', '"タップで開く":', '"魔法の大きさ":'))
        and all(k in kotlin for k in ('"自動モード" to listOf(', '"手動モード" to listOf(', '"手動" to listOf(',
                                      '"3秒ごと" to listOf(', '"5秒ごと" to listOf(', '"魔法のタイミング" to listOf(',
                                      '"タップで開く" to listOf(', '"魔法の大きさ" to listOf(')),
    'No.044 contract is wired into run-no007.sh':
        'python3 tests/no044_auto_mode_contract.py' in run_no007,
    'No.044 preview tooling + string script ship in the repo':
        (root / 'tools/lab/ar_build28_ui_mock.js').exists()
        and (root / 'tools/lab/ar_build28_ui_sheets.py').exists()
        and (root / 'tools/lab/ar_build28_auto_preview.py').exists()
        and (root / 'tools/lab/auto_show_dump.swift').exists()
        and (root / 'tools/lab/add_no044_strings.py').exists(),
    'Build 32 version bump (1.0.3 / CURRENT_PROJECT_VERSION 32 in project.yml and pbxproj)':
        "MARKETING_VERSION: '1.0.3'" in project and "CURRENT_PROJECT_VERSION: '32'" in project
        and pbx.count('CURRENT_PROJECT_VERSION = 32') == 2
        and pbx.count('MARKETING_VERSION = 1.0.3') == 2,
}

failed = [name for name, ok in checks.items() if not ok]
for name, ok in checks.items():
    print(('PASS ' if ok else 'FAIL ') + name)
print(f'No.044 auto mode / bold モデル調整 / all-spell size contract: {len(checks) - len(failed)}/{len(checks)} PASS (source level)')
sys.exit(1 if failed else 0)
