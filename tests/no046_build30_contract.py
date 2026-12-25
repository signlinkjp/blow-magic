"""No.046 source contract: AR MAGIC!! — Build 30 (出荷前ラスト).

Device feedback on Build 29 (2026-12-25, IMG_5236 + ScreenRecording_12-25-2026 12-03-49):
1. モデル調整(指で直接可能首のみ推奨) をどこかに明記:
   the bold モデル調整 header (shared by LIVE and AR) now carries a subtitle
   「指で直接可能・首のみ推奨」 in all 12 languages.
2. 長押しドラッグで恐竜・ドラゴンの画面上の位置を自由移動:
   a 0.40 s still press grabs the LIVE creature (light haptic) and the following drag moves it in
   the screen plane (clamped to 42% width / 30% height); 位置を戻す returns it to the centre.
   The existing one-finger rotate drag (体の向き / 顔の向き), pinch resize and tap aim are kept.
   The offset is applied to the SceneKit root transform, so the mouth ray (magic origin + aim),
   the mouth light, the contact shadow and photo/video snapshots all follow the creature.
   AR keeps its tap-to-place + ↩ reset untouched (it is already placed anywhere by tap).
3. LIVE 炎が顔面から出て見える問題 (口先ノズル):
   the mouth projection is already the lip front (No.043); the recording showed the ignition cone
   and the first particle puffs were as wide as the whole snout (T-Rex 大 + MAX root cone ~96 pt
   wide, glow radius ~160 pt). Directional fire now ignites in front of the mouth tip
   (FireNozzle.push), starts particles at 20% size and fans them out downstream (emergence),
   and draws a narrower teardrop ignition cone (coneScale + coneWidthRoot → coneWidthStep).
   The plume body keeps its Build 29 size; non-fire spells and free-aim casts are unchanged.
4. Regressions kept: No.040 AR fire guard, No.041 hand control, No.042/0824191 direction +
   off-screen fallback, No.043 mouth tip + natural fire palette, No.044 bold モデル調整 + 自動モード
   + 魔法の大きさ, No.045 longer exhale + compact translucent panel + 👀 mini buttons.
"""
import json
import sys
from pathlib import Path

root = Path(__file__).resolve().parents[1]
ios = root / 'ios/BlowMagic'
android = root / 'android/app/src/main/java/jp/signlink/blowmagic'

core = (ios / 'MagicVfxCore.swift').read_text()
magic = (ios / 'MagicScreen.swift').read_text()
stage = (ios / 'CreatureStage.swift').read_text()
ar = (ios / 'ARPlacement.swift').read_text()
app = (ios / 'BlowMagicApp.swift').read_text()
kotlin = (android / 'MainActivity.kt').read_text()
catalog = json.loads((root / 'localization/catalog.json').read_text())
vfx_test = (root / 'tests/vfx/main.swift').read_text()
run_no007 = (root / 'tests/run-no007.sh').read_text()
project = (root / 'ios/project.yml').read_text()
pbx = (root / 'ios/BlowMagic.xcodeproj/project.pbxproj').read_text()

