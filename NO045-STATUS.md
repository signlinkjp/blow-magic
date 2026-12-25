# AR MAGIC!! No.045 — 自動モード吐息延長＋コンパクト半透明パネル＋👀待機の小ボタン（Build 29）

2026-12-25 / ブランチ `fix/magic-mouth-042`（基点 `817d9ae` = 1.0.3 Build 28）
**ASC変更・審査提出は未実施（トモアキさんの実機確認待ち）。**

## 指示（原文・2026-12-25 12:11 のフィードバック＋画面収録2本＋IMG_5234）

> ・自動モードにした時の魔法出してる秒数をもう少しだけ長くしてください、短過ぎ
>
> ・設定画面のせいで、魔法の設定具合がわからない。
>
> ・👀だけの待機にした時に、
> 近くに魔法ボタンと、写真、動画撮影のボタンが小さくあった方が良いです。

## 1) 自動モードの吐息（魔法を出している秒数）を延長

- 実機録画（`ScreenRecording_12-25-2026 12-03-49`）を10fpsで測ると、炎が見えている時間は約1.1〜1.5秒・周期3秒。
  パワーが立っている区間（`power > 0.025`）は **0.90秒** しかなく、Build 28 の `burstSeconds = 0.95` は実機で「一瞬」に見えていた。
- `AutoShowCore`（`MagicVfxCore.swift`・純粋コア、`tests/vfx/main.swift` で実数検証）:
  - **`burstSeconds = 1.75`（3秒ごと）/ `burstSecondsLong = 2.45`（5秒ごと）**、`burstDuration(timing:)` が周期に応じて返す。
    実測（30fps・`power > 0.025`）: **3秒ごと 1.70秒 / 5秒ごと 2.40秒**（Before 0.90秒の約1.9倍 / 約2.7倍）。
  - 周期は 3秒 / 5秒のまま。`windupSeconds = 0.55` の溜めとの間の自然な見回しの余白は **3秒ごと 0.70秒 / 5秒ごと 2.00秒** を維持。
  - 吐息中は頭を狙い方向（strike pose）に保ち、**最後の `settleSeconds = 0.55` 秒**で待機の見回しへ戻す
    （`settleStart = max(strikeSeconds + holdSeconds, burst - settleSeconds)`）。パワーの立ち上がり `attackSeconds = 0.12`・
    尻すぼみ `burst - 0.30 → burst` は従来の比率。
  - `fireLead = 0.55`（録画ボタン直後の最初の一発）、`castLevel = 0.82`、`timingOptions = [0, 3, 5]`、手動 timing は自動発射ゼロのまま。
  - LIVE（`MagicScreen.swift`）・AR（`ARPlacement.swift`）とも同じ `AutoShowCore.cue` を読むだけで、追加の配線変更なし。

## 2) 設定パネルで魔法の設定具合が隠れない（コンパクト化＋半透明）

- `SettingsPanelLayout`（`MagicVfxCore.swift`・純粋コア）:
  - **フルパネルの高さ上限 `maxHeightFactor = 0.40`**（Build 28 は LIVE `0.58` / AR `0.62`）→ 画面の上 **60%** が常に演出用に空く
    （852pt端末で 340.8pt、`clearShare = 0.60`）。
  - **ガラス `glassOpacity = 0.70`**（従来の不透明マテリアル = 1.0 相当）＋ 角丸18pt・影は軽く。
- 新設 **`SettingsGlassPanel`（`settingsGlassPanel(_:)`）**: `GlassPanel` と同じぼかし素材＋ハイライト縁だが、
  `RoundedRectangle.fill(.ultraThinMaterial).opacity(SettingsPanelLayout.glassOpacity)` で透過。
- **LIVE**: フルパネル（`ScrollView`）の `.frame(maxHeight:)` を `UIScreen.main.bounds.height*CGFloat(SettingsPanelLayout.maxHeightFactor)` に、
  仕上げを `.settingsGlassPanel(SettingsPanelLayout.cornerRadius)` に。essential パネル（displayMode==1）も `.settingsGlassPanel(16)`。
- **AR**: フルパネルを同じ 0.40 上限＋`.settingsGlassPanel(16)`（黒78%ベタ塗りから変更）、essential も `.settingsGlassPanel(16)`。
- 「魔法の迫力」「魔法の大きさ」「モデル調整」はどちらのフルパネルにもそのまま残り、スクロールしながら上部60%のキャラ・口先・魔法を見て調整できる。

## 3) 👀（UI非表示）待機モードの近くに小さな 魔法 / 写真 / 動画 ボタン

