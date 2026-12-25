#!/usr/bin/env python3
"""No.029 source contract: the four shipping blockers of BLOW MAGIC!! 0.5.0.

The device recording from 12-17 20:31 showed, in one run:

  * LIVE MAGIC frozen on 「カメラ準備中」/「カメラ切替中」 with 「カメラ映像を取得できません」
    after coming back from AR MAGIC and after flipping to the front camera;
  * a photo and a video that ended in 「写真ライブラリへの追加許可が必要です」 with no way out;
  * a front-camera cast that always left in one direction;
  * an imported 3D character that arrived with the preview's own framing.

Each check below pins the decision that fixes one of them, in the file that ships. It is not a
device measurement: the AVFoundation, Photos and SceneKit calls are exercised on a phone and in
the CI simulator, and the pure parts are covered by tests/no029/main.swift.

    python3 tests/no029_contract.py
"""
import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]


def read(path):
    return (ROOT / path).read_text(encoding='utf-8')


results = []


def check(name, ok, detail=''):
    results.append((name, bool(ok), detail))


capture = read('ios/BlowMagic/Capture.swift')
screen = read('ios/BlowMagic/MagicScreen.swift')
ar = read('ios/BlowMagic/ARPlacement.swift')
stage = read('ios/BlowMagic/CreatureStage.swift')
plist = read('ios/BlowMagic/Info.plist')
recovery = read('ios/BlowMagic/CameraRecovery.swift')
photo_save = read('ios/BlowMagic/PhotoSave.swift')
aim = read('ios/BlowMagic/MouthAimCore.swift')
placement = read('ios/BlowMagic/CustomStagePlacement.swift')
catalog = json.loads(read('localization/catalog.json'))
app = read('ios/BlowMagic/BlowMagicApp.swift')
main_kt = read('android/app/src/main/java/jp/signlink/blowmagic/MainActivity.kt')

# ---------------------------------------------------------------- 1. the camera cannot stay stopped
check('one state machine decides every camera action',
      'CameraRecovery.decide(mode:desired, wired:wired, running:session.isRunning, state:&recovery, now:now)' in capture
      and 'static func decide(mode: Mode, wired: Bool = true, running: Bool, state: inout State, now: TimeInterval) -> Action' in recovery)
check('a live screen asks for the camera even when the object still thinks it is active',
      'if isActive && desired == .live { return }' in capture
      and 'guard !isActive else { return }' not in capture)
check('the live and AR screens set one explicit mode instead of starting and stopping each other',
      'private func setMode(_ mode: CameraRecovery.Mode)' in capture
      and 'setMode(.audioOnly)' in capture and 'setMode(.off)' in capture
      and 'desiredMode = .live' in capture)
check('an interruption is a timestamp with a grace, never a latch',
      'var interruptedAt: TimeInterval? = nil' in recovery
      and 'static func grace(reason: Int) -> TimeInterval' in recovery
      and 'interrupted = false' not in capture and 'self.interrupted=true' not in capture
      and 'if let at = state.interruptedAt {' in recovery)
check('the interruption reason is read from the notification',
      'AVCaptureSessionInterruptionReasonKey' in capture)
check('a session that stopped is restarted, and a session that keeps failing is replaced',
      'if !session.isRunning || quiet' not in capture  # the old half-recovery is gone
      and 'private func rebuildSession()' in capture
      and 'session.inputs.forEach { session.removeInput($0) }' in capture
      and 'session.outputs.forEach { session.removeOutput($0) }' in capture
      and 'let fresh = AVCaptureSession()' in capture)
check('the rebuilt session is published to the preview layer',
      '@Published private(set) var previewSession = AVCaptureSession()' in capture
      and 'if self.previewSession !== fresh { self.previewSession = fresh }' in capture
      and 'CameraPreview(session:capture.previewSession' in screen
      and 'if view.preview.session !== session { view.preview.session = session }' in capture)
check('a watchdog reconciles once a second on the capture queue',
      'timer.schedule(deadline:.now()+1,repeating:1)' in capture
      and 'timer.setEventHandler{[weak self] in self?.heartbeat()}' in capture
      and 'private func heartbeat()' in capture)
check('the "camera is ready" note is cleared by a real frame, not by isRunning',
      'let clearNote = analysisEnabled && !statusReady' in capture
      and 'if clearNote { publishStatus("") }' in capture
      and 'self.cameraStatus = ""' not in capture)
check('returning from AR waits for the device and retries instead of starting into the hand-off',
      'static let arHandoff: TimeInterval = 0.55' in recovery
      and 'func resumeAfterAR()' in capture
      and 'requestCamera(handoff: CameraRecovery.arHandoff)' in capture
      and 'onDismiss:{ if phase == .active { capture.resumeAfterAR() } }' in screen)
check('the AR screen no longer stops the camera its host screen owns',
      'arMedia.stop();capture.stop();dismiss()' not in ar
      and '.onDisappear { screenVisible=false;touch=false;arMedia.stop() }' in ar
      and 'arMedia.stop();capture.stop()}' in ar)  # the background branch keeps its stop
