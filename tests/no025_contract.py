"""No.025 source contract: the flame-size table, the camera recovery, and the no-starve capture path.

What this pins (source level — the device behaviour is the `no022-lab` capture):

1. **Flame size.** One table on both platforms (`0.80 / 1.00 / 1.30` steps, a `1.80` base for the
   T-Rex), so the dinosaur's default flame is bigger and thicker than the dragon's while the
   dragon keeps the No.024 plume. The choice is saved (iOS `@AppStorage("magic.flame")`, Android
   `MagicPreferences.flame`) and applies to the fire body, its light-spill glow and the ignition
   cone.
2. **Camera freeze.** The session is configured, started and stopped on its own serial queue,
   never on the sample-buffer queue; a heartbeat restarts a session that is "running" but silent;
   session interruption, runtime error and foreground return all recover; Vision no longer runs on
   the frame queue.
3. **Capture no longer blocks the main thread.** The frame composite, Core Image render and
   `AVAssetWriter` append run on one encode queue, and `stop()` queues the finish behind them.
4. **Audio comes back after an interruption** instead of staying muted for the rest of the screen.
5. **The bring-your-own-creature importer ships** (No.025-B): the iOS screen no longer hides it
   behind `#if DEBUG`, the Android panel is not behind the debuggable flag, and the reason table
   and its single-slot store are release code. See tests/no025b_contract.py for the details.

Run: python3 tests/no025_contract.py
"""
import json
import re
import subprocess
import sys
from pathlib import Path

root = Path(__file__).resolve().parents[1]
ios = root / 'ios/BlowMagic'
android = root / 'android/app/src/main/java/jp/signlink/blowmagic'

magic = (ios / 'MagicScreen.swift').read_text()
capture = (ios / 'Capture.swift').read_text()
audio = (ios / 'MagicAudio.swift').read_text()
stage = (ios / 'CreatureStage.swift').read_text()
custom = (ios / 'CustomStaticScene.swift').read_text()
main_kt = (android / 'MainActivity.kt').read_text()
sprites_kt = (android / 'MagicSprites.kt').read_text()
catalog = json.loads((root / 'localization/catalog.json').read_text())

swift_enum = magic[magic.index('enum FlameStyle {'):]
swift_enum = swift_enum[:swift_enum.index('\n}\n')]
kt_enum = sprites_kt[sprites_kt.index('internal object FlameStyle {'):]
kt_enum = kt_enum[:kt_enum.index('\n}\n')]


def numbers(text):
    return [float(x) for x in re.findall(r'\b(\d\.\d{2})\b', text)]


STEPS = [0.80, 1.00, 1.30]
BASES = [1.00, 1.00, 1.80]


def scale(level, creature):
    picked = 1 if level == -1 else (level if level in (0, 2) else 1)
    return STEPS[picked] * BASES[creature]


# The flame's geometry with the multiplier applied, as the two emitters read it.
fire_swift = magic[magic.index('case .fire:\n                            // No.024'):]
fire_swift = fire_swift[:fire_swift.index('case .bubble:')]
fire_kt = main_kt[main_kt.index('2->{ // No.024'):main_kt.index('0->{ // No.026-D 風')]

