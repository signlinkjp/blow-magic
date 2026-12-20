"""No.032/No.033 source contract: recorded video audio (app sound effects + microphone), ported
from the No.027 branch onto the AR MAGIC!! mouth-open base and hardened after the Build 16
recording crash.

What this pins (iOS; the Android recorder is unchanged and still writes video only):

1. **Two tracks in one MP4.** MagicMedia adds an AAC `AVAssetWriterInput(mediaType: .audio)`
   next to the H.264 video input, finishes both inputs, and flushes the audio pipeline before
   the writer is finished. A failure to start the audio engine falls back to the old video-only
   recording instead of failing the recording.
2. **Effects + microphone mixed in software.** During a recording MagicAudio plays the same
   cues through `AVAudioPlayerNode`s connected to the engine's main mixer; a tap on that mixer
   (the actual speaker signal) and a tap on the microphone input are forwarded to RecordingAudio,
   which aligns both on the recording clock and mixes them with `AudioMix.int16` (soft limiter +
   clamp). The microphone input node is never connected to the mixer or the output, so the
   recorded voice cannot loop back to the speaker.
3. **No AVAudioEngine graph change while the engine runs (No.033).** Build 16 called
   `engine.start()` first and then attached/connected player nodes, installed taps and reached
   `inputNode` on a running engine — AVAudioEngine answers those with ObjC NSExceptions that
   Swift's try/catch cannot catch (the device crash on tapping 動画). Now a fresh engine is
   created per recording: the session is configured, every effect node is attached and connected
   and every tap is installed while the engine is still stopped, its format is checked for a
   non-zero sample rate and channel count first, and `start()` is called once at the end. After
   start the graph is read-only: `play()` only schedules buffers on already connected nodes and
   only while `engine.isRunning`; nothing in the class attaches, connects, installs or removes a
   tap/tap while running. RecordingAudio no longer touches AVAudioEngine at all.
4. **One audio session, one engine.** Recording switches the session to `.playAndRecord` /
   `.videoRecording` with `.defaultToSpeaker` and `.allowBluetoothHFP` and restores `.playback`
   for the effect player afterwards (or releases the session if the screen is gone). The capture
   session leaves the app's audio session alone (`automaticallyConfiguresApplicationAudioSession
   = false`). No.031 removed breath detection; the app never opens the microphone outside a
   recording.
5. **Permission and fallback.** Recording start checks the microphone permission and asks for
   it when undetermined (`AVAudioApplication` on iOS 17+, `AVAudioSession` before). While the
   prompt is up nothing is started: the engine is built only after the answer (granted = with
   the microphone tap, denied = effects only). Any engine failure tears the engine down and
   falls back to video only (or, after the prompt, a silent chunk so the video still completes).
6. **Copy that matches the behaviour.** Info.plist describes in-video voice/sound recording only
   (no breath wording); iOS screens no longer say the video is silent; README and the privacy
   policy describe the microphone and recorded audio without any breath detection.
7. **Project wiring.** The two new Swift files are part of the Xcode target.
8. **The mix math itself** is compiled and run (`tests/audio-mix/main.swift`) when a Swift
   toolchain is available, and the changed Swift files are syntax-parsed with `swiftc -parse`.

    python3 tests/recording_audio_contract.py
"""
from pathlib import Path
import json
import os
import shutil
import subprocess
import sys
import tempfile

root = Path(__file__).resolve().parents[1]
ios = root / 'ios/BlowMagic'
capture = (ios / 'Capture.swift').read_text()
audio = (ios / 'MagicAudio.swift').read_text()
recording = (ios / 'RecordingAudio.swift').read_text()
mix = (ios / 'AudioMix.swift').read_text()
ar = (ios / 'ARPlacement.swift').read_text()
app = (ios / 'BlowMagicApp.swift').read_text()
screen = (ios / 'MagicScreen.swift').read_text()
plist = (ios / 'Info.plist').read_text()
pbx = (root / 'ios/BlowMagic.xcodeproj/project.pbxproj').read_text()
readme = (root / 'README.md').read_text()
privacy = (root / 'docs/privacy.md').read_text()
catalog = json.loads((root / 'localization/catalog.json').read_text())['strings']


def slice_between(text, start, end):
    """The text from `start` (inclusive) up to the first `end` after it (exclusive)."""
    i = text.index(start)
    j = text.index(end, i + len(start))
    return text[i:j]