check('a stall after the first-frame window is recovered, not waited on forever',
      'static let firstFrameTimeout: TimeInterval = 1.8' in recovery
      and 'static let silentTimeout: TimeInterval = 1.0' in recovery
      and 'static let backoff: [TimeInterval] = [0.30, 0.60, 1.20, 2.40]' in recovery
      and 'static let maxAttempts = 4' in recovery)

# No.028-C: device report #78842, 「カメラ切り替えしたらインカメラじゃなくて、画面反転しただけ」.
# The camera being left stayed running and kept delivering frames; those frames read as health,
# the policy answered 「何もしない」, `configure()` never ran and only the mirror flipped.
check('a switch is settled by the input the session really holds, not by frames',
      'let wired = inputPosition == wantedPosition' in capture
      and 'private var inputPosition: AVCaptureDevice.Position?' in capture
      and 'if wired && !state.switchPending && healthy(state: state, running: running, now: now) {' in recovery)
check('a pending switch cannot be cleared by a frame from the camera being left',
      'var switchPending = false' in recovery
      and 'static func noteSwitch(state: inout State, now: TimeInterval) {' in recovery
      and 'state.switchPending = true' in recovery
      and 'state.switchPending = false' in recovery)
check('the switch is handed over with the camera it switches to, in one step',
      'let position: AVCaptureDevice.Position = front ? .front : .back' in capture
      and capture.index('CameraRecovery.noteSwitch(state:&self.recovery', capture.index('func switchCamera()'))
          < capture.index('self.configuredPosition = position', capture.index('func switchCamera()')))
check('a camera request does not restart a session that already has that camera',
      'if configured && wired && !session.isRunning {' in capture
      and capture.count('CameraRecovery.noteSwitch') == 1)
check('the preview mirror follows the camera the preview really shows',
      '@Published private(set) var previewFront = false' in capture
      and 'CameraPreview(session:capture.previewSession,front:capture.previewFront)' in screen
      and 'if self.previewFront != showing { self.previewFront = showing }' in capture)

# ---------------------------------------------------------------- 2. saving works and explains itself
check('both photo-library usage descriptions ship',
      'NSPhotoLibraryAddUsageDescription' in plist and 'NSPhotoLibraryUsageDescription' in plist)
check('the save path is a decision, not a single request',
      'PhotoSave.step(addOnly:addOnly, readWrite:readWrite)' in capture
      and 'PhotoSave.writeLevel(addOnly:addOnly, readWrite:readWrite)' in capture
      and 'enum PhotoSaveStep' in photo_save)
check('both the add-only and the full-access switch are asked for',
      'requestAuthorization(for:.addOnly)' in capture
      and 'requestAuthorization(for:.readWrite)' in capture
      and 'authorizationStatus(for:.addOnly)' in capture
      and 'authorizationStatus(for:.readWrite)' in capture)
check('a refused save offers the Settings app',
      'UIApplication.openSettingsURLString' in capture
      and 'func openSettings()' in capture
      and 'func dismissSettingsHint()' in capture
      and '端末のアプリ設定を開く' in screen
      and 'media.openSettings()' in screen)
check('a refused save says which permission and where',
      'PhotoSave.message(for:.blocked)' in capture
      and '写真の保存が許可されていません。設定アプリで許可してください。' in catalog['strings'])
check('a save that worked is confirmed with a toast',
      'func flash(_ text:String)' in capture
      and 'self.flash(tr("写真アプリに保存しました"))' in capture
      and 'if let toast=media.toast' in screen)
check('a video is checked to exist before it is handed to Photos',
      'guard FileManager.default.fileExists(atPath:url.path) else' in capture)
check('a save leaves the record button usable in every outcome',
      capture.count('self.busy=false') >= 3)
check('a refused save is still reported to the haptics as a failure',
      'onHaptic?(.failed)' in capture and 'onHaptic?(.saved)' in capture)

# ---------------------------------------------------------------- 3. the front cast follows the mouth
check('the aim is solved in image space from the nose and the lip corners',
      'MouthAimCore.solve(.init(hasNose: !nose.isEmpty' in capture
      and 'face.landmarks?.nose?.normalizedPoints' in capture
      and 'cornerAngle = atan2(-Double(right.y - left.y), Double(right.x - left.x))' in capture)
check('the aim is smoothed between face passes',
      'MouthAimCore.smooth(previous: self.lastAim, target: solved, dt: dt)' in capture
      and 'static func smooth(previous:' in aim)
check('the aim is clamped and deadzoned so an extreme angle cannot break it',
      'static let deadZoneX = 0.10' in aim and 'static let deadZoneY = 0.08' in aim
      and 'static let maxDown = 0.80' in aim and 'static let maxRoll = 0.55' in aim)
check('the emitter throws along that direction instead of always up',
      'let mouthDirection: CGPoint? = {' in screen
      and 'let angle = atan2(direction.y, direction.x) + CGFloat.random(in:-0.30...0.30)' in screen
      and 'vx = cos(angle)*magnitude' in screen and 'vy = sin(angle)*magnitude' in screen)
