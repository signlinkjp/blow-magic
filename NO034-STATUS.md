# AR MAGIC!! No.034 — 録画中のプレビュー拡大縮小バグと約5fpsのカクカクを根本修正

2026-12-21 / ブランチ `feat/ar-magic-recording-audio-and-mic`（Build 17 の続き）
**main へのマージ・TestFlight（Build 18）発火は未実施。**

## 実機報告（Build 17）と実測

トモアキさんの Build 17 実機録画（`attachments/2026-12-21/…14b…mp4`）を `ffprobe` で確認:

- 映像：H.264 **432×960・68フレーム / 13.67秒（平均 4.97 fps）**。フレーム間隔は 0.11〜0.24 秒で不揃い。
- 音声：AAC 44.1kHz mono は正常（No.032/033 の音声は無傷）。
- 録画は LIVE MAGIC（インカメラ＋3Dドラゴン合成）。**保存された動画そのもののサイズ・構図は正常**（トモアキさん「動画では普通」）。
- 参考：前日 12-20 の Build 15 録画（音声なし）も約 4.9 fps で、カクカクは音声追加前からの持ち越しだった。

## 1. 「撮っている最中にプレビューが大きくなったり小さくなったりする」真因と修正

録画中だけ毎フレーム走る処理のうち、**画面に出ているビューを触っていたのは次の2つ**で、どちらも根治した。

### (a) 3D合成のスナップショットが**画面上の SCNView の解像度（contentScaleFactor）を 3→1→3 と毎フレーム書き換えていた**
`CreatureStageController.snapshot(size:)` / `CreatureStageUIView.customSnapshot(size:)`（No.028/029 で導入）は、
録画／写真の1フレームごとに、表示中の `SCNView.contentScaleFactor` を 3 倍から 1 倍へ落とし、
`sceneView.snapshot()` を呼び、3 倍へ戻していた（`MagicScreen` の `stage.snapshot(size:)` から1フレームごとに呼ばれる）。
画面上のビューの contentScaleFactor を変えると、その Metal ドローアブル（CAMetalLayer）が作り直され、
ビューの再レイアウト・再描画が走る。さらに旧実装は「エンコーダーが詰まっていて `admit` で捨てるフレーム」でも
先にスナップショットを取っていたため、捨てるフレームを含めて1秒に5回以上、表示中の3Dビューが揺さぶられていた。
（`CreatureStageUIView.layoutSubviews` → `stageSize = bounds.size` と、`setAim` の `stageSize = size` が
食い違うと `applyFraming()` が往復する経路もあった。）

**修正**
- `CreatureStageController` に専用の**オフスクリーン `SCNRenderer`**（`SCNRenderer(device: MTLCreateSystemDefaultDevice(), options:-)`、`scene` と `pointOfView = cameraNode` を固定）を持たせ、
  `renderer.snapshot(atTime:0, with:size, antialiasingMode:.multisampling2X)` で**出力ピクセルサイズ**（動画 432×960／写真 886×1920）に直接レンダリング。
  画面に出ている `SCNView` の `contentScaleFactor` も `snapshot()` も一切触らない。Metal が無い古いシミュレータのときだけ従来方式へフォールバック。
- 取込履歴（カスタム3D）も同じく専用オフスクリーン `SCNRenderer`（`customRenderer`）で描画。画面のビューは触らない。
- `CreatureStageController.setAim` は `stageSize` を上書きしない（サイズの持ち主はビューの `layoutSubviews` だけ）。

### (b) カメラプレビューの接続を SwiftUI 更新（6〜10Hz）のたびに無条件で書き換えていた
`CameraLayerView.apply()` は `AVCaptureConnection.videoOrientation` と `isVideoMirrored` を **値が同じでも毎回代入**し、
`CameraPreview.updateUIView` は毎回 `setNeedsLayout()` を呼んでいた。顔パスは 3D表示中 6Hz・非3D 10Hz で
`Capture` の `@Published`（mouth/power）を更新するので、SwiftUI がそのたびにこのビューを更新する。
AVFoundation は**動作中のプレビュー接続への書き込み**でプレビューを再レイアウト／再構成するため、
`videoGravity = .resizeAspectFill` のプレビューが拡大・縮小を繰り返して見える原因になる。