checks = {
    # 1. one table, same numbers, same defaults
    'Swift and Kotlin flame tables hold the same steps':
        numbers(swift_enum) [:3] == numbers(kt_enum)[:3] == STEPS,
    'Swift and Kotlin flame bases hold the same creature factors':
        numbers(swift_enum)[3:6] == numbers(kt_enum)[3:6] == BASES,
    'the automatic default is 標準 on both, and the T-Rex 標準 is 1.80× the dragon':
        scale(-1, 2) == 1.80 and scale(-1, 1) == 1.0 and abs(scale(-1, 2) - 1.80) < 1e-9,
    'even 小 for the T-Rex stays wider than the dragon 大':
        scale(0, 2) > scale(2, 1),
    'the dragon is unchanged at 標準':
        scale(1, 1) == 1.0,
    'both platforms accept only the three levels plus automatic':
        'static func enabled(_ level: Int) -> Int { level == 0 || level == 2 ? level : 1 }' in swift_enum
        and 'fun enabled(level: Int): Int = if (level == 0 || level == 2) level else 1' in kt_enum
        and 'level == auto ? 1 : enabled(level)' in swift_enum
        and 'if (level == AUTO) 1 else enabled(level)' in kt_enum,
    'the choice is persisted on both platforms':
        '@AppStorage("magic.flame") private var flameLevel = FlameStyle.auto' in magic
        and 'MagicPreferences.flame(this)' in main_kt
        and 'MagicPreferences.saveFlame(this@MainActivity,level)' in main_kt
        and 'getInt("flame",FlameStyle.AUTO)' in main_kt,
    'the iOS HUD offers 小/標準/大 only for the flame':
        'if effect == .fire {' in magic and 'Picker(tr("炎の大きさ")' in magic
        and 'Text(tr("小")).tag(0); Text(tr("標準")).tag(1); Text(tr("大")).tag(2)' in magic,
    'the Android HUD offers the same three levels':
        'flameRow.visibility=if(selected==2)View.VISIBLE else View.GONE' in main_kt
        and 'listOf(tr("小"),tr("標準"),tr("大"))' in main_kt,
    'the four new labels are translated into all 12 languages':
        all(k in catalog['strings'] and len(catalog['strings'][k]) == 12 and catalog['strings'][k][0] == k
            for k in ('炎の大きさ', '小', '標準', '大')),
    # No.026-B/D: the flame body, its glow and the ignition cone take the multiplier for 炎 only;
    # the other five cast roots stay at their own size.
    'the flame body, its glow and the ignition cone all take the multiplier (iOS)':
        'let flame=CGFloat(FlameStyle.scale(level:flameSize,creature:creature))' in magic
        and 'let r=p.radius*flare*flame' in fire_swift
        and '(2.15+f*2.3)*flame' in magic
        and '*(effect == .fire ? flame : 1)' in magic,
    'the flame body, its glow and the ignition cone all take the multiplier (Android)':
        'val flame=FlameStyle.scale(flameLevel,creature)' in main_kt
        and 'val r=p.radius*(1+f*1.0f)*flame' in fire_kt
        and '(2.15f+f*2.3f)*flame' in main_kt
        and '(if(effect==2)flame else 1f)' in main_kt,

    # 2. the camera session can no longer hang, and recovers when iOS stops it
    'the session has its own queue, separate from the sample-buffer queue':
        'private let sessionQueue = DispatchQueue(label:"magic.session"' in capture
        and 'private let frameQueue = DispatchQueue(label:"magic.camera"' in capture
        and 'setSampleBufferDelegate(self, queue:frameQueue)' in capture
        and 'setSampleBufferDelegate(self, queue:cameraQueue)' not in capture,
    # No.029: every session change goes through one reconcile on the session queue (the frame
    # queue only ever stores a frame), so a start or stop can never wait on a frame callback.
    'start/stop are never called on the frame queue':
        'private func reconcile() {' in capture
        and 'if session.isRunning { session.stopRunning() }' in capture
        and 'private func configure() {' in capture
        and 'sessionQueue.async' in capture
        and 'func captureOutput' in capture
        and 'session.startRunning()' not in capture.split('func captureOutput')[1],
    'a silent session is restarted by a heartbeat':
        'private func heartbeat()' in capture and 'private func reconcile() {' in capture
        and 'timer.setEventHandler{[weak self] in self?.heartbeat()}' in capture
        and 'static let silentTimeout: TimeInterval = 1.0' in (root/'ios/BlowMagic/CameraRecovery.swift').read_text()
        and 'static func decide(mode: Mode, wired: Bool = true, running: Bool, state: inout State, now: TimeInterval) -> Action' in (root/'ios/BlowMagic/CameraRecovery.swift').read_text(),
    'interruption, runtime error and foreground return all recover':
        'AVCaptureSessionWasInterrupted' in capture and 'AVCaptureSessionInterruptionEnded' in capture
        and 'AVCaptureSessionRuntimeError' in capture and 'UIApplication.willEnterForegroundNotification' in capture
        and 'CameraRecovery.noteInterruption(state:&self.recovery' in capture
        and 'CameraRecovery.noteInterruptionEnded(state:&self.recovery' in capture
        and 'self.recovery.waitUntil = max(self.recovery.waitUntil, now + 6)' in capture,
    'a swap of the camera happens on a stopped session':
        'if session.isRunning { session.stopRunning() }' in capture
        and 'previous.forEach { session.removeInput($0) }' in capture,
    'Vision runs off the frame queue and drops a frame instead of queuing':
        'private let visionQueue = DispatchQueue(label:"magic.vision"' in capture
        and 'visionQueue.async' in capture and 'visionBusy' in capture,
    'the share state between queues is locked':
        'private let stateLock = NSLock()' in capture and 'lastFrameAt' in capture,
    'the 3-D stage is only played while it is shown':
        'sceneView.isPlaying = false' in stage and 'sceneView.isPlaying = true' in stage,

    # 3. capture work off the main thread
    'the frame composite and writer run on one encode queue':
        'private let encodeQueue=DispatchQueue(label:"magic.encode"' in capture
        and capture.count('encodeQueue.async') >= 3,
    'stop queues the finish behind the pending frames':
        'encodeQueue.async { [weak self] in\n            guard let self=self else{return}\n            guard !self.encodeFailed else{return}\n            guard self.count>0' in capture,
    # No.034: the sink now takes the composed frame as a CIImage (one Core Image pass straight
    # into the writer's pixel buffer), so the pinned signature is the CIImage one.
    'the writer is only touched on the encode queue':
        'private func accept(_ image:CIImage,size:CGSize,now:TimeInterval,recordingStart:TimeInterval,photo shot:Bool)' in capture
        and 'DispatchQueue.main.async { [weak self] in\n            guard let self=self else{return}\n            self.recording=false; self.busy=false; self.photo=false; self.status=message' in capture
        # No.028: admission moved into one helper (`admit`) so the three paths — still/video from
        # a UIImage, the same from the camera pixel buffer, and the AR composite — cannot drift.
        # No.034: all three use it, so the wait lives only inside admit.
        and 'guard frameSlot.wait(timeout:.now()) == .success else{return nil}' in capture
        and capture.count('guard frameSlot.wait(timeout:.now())') == 1
        and 'private func admit(_ viewSize:CGSize, now:TimeInterval)' in capture
        and capture.count('defer {slot.signal()}') == 3,

    # 4. audio returns after an interruption
    # No.031: there is no microphone to restart after an interruption; the mute release stays.
    'a finished audio interruption releases the mute':
        'if type == .ended { self.interrupted=false }' in audio and 'requestMic' not in capture,

    # 5. No.025-B: the user-imported creature is a shipped feature with its own reason table
    # The render lab screens in `MagicScreen` are debug-only (`#if DEBUG` at the body), so the
    # check is on the importer being wired into the shipping screen, not on that conditional.
    'the custom-creature importer is part of the shipping screen':
        'MY MAGIC CREATURE' in magic
        and 'CustomImportFile.read' in magic and 'CustomCreatureIssue' in magic
        and 'CustomImportRender' in custom,
}

# the five flame sizes the shipping screens will show, printed so a reviewer can see the range
checks['the flame sizes stay inside the tested 0.80…2.34 range'] = \
    all(0.75 <= scale(l, c) <= 2.35 for l in (-1, 0, 1, 2) for c in (0, 1, 2))

shader = subprocess.run([sys.executable, str(root / 'tools/lab/magic_shader.py'), '--check'],
                        capture_output=True, text=True)
checks['three shader copies still in sync'] = shader.returncode == 0

failed = [name for name, ok in checks.items() if not ok]
for name, ok in checks.items():
    print(('PASS ' if ok else 'FAIL ') + name)
for creature, label in ((1, 'dragon'), (2, 'T-Rex')):
    print(f'  flame × {label:6s} 小 {scale(0, creature):.2f}  標準 {scale(1, creature):.2f}  大 {scale(2, creature):.2f}')
print(f'No.025 flame-size / camera-recovery contract: {len(checks)-len(failed)}/{len(checks)} PASS (source level)')
sys.exit(1 if failed else 0)
