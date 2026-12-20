# AR MAGIC!! No.032 — 録画動画の音声（効果音＋マイク録音）実装メモ（No.027 からの移植）

2026-12-20 / ブランチ `feat/ar-magic-recording-audio-and-mic`（基点 `no028-camera-dragon-quality` = `ee98a29`）
**main / `no028-camera-dragon-quality` へのマージ・TestFlight 発火は未実施。**

> **2026-12-21 追記（No.033）**: Build 16 の実機で「動画ボタンを押した瞬間にクラッシュ」が発生したため、
> `AVAudioEngine` の起動順・配線・タップ設置を作り直した。真因と修正は [NO033-STATUS.md](NO033-STATUS.md) を参照。
> 以下の本文は No.032 時点の記録（「共有エンジン」「`attachRecordingMic`」等の記述は No.033 で置き換え済み）。

No.027 ブランチ（`feat/recording-audio-and-mic` = `4f5d056`）で実装した「アプリ内効果音＋マイク音声の録画ミックス」を、Build 15 の現行コード（AR MAGIC!! / 口開け認識 / 息検知なし）へ移植したもの。
Android の録画（`MagicMedia.kt`）は従来どおり映像のみ（音声トラックなし）。カタログの旧「無音」文言は Android 用に残している。

## 変更内容

### 1. 音声トラック（AAC）を MP4 に追加 — `ios/BlowMagic/Capture.swift`
- `MagicMedia` に `weak var sfx:MagicAudio?` を追加し、`Capture.init` で `media.sfx = sfx` を接続。AR では `arMedia.sfx = capture.sfx`（`ARPlacement.swift`）。
- `MagicMedia.start()` で `MagicAudio.beginRecording(started:emit:)` を呼び、録画の基準時刻（`ProcessInfo.systemUptime`）を映像と共有。`● 録画中（最大15秒）` に変更。
- `setup()` で映像 `AVAssetWriterInput(mediaType:.video)` に加えて AAC 音声入力（44.1 kHz モノラル、96 kbps、`RecordingAudio.formatDescription`）を追加。エンジン起動失敗時は `audioRequested = false` となり従来どおり映像のみで保存。
- `stop()` は `MagicAudio.endRecording` で音声をフラッシュしてから `finishVideo()` へ。両入力の `markAsFinished()` 後に `finishWriting`。途中の音声チャンクは `encodeQueue` 上で `pendingAudio`（最大600チャンク）に並べ、最初の映像フレームで writer ができた時点で書き出す。
- 失敗時 `fail()` は `sfx.cancelRecording()` を呼ぶ。No.028 以降の `admit` / `frameSlot` / `encodeFailed` / `dimensions` / `onHaptic` / `toast` / `settingsHint` はそのまま維持。

### 2. 効果音＋マイクのミキシング — `MagicAudio.swift` / `RecordingAudio.swift` / `AudioMix.swift`
- `MagicAudio` がひとつの `AVAudioEngine` を所有。通常時（録画外）は従来どおり `AVAudioPlayer`（`.playback` / `.mixWithOthers`）で再生。
- **録画中**は同じ効果音を `AVAudioPlayerNode`（`engine.mainMixerNode` へ接続）で再生し、mainMixer のタップからスピーカーへ出る実信号の PCM を取得。`RecordingAudio` がマイク入力（`engine.inputNode` のタップ）と 44.1 kHz モノラルへ変換・録画開始基準で整列し、`AudioMix.int16`（ソフトリミッター＋16bitクランプ）でミックスして `CMSampleBuffer` を生成。
- マイク入力ノードはミキサー／出力へ接続しない（ハウリング防止）。マイクのタップは録画中のみ設置し、録画停止・中断・画面終了で必ず外す。**No.031 で撤去された息検知の処理は持たない**。
- 録画中は `.playAndRecord / .videoRecording`（`[.defaultToSpeaker, .allowBluetoothHFP]`）、終了後は開いている画面なら `.playback` に戻し、画面が閉じていればセッションを非アクティブ化（No.031 の `stop()` の挙動を維持）。
- 録画開始時にマイク権限を確認（granted は即時、未確定は iOS 17+ `AVAudioApplication.requestRecordPermission` / iOS 16 `AVAudioSession.requestRecordPermission`）。拒否時は効果音のみ収録。権限があれば録画中は常にマイク音声を収録する。
- `AudioMix.swift` / `RecordingAudio.swift` は No.027 の実装をそのまま移植（息検知への依存なし）。

