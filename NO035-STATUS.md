# AR MAGIC!! No.035 — MY MAGIC CREATURE（持ち込み3D）の文字サイズ拡大・ボタン化

2026-12-21 / ブランチ `feat/ar-magic-recording-audio-and-mic`（Build 18 = `ba33cb8` の続き）
**TestFlight 発火・main へのマージは未実施（トモアキさん確認後に発火）。**

## 実機フィードバック（Build 18）

- 添付スクショ `IMG_5134`（LIVE MAGIC の操作パネル、`MY MAGIC CREATURE（持ち込み3D）` 展開・画像読み込み済み）
  と画面収録 `ScreenRecording_12-21-2026 23-31-34_1`:
  **「データ読み込みを選択する文字や説明が小さ過ぎるので、わかりやすく大きな字で表記お願いします」**
- 旧 UI は `DisclosureGroup(...).font(.caption)` 配下で、説明文が `.caption2`（11pt）、
  「ファイルを選ぶ（GLB / PNG / JPEG）」「端末に保存」「呼び出す」「保存を削除」「このキャラクターを取り除く」が
  背景も枠もない白文字（12pt 前後）のまま中央寄せで密着していた。

## 画面収録 `ScreenRecording_12-21-2026 23-31-34_1` の ffprobe 確認（No.034 録画修正の実機確認）

- 映像: H.264 **588×1280・30/1 fps（avg 30.0）・561フレーム・18.67秒**。
  フレーム間隔は全 560 区間が **33.3 ms で完全に均一**（Build 17 は平均 4.97fps・間隔 0.11〜0.24 秒の不揃いだった）。
- 音声: AAC 48 kHz stereo のトラックあり（mean −34.8 dB / max −10.2 dB、無音ではない）。
- 結論: No.034 の 30fps 録画・音声トラックとも Build 18 で正常に効いている。

## 変更内容（`ios/BlowMagic/MagicScreen.swift` のみ）

1. **見出し・説明文**
   - `DisclosureGroup` のラベルを立方体アイコン＋`.headline.weight(.semibold)`（17pt、特大で自動拡大）に変更。
   - 説明は左寄せの半透明カード（角丸14）に整理：
     - 「端末内のGLB・PNG・JPEGを読み込みます。外部に送信しません。」＝ `.subheadline.weight(.semibold)`（15pt）
     - 「対応：GLB（30MBまで）…」＝ `.subheadline`（15pt）・行間4・`fixedSize(horizontal:false, vertical:true)` で折り返し。
2. **ボタン化（すべて幅いっぱい・最小高52pt・`.headline.bold()`・角丸16・SF Symbols付き）**
   - 「ファイルを選ぶ（GLB / PNG / JPEG）」＝ 青→紫グラデーションの塗りボタン（folder アイコン）。
   - 「端末に保存」＝ 緑→青の塗りボタン（保存アイコン）。
   - 「呼び出す」＝ 白半透明の枠付きボタン。
   - 「保存を削除」「このキャラクターを取り除く」＝ 赤系の破壊ボタン（ゴミ箱／×アイコン）。
   - 「PROで解放する」＝ 青→紫グラデーションの塗りボタン。
   - 3つ並びだった保存系は縦積みにし、特大文字でも押し分け・折り返しが崩れないようにした。
3. **調整UI・状態表示**
   - 画像読み込み時の「画像の口の位置をタップしてください」「大きさ」スライダー・座標（50%, 35%）・取り除くを
     左寄せカードにまとめ、`.subheadline` に拡大。
   - GLB 読み込み時の「表面をタップするか X / Y / Z…」・X/Y/Z スライダー・「向き」＋角度・取り除くも同カードで拡大。
   - 読み込み完了メッセージ・エラー理由は `.subheadline.weight(.semibold)` のバナー表示に拡大。
4. **12言語**: 文言は既存の `localization/catalog.json` の217キー（12言語）をそのまま使用し、新規キーなし。
   `CustomCreatureButtonStyle`（`primary` / `save` / `secondary` / `destructive`）と
   `customCreatureButtonLabel(_:icon:)`、カード用の `customCreatureCard()` を追加。
   `MagicEditionAccess.custom` による PRO ガード、`invalidateImport()`、保存／呼び出し／削除の処理は不変。
5. **Android**: 同じ「MY MAGIC CREATURE」パネルは Android 側にもあるが、今回は iOS 実機スクショ・
   SwiftUI 指摘への対応に限定（Android は未変更）。

## 検証

- ソース契約テスト `tests/*.py` 全 PASS:
  localization（217×12）、edition 16、home_settings 11、no022b 54、no023k 22、no023k_icon 35、no024 25、
  no025 27、no025b 22、no026d 22、no026d_audio 1818組合せ、no028 64、no029 50、performance 24、pro 40、
  recording_audio 42（Swift 構文解析含む）、recording_smooth 18、ar_capture 12、dev_metrics、no022c_bmc。
  ※ `custom_import_parity.py` は `--swift/--kotlin` 必須のため単体対象外。
  ※ `no022c_bmc.py` は `.bmc`（gitignore 対象の生成物）を `tools/lab/convert_model.py` で生成して実行。
- ローカル Swift 6.0.3 で `swiftc -parse ios/BlowMagic/MagicScreen.swift` 構文エラー0。
- 見た目: SwiftUI の寸法・色・Dynamic Type（L / XXXL=特大 / AX1）を再現した HTML プレビューで確認。
  12言語 × 3サイズ × 4状態（画像読込済／GLB読込済／未読込／PRO未購入）の **144セルで横はみ出し・見切れ0件**。
- macOS ビルド確認: `native.yml`（workflow_dispatch）**Run 50827650963 = success**
  （headSha `0f33e85`、https://github.com/signlinkjp/blow-magic/actions/runs/50827650963 ）。

## CI

- `native.yml` Run 50827650963（`0f33e85`）: success。
  - ios-and-core: Core/sync/rig/parity テスト、iOS simulator build（署名なし）、iPhone arm64 build（署名なし）すべて success。
  - android: Gradle assembleDebug + testDebugUnitTest success。
- TestFlight ワークフロー（`ios-testflight.yml`）は未実行・workflow ファイルは未変更。

## 実機での確認が必要な項目（未検証）

- 実機 LIVE MAGIC パネルでの見た目・タップ領域・特大文字サイズでの折り返し。
- 録画中にパネルを開いた状態でのフレームレート（No.034 の 30fps が維持されること）。
