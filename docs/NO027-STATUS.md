# No.027 — 録画動画の音声（効果音＋マイク録音）実装メモ

対象: iOS `AR MAGIC!!`（LIVE MAGIC / AR MAGIC の両方の動画録画）。
Android の録画（`MagicMedia.kt`）は従来どおり映像のみ（音声トラックなし）。カタログの旧「無音」文言は Android 用に残している。

## 変更内容

### 1. 音声トラック（AAC）を MP4 に追加 — `ios/BlowMagic/Capture.swift`
- `MagicMedia.start()` で `MagicAudio.beginRecording(started:emit:)` を呼び、録画の基準時刻（`ProcessInfo.systemUptime`）を映像と共有。
- `MagicMedia.setup()` で映像 `AVAssetWriterInput(mediaType: .video)` に加えて
  `AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44100, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 96000], sourceFormatHint: 16bit PCM)` を追加。
- 音声エンジンが起動できなかった場合は `audioRequested = false` となり、従来どおり映像のみの MP4 を保存（録画自体は失敗しない）。
- `stop()` は `MagicAudio.endRecording` で音声をフラッシュ（残りサンプルを `encodeQueue` に投入）してから `finishVideo()` を実行し、映像・音声両方の入力に `markAsFinished()` してから `finishWriting`。
- 録画状態の文言は `● 録画中（最大15秒）`（「無音」を削除）。

### 2. 効果音＋マイクのミキシング — `MagicAudio.swift` / `RecordingAudio.swift` / `AudioMix.swift`
- **1つの `AVAudioEngine`** を `MagicAudio` が所有。Capture は独自エンジンを持たず `sfx.engine` のマイクタップを使う。
- 通常時（録画外）は従来どおり `AVAudioPlayer` で効果音を再生（タイミング・ゲート・割り込み復帰のロジックは不変）。
- **録画中**は同じ効果音を `AVAudioPlayerNode`（`engine.mainMixerNode` へ接続）で再生し、mainMixer のタップから**スピーカーへ出る実信号の PCM** を取得。
- **マイク入力**は `engine.inputNode` のタップ（息検知と共用）から PCM を取得。入力ノードはミキサー／出力へ接続しないため、録音した声がスピーカーへ回り込まない（`mode: .videoRecording` のボイスプロセッシングでスピーカー音のエコーも抑える）。
- `RecordingAudio` が両ストリームを 44.1kHz モノラル Float32 に変換（`AVAudioConverter`）し、`AVAudioTime.seconds(forHostTime:)` から録画開始基準の絶対フレーム位置へ整列。1024 フレーム単位で `AudioMix.int16` により加算＋ソフトリミッター（0.75 までリニア、それ以上は tanh で ±1.0 以内へ）して 16bit PCM に変換し、`CMSampleBuffer` にして `AVAssetWriterInput` へ供給。
- タイムスタンプは `CMTime(value: フレーム, timescale: 44100)`。映像 PTS（`now - started`）と同じ基準時刻。
- 停止時は残りをフラッシュ。一度もサンプルが来なかった場合も無音 1024 フレームを 1 つ書き出し、音声トラック付きで完了できるようにする。

### 3. AVAudioSession の統一と権限フォールバック — `MagicAudio.swift`
- 息検知のみ: `.playAndRecord / .measurement`、`options: [.defaultToSpeaker, .mixWithOthers]`（従来どおり）。
- 録画中: `.playAndRecord / .videoRecording`、`options: [.defaultToSpeaker, .allowBluetoothHFP]`。
- 録画終了後: 息検知 ON なら `.measurement` に戻してエンジン継続、息検知 OFF で画面表示中なら `.ambient` に戻して `AVAudioPlayer` 再生、画面を離れたならセッションを非アクティブ化。
- 録画開始時にマイク権限を確認（already granted なら即時、未確定なら `AVAudioApplication.requestRecordPermission`（iOS 17+）/ `AVAudioSession.requestRecordPermission`（iOS 16）で非同期リクエスト）。
- 拒否された場合は `recordingMicHandler` を付けず、**効果音のみ**を録音して動画を保存。息検知 OFF の設定でも、録画中は権限があればマイク音声を収録する。

### 4. 文言・Privacy
- `Info.plist` の `NSMicrophoneUsageDescription` を「息を検知するためと、魔法動画の撮影時に周囲の音や声を録音するためにマイクを使用します。録画していないときの音声は保存しません。」へ更新。
- 設定画面の「撮影 / プライバシー・権限」、AR 画面の「最大15秒・音声つき」を新メッセージに差し替え（12言語カタログ・`localization/catalog.json`・Android のカタログ辞書にも同キーを追加。`tools/lab/add_recording_strings.py`）。
- `docs/privacy.md`（日英）にマイク項を追加し「マイクは使用しません」を修正。`README.md` の iOS 録画・マイク記述を更新。

### 5. Xcode プロジェクト
- `ios/BlowMagic.xcodeproj/project.pbxproj` に `AudioMix.swift` / `RecordingAudio.swift` を追加（Sources / Group）。

## テスト
- `python3 tests/recording_audio_contract.py` — 新規 No.027 ソース契約 28 項目＋`AudioMix` Swift テスト 14 項目＋変更 Swift ファイルの `swiftc -parse`。
- `tests/audio-mix/main.swift` — 効果音・マイクの全 40,401 組合せで ±1.0 以内、リミッターの連続性・対称性・16bit 変換のクランプを検証。
- `tests/ar_capture_contract.py` の iOS チェックを「映像＋AAC 音声トラック」に更新（Android は音声なしのまま）。
- 既存の Python 契約テスト（localization / no025 / no026d / edition / performance 等）はすべて PASS。

## 実機確認が必要な項目（未検証）
- MP4 に実際に AAC 音声トラックが入り、効果音と声が同期して聞こえること（`ffprobe` 等での音声トラック確認）。
- Bluetooth（HFP）接続時の音質・遅延、スピーカー音量、ハウリング／エコーの聞こえ方。
- マイク権限拒否・息検知 OFF・効果音 OFF でのフォールバック、割り込み（電話・Siri）中の録画挙動。
- AR MAGIC 画面での録画（`arMedia.sfx = capture.sfx` 経由）。
