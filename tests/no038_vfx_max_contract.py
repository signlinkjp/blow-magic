"""No.038 source contract: AR MAGIC!! all-six MAX effects, 迫力 slider, モデル調整 (size / pitch /
yaw), instant AR placement and the cleaned-up guidance text.

Source-level invariants (the rendered look and real ARKit behaviour are device checks; the pure
numbers are tested by tests/vfx/main.swift and tests/ar-fast/main.swift):

1. all six spells are scaled by the 迫力 slider (50%–200%, default MAX): SceneKit rig applies
   size / density / speed / spread / alpha, LIVE canvas uses MagicVfxCore.liveSpawn and the same
   size / speed / spread / opacity factors, and both screens share `@AppStorage("magic.vfxPower")`;
2. モデル調整 adds size (0.4×–2.5× LIVE, 0.1×–5× AR), up/down pitch (-45°…+45°) and left/right
   yaw, persisted in `magic.modelScale` / `magic.modelPitch` / `magic.modelYaw`; the LIVE stage
   transforms the model root and the AR content node, so the mouth origin, light and the VFX
   rig's local +X emission direction all follow;
3. AR MAGIC no longer waits for floor detection: no planeDetection / raycast / estimatedPlane
   anywhere in ARPlacement.swift, a tap or ここに置く places straight in front of the camera via
   ARPlacementPolicy.frontPoint / frontYaw, and 配置を戻す clears it for re-placement;
4. new UI labels exist for all 12 languages, and the old floor-scan guidance is gone from the
   iOS screens (the catalog keeps the legacy keys for the untouched Android prototype).
"""
import json
import re
import sys
from pathlib import Path

root = Path(__file__).resolve().parents[1]
ios = root / 'ios/BlowMagic'
android = root / 'android/app/src/main/java/jp/signlink/blowmagic'

core = (ios / 'MagicVfxCore.swift').read_text()
vfx = (ios / 'ARMagicVfx.swift').read_text()
ar = (ios / 'ARPlacement.swift').read_text()
policy = (ios / 'ARPlacementPolicy.swift').read_text()
magic = (ios / 'MagicScreen.swift').read_text()
stage = (ios / 'CreatureStage.swift').read_text()
home = (ios / 'BlowMagicApp.swift').read_text()
catalog = json.loads((root / 'localization/catalog.json').read_text())
run_no007 = (root / 'tests/run-no007.sh').read_text()
preview = root / 'tools/lab/ar_vfx_max_preview.py'

home_code = home.split('static let catalog')[0]

