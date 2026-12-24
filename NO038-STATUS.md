# AR MAGIC!! No.038 — 全6魔法 MAX強化・迫力スライダー・モデル調整（サイズ/ピッチ/ヨー）・ARタップ即配置

2026-12-24 / ブランチ `feat/vfx-max-power-slider`（基点 `7c5d2ad` = `feat/vfx-fire-wind-realism` / 1.0.2 Build 21）
**CI発火・ASC変更・main マージは未実施（見た目確認後にトモアキさん判断）。**

## 指示（要旨）

1. AR MAGIC!! の全6魔法（風・泡・炎・氷・水・花）の太さ・大きさ・迫力を最大限に強化し、
   調節できるスライダーを付ける（`50%〜200%`、デフォルトは迫力重視で MAX）。
2. 全3Dモデルのサイズ調整（`0.4×〜2.5×` 等）と、既存の左右回転に加えて上下の向き（ピッチ角、
   `-45°〜+45°`、0°リセット）を Live / AR 両モードへ追加。**魔法の吐出位置・飛ぶ方向も追従**。
3. AR マジックの床認識を撤去し、**タップで目の前に即配置**（起動直後から）。「配置を戻す」/
   戻るボタンも分かりやすく。不要な床認識の案内文も整理。
4. 12言語（catalog.json 全言語）・特大文字で切れ・重なり・横溢れ0、コンパクトな開閉式UI。
5. 検証・スクショ（全6魔法 Before/After MAX コンタクトシート、サイズ/迫力スライダー最小・標準・MAX、
   上下角度 下・正面・上 の Live/AR スクショ）を `downloads/ar-magic-vfx-max/` に保存し、
   ブランチへ commit & push。

## 変更内容（iOS）

### 新規共有コア（`ios/BlowMagic/MagicVfxCore.swift` を拡張）
- `effects = [0,1,2,3,4,5]` / `handles(effect)` を全6魔法へ。従来 `SCNSphere` だった泡(1)・氷(3)・花(5)も
  SceneKit 多層VFXへ（球パスは互換フォールバックとして ARPlacement に残置）。
- 4層テーブル追加：泡 `film/globules/glints/mist`、氷 `shards/core/snow/mist`、花 `petals/ribbons/sparkles/mist`。
  炎・風・水の No.037 テーブルは 1.0× 標準として不変。
- 迫力スライダー係数（すべて Foundation のみ・テスト可能）：
  - `scaleMin = 0.5` / `scaleMax = 2.0` / `scaleStandard = 1.0` / **`scaleDefault = 2.0`（MAX）**
  - presets `控えめ 0.5 / 標準 1.0 / 大 1.5 / MAX 2.0`
  - `sizeScale = scale`（MAX 2.0×）／ `densityScale = 1 + 0.6·(scale−1)`（MAX 1.6×）
  - `alphaScale = 1/(1+0.25·(scale−1))`（MAX 0.8×・白飛びガード）
  - `speedScale = 1+0.15·(scale−1)` ／ `spreadScale = stretchScale = 1+0.35·(scale−1)`
  - `birthRate(layer,power,scale)` / `liveCount(effect,power,scale)`、`liveCap = 240`（MAX の最大 fire ≈217.8）
  - LIVE 用 `liveSpawn(power:live:dt:carry:scale:)` と `liveCap(scale:)`（標準160 → MAX256）。標準時は
    `MagicMath.timedSpawn` と完全一致。
  - `mouthGlow(..., scale:)` は既存上限 `maxGlowIntensity=96` のまま MAX で最大1.25倍まで（ゼブラ対策維持）。
- `MagicModelAdjust`：`scaleMin 0.4 / scaleMax 2.5 / scaleDefault 1.0`、`pitch -45…+45 / default 0`、
  yaw wrap、storage keys `magic.modelScale` / `magic.modelPitch` / `magic.modelYaw` / `magic.vfxPower`。
  - AR のピッチはローカル **+Z 軸まわり +angle**（モデル前方 +X → 上 +Y）。
  - LIVE のピッチは **X 軸まわり −angle**（モデルは +Z でカメラ向き）。正のスライダーは常に「上向き」。
  - 2Dフォールバック（3Dモデル読込前）用 `liveFallbackPoint` で左右反転時も同じ向きに頭が上がる。

### `ios/BlowMagic/ARMagicVfx.swift`
- `ARMagicVfxRig` が全6魔法×4層=24個の `SCNParticleSystem` を常設。`Attached` に spec を保持。
- `update(power:effect:origin:scale:)` に迫力スケールを追加。`applyScale` が全システムへ
  `particleSize`・`particleVelocity`・`spreadingAngle`・`stretchFactor` と、**寿命カーブ**
  （`.size` / `.opacity` の `propertyControllers`）を同じ係数で再構築。