- `EyeModeControls`（純粋コア）: **ボタン40pt**（38〜42pt目安）・間隔8pt・**タップ発射 0.8秒**・録画中の赤グロー8pt。
- 共有ビュー **`ViewingModeControls`**（`MagicScreen.swift`、LIVE / AR 両方で使用）。`displayMode == 2` のときだけ、
  右下の44pt 👀 ボタンの左隣に横並びで表示:
  1. **魔法**（`sparkles`）: 長押しで押している間ずっと発射（`DragGesture(minimumDistance:0)` → `touch`）、
     短いタップでも `tapCastSeconds = 0.8` 秒だけ発射が続く（`handlePress`）。押下中はオレンジの縁取り＋グロー。
  2. **写真**（`camera.fill`）: `requestPhoto()`。`busy || !cameraReady` で無効化・減光。
  3. **動画**（`record.circle` / 録画中は `stop.fill`）: 開始 / 停止。**録画中は赤ベタ＋白い停止スクエア＋白縁＋赤グロー＋1.06倍**で点灯。
     録画中は既存の大きな「録画停止」ボタンも併設のまま。
- アクセシビリティラベルは既存の12言語文字列（`魔法を放つ` / `写真` / `動画` / `録画停止`）をそのまま使用（新規文字列なし・カタログ241×12維持）。
- **撮影結果に写り込まない**: これらはカメラ / AR ビューと兄弟の SwiftUI オーバーレイ。
  LIVE はカメラバッファ＋3Dスナップショット＋魔法キャンバスのみ合成（`MagicMedia.ingest(buffer:...layers:)`）、
  AR は `ARSCNView.snapshot()` のみ（`ingestComposite`）で、既存のUI除外設計は不変。

## 4) 先祖返りガード（契約テストで確認）

- No.040 `fireLayerGain` / `fireMaxSizeGain` / 炎のみ・有界 不変
- No.041 AR配置後UI（上部黒帯なし・左上 `〈 通常カメラ`・丸い `↩`・`体/顔` ピル・ピンチ拡大）不変
- No.042 `mouthRay` 口の向き発射、`0824191` 画面外フォールバック 不変
- No.043 口先 0.75/0.25・自然な炎色・`firePuff` 緑バグ修正・`🌐 言語 (Language)` 不変
- No.044 太字「モデル調整」ヘッダー（`ModelAdjustDisclosureStyle`）・手動/自動モード・3秒/5秒ごと・0.55秒リード・全6魔法の大きさ `小/標準/大`・外部3D/静止画対応 不変
- 新規/変更文言は既存キーのみ（カタログ 241 × 12言語、変更なし・欠けなし）

## 5) 検証

- 全 Swift ファイル `swiftc -parse` エラー0
- `bash tests/run-no007.sh` 全PASS（`downloads/ar-magic-build29-preview/run-no007-final-build29.log`）:
  - VFX core **36,633** PASS（No.045 の吐息延長・周期連続性・パネル上限・小ボタン寸法の9チェック追加）
  - No.037 25/25・No.038 26/26・No.039 20/20・No.040 19/19・No.041 22/22・No.043 16/16・No.044 31/31・**No.045 28/28 新規**
  - localization catalog 241 × 12 PASS
- `bash tests/run-no022.sh` 全PASS（`downloads/ar-magic-build29-preview/run-no022-final-build29.log`）
- 12言語 × XXXL/AX1 × LIVE/AR フルパネル: **48ケース 0件**（`downloads/ar-magic-build29-preview/overflow-check.json`）
- ASC実測（App ID `6844052754`）: 使用済み最新 **Build 28 VALID** → 未使用 **29** を `ios/project.yml` / `ios/BlowMagic.xcodeproj/project.pbxproj` に反映（`1.0.3 (Build 29)`）
- no041 / no044 契約のビルド番号チェックを 28 → 29 に更新（no044 の `burstSeconds` 期待値 0.95 → 1.75）

## 確認用プレビュー（`downloads/ar-magic-build29-preview/`）

- `contact-build29-eye-mode.png` — 👀待機モード（LIVE / AR × 通常 / 録画中）。右下の 👀 の隣に 40pt の 魔法(✦)・写真(📷)・動画(⏺) が並び、録画中は動画ボタンが赤点灯＋「録画停止」
- `contact-build29-compact-panel.png` — フルパネルを高さ40%＋半透明70%にした LIVE / AR（炎 大・風 標準）。上部60%にキャラと魔法が残る
- `auto_mode_duration_before_after.png` — 実 `AutoShowCore` 30fps サンプルによる吐息時間の Before/After（0.90秒 → 1.70秒 / 2.40秒）と頭の向き・周期
- `contact-build29-large-text.png` — AX1 特大文字での収まり確認
- 個別 PNG（`live-compact-fire.png` ほか）、`overflow-check.json`
- 再現: `tools/lab/ar_build29_ui_mock.js`・`ar_build29_ui_sheets.py`・`auto_show_build29_dump.swift`・`ar_build29_auto_preview.py`

## TestFlight

- `ios-testflight.yml`（`signing=manual`, `upload=yes`, `internal_beta=no`, `marketing_version=1.0.3`, `build_number=29`）を
  `fix/magic-mouth-042` へ push 後に **1回だけ**ディスパッチ（結果は report に記載）。