checks = {
    # ---------------------------------------------------------------- 1. 指で直接可能・首のみ推奨
    'モデル調整 header carries the subtitle tr("指で直接可能・首のみ推奨") beside the bold title':
        'Text(tr("指で直接可能・首のみ推奨"))' in magic
        and 'struct ModelAdjustDisclosureStyle: DisclosureGroupStyle' in magic
        and '.font(.caption2.weight(.semibold))' in magic
        and '.fixedSize(horizontal: false, vertical: true)' in magic,
    'the subtitle is translated into all 12 languages (catalog + Swift + Kotlin)':
        '指で直接可能・首のみ推奨' in catalog['strings']
        and len(catalog['strings']['指で直接可能・首のみ推奨']) == 12
        and catalog['strings']['指で直接可能・首のみ推奨'][0] == '指で直接可能・首のみ推奨'
        and all(v.strip() for v in catalog['strings']['指で直接可能・首のみ推奨'])
        and '"指で直接可能・首のみ推奨": [' in app
        and '"指で直接可能・首のみ推奨" to listOf(' in kotlin,

    # ---------------------------------------------------------------- 2. 長押し移動 (pure + LIVE)
    'LiveStageMove lives in MagicVfxCore.swift: 0.40 s hold, 10 pt, 42% / 30% clamps, offset, worldOffset':
        'enum LiveStageMove {' in core
        and 'static let longPressSeconds: Double = 0.40' in core
        and 'static let dragThresholdPoints: Double = 10' in core
        and 'static let maxXFraction: Double = 0.42' in core
        and 'static let maxYFraction: Double = 0.30' in core
        and 'static func clampX(_ x: Double, viewWidth: Double) -> Double' in core
        and 'static func clampY(_ y: Double, viewHeight: Double) -> Double' in core
        and 'static func offset(startX: Double, startY: Double,' in core
        and 'static func worldOffset(offsetX: Double, offsetY: Double,' in core,
    'tests/vfx drive the No.046 pure helpers (hold/clamp/offset/worldOffset/nozzle)':
        all(tok in vfx_test for tok in (
            'LiveStageMove.longPressSeconds >= 0.35 && LiveStageMove.longPressSeconds <= 0.45',
            'LiveStageMove.dragThresholdPoints == 10',
            'LiveStageMove.clampX(999, viewWidth: 393) == 393 * 0.42',
            'LiveStageMove.clampY(999, viewHeight: 852) == 852 * 0.30',
            'LiveStageMove.offset(startX: 12, startY: -8, translationX: 60, translationY: 30,',
            'LiveStageMove.worldOffset(offsetX: 100, offsetY: 0, cameraYawDegrees: 0, cameraPitchDegrees: 0,',
            'LiveStageMove.worldOffset(offsetX: 50, offsetY: 70, cameraYawDegrees: 22, cameraPitchDegrees: 8,',
            'FireNozzle.forwardPush(flame: 1.0) == 10 && close(FireNozzle.forwardPush(flame: 2.34), 19)',
            'FireNozzle.emergence(0) == FireNozzle.rootRadius',
            'FireNozzle.glowScale == 0.5',
            'rootConeNewW < rootConeOldW * 0.25',
            'fullRadiusOld * FireNozzle.rootRadius < fullRadiusOld * 0.25')),
    'LIVE state: liveOffset / liveMoving / hold timer / haptic, clamp via LiveStageMove.offset':
        '@State private var liveOffset = CGPoint.zero' in magic
        and '@State private var liveMoving = false' in magic
        and '@State private var longPressWork: DispatchWorkItem?' in magic
        and 'private func armLongPress()' in magic
        and 'private func cancelLongPress()' in magic
        and 'DispatchQueue.main.asyncAfter(deadline: .now() + LiveStageMove.longPressSeconds, execute: work)' in magic
        and 'moveStartOffset = liveOffset' in magic
        and 'moveAnchor = liveTranslation' in magic
        and 'capture.haptics.play(.panelToggle)' in magic
        and 'let moved = LiveStageMove.offset(startX: Double(moveStartOffset.x), startY: Double(moveStartOffset.y),' in magic
        and 'liveOffset = CGPoint(x: moved.x, y: moved.y)' in magic
        and 'liveTranslation = value.translation' in magic,
    'LIVE gesture: hold grabs, 10 pt still rotates, pinch ignored while moving, tap aim kept':
        'if !liveDragging && hypot(tx,ty) > 10 {' in magic
        and 'cancelLongPress()' in magic
        and 'armLongPress()' in magic
        and 'if pinchActive || suppressTap { suppressTap=true; return }' in magic
        and 'let manipulated=liveDragging || pinchActive || suppressTap' in magic
        and 'let didManipulate = manipulated || liveMoving' in magic
        and 'liveDragging=false;liveMoving=false;suppressTap=false' in magic
        and 'guard !liveMoving else { return }' in magic
        and 'if !pinchActive { pinchActive=true;pinchStartScale=modelScale;cancelLongPress() }' in magic
        and 'MagnificationGesture().onChanged { value in' in magic
        and 'if autoTrack && capture.selectFace(at:value.location,in:geo.size) { return }' in magic,
    'stage offset: handle → controller → offset matrix in applyUserTransform and renderer stageMatrix':
        'private(set) var stageOffsetX: Double = 0' in stage
        and 'func setStageOffset(x: Double, y: Double)' in stage
        and 'controller?.setStageOffset(x: stageOffsetX, y: stageOffsetY)' in stage
        and 'built.setStageOffset(x: self.handle.stageOffsetX, y: self.handle.stageOffsetY)' in stage
        and 'private var offsetMatrix = Mat4()' in stage
        and 'let world = LiveStageMove.worldOffset(offsetX: ox, offsetY: oy,' in stage
        and 'let offset = Mat4.translation(world.x, world.y, world.z)' in stage
        and 'creatureRoot.simdTransform = CreatureStageLighting.simd(offset * user * CreatureStageCore.rootMatrix(resolved.frame) * normaliseMatrix)' in stage
        and 'let om = offsetMatrix' in stage
        and 'let stageMatrix = om * um * CreatureStageCore.rootMatrix(stageFrame) * normaliseMatrix' in stage,
    'LIVE passes the offset to the stage and keeps the mouth ray on creatureRoot (follows automatically)':
        'stage.setStageOffset(x:Double(liveOffset.x),y:Double(liveOffset.y))' in magic
        and '.onChange(of:liveOffset){ value in stage.setStageOffset(x:Double(value.x),y:Double(value.y)) }' in magic
        and 'let matrix = creatureRoot.simdWorldTransform' in stage
        and 'let placed = matrix * SIMD4<Float>(Float(world.x), Float(world.y), Float(world.z), 1)' in stage,
    'reset 位置を戻す (model panel + pill row when moved) and the 長押しドラッグで位置を移動 hint':
        'Button(tr("位置を戻す")) { liveOffset = .zero; capture.haptics.play(.panelToggle) }' in magic
        and 'Text(tr("長押しドラッグで位置を移動"))' in magic
        and 'if displayMode != 2 && creature != 0 && customScene == nil && liveOffset != .zero {' in magic
        and magic.count('accessibilityLabel(tr("位置を戻す"))') == 2
        and '位置を戻す' in catalog['strings'] and len(catalog['strings']['位置を戻す']) == 12
        and '長押しドラッグで位置を移動' in catalog['strings'] and len(catalog['strings']['長押しドラッグで位置を移動']) == 12
        and '"長押しドラッグで位置を移動": [' in app and '"長押しドラッグで位置を移動" to listOf(' in kotlin
        and '"位置を戻す": [' in app and '"位置を戻す" to listOf(' in kotlin,

    # ---------------------------------------------------------------- 3. 口先ノズル (pure + LIVE)
    'FireNozzle lives in MagicVfxCore.swift: forward push, root radius, emergence, teardrop cone':
        'enum FireNozzle {' in core
        and 'static let forwardPushBase: Double = 10' in core
        and 'static func forwardPush(flame rawFlame: Double) -> Double' in core
        and 'static func push(originX: Double, originY: Double, dirX: Double, dirY: Double, flame: Double)' in core
        and 'static let rootRadius: Double = 0.20' in core
        and 'static let widenEnd: Double = 0.34' in core
        and 'static func emergence(_ fraction: Double) -> Double' in core
        and 'static let coneScale: Double = 0.42' in core
        and 'static let coneWidthRoot: Double = 0.42' in core
        and 'static let coneWidthStep: Double = 0.34' in core
        and 'static let coneHeightBase: Double = 1.30' in core
        and 'static let coneHeightStep: Double = 0.62' in core
        and 'static let glowScale: Double = 0.5' in core,
    'LIVE directional fire ignites in front of the mouth tip (push inside the mouthRay branch)':
        'if let ray = stage.mouthRay() {' in magic
        and 'axis = ray.direction' in magic
        and 'let pushed = FireNozzle.push(originX: Double(ray.point.x), originY: Double(ray.point.y),' in magic
        and 'start = CGPoint(x: pushed.x, y: pushed.y)' in magic
        and 'if effect == .fire {' in magic,
    'LIVE fire particles are nozzle-tapered: spawn flag, glow emergence, body emergence':
        'var nozzle: Bool = false' in magic
        and 'nozzle: effect == .fire && castAxis != nil' in magic
        and 'let nozzle = p.nozzle ? CGFloat(FireNozzle.emergence(Double(f))) : 1' in magic
        and 'let nozzleGlow = p.nozzle ? CGFloat(FireNozzle.glowScale) : 1' in magic
        and 'let gr=p.radius*nozzle*nozzleGlow*(p.kind == .fire ? CGFloat(2.15+f*2.3)*flame : CGFloat(1.5+f*1.5))' in magic
        and 'if p.nozzle { p.radius *= CGFloat(FireNozzle.emergence(Double(p.age / p.ttl))) }' in magic
        and 'let r=p.radius*flare*flame' in magic,
    'LIVE ignition cone: fireNozzle scale + narrow-to-wide cone, No.043 base-at-origin literal kept':
        'let directional = castAxis != nil' in magic
        and 'let fireNozzle = effect == .fire && directional' in magic
        and '(fireNozzle ? CGFloat(FireNozzle.coneScale) : 1)' in magic
        and 'let w = fireNozzle ? s*CGFloat(FireNozzle.coneWidthRoot + FireNozzle.coneWidthStep*Double(k)) : s*(1.0+0.5*kd)' in magic
        and 'let h = fireNozzle ? s*CGFloat(FireNozzle.coneHeightBase + FireNozzle.coneHeightStep*Double(k)) : s*(1.55+0.75*kd)' in magic
        and 'let top = directional ? origin.y-h-kd*s*0.42 : origin.y-h*0.52-kd*s*0.42' in magic
        and 'let cone=s*CGFloat(SpellStyle.nonFireScale(level: flameSize, effect: Magic.allCases.firstIndex(of: effect) ?? 0))' in magic
        and 'CGRect(x:origin.x-cone*1.7,y:origin.y-cone*1.7,width:cone*3.4,height:cone*3.4)' in magic,
    'non-directional casts keep the Build 29 cone formula (else branch untouched)':
        ': s*(1.0+0.5*kd)' in magic and ': s*(1.55+0.75*kd)' in magic
        and 'let directional = castAxis != nil' in magic,
    'other five spells emit from the same mouthRay point (no shift, no nozzle flag)':
        'nozzle: effect == .fire && castAxis != nil' in magic
        and 'if custom3D {guard let mouth=stage.mouthPoint() else{emissionCarry=0;return};start=mouth}' in magic
        and 'let spellMul=CGFloat(SpellStyle.nonFireScale(level: flameSize, effect: Magic.allCases.firstIndex(of: effect) ?? 0))' in magic,

    # ---------------------------------------------------------------- 4. regressions
    'No.040 / No.043 guards kept (fireMaxSizeGain, mouth tip share, natural fire palette)':
        'static let fireMaxSizeGain: Double = 1.70' in core
        and 'static func fireLayerGain(effect: Int, name: String, scale rawScale: Double, flame rawFlame: Double) -> Double' in core
        and 'public static let mouthTipLowerShare: Double = 0.25' in (ios / 'CreatureLabPose.swift').read_text()
        and 'heat=(1.0, 0.99+(0.86-0.99)*t, 0.94+(0.46-0.94)*t)' in magic,
    'No.041 hand control kept: 体/顔 pill, rotate drag, pinch resize, 10 pt threshold':
        'if displayMode != 2 && creature != 0 && customScene == nil { AdjustModePill(mode:$adjustMode) }' in magic
        and 'headYaw=MagicModelAdjust.headDragYaw(startDeg:dragStartHeadYaw,deltaX:tx)' in magic
        and 'modelScale=MagicModelAdjust.liveScale(pinchStartScale*Double(value))' in magic
        and 'if adjustMode == 1 {' in magic,
    'No.042 + 0824191 kept: on-screen fallback when the mouth projection is off-screen':
        'var start = front ? aim : CGPoint(x:size.width*0.5,y:size.height*0.60)' in magic
        and 'if let ray = stage.mouthRay() {' in magic,
    'No.044/No.045 kept: bold モデル調整 DisclosureGroup (LIVE + AR), compact translucent panel, eye buttons':
        'DisclosureGroup(tr("モデル調整"),isExpanded:$modelPanelOpen)' in magic
        and 'DisclosureGroup(tr("モデル調整"),isExpanded:$modelPanelOpen)' in ar
        and magic.count('.disclosureGroupStyle(ModelAdjustDisclosureStyle())') == 1
        and ar.count('.disclosureGroupStyle(ModelAdjustDisclosureStyle())') == 1
        and 'static let maxHeightFactor: Double = 0.40' in core
        and 'static let glassOpacity: Double = 0.70' in core
        and 'struct ViewingModeControls: View' in magic
        and 'if displayMode == 2 && capture.media.recording {' in magic,
    'AR placement / reset untouched: tap-to-place and ↩ button still present':
        'Image(systemName:"arrow.uturn.backward")' in ar
        and 'UITapGestureRecognizer' in ar and '@objc func place(' in ar
        and 'struct ARPlacementScreen' in ar
        and 'ARPlacementScreen(capture:capture)' in magic,
    'T-set 🌐 言語 (Language) label untouched':
        'private var languageSettingLabel: String' in app
        and '🌐 \\(base) (Language)' in app
        and 'langLabel=tr("言語")' in kotlin,

    # ---------------------------------------------------------------- 5. build + wiring
    'Build 31 version bump (1.0.3 / CURRENT_PROJECT_VERSION 31 in project.yml and pbxproj)':
        "MARKETING_VERSION: '1.0.3'" in project and "CURRENT_PROJECT_VERSION: '31'" in project
        and pbx.count('CURRENT_PROJECT_VERSION = 31') == 2
        and pbx.count('MARKETING_VERSION = 1.0.3') == 2,
    'No.046 contract is wired into run-no007.sh':
        'python3 tests/no046_build30_contract.py' in run_no007,
    'No.046 preview tooling ships in the repo':
        (root / 'tools/lab/ar_build30_ui_mock.js').exists()
        and (root / 'tools/lab/ar_build30_ui_sheets.py').exists()
        and (root / 'tools/lab/ar_build30_nozzle_preview.py').exists(),
}

failed = [name for name, ok in checks.items() if not ok]
for name, ok in checks.items():
    print(('PASS ' if ok else 'FAIL ') + name)
print(f'No.046 Build 30 (モデル調整 subtitle / 長押し移動 / 口先ノズル) contract: '
      f'{len(checks) - len(failed)}/{len(checks)} PASS (source level)')
sys.exit(1 if failed else 0)
