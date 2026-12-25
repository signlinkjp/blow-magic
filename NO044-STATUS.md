# AR MAGIC!! No.044 — モデル調整の太字アピール＋自動モード（3秒/5秒）＋外部データ対応＋全6魔法サイズ調整（Build 28）

2026-12-25 / ブランチ `fix/magic-mouth-042`（基点 `a8975f7` = 1.0.3 Build 27）
**ASC変更・審査提出は未実施（トモアキさんの実機確認待ち）。**

## 指示（原文）

> モデル調整が隠れててわかりづらいので、太字でアピールしてください

> 顔の左右、上下調節機能は維持しつつ、先祖返りもしないまま、自動モード(恐竜が自然な感じで首を動かす)も
> 選択出来るようにしてください(魔法が出るタイミングも自動選択出来たら)ユーザーが撮影するだけの作業にも出来ますので。

> ３秒ごと、５秒ごと選べるようにお願いします。

> 他のモード、ドラゴン、アップロードされるデータにも適応されるように設計してください

追加指示（同日 steer）:

> ・ARマジック、🔥だけ太さ調整出来るようになってるので、他の魔法も全部調節出来るようにしてください

## 1) モデル調整を「太字」でアピール（LIVE / AR）

- `DisclosureGroup(tr("モデル調整"),isExpanded:$modelPanelOpen)` はそのままに、共有の
  **`ModelAdjustDisclosureStyle`（`DisclosureGroupStyle`）** を追加。
  - スライダーアイコン ＋ **太字ヘビー（`.headline.weight(.heavy)`）** の見出し ＋ 開閉シェブロン、
    最小高 48pt の大きなタップ行、オレンジ→ピンクのグラデーション台紙＋白フチ＋影。
  - 開閉は `configuration.isExpanded` をアニメーション付きでトグル。展開時の中身は従来どおり `.caption`。
  - `accessibilityHint(tr("タップで開く"))`、`accessibilityLabel(tr("モデル調整"))`、展開状態は `.isSelected`。
- **LIVE も初期状態で展開**（`modelPanelOpen = true`）。AR は従来どおり初期展開（No.039 契約維持）。
- No.041 の配置後UI（上部黒帯なし・左上 `〈 通常カメラ` カプセル・丸い `↩`・`体/顔` ピル）は不変。

## 2) 自動モード（手動モードと切替・3秒ごと/5秒ごと）

### 純粋コア `AutoShowCore`（`MagicVfxCore.swift`、Foundation のみ → `tests/vfx/main.swift` で実測）
- 保存キー: `magic.autoMode`（Bool, 既定 **false = 手動モード**）/ `magic.autoTiming`（Int, 既定 3）。
- タイミング: **手動(0) / 3秒ごと(3) / 5秒ごと(5)**（それ以外は手動に丸め）。
- 1つの `Cue` が全ターゲットを駆動: `power` / `headYaw` / `headPitch` / `bodyYaw` / `bodyPitch` / `breath` / `tilt`。
- 動き: ゆっくりした自然な見回し（±19° yaw、±5° pitch、2つの周期波）＋発射前の溜め（最大 0.55 秒、
  横 −13°・上 +5°へ引く）→ 振り向き（0.16 秒で +7°・−3°へスナップ）→ 吐息パルス（0.95 秒、
  `power` 0.82 ピーク、attack 0.12 秒）→ ゆっくり待機へ復帰。3 秒/5 秒の周期境界も連続（最大変化 < 2°/0.01 s をテスト）。
- `fireLead = 0.55 秒`: 自動モードON・タイミング変更・**録画開始**の瞬間に `autoFireStart = now + 0.55` とし直すので、
  **録画ボタンを押した直後に溜め→最初の一発**がクリップ内（0.55 秒時点）に入る。以降は 3 秒/5 秒ごと。
- 手動タイミング（`手動`）では自動発射ゼロのまま、首の自然な動きだけが続く（ボタン長押し・口あけ発射は従来どおり）。

### LIVE MAGIC（`MagicScreen.swift`）
- `@AppStorage("magic.autoMode")` / `@AppStorage("magic.autoTiming")`、`AutoModeControls` を
  フルパネルと essential パネルの両方に配置（`手動モード/自動モード` の切替トグル、ON時に
  `魔法のタイミング` のセグメント `手動 / 3秒ごと / 5秒ごと` と説明文）。
- `MagicParticles.step` で 30〜60fps の時計から `AutoShowCore.cue` を計算し、
  `let power: Float = autoMode ? max(self.power, Float(cue.power)) : self.power` として
  **既存の全6魔法パイプライン（mouthRay の口先・口の向き、No.042/043）にそのまま乗せる**。手動時は完全に従来値。
- `stage.setAutoPose(...)` で 3D ステージへ。`draw` も同じ auto power を表示。自動モード中は TimelineView を 60/30fps で回す。
- 録画開始（`capture.media.recording` の false→true）で `autoFireStart` を `now + fireLead` に再セット。

### AR MAGIC（`ARPlacement.swift`）
- 同じ `@AppStorage` と `AutoModeControls`（フル/essential 両パネル）。`WorldScene` に `autoMode/autoTiming/recording/flameLevel` を渡す。
- `Coordinator.refresh` で毎フレーム `AutoShowCore.cue` を計算し、`input = ready ? max(parent.input, autoCue.power) : 0`
  で `WorldMagicCore` へ。`worldCreature?.setAutoPose(yaw:pitch:)` で 頭・首ボーンへ（`updateWorld` 内で 手動の顔の向き＋追跡に加算）。
  タイミング変更・録画開始・自動ONで発射時計を `now + fireLead` にリセット。