- 新規手続き型テクスチャ4枚：`bubble` / `glint` / `iceShard` / `petal`（すべて実行時生成、`warm()` に追加）。
- 泡・氷・花の4層スペックを追加（`film/globules/glints/mist`、`shards/core/snow/mist`、`petals/ribbons/sparkles/mist`）。

### `ios/BlowMagic/MagicScreen.swift`（LIVE MAGIC）
- `@AppStorage("magic.vfxPower")`（既定2.0）、`"magic.modelScale"`（1.0）、`"magic.modelPitch"`（0）、
  `"magic.modelYaw"`（0）を追加。
- 新規 UI：`VfxPowerControl`（魔法の迫力スライダー 50–200% + 90%刻みプリセット 控えめ/標準/大/MAX）と
  `ModelAdjustControls`（大きさ 0.4–2.5× / 上下の向き ±45°+0°リセット / 左右の向き ±180°+0°リセット）。
  - フルパネル：迫力スライダー常設＋`DisclosureGroup("モデル調整")`（開閉式）。
  - エッセンシャルパネル（displayMode=1）：迫力スライダーのみのコンパクト行。
- `MagicParticles`：`vfxScale` でスポーン数（`liveSpawn`）・半径 `sizeMul`・速度 `speedMul`・広がり `spreadMul`・
  不透明度 `vfxDim` を適用。点火コーンもサイズ倍率適用。
- 2Dフォールバックのキャラクター・口元も `modelScale` / `modelPitch` に追従（`liveFallbackPoint`）。
- 3Dステージへ `modelScale:modelPitch:modelYaw` を伝播。

### `ios/BlowMagic/CreatureStage.swift`
- `CreatureStageView` / `CreatureStageUIView.configure` に `modelScale / modelPitch / modelYaw` を追加。
- `CreatureStageController.setModelAdjust(scale:pitch:yaw:)`：`applyUserTransform()` で
  `user = R_y(yaw) · T(c) · R_x(−pitch) · T(−c) · S(scale)` を `rootMatrix(frame) · normaliseMatrix` の前に適用。
  ピッチの中心はスケール後の体中心 `c = 0.5·scale`。カメラ・framing は再計算しない（スライダー操作が軽い）。
- `renderer` の口元アンカーと口元ライトも `stageMatrix` で変換し、追従。
- `mouthPoint()` / `feetPoint()` は既存どおり `creatureRoot.simdWorldTransform` 経由なので
  **LIVE の魔法の吐出位置（`stage.mouthPoint()`）は自動的に追従**。
- インポート3D：`rig.scale = placed.scale × modelScale`、`simdOrientation = R_y(customYaw+modelYaw) · R_x(−pitch)`。
- AR world モード：`updateWorld(..., vfxScale:)` を追加し口元ライトにも迫力係数を反映。

### `ios/BlowMagic/ARPlacement.swift` / `ARPlacementPolicy.swift`
- **床認識撤去**：`ARWorldTrackingConfiguration().planeDetection` を削除（既定の空のまま）。
  `tryPlacement` / raycast / `existingPlane*` / `estimatedPlane` / 待機リトライを全削除。
- **即配置 `placeInFront()`**：
  - `view.session.currentFrame` のカメラ前方（-Z列の水平成分）を正規化し、
    `ARPlacementPolicy.frontPoint` で **1.35m 前（1.2〜1.5m クランプ）・レンズ下 1.25m** の点を計算。
  - `ARPlacementPolicy.frontYaw` で **その場所からカメラの方を向く** Y回転を求め、`ARAnchor(transform:)` を即追加。
  - 画面タップ（`place`）で未配置なら即 `placeInFront()`。上部の「ここに置く」ボタン（`quickPlace` カウンタ →
    Coordinator が `placeInFront()`）でも同様。
  - パン（ドラッグ終了）は「前方に置き直す」動作に変更。
  - 追跡状態が `.normal` でない最初の瞬間だけ「カメラ準備中」と表示。
- **配置UI**：上部に戻る「〈 通常カメラ」＋未配置なら「ここに置く」／配置後なら「配置を戻す」。
  フルパネル下部も「配置を戻す」に変更（`reset += 1` → `clear()`）。「リセット」は scale=1 / pitch=0 / yaw=0。
  - 配置後のモデルにもサイズ・上下・左右・迫力スライダーが全て効く。
  - `content.simdOrientation = q_yaw(aimYaw) * q_pitchZ(pitch)`、`content.scale = ARPlacementPolicy.scale(kind,userScale)`。
    VFX リグとライトは `content` の子なので、口元位置・粒子の飛ぶ方向（ローカル +X）・口元ライトが全て追従。
