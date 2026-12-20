# AR MAGIC!! No.033 — Build 16「動画ボタンを押した瞬間にクラッシュ」の原因と修正

2026-12-21 / ブランチ `feat/ar-magic-recording-audio-and-mic`（Build 16 の続き）
**main へのマージ・TestFlight（Build 17）発火は未実施。**

## 真因（Build 16 の何が落ちたか）

Build 16 の録音は、`MagicMedia.start()`（動画ボタンを押したメインスレッド）から
`MagicAudio.beginRecording()` → `onSound("rec_start")` までを**同期的に**次の順で実行していた:

1. `configureRecordingSession()`（`.playback` → `.playAndRecord / .videoRecording`）
2. **ノードを1つも attach しないまま `engine.start()`**
3. **起動済みのエンジンで** `engine.mainMixerNode` を初めて取得し、`installTap(format:)` を設置
4. `onSound("rec_start")` → `MagicAudio.play()` → `node("rec_start")` が
   **起動済みエンジン＋タップ付きミキサーに対して** `engine.attach(n)` / `engine.connect(n, to: mainMixerNode, format: b.format)` を実行し、
   続けて `n.play()`
5. その直後に（または並行して）`attachRecordingMic()` が **起動済みエンジンで初めて** `engine.inputNode` に触れて `installTap`
6. マイク許可ダイアログ（`.undetermined`）は 3〜5 と並行して表示されていた

`AVAudioEngine` は、起動中のグラフ変更・未接続ノードの `play()`・0サンプルレート等の不正フォーマットでの
タップ設置を **ObjC の `NSException`（`com.apple.coreaudio.avfaudio`）** で報告する。これは Swift の
`do/catch` では捕捉できず、そのままプロセスが落ちる。トモアキさんの追加情報どおり
**「動画ボタンを押した瞬間」＝この同期チェーンのどこか**で落ちていた。
（既知の代表例: `CreateRecordingTap: required condition is false: IsFormatSampleRateAndChannelCountValid(format)`、
`player started when in a disconnected state`、起動中ミキサーへの動的接続が無効化される AudioKit #2527 の既知挙動）

## 修正（すべて `ios/BlowMagic/MagicAudio.swift` / `RecordingAudio.swift` / `Capture.swift`）

### 1. 録画ごとに新しい `AVAudioEngine` を作り、**停止中に全部配線してから最後に1回だけ `start()`**
`MagicAudio.activateRecording(_:mic:)` の順序を固定:

1. `configureRecordingSession()`（`.playAndRecord / .videoRecording [.defaultToSpeaker, .allowBluetoothHFP]`）
2. `AVAudioEngine()` を新規作成、`mainMixerNode` を取得（起動前）
3. マイク許可があるときだけ先に `engine.inputNode` を取得（起動前＝エンジンが入力用に構成される）
4. 同梱の効果音 **15本すべて**を `AVAudioPlayerNode` として `attach` → `connect(..., to: mainMixerNode, format: b.format)`（起動前）
5. ミキサーの出力フォーマットを取得し、`sampleRate > 0 && channelCount > 0` を確認してから `mainMixerNode.installTap`（起動前）
6. 入力は `inputFormat(forBus:0)` と `outputFormat(forBus:0)` の両方を確認し、有効なときだけ `inputNode.installTap`（起動前）。無効なら効果音のみ
7. `engine.prepare()` → `try engine.start()`（この1回だけ）→ `engine.isRunning` を確認
8. 成功時にだけ `self.engine` / `self.nodes` / `self.recorder` を差し替え。失敗時は `teardown(engine)`（停止→タップ除去）して `false` を返し、**従来どおり映像のみ録画**へフォールバック

起動後のグラフは**読み取り専用**: `play()` は既に接続済みのノードに `scheduleBuffer` するだけで、
`attach` / `connect` / `installTap` / `removeTap` は走らない（`engine.isRunning` を確認してから `n.play()`）。
`attach`/`connect` は各1回、`installTap` は2回（ミキサー・入力）、`removeTap` は `teardown` 内の2回だけ。

### 2. 記録開始時にエンジンを触るのは「マイク許可の答えが出てから」
- `.granted` → その場で `activateRecording(mic: true)`
- `.denied` → その場で `activateRecording(mic: false)`（効果音のみ）
- `.undetermined` → まず許可ダイアログだけを出す（`pendingRecorder` に保持し、この間はエンジンもセッション変更も一切なし）。
  答えが返ったメインキュー上で `activateRecording(mic: granted)` を実行。
  ここで起動に失敗した場合は `recorder` を「無音の受け皿」として残し、停止時に必ず有効な無音チャンクが1つ出るので動画は失われない。

### 3. `RecordingAudio` から `AVAudioEngine` を完全に排除
- タップの設置・除去は `MagicAudio` だけが行い、`RecordingAudio` は `pushSfx` / `pushMic` でコピー済みバッファを受け取る純粋なサンプル処理に変更（`engine` 参照・`installSfxTap`・`removeSfxTap` を削除）
- `ingest` にサンプルレート検証、`makeSampleBuffer` にプレゼンテーションタイムの妥当性・非負チェックを追加
- それ以外の整列・変換・`AudioMix` ミックス・無音フォールバックのロジックは No.032 のまま

### 4. その他の安全化
- `Capture`: `AVCaptureSession.automaticallyConfiguresApplicationAudioSession = false` を初期化時と `rebuildSession()` の両方で設定（キャプチャセッションがアプリの `AVAudioSession` を勝手に再構成しない）
- 割り込み終了時は「配線済みの同じエンジン」を `prepare()` + `try? start()` するだけ（未接続ノードの `play()` はしない）
- 画面を閉じた・キャンセル時の `stop()` / `cancelRecording()` でもエンジンとタップを確実に破棄

## テスト
- `tests/recording_audio_contract.py` — No.033 の安全契約を追加して 42/42 PASS（起動前配線の順序、起動中グラフ変更なし、フォーマット検証、入力ノードを起動前に取得、`isRunning` ガード、失敗時フォールバック、許可ダイアログ前にエンジン処理をしない、キャプチャセッションの音声セッション非干渉 等）。
- 既存: `ar_capture_contract.py` 12 PASS / `no026d_audio.py` 1818組合せ PASS / `no025_contract.py` 27 PASS / `no028_contract.py` 64 PASS / `no029_contract.py` 50 PASS / `no022b_contract.py` 54 PASS（既存不整合の `no025b_contract.py` のみ FAIL、No.032 時点から同一）。
- この環境に `swiftc` がないため Swift テスト・`swiftc -parse` は SKIP（macOS CI か実機ビルドでの初回確認が必要）。

## 実機確認が必要な項目（未検証）
- 動画ボタン押下でクラッシュしないこと（初回＝許可ダイアログあり／2回目以降＝許可有効・拒否の両方）
- MP4 に AAC 音声トラックが入り、効果音と声が同期して聞こえること（`ffprobe` 等）
- Bluetooth(HFP)・スピーカー音量・ハウリングの聞こえ方、割り込み中の挙動、LIVE MAGIC / AR MAGIC 両画面での録画