play_body = slice_between(audio, 'private func play(', 'private func scheduleStop')
begin_body = slice_between(audio, 'func beginRecording(', 'private func activateRecording')
activate = slice_between(audio, 'private func activateRecording', '/// Main thread. Flushes')
teardown_body = slice_between(audio, 'private func teardown(', '/// Main thread (MagicMedia.start)')
interruption = slice_between(audio, 'observer=NotificationCenter', 'deinit{')

MIC_PRIVACY = ('カメラは魔法の表示と顔の位置の検出に、マイクは魔法動画の撮影時に周囲の音や声を録音するために使用します。'
               '顔の位置は端末内で処理し、個人を識別するためには使用しません。録画中は効果音とマイクの音声を動画に収録します。'
               '録画していないときのマイク音声は保存しません。撮影した作品は操作したときだけ保存します。')

checks = {}

# 1. video + AAC audio track in the same writer
checks['iOS adds an AAC audio writer input'] = (
    'AVAssetWriterInput(mediaType:.video' in capture
    and 'AVAssetWriterInput(mediaType:.audio,outputSettings:[AVFormatIDKey:kAudioFormatMPEG4AAC' in capture
    and 'AVSampleRateKey:RecordingAudio.sampleRate' in capture
    and 'AVNumberOfChannelsKey:1' in capture
    and 'AVEncoderBitRateKey:96000' in capture
    and 'sourceFormatHint:RecordingAudio.formatDescription' in capture)
checks['the audio input is only added when the audio engine started'] = (
    'if audioRequested {' in capture and 'w.canAdd(track)' in capture
    and 'audioRequested=sfx?.beginRecording(started:uptime' in capture)
checks['both inputs are finished before finishWriting'] = (
    'input.markAsFinished(); self.audioInput?.markAsFinished()' in capture
    and 'writer.finishWriting' in capture)
checks['audio is flushed before the video is finished'] = (
    'sfx.endRecording { [weak self] in self?.finishVideo() }' in capture
    and 'private func finishVideo()' in capture
    and 'encodeQueue.async { [weak self] in\n            guard let self=self else{return}\n            guard !self.encodeFailed else{return}\n            guard self.count>0' in capture)
checks['audio chunks queue on the encode queue in arrival order'] = (
    'private func audioArrived(_ chunk:RecordingAudioChunk)' in capture
    and 'encodeQueue.async { [weak self] in' in capture
    and 'pendingAudio' in capture and 'private func appendAudioChunk' in capture)
checks['an audio engine failure keeps the old video-only recording'] = (
    'return false' in audio and 'rec.abort();restoreSession();return false' in audio
    and 'audioRequested=sfx?.beginRecording' in capture)

# 2. effects through the engine mixer + microphone, software mix
checks['effects play through engine player nodes while recording'] = (
    'AVAudioPlayerNode' in audio and 'n.scheduleBuffer(b,at:nil,options:loop ? AVAudioPlayerNodeBufferOptions.loops : []' in audio
    and 'engine.attach(n)' in activate
    and 'engine.connect(n,to:engine.mainMixerNode,format:b.format)' in activate
    and 'for name in MagicAudio.sounds' in activate)
checks['recording tap sits on the main mixer (speaker signal)'] = (
    'let mixer=engine.mainMixerNode' in activate
    and 'let mixerFormat=mixer.outputFormat(forBus:0)' in activate
    and 'mixer.installTap(onBus:0,bufferSize:1024,format:mixerFormat){[weak rec] buffer,time in rec?.pushSfx(buffer,time:time)}' in activate)
checks['microphone input is never routed to the mixer or output'] = (
    'connect(engine.inputNode' not in (audio + recording)
    and 'connect(inputNode' not in (audio + recording)
    and 'inputNode,to:' not in (audio + recording)
    and 'inputNode, to:' not in (audio + recording))
checks['microphone buffers are copied and forwarded to the active recording'] = (
    'input.installTap(onBus:0,bufferSize:1024,format:tapFormat){[weak rec] buffer,time in rec?.pushMic(buffer,time:time)}' in activate
    and 'rec?.pushMic(buffer,time:time)' in audio and 'rec?.pushSfx(buffer,time:time)' in audio
    and 'func pushMic(_ buffer: AVAudioPCMBuffer, time: AVAudioTime)' in recording
    and 'func pushSfx(_ buffer: AVAudioPCMBuffer, time: AVAudioTime)' in recording
    and 'queue.async { self.ingest(copy, time: time, source: .mic) }' in recording
    and 'queue.async { self.ingest(copy, time: time, source: .sfx) }' in recording)