- パネル：`VfxPowerControl`（常設）＋`DisclosureGroup("モデル調整")`（`ModelAdjustControls` 0.1×〜5× / ±45° / ±180°）＋リセット。
  AR の「サイズ」スライダー範囲は既存の 0.1×〜5× を維持（`ModelAdjustControls` に `scaleRange:0.1...5`）。
- 案内文の整理：`画面をタップして目の前に配置`（初期・クリア後）、`ここに置く`、`タップで配置`、
  `配置を戻す`、`カメラ準備中`、`配置しました。長押しで発射`。
  旧「床にカメラを向け…」「空間を認識中です」「床を認識できません…」「床をタップして配置」「床を再認識…」は
  iOS の AR 画面から全削除。`BlowMagicApp.swift` のホームARカード説明と遊び方も床表記を撤去。
- `ARPlacementPolicy` に `frontDistance=1.35 / frontDistanceMin=1.2 / frontDistanceMax=1.5 / frontDrop=1.25`、
  `frontPoint(...)`、`frontYaw(...)` を追加（既存 `accepts` 等は Android/旧テスト互換のため残置）。

### ローカライズ
- `tools/lab/add_no038_strings.py` で新規13キーを `localization/catalog.json`・
  `ios/BlowMagic/BlowMagicApp.swift`・`android/.../MainActivity.kt` へ 12言語追加：
  `魔法の迫力 / 控えめ / MAX / モデル調整 / 上下の向き / 左右の向き / ここに置く / 配置を戻す /
  画面をタップして目の前に配置 / 配置しました。長押しで発射 / タップで配置 /
  AR：タップで目の前に配置。大きさ・向き・迫力を調整して魔法を放てます。/ タップで目の前に出現。6種類の魔法を放てる`
- 古い床認識キーは Android プロトタイプが参照しているため catalog に残置（iOS 画面からは未使用）。

### Android
- 今回の VFX・UI・即配置は **iOS のみ**（No.037 と同じく iOS AR SceneKit と LIVE Canvas が対象）。
  Android は文字列テーブルへの新キー追加のみで、ロジック・デザインは未変更。

## 検証

### ローカル（Linux ツールチェーン）
- `bash tests/run-no007.sh` **全PASS**（`SWIFT_SDK=/workspace/.toolchain/sysroot` 等を指定）
  - 新規 `tests/vfx/main.swift`：**36,476 checks PASS**（6魔法の層・MAX係数・liveCap・`liveSpawn`・mouthGlow・
    `MagicModelAdjust` の範囲/ピッチ符号/保存キー）
  - 新規 `tests/ar-fast/main.swift`：**24 checks PASS**（frontPoint 1.2–1.5m / drop 1.25m / frontYaw の向き・NaN安全）
  - 新規 `tests/no038_vfx_max_contract.py`：**26/26 PASS**
  - 既存契約：no037 25/25（6魔法対応へ更新）、no022b 54、no023k 22/22（ARスライダーを `ModelAdjustControls` 参照へ更新）、
    no024 25、no025 27、no025b 22、no026d 22・audio 1818、no028 64、no029 50、performance 24、edition 17、pro 44、
    home_settings 11、localization 225×12、ar_capture 12、recording_smooth 18、recording_audio 42 — すべて PASS。
  - 追加で個別実行：`tests/no023i/main.swift` 18/18 PASS、`tests/no022b_contract.py` 54 PASS、`tests/no023k_contract.py` 22/22 PASS。
- `swiftc -parse`：変更 Swift 7ファイル すべて 0 エラー。
- プレビュー生成：
  - `python3 tools/lab/ar_vfx_max_preview.py --out downloads/ar-magic-vfx-max`（6魔法 Before/After MAX、迫力スライダー3段階）
  - `CHROMIUM_PATH=... node tools/lab/ar_vfx_max_ui_mock.js --out downloads/ar-magic-vfx-max --tmp ...`
    → 68枚スクショ、**12言語 × XXXL/AX1 × LIVE/AR = 48ケースで横溢れ・切れ 0件**（`overflow-check.json`）
  - `python3 tools/lab/ar_vfx_max_ui_sheets.py` → コンタクトシート9枚＋単体20枚を `downloads/ar-magic-vfx-max/` に保存
    （ワークスペース `/workspace/downloads/ar-magic-vfx-max/` とリポジトリ `downloads/ar-magic-vfx-max/` の両方）。

## 未検証・残課題
- **実機未検証**：SceneKit の見た目（MAX の粒子サイズ・密度・加色の出方・fps）と、ARKit 即配置の実際の見え方
  （カメラ前方1.35m・仮想床の高さ・顔向き）は TestFlight ビルド後に実機で要確認。
  数値・レイアウトはデスクトップ再現と HTML モックで合わせたもので、実機での微調整があり得る。
- Android 版は未実装（文字列のみ追加）。
- CI発火・ASC・main マージは未実施。
