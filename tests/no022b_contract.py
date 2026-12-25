"""No.022-B source contracts: the real 3D creature is wired into the shipping AR screen.

These are structural checks — they prove the wiring exists and that the surrounding guarantees
were kept. They are not a substitute for the render checks, which need a device and are listed as
unverified in NO022-B-STAGE.md.
"""
from pathlib import Path

root = Path(__file__).resolve().parents[1]
main = (root / 'android/app/src/main/java/jp/signlink/blowmagic/MainActivity.kt').read_text()
stage = (root / 'android/app/src/main/java/jp/signlink/blowmagic/CreatureStageView.kt').read_text()
core_k = (root / 'android/app/src/main/java/jp/signlink/blowmagic/CreatureStageCore.kt').read_text()
rig_k = (root / 'android/app/src/main/java/jp/signlink/blowmagic/CreatureLabRig.kt').read_text()
live = (root / 'ios/BlowMagic/MagicScreen.swift').read_text()
ios_stage = (root / 'ios/BlowMagic/CreatureStage.swift').read_text()
core_s = (root / 'ios/BlowMagic/CreatureStageCore.swift').read_text()
pose = (root / 'ios/BlowMagic/CreatureLabPose.swift').read_text()
gradle = (root / 'android/app/build.gradle.kts').read_text()