checks['mix is a soft-limited sum, not a raw cast'] = (
    'AudioMix.int16(sfx: sfx[i], mic: mic[i])' in recording
    and 'Int16(' not in recording.replace('AVAudioFrameCount', '')
    and 'static func softLimit' in mix and 'tanhf(' in mix
    and 'static func int16' in mix)
checks['audio and video share the recording start clock'] = (
    'let uptime=ProcessInfo.processInfo.systemUptime' in capture
    and 'started=uptime' in capture and 'audioRequested=sfx?.beginRecording(started:uptime' in capture
    and 'let pts=CMTime(seconds:max(0,now-recordingStart),preferredTimescale:60000)' in capture
    and 'AVAudioTime.seconds(forHostTime: time.hostTime)' in recording
    and 'CMTime(value: start, timescale: CMTimeScale(RecordingAudio.sampleRate))' in recording)
checks['a recording that captured no samples still writes a valid silent chunk'] = (
    'AudioMix.silence(count: chunkFrames)' in recording and 'emittedAny' in recording)
checks['stopping flushes the queued samples'] = (
    'private func flush()' in recording and 'self.flush()' in recording and 'self.stopped = true' in recording)
checks['sample buffers are refused unless the presentation time is valid and non-negative'] = (
    'presentationTime.isValid, presentationTime.seconds.isFinite, presentationTime.seconds >= 0' in recording)

# 3. one engine, one session policy
checks['Capture uses the shared engine owned by MagicAudio'] = (
    'private var engine:AVAudioEngine?' in audio and 'AVAudioEngine(' not in capture
    and 'media.sfx = sfx' in capture and 'weak var sfx:MagicAudio?' in capture)
checks['there is no breath detection or microphone switch in the app'] = (
    'beginBreathCapture' not in audio and 'breathHandler' not in audio
    and 'magic.mic' not in app and 'magic.mic' not in screen)
checks['recording sets playAndRecord / videoRecording with speaker + Bluetooth route'] = (
    'try session.setCategory(.playAndRecord,mode:.videoRecording,options:[.defaultToSpeaker,.allowBluetoothHFP])' in audio
    and 'try session.setActive(true)' in audio)
checks['the playback session is restored after recording'] = (
    'private func restoreSession()' in audio
    and 'try? session.setCategory(.playback,mode:.default,options:[.mixWithOthers])' in audio
    and 'try? session.setActive(false,options:[.notifyOthersOnDeactivation])' in audio
    and 'mode == .measurement' not in audio)
checks['a fresh recording engine is built per recording and discarded when it ends'] = (
    'let engine=AVAudioEngine()' in activate
    and 'self.engine=engine' in activate
    and 'self.engine=nil' in audio
    and 'nodes.removeAll()' in audio
    and 'engine.stop()' in teardown_body)
checks['the whole audio graph is wired while the engine is stopped, before the single start()'] = (
    activate.count('engine.start()') == 1
    and activate.index('engine.attach(n)') < activate.index('engine.start()')
    and activate.index('engine.connect(n,to:engine.mainMixerNode,format:b.format)') < activate.index('engine.start()')
    and activate.index('mixer.installTap(') < activate.index('engine.start()')
    and activate.index('input.installTap(') < activate.index('engine.start()')
    and activate.index('engine.prepare()') < activate.index('engine.start()')
    and 'engine.prepare()\n        do{try engine.start()}catch{' in activate)
checks['the graph is never edited while the engine runs'] = (
    'attach(' not in play_body and 'connect(' not in play_body
    and 'installTap' not in play_body and 'removeTap' not in play_body
    and audio.count('engine.attach(') == 1 and audio.count('engine.connect(') == 1
    and audio.count('installTap(') == 2 and audio.count('removeTap(onBus:0)') == 2
    and 'removeTap(onBus:0)' not in activate
    and 'AVAudioEngine(' not in recording and 'installTap' not in recording and 'removeTap' not in recording)
checks['every tap format is validated before installTap'] = (
    'guard mixerFormat.sampleRate>0,mixerFormat.channelCount>0 else{return false}' in activate
    and 'let available=input.inputFormat(forBus:0)' in activate
    and 'let tapFormat=input.outputFormat(forBus:0)' in activate
    and 'if available.sampleRate>0,available.channelCount>0,tapFormat.sampleRate>0,tapFormat.channelCount>0{' in activate
    and activate.index('if available.sampleRate>0') < activate.index('input.installTap('))