checks = {
    # 1. all-six MAX + 迫力 slider
    'core declares 50%–200% with MAX default and the four presets':
        'static let scaleMin: Double = 0.5' in core and 'static let scaleMax: Double = 2.0' in core
        and 'static let scaleDefault: Double = 2.0' in core
        and '("控えめ", 0.5), ("標準", 1.0), ("大", 1.5), ("MAX", 2.0)' in core,
    'scale factors cover size / density / alpha / speed / spread / stretch':
        all(tok in core for tok in (
            'static func sizeScale', 'static func densityScale', 'static func alphaScale',
            'static func speedScale', 'static func spreadScale', 'static func stretchScale',
            '1 + 0.6 * (clampScale(raw) - 1)', '1 / (1 + 0.25 * (s - 1))')),
    'core liveCap is 280 and holds MAX live counts':
        'static let liveCap: Double = 280' in core,
    'SceneKit rig scales size (incl. size curve), velocity, spread, stretch and opacity curve':
        all(tok in vfx for tok in (
            'func update(power raw: Double, effect: Int, origin: SCNVector3, scale rawScale: Double = MagicVfxCore.scaleStandard, flame rawFlame: Double = 1)',
            'private func applyScale(_ raw: Double, flame: Double = 1)', 'MagicVfxCore.sizeScale(raw)',
            'MagicVfxCore.speedScale(raw)', 'MagicVfxCore.spreadScale(raw)',
            'MagicVfxCore.stretchScale(raw)', 'MagicVfxCore.alphaScale(raw)',
            'spec.sizeCurve.map { $0 * CGFloat(size * gain) }',
            'spec.opacityCurve.map { $0 * CGFloat(alpha) }',
            'MagicVfxCore.birthRate(item.layer, power: p, scale: s)')),
    'bubble, ice and petals get their own layered VFX and procedural textures':
        all(tok in vfx for tok in (
            'case (1, "film"):', 'case (1, "globules"):', 'case (1, "glints"):',
            'case (3, "shards"):', 'case (3, "core"):', 'case (3, "snow"):',
            'case (5, "petals"):', 'case (5, "ribbons"):', 'case (5, "sparkles"):',
            'makeBubble(seed:', 'makeGlint()', 'makeIceShard()', 'makePetal(seed:',
            '_ = bubble; _ = glint; _ = iceShard; _ = petal')),
    'AR feeds the 迫力 slider into the rig':
        'vfx.update(power:vfxOwned ? simulation.power:0,effect:vfxOwned ? parent.effect:-1,origin:SCNVector3(Float(m.x),Float(m.y),Float(m.z)),scale:parent.vfxPower,flame:parent.flame)' in ar
        and '@AppStorage("magic.vfxPower") private var vfxPower = MagicVfxCore.scaleDefault' in ar,
    'LIVE canvas applies 迫力 to spawn budget, size, speed, spread and opacity':
        all(tok in magic for tok in (
            'MagicVfxCore.liveSpawn(power:power,live:particles.count,dt:dt,carry:&carry,scale:vfxScale)',
            'let sizeMul=CGFloat(MagicVfxCore.sizeScale(vfxScale))',
            'let speedMul=CGFloat(MagicVfxCore.speedScale(vfxScale))',
            'let spreadMul=CGFloat(MagicVfxCore.spreadScale(vfxScale))',
            'let vfxDim=MagicVfxCore.alphaScale(vfxScale)',
            '*sizeMul', '*spreadMul', '*speedMul',
            '*(effect == .fire ? flame : 1)*(fireNozzle ? CGFloat(FireNozzle.coneScale) : 1)*CGFloat(MagicVfxCore.sizeScale(vfxScale))',
            '@AppStorage("magic.vfxPower") private var vfxPower = MagicVfxCore.scaleDefault')),
    'both modes expose the 迫力 control UI':
        'struct VfxPowerControl: View' in magic
        and magic.count('VfxPowerControl(value:$vfxPower') >= 2
        and 'VfxPowerControl(value:$vfxPower, compact:false)' in ar
        and 'VfxPowerControl(value:$vfxPower, compact:true)' in ar,

    # 2. モデル調整: size / pitch / yaw, persisted, follows magic
    'LIVE and AR persist model scale / pitch / yaw via AppStorage':
        '@AppStorage("magic.modelScale")' in magic and '@AppStorage("magic.modelPitch")' in magic
        and '@AppStorage("magic.modelYaw")' in magic
        and '@AppStorage("magic.modelScale")' in ar and '@AppStorage("magic.modelPitch")' in ar
        and '@AppStorage("magic.modelYaw")' in ar,
    'model adjustment is a compact collapsible panel on both modes':
        'struct ModelAdjustControls: View' in magic
        and 'DisclosureGroup(tr("モデル調整"),isExpanded:$modelPanelOpen)' in magic
        and 'DisclosureGroup(tr("モデル調整"),isExpanded:$modelPanelOpen)' in ar
        and 'ModelAdjustControls(scale:$scale,pitch:$pitch,yaw:$yaw,showYaw:true,scaleRange:0.1...5,yawEnabled:!faceMode)' in ar
        and 'ModelAdjustControls(scale:$modelScale,pitch:$modelPitch,yaw:$modelYaw,showYaw:true,scaleRange:MagicModelAdjust.scaleMin...MagicModelAdjust.scaleMax)' in magic,
    'LIVE passes scale / pitch / yaw into the 3D stage and the 2D fallback':
        'CreatureStageView(handle:stage,kind:creature,customScene:customScene,customAnchor:customXYZ,customYaw:customYaw,modelScale:modelScale,modelPitch:modelPitch,modelYaw:modelYaw,panelOpen:displayMode != 2)' in magic
        and 'var modelScale:Double=MagicModelAdjust.scaleDefault' in stage
        and 'var modelPitch:Double=MagicModelAdjust.pitchDefault' in stage
        and 'var modelYaw:Double=0' in stage
        and 'MagicModelAdjust.liveFallbackPoint(x:m.x,y:m.y,flip:layout.flip,pitchDeg:modelPitch)' in magic
        and 'MagicModelAdjust.liveFallbackPoint(x:x,y:y,flip:l.flip,pitchDeg:modelPitch)' in magic
        and 'min(size.width,size.height)*0.155*CGFloat(MagicModelAdjust.liveScale(modelScale))' in magic,
    'LIVE stage transform scales around the feet, tilts around the body centre and yaws':
        all(tok in stage for tok in (
            'func setModelAdjust(scale: Double, pitch: Double, yaw: Double = 0)',
            'MagicModelAdjust.liveScale(scale)', 'MagicModelAdjust.livePitchXDegrees(up)',
            'let yawM = Mat4.rotation(axis: Vec3(0, 1, 0), degrees: uy)',
            'let user = yawM * pitchM * scaleM',
            'creatureRoot.simdTransform = CreatureStageLighting.simd(offset * user * CreatureStageCore.rootMatrix(resolved.frame) * normaliseMatrix)',
            'let stageMatrix = om * um * CreatureStageCore.rootMatrix(stageFrame) * normaliseMatrix',
            'let anchorWorld = stageMatrix.transform(pose.mouthWorld)',
            'let placedSocket = stageMatrix.transform(socket)')),
    'LIVE mouthPoint follows the transformed creatureRoot (same existing projection)':
        'let matrix = creatureRoot.simdWorldTransform' in stage and 'let placed = matrix * SIMD4<Float>(Float(world.x), Float(world.y), Float(world.z), 1)' in stage,
    'imported LIVE model takes the same scale / pitch / yaw':
        'customBaseScale=placed.scale*modelScaleValue' in stage
        and 'rig.scale=SCNVector3(Float(customBaseScale)' in stage
        and 'private func applyCustomAdjust()' in stage
        and 'MagicModelAdjust.liveYaw(custom: customYawValue, shared: modelYawValue)' in stage
        and 'simd_quatf(angle:yaw,axis:simd_float3(0,1,0)) * simd_quatf(angle:pitch,axis:simd_float3(1,0,0))' in stage,
    'AR content node carries yaw × local-Z pitch so the mouth rig, light and emission follow':
        'let q=MagicModelAdjust.arOrientation(yawRadians:aimYaw,pitchDeg:parent.pitch)' in ar
        and 'content.simdOrientation=simd_quatf(ix:Float(q.x),iy:Float(q.y),iz:Float(q.z),r:Float(q.w))' in ar
        and 'let presence=Float(ARPlacementPolicy.frontPresence)' in ar
        and 'content.scale=SCNVector3(scale*presence,scale*presence,scale*presence)' in ar
        and 'detail.updateWorld(time:simulation.time,power:simulation.power,effect:parent.effect,vfxScale:parent.vfxPower)' in ar
        and 'MagicVfxCore.mouthGlow(effect:effect,power:power,time:time,scale:vfxScale)' in stage,
    'AR model adjust reset restores scale 1, pitch 0 and yaw 0':
        'Button(tr("リセット")) { scale=1; pitch=0; yaw=0 }' in ar,

    # 3. instant AR placement, no floor detection
    'ARPlacement no longer configures plane detection or raycasts':
        'planeDetection' not in ar.replace('// No.038: floor detection is gone. No planeDetection scan, no waiting for a horizontal', '')
        and 'raycast' not in ar.replace('// No.038: a pan simply re-centres the creature in front of the camera (no raycast needed).', '').replace('/// No.038: instant front placement — no plane detection, no raycast, no waiting.', '')
        and 'tryPlacement' not in ar and 'existingPlane' not in ar and 'estimatedPlane' not in ar,
    'AR session still runs world tracking with light estimation':
        'let config=ARWorldTrackingConfiguration()' in ar and 'config.isLightEstimationEnabled=true' in ar,
    'instant front placement uses the shared policy and places a facing anchor':
        'func placeInFront()' in ar
        and 'let p=ARPlacementPolicy.frontPoint(cameraX:cx,cameraY:cy,cameraZ:cz,forwardX:fx,forwardZ:fz)' in ar
        and 'let yawRad=ARPlacementPolicy.frontYaw(placeX:p.x,placeZ:p.z,cameraX:cx,cameraZ:cz)' in ar
        and 'let q=simd_quatf(angle:Float(yawRad),axis:SIMD3<Float>(0,1,0))' in ar
        and 'transform.columns.3=SIMD4<Float>(Float(p.x),Float(p.y),Float(p.z),1)' in ar
        and 'let next=ARAnchor(transform:transform)' in ar
        and 'anchor=next;view.session.add(anchor:next)' in ar,
    'tap anywhere before placement places immediately; the button does too':
        'if content == nil { placeInFront() }' in ar
        and 'quickPlace += 1' in ar
        and 'if quickPlace != c.lastQuickPlace { c.lastQuickPlace=quickPlace; c.placeInFront() }' in ar
        and 'var lastQuickPlace=0' in ar,
    '配置を戻す clears the placed model for re-placement and the back button stays':
        ar.count('tr("配置を戻す")') >= 2 and 'reset += 1' in ar
        and 'backTitle' in ar and 'Button(backTitle) { screenVisible=false;touch=false;arMedia.stop();dismiss() }' in ar
        and 'message(tr("配置しました。長押しで発射"))' in ar,
    'policy front placement constants: 0.95–1.25 m ahead, 1.10 m below the lens, presence 1.35':
        'static let frontDistance: Double = 1.05' in policy
        and 'static let frontDistanceMin: Double = 0.95' in policy
        and 'static let frontDistanceMax: Double = 1.25' in policy
        and 'static let frontDrop: Double = 1.10' in policy
        and 'static let frontPresence: Double = 1.35' in policy
        and 'static func frontPoint(' in policy and 'static func frontYaw(' in policy,
    'old floor-scan guidance is gone from the iOS AR screen and home':
        all(s not in ar for s in ('床にカメラを向け', '床を認識できません', '空間を認識中です', '床をタップして配置', '床を再認識'))
        and '画面をタップして目の前に配置' in ar and 'ここに置く' in ar and 'タップで配置' in ar
        and '床にドラゴンや恐竜を置いて' not in home_code
        and 'AR：床をタップして配置' not in home_code
        and 'タップで目の前に出現。6種類の魔法を放てる' in home_code
        and 'AR：タップで目の前に配置。大きさ・向き・迫力を調整して魔法を放てます。' in home_code,

    # 4. 12-language catalog
    'new No.038 labels exist in all 12 languages and both string tables':
        all(k in catalog['strings'] and len(catalog['strings'][k]) == 12 and catalog['strings'][k][0] == k
            for k in ('魔法の迫力', '控えめ', 'MAX', 'モデル調整', '上下の向き', '左右の向き',
                      'ここに置く', '配置を戻す', '画面をタップして目の前に配置',
                      '配置しました。長押しで発射', 'タップで配置'))
        and '「魔法の迫力」' not in home
        and '魔法の迫力' in home and '魔法の迫力' in (android / 'MainActivity.kt').read_text(),

    # 5. tests and preview ship
    '新 test files wired into run-no007.sh':
        'tests/ar-fast/main.swift' in run_no007 and 'python3 tests/no038_vfx_max_contract.py' in run_no007
        and 'ios/BlowMagic/ARPlacementPolicy.swift' in run_no007,
    'six-spell MAX preview script exists':
        preview.exists() and all(v in preview.read_text() for v in ('fire', 'wind', 'water', 'bubble', 'ice', 'petals')),
}

failed = [name for name, ok in checks.items() if not ok]
for name, ok in checks.items():
    print(('PASS ' if ok else 'FAIL ') + name)
print(f'No.038 VFX MAX / model adjust / instant AR placement contract: {len(checks) - len(failed)}/{len(checks)} PASS (source level)')
sys.exit(1 if failed else 0)