checks = {
    # --- Android: the 3D stage is part of the shipping screen, driven by the real microphone
    'Android stage is in the shipping screen':
        'stage=CreatureStageView(this)' in main and 'root.addView(stage,FrameLayout.LayoutParams(-1,-1))' in main,
    'Android real mic power drives the stage':
        'stage?.setPower(p)' in main and '? sfx.blocksMic()' not in main,
    'Android stage replaces the software creature':
        'stageKind=kind; view.visibility=View.VISIBLE; view.setCreature(kind)' in main and 'particles.setCreature(0)' in main,
    'Android stage falls back when a model is missing':
        'stageAssetsAvailable()' in main and 'particles.setCreature(kind)' in main,
    'Android face tracking feeds the stage':
        'stage?.setAim(x,y,true)' in main and 'stage?.setAim(0f,0f,false)' in main,
    # No.023-J moved the stage mouth into a local so a 3D mouth is still only used when the
    # software creature is off; the intent (magic starts at the measured 3D mouth) is unchanged.
    'Android magic starts at the 3D mouth':
        'val projectedMouth=if(creature==0)stageMouth?.invoke() else null' in main
        and 'projectedMouth?.let { sx=it.x; sy=it.y }' in main,
    'Android photo and video composite the 3D layer':
        'CreatureStageCore.fillRect(view.width.toFloat(),view.height.toFloat(),w.toFloat(),h.toFloat())' in main
        and 'view.snapshotBitmap(pw,ph)' in main,
    'Android stage lifecycle':
        'stage?.resume()' in main and 'stage?.pause()' in main and 'stage?.release()' in main,
    'Android jaw is independent of the clip':
        'writeBone(spec.jawBone, jawEntity, CreatureLabRig.rotation(spec.jawAxis, spec.jawOpenSign * pose.jawDegrees))' in stage,
    'Android head turns around a measured axis':
        'CreatureLabRig.inverseDirection(world' in stage,
    'Android mouth is projected for the magic origin':
        'CreatureStageCore.project(mouthWorld, viewProjection' in stage,
    'Android stage renders transparent over the camera':
        'clearColor = doubleArrayOf(0.0, 0.0, 0.0, 0.0)' in stage and 'isOpaque = false' in stage,
    'Android filament ships in the release variant':
        'implementation("com.google.android.filament:filament-utils-android:1.74.0")' in gradle
        and 'debugImplementation("com.google.android.filament' not in gradle,
    'Android stage assets ship':
        'sourceSets { getByName("main") { assets.srcDir("../../assets/creaturelab") } }' in gradle,

    # --- iOS
    # No.023-H/I pass the imported static scene through the same shipping stage view.
    'iOS stage is in the shipping screen':
        'CreatureStageView(handle:stage,kind:creature,customScene:customScene,customAnchor:customXYZ,customYaw:customYaw,modelScale:modelScale,modelPitch:modelPitch,modelYaw:modelYaw,panelOpen:displayMode != 2)' in live,
    # No.023-B guards the shot with the camera state and the lab fixture, so the exact
    # call changed; the intent (real mic power reaches the 3D stage) is unchanged.
    'iOS real mic power drives the stage':
        'stage.setPower(capture.cameraStatus.isEmpty || labFixture ? power : 0)' in live,
    'iOS face tracking feeds the stage':
        'stage.setAim(aimPoint, in: size)' in live,
    'iOS magic starts at the 3D mouth':
        'if let ray = stage.mouthRay()' in live and 'start = ray.point' in live,
    # No.042 audit: an off-screen mouth projection (big 大きさ / turned head) must fall back to
    # the former on-screen start instead of silently emitting nothing.
    'iOS LIVE keeps the on-screen fallback when the mouth projection is nil':
        'guard let ray = stage.mouthRay() else' not in live
        and 'var start = front ? aim : CGPoint(x:size.width*0.5,y:size.height*0.60)' in live
        and 'if let ray = stage.mouthRay()' in live and 'axis = ray.direction' in live,
    'LIVE uses the head axis before face or screen targeting':
        'mouthAxis = pose.aimWorld' in ios_stage
        and 'Float(axis.z), 0)' in ios_stage
        and 'end.x - point.x' in ios_stage and 'end.y - point.y' in ios_stage
        and 'axis = ray.direction' in live
        and 'castAxis != nil || front' in live
        and 'if let d = castAxis {' in live
        and 'vx = (d.x*cos(angle) - d.y*sin(angle))*magnitude' in live
        and 'vy = (d.x*sin(angle) + d.y*cos(angle))*magnitude' in live,
    # No.023-I: an imported static 3D scene takes the same capture path as the built-in model.
    # No.034: the snapshot is rendered at the output's pixel size (outSize), not the point size.
    'iOS photo and video composite the 3D layer':
        'if (creature != 0 || custom3D), let scene=stage.snapshot(size:outSize)' in live,
    'iOS software creature is skipped when the 3D one draws':
        'if creature != 0 && !stage.ready {' in live,
    # No.024: the mouth is model space, so it is placed by creatureRoot before the same camera
    # projects it (the bare model-space projection put the socket off the creature).
    'iOS mouth is projected by the same camera':
        'let matrix = creatureRoot.simdWorldTransform' in ios_stage and 'matrix * SIMD4<Float>(Float(world.x)' in ios_stage
        and 'sceneView.projectPoint(SCNVector3(placed.x' in ios_stage,
    'iOS jaw and gaze come from the shared cue':
        'pose.update(time: seconds, breathPower: state.power, stage: cue)' in ios_stage,
    'iOS stage renders over the camera':
        'sceneView.backgroundColor = .clear' in ios_stage and 'scene.background.contents = nil' in ios_stage,
    'iOS blink has follow-through':
        'Mat4.scale(1, 1 - 0.8 * stage.blink, 1)' in pose and 'stage.blinkDip' in pose,

    # --- both platforms share one performance layer
    'shared performance step is pure state':
        'fun step(previous: State, input: Input, spec: CreatureLabRig.CreatureSpec): State' in core_k
        and 'public static func step(previous: State, input: Input, spec: CreatureLabSpec) -> State' in core_s,
    'jaw comes from the measured rig':
        'val jaw = CreatureLabRig.jawDegrees(spec, power, seconds)' in core_k
        and 'let jaw = CreatureLabPose.jawDegrees(spec: spec, breathPower: power, seconds: seconds)' in core_s,
    'settle back to idle exists':
        'SETTLE_SECONDS' in core_k and 'settleSeconds' in core_s,
    'blink is suppressed mid cast':
        'if (breathPower > 0.55f) return Blink(0f)' in core_k
        and 'if breathPower > 0.55 { return Blink(amount: 0) }' in core_s,
    'gaze is clamped and damped':
        'MAX_HEAD_YAW' in core_k and 'maxHeadYaw' in core_s and 'exp(-dt * 7.5f)' in core_k,
    'magic origin is the measured mouth socket':
        'fun mouthWorld(spec: CreatureSpec, headWorld: FloatArray, jawWorld: FloatArray)' in rig_k
        and 'public static func mouthWorld(spec: CreatureLabSpec' in core_s,

    # --- framing: both renderers take the placement and camera from one solver
    'shared framing solver exists':
        'fun framing(' in core_k and 'MAX_WIDTH_FRACTION' in core_k
        and 'public static func framing(' in core_s and 'maxWidthFraction' in core_s,
    'framing works from model bounds':
        'data class Bounds(' in core_k and 'public struct Bounds' in core_s,
    'Android stage applies the resolved placement and camera':
        'CreatureStageCore.framing(bounds' in stage and 'CreatureStageCore.rootMatrix(resolved.frame)' in stage
        and 'val cam = framing.camera' in stage,
    'iOS stage applies the resolved placement and camera':
        'CreatureStageCore.framing(bounds: bounds' in ios_stage
        and 'CreatureStageCore.rootMatrix(resolved.frame)' in ios_stage
        and 'let cam = resolved.camera' in ios_stage,
    'iOS bounds include the node transforms':
        'nodeWorld' in pose and 'nodeMatrix.transform(' in pose,
    'launch intent syncs the creature dropdown':
        'modelChoice.setSelection(totalStage-1,false)' in main,

    # --- guarantees that must not regress
    'no Ashwing asset referenced':
        'Ashwing' not in stage and 'Ashwing' not in ios_stage,
    'no pseudo breath input':
        'AudioRecord' not in stage and 'AVAudioEngine' not in ios_stage,
    'no new untranslated strings':
        'tr("' not in stage and 'tr("' not in ios_stage,
}