check('the mouth sample carries the direction in the same space as its point',
      'var direction: CGPoint? = nil' in capture and 'let direction: CGPoint? = nil' not in capture
      and 'aimConfidence' in capture)
check('the back camera keeps its flight-to-target behaviour',
      'if let flight = flight {' in screen and 'MagicMath.flightVelocity(from:Double(start.x),to:Double(aim.x+jitter),seconds:flight)' in screen)

# ---------------------------------------------------------------- 4. the imported character lands properly
check('the imported mesh is taken out of the preview scene it arrived in (No.053: as a private copy)',
      'private func adoptCustom(_ custom:SCNScene)' in stage
      and 'guard let adopted=mesh.clone() as? SCNNode else { return }' in stage
      and 'rig.addChildNode(adopted)' in stage
      and 'custom-stage-camera' in stage)
check('it is placed by the shared solver, not by the preview framing',
      'CustomStagePlacement.solve(lo:' in stage
      and 'customBaseScale=placed.scale*modelScaleValue' in stage and 'rig.scale=SCNVector3(Float(customBaseScale)' in stage
      and 'rig.position=SCNVector3(0,Float(customRigY),0)' in stage
      and 'camera.position=SCNVector3(0,0,Float(placed.cameraDistance))' in stage)
check('the character is normalised to one world unit and stands on a ground line',
      'let scale = 1 / vertical' in placement
      and 'static let groundFraction = 0.66' in placement
      and 'static let heightFraction = 0.50' in placement)
check('a wide character is pulled back rather than clipped',
      'distance *= (widest / 2) / (halfWidth * widthFraction)' in placement
      and 'static let widthFraction = 0.92' in placement)
check('the imported character gets a contact shadow like the built-in ones',
      'shadow.name="custom-shadow"' in stage
      and 'material.diffuse.contents=CreatureStageLighting.shadowImage()' in stage
      and 'shadow.position=SCNVector3(0,Float(placed.feetY),0)' in stage)
check('turning the character rotates it around its own centre',
      # No.038: the same rig orientation now also carries the shared モデル調整 pitch / yaw.
      'let totalYaw=MagicModelAdjust.liveYaw(custom: customYawValue, shared: modelYawValue)' in stage
      and 'rig.simdOrientation=simd_quatf(angle:yaw,axis:simd_float3(0,1,0)) * simd_quatf(angle:pitch,axis:simd_float3(1,0,0))' in stage
      and 'mesh.position=SCNVector3(-(lo.x+hi.x)/2,-(lo.y+hi.y)/2,-(lo.z+hi.z)/2)' in stage)
# No.034: the imported scene is rendered by its own offscreen SCNRenderer at the output size; the
# old drawable-scale snapshot is kept only as the no-Metal fallback.
check('a recording does not snapshot the imported scene at screen scale',
      'func customSnapshot(size:CGSize)->UIImage?' in stage
      and 'renderer.scene=scene; renderer.pointOfView=camera; customRenderer=renderer' in stage
      and 'renderer.snapshot(atTime:0,with:size,antialiasingMode:.multisampling2X)' in stage
      and 'return drawableCustomSnapshot(size:size)' in stage
      and 'sceneView.contentScaleFactor=CGFloat(needed)' in stage
      and 'customView?.customSnapshot(size: size)' in stage)
check('the placement is re-solved on layout',
      'if customScene != nil { applyCustomStage() }' in stage)
check('a scene without a mesh leaves the stage alone; releaseCustom still clears the view (No.050)',
      'guard let mesh=Self.customMeshNode(for:custom) else { return }' in stage
      and 'sceneView.scene=nil;sceneView.isPlaying=false' in stage
      and 'sceneView.scene=nil;sceneView.isPlaying=false' not in stage.split('private func adoptCustom(_ custom:SCNScene)', 1)[1].split('private func releaseCustom()', 1)[0])

# ---------------------------------------------------------------- the four checks are exercised
desktop = read('tests/no029/main.swift')
for name in ['camera recovery', 'the camera switch', 'photo library', 'mouth aim', 'imported character placement']:
    check('the desktop test covers %s' % name, name in desktop)
check('the desktop test runs with the shipping sources',
      'ios/BlowMagic/CameraRecovery.swift' in read('tests/run-no029.sh')
      and 'tests/no029/main.swift' in read('tests/run-no029.sh'))
check('the new message is in all three catalog copies',
      json.dumps('写真の保存が許可されていません。設定アプリで許可してください。', ensure_ascii=False) in app
      and '写真の保存が許可されていません。設定アプリで許可してください。' in main_kt)

# The old latch and the old early return must not come back.
check('no permanent interrupted flag remains',
      not re.search(r'\binterrupted\s*=\s*(true|false)', capture))
check('the AR screen still reports its own media state',
      'arMedia.stop()' in ar)

failed = [r for r in results if not r[1]]
for name, ok, detail in results:
    print(('PASS ' if ok else 'FAIL ') + name + (('  [' + detail + ']') if detail else ''))
print('No.029 contract: %d/%d PASS (source level)' % (len(results) - len(failed), len(results)))
sys.exit(1 if failed else 0)