checks['the input node is created before the engine starts'] = (
    'var input:AVAudioInputNode?=nil' in activate and 'if mic{ input=engine.inputNode }' in activate
    and activate.index('engine.inputNode') < activate.index('engine.start()'))
checks['player nodes only play while the engine is running'] = (
    'if !engine.isRunning{engine.prepare();try? engine.start()}' in play_body
    and 'if engine.isRunning{' in play_body
    and play_body.index('if engine.isRunning{') < play_body.index('n.play()')
    and 'guard engine.isRunning else{ teardown(engine); rec.setMicEnabled(false); return false }' in activate)
checks['an engine failure tears the taps down and falls back to video only'] = (
    'do{try engine.start()}catch{\n            teardown(engine)' in activate
    and teardown_body.index('engine.stop()') == teardown_body.index('engine.stop()')
    and teardown_body.index('engine.stop()') < teardown_body.index('removeTap(onBus:0)')
    and 'engine.mainMixerNode.removeTap(onBus:0)' in teardown_body
    and 'engine.inputNode.removeTap(onBus:0)' in teardown_body)
checks['a finished interruption restarts only the wired graph and never forces play'] = (
    'if type == .ended, let engine=self.engine, !engine.isRunning { engine.prepare();try? engine.start() }' in interruption
    and 'n.play()' not in interruption)
checks['the capture session leaves the app audio session alone'] = (
    capture.count('automaticallyConfiguresApplicationAudioSession = false') == 2)

# 4. permission + fallback
checks['recording start checks and requests microphone permission'] = (
    'switch MagicAudio.microphonePermission()' in begin_body
    and 'AVAudioApplication.requestRecordPermission' in audio
    and 'AVAudioSession.sharedInstance().requestRecordPermission' in audio
    and 'if #available(iOS 17.0,*)' in audio)
checks['granted permission builds the recording engine with the microphone tap'] = (
    'case .granted:\n            if activateRecording(rec,mic:true){return true}' in begin_body
    and 'rec.setMicEnabled(mic)' in activate
    and 'if mic{ input=engine.inputNode }' in activate)
checks['denied permission continues with the effects only'] = (
    'case .denied:\n            if activateRecording(rec,mic:false){return true}' in begin_body
    and 'rec.setMicEnabled(false)' in audio
    and 'if source == .mic && !micEnabled { return }' in recording
    and 'let holdback = micEnabled ? Int64(holdbackFrames) : 0' in recording)
checks['the permission prompt is answered before any engine work starts'] = (
    'case .undetermined:' in begin_body
    and 'pendingRecorder=rec' in begin_body
    and 'self.pendingRecorder === rec' in begin_body
    and 'guard !self.activateRecording(rec,mic:granted) else{return}' in begin_body
    and 'AVAudioEngine(' not in begin_body and 'installTap' not in begin_body
    and '.start()' not in begin_body and 'setCategory' not in begin_body
    and 'requestMicrophonePermission' in begin_body)
checks['a waiting permission recording still flushes a valid silent chunk when stopped'] = (
    'guard let rec=recorder ?? pendingRecorder else{completion();return}' in audio
    and 'self.recorder=rec\n                rec.setMicEnabled(false)' in audio)
checks['AR and LIVE recordings both use the shared sound engine'] = (
    'arMedia.sfx=capture.sfx' in ar
    and 'media.sfx = sfx' in capture
    and 'weak var sfx:MagicAudio?' in capture
    and 'capture.sfx.update(mode:' in screen)

# 5. copy: plist, UI strings, README, privacy
checks['Info.plist describes recording voice/sound without breath wording'] = (
    'NSMicrophoneUsageDescription' in plist and '録音' in plist and '周囲の音や声' in plist
    and '録画していないときの音声は保存しません' in plist
    and '息' not in plist and '音声は保存・送信しません' not in plist)
checks['iOS screens no longer call anything silent'] = (
    not any('無音' in line for line in (capture + ar + screen).splitlines())
    and 'tr("' in app and not any('無音' in part.split('")')[0] for part in app.split('tr("')[1:]))
checks['the new UI messages exist in the 12-language catalog'] = (
    all(key in catalog for key in (
        '● 録画中（最大15秒）', '最大15秒・音声つき',
        '撮影：写真または動画ボタン。動画は最大15秒で、効果音とマイクの音声を収録します。', MIC_PRIVACY))
    and all(len(catalog[key]) == 12 for key in (
        '● 録画中（最大15秒）', '最大15秒・音声つき',
        '撮影：写真または動画ボタン。動画は最大15秒で、効果音とマイクの音声を収録します。', MIC_PRIVACY)))