# No.026-B: structural guards for visual/capture consistency (not a rendered test).
checks.update({
    'iOS cast root invalidated before source resolution':
        'castOrigin=nil' in live and 'if custom3D {guard let mouth=customSource else{emissionCarry=0;return};start=mouth}' in live,
    'Android snapshots preserve the live cast root':
        'if(advance){\n            castActive = power>.025f' in main
        and 'castActive = advance &&' not in main,
    'flame size cannot scale the other five cast roots':
        '*(effect == .fire ? flame : 1)' in live
        and '*(if(effect==2)flame else 1f)' in main,
    'imported cast sound requires a valid mouth projection':
        'let sourceReady = !custom3D || customSource != nil' in live
        and 'val ready=!particles.custom3D || stage?.mouthPoint()!=null' in main,
    'Android idle stage does not force the magic canvas to 60 fps':
        'val high=moving && !batchRequested' in main,
    'imported model lighting is smoothed on both platforms':
        'customLightIntensity +=' in ios_stage
        and 'magicIntensity+=(targetIntensity-magicIntensity)*blend' in stage,
    'Android flame rotation uses degrees instead of radians':
        '120.32f else -120.32f' in main,
    'water highlights are present on both platforms':
        'shine.move(to:CGPoint(x:x-dw*0.16' in live and 'trianglePath.moveTo(x-dw*.16f,y-dh*.54f)' in main,
})

# No.026-C: keep the existing rendering and audio contracts aligned across platforms.
ar_s = (root / 'ios/BlowMagic/ARPlacement.swift').read_text()
ar_k = (root / 'android/app/src/main/java/jp/signlink/blowmagic/ARPlacementActivity.kt').read_text()
audio_s = (root / 'ios/BlowMagic/MagicAudio.swift').read_text()
audio_k = (root / 'android/app/src/main/java/jp/signlink/blowmagic/MagicAudio.kt').read_text()
checks.update({
    'six effect glow strengths match':
        all(v in live for v in ('glowStrength=0.14','glowStrength=0.09','glowStrength=0.54','glowStrength=0.34','glowStrength=0.09','glowStrength=0.08'))
        and '0->.14f;1->.09f;2->.54f;3->.34f;4->.09f;else->.08f' in main,
    'nearly invisible glow is skipped':
        'glowAlpha >= 0.012' in live and 'glowAlpha<.012f' in main,
    'wind respects direction on both platforms':
        'let dir:CGFloat = p.vx >= 0 ? 1 : -1' in live and 'val dir=if(p.vx>=0)1f else -1f' in main,
    'ice highlight and petal variation are aligned':
        '0.45+0.55*abs(sin(p.age*6+p.seed))' in live and '.45f+.55f*abs(sin(p.age*6+p.seed))' in main
        and '0.20+0.34*abs(cos(p.age*5+p.seed))' in live and '.20f+.34f*abs(cos(p.age*5+p.seed))' in main,
    'bone solver sanitizes raw power, timing and target coordinates':
        all(x in core_s for x in ('input.dt.isFinite','input.rawPower.isFinite','input.seconds.isFinite','input.targetX,input.targetY'))
        and all(x in core_k for x in ('input.dt.isFinite()','input.rawPower.isFinite()','input.seconds.isFinite()','input.targetX.isFinite()')),
    'AR environmental light is filtered and reset':
        'filteredARLight +=' in ar_s and 'lastTick=0;filteredARLight=1.0' in ar_s
        and 'filteredARLight+=' in ar_k and 'lastTick=0;filteredARLight=1f' in ar_k,
    'layered audio reserves peak headroom':
        'layered ? 0.50 : 1' in audio_s and 'power*0.25,loop:true' in audio_s and 'strength:0.25,cast:true' in audio_s
        and 'if(layered).50f else 1f' in audio_k and 'power*.25f,loop=true' in audio_k and '.25f,cast=true' in audio_k,
})

for name, ok in checks.items():
    print(('PASS ' if ok else 'FAIL ') + name)
assert all(checks.values()), [n for n, v in checks.items() if not v]
print(f'No.022-B stage source contracts: {len(checks)} PASS')

# No.025-B: the shipped "MY MAGIC CREATURE" importer has its own contract, and it is part of the
# same shared step so the render workflow fails on a regression without editing the workflow.
import subprocess, sys
result = subprocess.run([sys.executable, str(root / 'tests/no025b_contract.py')])
if result.returncode != 0:
    raise SystemExit('No.025-B importer contract failed')