### 3D / 外部データへの適応
- **ボーン付き3D（🦖 T-Rex / 🐉 ドラゴン、LIVE + AR）**: `CreatureStageController` に `setAutoPose(yaw:pitch:)` を追加し、
  `CreatureLabPose.StageCue` の head / neck ボーンへ加算（`MagicModelAdjust.autoHeadCue` で ±24°/±12° にクランプ、
  neck へ 38%。合成後は ±72°/±33° にクランプ ※手動モード時は従来値のまま）。口の位置・向きは `pose.mouthWorld`/`aimWorld` から
  自動的に追従するので、6魔法すべて口先から口の向きへ出る。
- **ボーン無し3D（MY MAGIC CREATURE の GLB、LIVE）**: `CreatureStageUIView.setAutoPose(bodyYaw:bodyPitch:breath:)` で
  rig 全体を ±7° 程度ゆっくり揺らし、±2.4° の呼吸ピッチ＋±2% の呼吸スケール。口アンカーは `mesh` 投影なので追従。
- **静止画（MY MAGIC CREATURE の画像、LIVE）**: `tiltedPoint` と `draw` の変換で、中心まわりに ±2.5% の呼吸スケール
  ＋ ±2.5° の傾き揺れ。魔法の開始点（口アンカー）も同じ変換で追従。

## 3) 魔法の大きさ（太さ）を全6魔法へ（追加指示）

- これまで 🔥炎 だけに出ていた **小/標準/大（炎の大きさ）** を、`SpellStyle` として全6魔法に適用。
  - 炎: 従来の `FlameStyle.scale(level:creature:)`（小/標準/大 0.80/1.00/1.30 × T-Rex 1.80 / ドラゴン 1.00）**不変**。
  - 他5魔法（風・泡・氷・水・花）: ステップのみ（0.80 / 1.00 / 1.30、標準 = 1.00 で従来の見た目不変）。
- **LIVE**: ピッカーを常時表示（炎 = `炎の大きさ`、他5魔法 = `魔法の大きさ`、同じ保存値 `magic.flame`）。
  パーティクル半径と着火オーブに `SpellStyle.nonFireScale` を乗算（炎は `flame` 経路のまま＝二重掛けなし）。
- **AR**: これまでAR画面にピッカーが無かったため **`spellSizePicker` を新設**（フル/essential 両パネル、全魔法で切替）。
  `ARMagicVfxRig.setSizeLevel(_:)` → `applyScale` で他5魔法の `particleSize` と sizeCurve に `nonFireScale` を乗算
  （炎は No.040 の `fireLayerGain` 経路のまま、`let gain = ...` 行は不変）。
- 新規ラベル `魔法の大きさ` を12言語へ追加（`tools/lab/add_no044_strings.py`）。

## 4) 先祖返りガード（契約テストで確認）

- No.040 `fireLayerGain` / `fireMaxSizeGain` / `fireFlameGainLayer`（炎のみ・有界）不変
- No.041 AR配置後UI（上部黒帯なし・丸い↩・`配置を戻す` Labelボタンなし）・手操作（ピンチ/ドラッグ/顔の向き）不変
- No.042 `mouthRay` 方向発射、`0824191` 画面外フォールバック（`guard let ray = stage.mouthRay() else` なし）不変
- No.043 口先 0.75/0.25、自然な炎色ランプ、`firePuff` 緑バグ修正、`🌐 言語 (Language)` 不変
- `DisclosureGroup(tr("モデル調整"),isExpanded:$modelPanelOpen)` の呼び出し（No.038 契約）と
  `detail.setHeadAdjust(...)` / `detail.updateWorld(...)` / `vfx.update(...)` の既存行は文字列ごと維持

## 5) 検証

- `swiftc -parse` 全 Swift ファイル エラー0
- `bash tests/run-no007.sh` 全PASS: VFX core **36,624**、No.037 25/25、No.038 26/26、No.039 20/20、No.040 19/19、No.041 22/22、No.043 16/16、**No.044 30/30 新規**、localization 241 × 12
- `bash tests/run-no022.sh` 全PASS（lab/stage + parity）
- 12言語 × XXXL/AX1 横溢れ・切れ: **48ケース 0件**（`downloads/ar-magic-build28-preview/overflow-check.json`）
- ASC実測: 使用済み最新 **Build 27 VALID** → 未使用 **28** を `ios/project.yml` / `project.pbxproj` に反映（`1.0.3 (Build 28)`）

## 確認用プレビュー（`downloads/ar-magic-build28-preview/`）

- `contact-build28-live.png` / `contact-build28-ar.png` / `contact-build28-large-text.png` — HTML/CSS モック
  （`tools/lab/ar_build28_ui_mock.js` + `ar_build28_ui_sheets.py`。実機スクショではなくレイアウト確認用）
- `auto_mode_timeline.png` — 実 `AutoShowCore` を 30fps サンプルした 3秒ごと / 5秒ごと / 手動 の首・吐息タイムライン
- `spell_size_table.png` — 全6魔法の 小/標準/大 倍率（炎は T-Rex 1.80 基準を別表示）
- `live-wind-auto3.png` ほか単体PNG

## TestFlight

- `ios-testflight.yml`（`signing=manual`, `upload=yes`, `internal_beta=no`, `marketing_version=1.0.3`, `build_number=28`）を
  `fix/magic-mouth-042` へ push 後に **1回だけ**ディスパッチ（結果は report に記載）。