### 3. 文言・Privacy（息検知の記述なし）
- `Info.plist` に `NSMicrophoneUsageDescription` を追加：「魔法動画の撮影時に周囲の音や声を録音するためにマイクを使用します。録画していないときの音声は保存しません。」
- 設定画面の「撮影」「プライバシー・権限」を録画音声収録の内容へ差し替え（12言語カタログ・`localization/catalog.json`・Android のカタログ辞書にも新キー4件を追加。`tools/lab/add_recording_strings.py`）。「無音」表記は iOS 画面（Capture / ARPlacement / BlowMagicApp）から削除。
- `docs/privacy.md`（日英）にマイク項を追加し「マイクは使用しません」を修正。最終更新日 2026-12-20。`README.md` の iOS 録画・マイク記述を更新。

### 4. Xcode プロジェクト
- `ios/BlowMagic.xcodeproj/project.pbxproj` に `AudioMix.swift` / `RecordingAudio.swift` を追加（ID `...002A` / `...002B`、Sources / Group）。

## テスト
- `python3 tests/recording_audio_contract.py` — 新規 No.032 ソース契約 30 項目＋`AudioMix` Swift テスト（14 PASS）＋変更 Swift ファイルの `swiftc -parse` すべて PASS。
- `tests/audio-mix/main.swift` — 効果音・マイクの全 40,401 組合せで ±1.0 以内、リミッターの連続性・対称性、16bit 変換のクランプを検証。
- `tests/ar_capture_contract.py` — 12 PASS（iOS チェックを「映像＋AAC 音声トラック」に更新、Android 無音は維持）。
- 既存の Python 契約テスト（localization 217メッセージ×12言語 / no028 64 / no029 50 / no026d_audio 1818組合せ / no026d_contract 22 / no025 27 / edition 16 / performance 24 / home_settings 11 / pro 40 / no022b 54 / no023k 22 / no023k_icon 35 / no024 25 / dev_metrics）は PASS。
- 備考：`tests/no025b_contract.py` は「iOS: no debug gate around the import UI」で FAIL しますが、これは `origin/no028-camera-dragon-quality` 時点から存在する既存の不整合（`MagicScreen.swift` の `#if DEBUG` が3箇所、今回未変更）です。`tests/custom_import_parity.py` は `--swift`/`--kotlin` 引数必須のため単体実行対象外です。
- 実機ビルド・Xcode型検査は未実施（Linux環境のため `swiftc -parse` と純Swift部の実行のみ）。AVFoundation固有の型まで保証するものではないので、macOS CI または実機での初回ビルド確認が必要です。

## 実機確認が必要な項目（未検証）
- MP4 に実際に AAC 音声トラックが入り、効果音と声が同期して聞こえること（`ffprobe` 等での音声トラック確認）。
- Bluetooth（HFP）接続時の音質・遅延、スピーカー音量、ハウリング／エコーの聞こえ方。
- マイク権限拒否・効果音OFFでのフォールバック、割り込み（電話・Siri）中の録画挙動。
- LIVE MAGIC / AR MAGIC 両画面での録画（`arMedia.sfx = capture.sfx` 経由）。
- `ios-testflight.yml` の `NSMicrophoneUsageDescription` 確認は No.031 のコミット `ee98a29` で外れているため、TestFlight 発火時のワークフロー確認は現状のまま（変更なし）。
