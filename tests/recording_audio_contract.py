"""No.032 source contract: recorded video audio (app sound effects + microphone), ported from
the No.027 branch onto the AR MAGIC!! mouth-open base.

What this pins (iOS; the Android recorder is unchanged and still writes video only):

1. **Two tracks in one MP4.** MagicMedia adds an AAC `AVAssetWriterInput(mediaType: .audio)`
   next to the H.264 video input, finishes both inputs, and flushes the audio pipeline before
   the writer is finished. A failure to start the audio engine falls back to the old video-only
   recording instead of failing the recording.
2. **Effects + microphone mixed in software.** During a recording MagicAudio plays the same
   cues through `AVAudioPlayerNode`s connected to the engine's main mixer; RecordingAudio taps
   that mixer (the actual speaker signal) and the microphone tap, aligns both on the recording
   clock, and mixes them with `AudioMix.int16` (soft limiter + clamp). The microphone input
   node is never connected to the mixer or the output, so the recorded voice cannot loop back
   to the speaker.
3. **One audio session, one engine.** The microphone tap lives in MagicAudio's engine and is
   installed only while a recording is active. Recording switches the session to
   `.playAndRecord` / `.videoRecording` with `.defaultToSpeaker` and `.allowBluetoothHFP` and
   restores `.playback` for the effect player afterwards (or releases the session if the screen
   is gone). No.031 removed breath detection; the app never opens the microphone outside a
   recording.
4. **Permission and fallback.** Recording start checks the microphone permission and asks for
   it when undetermined (`AVAudioApplication` on iOS 17+, `AVAudioSession` before). A denied
   microphone still records the effects only; a missing engine still records video only.
5. **Copy that matches the behaviour.** Info.plist describes in-video voice/sound recording only
   (no breath wording); iOS screens no longer say the video is silent; README and the privacy
   policy describe the microphone and recorded audio without any breath detection.
6. **Project wiring.** The two new Swift files are part of the Xcode target.
7. **The mix math itself** is compiled and run (`tests/audio-mix/main.swift`) when a Swift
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
    'return false' in audio and 'recorder=nil;rec.abort();restoreSession()' in audio
    and 'audioRequested=sfx?.beginRecording' in capture)

# 2. effects through the engine mixer + microphone, software mix
checks['effects play through engine player nodes while recording'] = (
    'AVAudioPlayerNode' in audio and 'scheduleBuffer(b,at:nil,options:loop ? AVAudioPlayerNodeBufferOptions.loops : []' in audio
    and 'engine.attach(n);engine.connect(n,to:engine.mainMixerNode,format:b.format)' in audio)
checks['recording tap sits on the main mixer (speaker signal)'] = (
    'let mixer = engine.mainMixerNode' in recording
    and 'mixer.installTap(onBus: 0, bufferSize: 1024, format: format)' in recording)
checks['microphone input is never routed to the mixer or output'] = (
    'connect(engine.inputNode' not in (audio + recording)
    and 'connect(inputNode' not in (audio + recording)
    and 'inputNode,to:' not in (audio + recording)
    and 'inputNode, to:' not in (audio + recording))
checks['microphone buffers are copied and forwarded to the active recording'] = (
    'node.installTap(onBus:0,bufferSize:1024,format:format)' in audio
    and 'rec?(buffer,time)' in audio
    and 'rec?.pushMic(buffer,time:time)' in audio
    and 'queue.async { self.ingest(copy, time: time, source: .mic) }' in recording)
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
    'private func flush()' in recording and 'self.flush()' in recording and 'self.removeSfxTap()' in recording)

# 3. one engine, one session policy
checks['Capture uses the shared engine owned by MagicAudio'] = (
    'let engine=AVAudioEngine()' in audio and 'AVAudioEngine()' not in capture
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

# 4. permission + fallback
checks['recording start checks and requests microphone permission'] = (
    'switch MagicAudio.microphonePermission()' in audio
    and 'AVAudioApplication.requestRecordPermission' in audio
    and 'AVAudioSession.sharedInstance().requestRecordPermission' in audio
    and 'if #available(iOS 17.0,*)' in audio)
checks['granted permission attaches the microphone to the recording'] = (
    'case .granted: attachRecordingMic(rec)' in audio
    and 'rec.setMicEnabled(true)' in audio
    and 'recordingMicHandler={[weak rec] buffer,time in rec?.pushMic(buffer,time:time)}' in audio)
checks['denied permission continues with the effects only'] = (
    'case .denied: break' in audio
    and 'if granted{self.attachRecordingMic(rec)}' in audio
    and 'if source == .mic && !micEnabled { return }' in recording
    and 'let holdback = micEnabled ? Int64(holdbackFrames) : 0' in recording)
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

print('No.032 recording audio contract: %d/%d PASS (source level)' % (len(checks) - len([n for n in failed if n in checks]), len(checks)))
sys.exit(1 if failed else 0)