checks['the microphone privacy copy never mentions breath'] = (
    '息' not in ''.join(catalog[MIC_PRIVACY])
    and 'breath' not in ''.join(catalog[MIC_PRIVACY]).lower())
checks['README describes the iOS audio track and the microphone use'] = (
    'AAC音声トラック' in readme and 'マイク入力をスピーカーへは出力しない' in readme
    and 'AVAssetWriterで無音H.264/MP4' not in readme
    and 'マイクは息検知' not in readme
    and any(line.startswith('- iOSでは、動画の録画中に') and '息' not in line for line in readme.splitlines()))
checks['privacy policy explains the microphone and recorded audio in both languages'] = (
    'マイク（音声入力）は使用しません' not in privacy
    and 'does not use the microphone' not in privacy
    and '**マイク**' in privacy and '録画中の音声' in privacy
    and '**Microphone**' in privacy and 'audio track of the video' in privacy)
checks['privacy policy carries no breath-detection wording'] = (
    '息' not in privacy and 'breath' not in privacy.lower())

# 6. project wiring
checks['the new Swift files are compiled by the Xcode target'] = (
    pbx.count('path = AudioMix.swift') == 1 and pbx.count('path = RecordingAudio.swift') == 1
    and '11000000000000000000002A' in pbx and '11000000000000000000002B' in pbx)

failed = [name for name, ok in checks.items() if not ok]
for name, ok in checks.items():
    print(('PASS ' if ok else 'FAIL ') + name)

# 7. run the pure-Swift mix test and parse the changed Swift files when a toolchain exists
toolchain_notes = []


def find_tool(name):
    found = shutil.which(name)
    if found:
        return found
    for candidate in (os.environ.get('SWIFT_BIN', ''), '/usr/bin', '/usr/local/bin'):
        if candidate and (Path(candidate) / name).exists():
            return str(Path(candidate) / name)
    return None


swiftc = find_tool('swiftc')
if swiftc:
    with tempfile.TemporaryDirectory() as tmp:
        tmp_path = Path(tmp)
        exe = tmp_path / 'audio-mix-test'
        compiled = subprocess.run([swiftc, str(ios / 'AudioMix.swift'), str(root / 'tests/audio-mix/main.swift'), '-o', str(exe)],
                                  capture_output=True, text=True)
        ran = None
        if compiled.returncode == 0:
            ran = subprocess.run([str(exe)], capture_output=True, text=True)
        else:
            swift = find_tool('swift')
            if swift:
                combined = tmp_path / 'audio-mix-test.swift'
                combined.write_text((ios / 'AudioMix.swift').read_text() + '\n' + (root / 'tests/audio-mix/main.swift').read_text())
                cmd = [swift]
                sdk = os.environ.get('SWIFT_SDK')
                if sdk:
                    cmd += ['-sdk', sdk]
                cmd.append(str(combined))
                ran = subprocess.run(cmd, capture_output=True, text=True)
        mix_ok = ran is not None and ran.returncode == 0 and 'AudioMix: 14 PASS' in ran.stdout
        print(('PASS ' if mix_ok else 'FAIL ') + 'AudioMix Swift test (tests/audio-mix/main.swift)')
        if not mix_ok:
            failed.append('AudioMix Swift test')
            toolchain_notes.append((ran.stdout + ran.stderr)[-1500:] if ran else compiled.stderr[-1500:])
        parsed_ok = True
        for name in ('AudioMix.swift', 'RecordingAudio.swift', 'MagicAudio.swift', 'Capture.swift', 'ARPlacement.swift', 'BlowMagicApp.swift', 'MagicScreen.swift'):
            parse = subprocess.run([swiftc, '-parse', str(ios / name)], capture_output=True, text=True)
            if parse.returncode != 0:
                parsed_ok = False
                toolchain_notes.append(name + ': ' + parse.stderr[-800:])
        print(('PASS ' if parsed_ok else 'FAIL ') + 'swiftc -parse on the changed Swift files')
        if not parsed_ok:
            failed.append('swift parse')
else:
    print('SKIP swiftc not found: AudioMix Swift test and syntax parse not run here (run on macOS CI)')

for note in toolchain_notes:
    print(note)

print('No.032/No.033 recording audio contract: %d/%d PASS (source level)' % (len(checks) - len([n for n in failed if n in checks]), len(checks)))
sys.exit(1 if failed else 0)