**修正**
- `apply()` を**値が違うときだけ書く**冪等な処理に変更（`c.videoOrientation != .portrait`、`c.isVideoMirrored != front`、`automaticallyAdjustsVideoMirroring` も差分時のみ）。
- `updateUIView` から `setNeedsLayout()` を削除（`view.front=front; view.apply()` のみ）。

これに加えて、後述の負荷削減で録画中のメインスレッドの 100〜200ms 級の停止が無くなり、
表示リンクやスワイプが溜まって飛ぶこともなくなる。

## 2. 「約5fpsのカクカク」の真因と修正

Build 17 の録画ループ（LIVE MAGIC）は 1 フレームあたりにこうなっていた:

1. `MagicMedia.wantsFrame` が **1.0/15.0 秒（15fps上限）**。
2. メインスレッドで SwiftUI `ImageRenderer(Canvas)`（画面表示用 Canvas の**もう一度の全描画**）を呼ぶ。
3. 続けて `stage.snapshot(size:)`（表示中の SCNView の contentScaleFactor 3→1→3 と同期スナップショット）。
4. `UIGraphicsImageRenderer(size: geo.size)` を**既定スケール＝画面3倍**で作り（1179×2556×4 ≈ 12MB）、3DとCanvasを描き直す。
5. ここまで**毎ティック**実行してから `admit()` → `frameSlot.wait(timeout: .now())`。エンコーダーが前のフレームを処理中ならこの時点で破棄。＝描画を払った5〜15フレームに1つが捨てられる。
6. エンコード側では `CIImage(cvPixelBuffer:)`（1080×1920）→ `ci.createCGImage`（**フル解像度のCPU読み出し**）→ `UIImage` → `UIGraphicsImageRenderer`（432×960）→ CGImage → `CIImage` → `ci.render` と、フルサイズのコピーを3回作っていた。

合計 1 フレーム 150〜250ms で、平均 4.97fps・間隔 0.11〜0.24 秒の不揃い。

**修正（目標 30fps、下限 24fps 程度）**
- `MagicMedia.videoFrameInterval = 1.0/30.0`、`wantsFrame` は `now-last >= 1/30 - 2ms`（30Hzの TimelineView が録画中なので毎ティック取れる）。15fps上限を撤去。
- **採否を決めてから描く**：`ingest(buffer:viewSize:now:layers:)` は先に `admit`（非ブロッキング）し、採用されたフレームだけ `layers()` でオーバーレイを描く。捨てるフレームの描画コストがゼロに。
- **オーバーレイは出力ピクセルサイズで直接**：`renderer.scale = outSize.width / geo.size.width`（動画 432/393≈1.10、写真 886/393≈2.25）、`ImageRenderer.cgImage` をそのまま層に渡す。画面3倍（1179×2556）の UIGraphics 合成は廃止（`MagicScreen` から `UIGraphicsImageRenderer` が消えた）。3Dは 432×960（写真は 886×1920）のオフスクリーンスナップショット。
- **静止時は SwiftUI 描画をスキップ**：Canvas に何も無い時（`power<=0.025 && particles.isEmpty && customImage==nil && (creature==0 || stage.ready)`）は ImageRenderer を呼ばない。
- **1回の Core Image 合成で writer のピクセルバッファへ直接**：`composite(buffer:layers:viewSize:size:)` が `CIImage(cvPixelBuffer:)` をアスペクトフィル（従来と同じ枠計算）→ `.cropped(to: target)` → 各レイヤーを `composited(over:)` で重ね、`accept` が `ci.render(image,to:buffer)` で CVPixelBuffer に1回で描く。`createCGImage`（1080p読み出し）・`UIGraphicsImageRenderer`・2度目の `CIImage` 化は全部なくなった。写真は同じグラフを `ci.createCGImage` → `UIImage` → 保存。
- AR（`ingestComposite`）も同様に admission を共通化し、`UIGraphicsImageRenderer` を経ずに `CIImage(cgImage:)` を出力サイズへ拡大して1回で描く。`view.snapshot()` は AR の見た目（ARKit のカメラ背景と投影）を変えないため従来どおり（AR はメインスレッドのスナップショットが下限）。
- **音声（No.032/033）は不変**：`audioRequested=sfx?.beginRecording(started:uptime…`, AAC 入力、`audioArrived`/`pendingAudio`/`appendAudioChunk`、`endRecording { finishVideo }`、`RecordingAudio`/`MagicAudio`/`AudioMix` は一切触っていない。

## テスト
- `python3 tests/recording_smooth_contract.py`（新規 No.034 契約）: **18/18 PASS**（30fps採否、admit先行、単一CI合成、UIGraphics廃止、オフスクリーンSceneKit、プレビュー冪等適用、setAimのサイズ非上書き、音声不変）。
- 既存契約を新設計に合わせて更新:
  - `no025_contract.py`（`accept` の引数が `CIImage` に、`frameSlot.wait` は `admit` の1箇所）
  - `performance_contract.py`（`frameSlot.wait` の文字列）
  - `no022b_contract.py`（`stage.snapshot(size:outSize)`）
  - `no028_contract.py` / `no029_contract.py`（オフスクリーンSCNRendererを主経路として固定。従来の contentScaleFactor はフォールバックのみ）
- あわせて既知の既存不整合 `no025b_contract.py`「iOS: no debug gate around the import UI」を解消：`StoreShotFixture` の3つの `#if DEBUG` を1つにまとめた（挙動は同一、リリースでは引数を読まない）。これで `no022b_contract.py` も最後まで PASS。
- 全 `tests/*.py`（`custom_import_parity.py` は `--swift/--kotlin` 必須のため単体対象外）PASS：recording_audio_contract 42/42、ar_capture_contract 12、no028 64、no029 50、no025 27、no025b 22、no022b 54、performance 24、no026d_audio 1818組合せ、no024 25、no026d_contract 22、edition 16、home_settings 11、pro 40、localization 217×12、dev_metrics、no023k 22、no023k_icon 35、no022c_bmc。
- ローカルの Swift 6.0.3 で `swiftc -parse`：Capture.swift / MagicScreen.swift / CreatureStage.swift / ARPlacement.swift すべて構文エラー0。
- macOS 検証ワークフロー `native.yml`（workflow_dispatch・アップロードなし）: 結果は下記「CI」参照。

## 実機での確認が必要な項目（未検証）
- 録画中のプレビューが拡大縮小しないこと（3D合成 ON／OFF、LIVE MAGIC・AR MAGIC 両画面）。
- 録画動画の平均フレームレート（目標 24〜30fps）と滑らかさ、画質（432×960、3Dと魔法の合成位置が従来どおりか）。
- 写真の画質（3Dスナップショットが 886×1920 になったので従来より精細なはず）。
- AR画面の録画フレームレート（`view.snapshot()` のコスト次第）。
- 音声（効果音＋マイク）が従来どおり同期して入ること。

## CI
- `native.yml`（workflow_dispatch、アップロードなしの検証ビルド）**Run 50660005092 = success**
  （headSha `30a2e2e`、https://github.com/signlinkjp/blow-magic/actions/runs/50660005092 ）。
  ios-and-core（core/sync/rig/parity テスト、iOS simulator ビルド、iPhone arm64 署名なしビルド）success、
  android（Gradle assembleDebug + testDebugUnitTest）success（1回目は Maven Central の 429 Too Many Requests で失敗し、rerun --failed で success）。
- 途中の Run 50659192066（`54efb58`）と Run 50659588686（`8dd4b85`）は、`SCNRenderer(device:options:)` が非フォールブルである点と
  `layers` クロージャの引数（出力サイズ）の型で Xcode ビルドだけが落ちたため修正コミットを追加（`8dd4b85`, `30a2e2e`）。
