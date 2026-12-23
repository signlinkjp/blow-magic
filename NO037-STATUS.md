# AR MAGIC!! No.037 — AR の炎・風・水を SceneKit 多層 VFX へ刷新＋口元ライトのゼブラ修正

2026-12-23 / ブランチ `feat/vfx-fire-wind-realism`（基点 `a6a5aac` = 1.0.1 Build 20 審査提出時点）
**TestFlight 発火・main マージは未実施（見た目確認後にトモアキさん判断）。1.0.1 Build 20 の審査中ブランチと ASC には触れていない。**

## 指示（要旨）

- `signlinkjp/blow-magic`（AR MAGIC!!）の **炎・風のエフェクトを映画級・実機リアル水準へ全面刷新**（SceneKit：SCNParticleSystem / シェーダ / 手続き型テクスチャ）。
- 追加仕様：**水（Water）も同じ 4層マルチレイヤー**で刷新し、比較プレビューにも水の Before/After を含める。
- あわせて **T-REX の肌の白／黄ゼブラ状フラッシュ**を解消し、自然な口元の照り返し（炎＝暖かい橙、水＝青白）にする。
- 制約：1.0.1 (Build 20) は App Store 審査待ち（`WAITING_FOR_REVIEW`）なので審査中ブランチ・ASC は触らない。録画（30fps・音声）・全6魔法・無料/PRO 仕様は壊さない。

## 実機録画（2026-12-23 02:06・TestFlight）で確認した現状

- 🔥 炎：`SCNSphere` ノード（単色オレンジの発光球）が一直線に並ぶ「ソーセージ」。白熱の芯・乱流の広がり・黒煙・火花なし。
- 🌪️ 風：`SCNSphere`（x 方向に 2.4 倍で伸ばした半透明球）がまばらに見えるだけ。気流のスピード感・渦・衝撃波なし。
- 💧 水：`SCNSphere`（単色青）の列。水流・泡・跳ねなし。
- 発射中、T-REX の体が **黒＋白／黄のゼブラ状のハイライト** に潰れる（上段 3〜5 コマ）。

## 原因（ゼブラ）

AR ワールドモードの口元オムニライトが `intensity = 650 * power²`・`attenuationEndDistance = 2`（実質減衰なし）で口元の直近にあるため、
PBR 肌の赤〜黄チャンネルが飽和。法線マップの鱗の凹凸が「白（飽和）／黒（法線が背く溝）」のゼブラとして現れていた。
LIVE（通常カメラ）側のステージライトも `520 * power^1.5` で同系統のリスクを持っていた。

## 変更内容（iOS）

### 新規 `ios/BlowMagic/MagicVfxCore.swift`（Foundation のみ＝Linux swiftc でテスト可能）
- 対象エフェクト：`effects = [0, 2, 4]`（風・炎・水）。`handles(effect)` で判定。
- レイヤーテーブル（フルパワー時の birthRate / lifeSpan / powerExponent）：
  - 炎①core 90/0.11/1.0 ②flame 95/0.62/0.9 ③smoke 34/0.95/1.2 ④sparks 50/0.70/1.1 → 定常ライブ **136.1**
  - 風①ribbons 52/0.55/0.85 ②rings 6.5/0.55/0.8 ③mist 26/0.90/1.1 ④debris 12/0.75/1.0 → **64.6**
  - 水①jet 110/0.34/0.8 ②foam 54/0.50/1.0 ③droplets 56/0.85/1.0 ④mist 24/1.00/1.1 → **136.0**
  - `birthRate = layer.birthRate × min(1,power)^powerExponent`（power ≤ 0.02 は 0）、`liveCap = 160`。
- `mouthGlow(effect:power:time:) -> Glow(r,g,b,intensity)`：口元オムニの共有表。`maxGlowIntensity = 96`。
  - 炎 `min(96, 88·p^1.5·pulse)` 色 (1.00, 0.55, 0.20)、pulse = 0.86 + 0.10 sin(19t) + 0.04 sin(43t+1.1)
  - 水 `min(96, 72·p^1.5·pulse)` 色 (0.62, 0.86, 1.00)
  - 風 `min(96, 42·p^1.5·pulse)` 色 (0.78, 0.92, 1.00)
  - 泡 44 / 氷 66 / 花 50 も同じ上限で安全側に。

### 新規 `ios/BlowMagic/ARMagicVfx.swift`
- `ARMagicVfxRig`：口元ノードに 12 個の `SCNParticleSystem`（炎4・風4・水4）を常設し、毎フレーム `birthRate` を呼吸パワーで設定（0 で停止）。エフェクト切替時は旧レイヤーを `reset()`。`isLocal = true` で AR のサイズ倍率（0.45×〜5×）に追従。
- `ARMagicVfxBuilder`：各レイヤーの `SCNParticleSystem` 設定。
  - 共通：`loops`、`isLocal = true`、`isLightingEnabled = false`、`writesToDepthBuffer = false`、`propertyControllers` で不透明度カーブ／サイズカーブ／色温度カーブ（`.opacity` `.size` `.color`）。
  - 炎：コア（白→黄 加算・高速・狭角）、炎の舌（`flameTongue` 手続き型テクスチャ、cone 20°・浮力 acc y=1.5・白→黄→橙→深紅の色温度カーブ）、黒煙（`.alpha`・暗灰 0.22・膨張＋上昇）、火花（加算・`stretchFactor 2.8` の速度ストリーク・白→橙→赤）。
  - 風：リボン（`.alpha`・`stretchFactor 5.2`・速度 4.2）、渦リング（256px の螺旋リングテクスチャ・`.billboardViewAligned`・spin 240°/s・サイズ 0.10→0.74 に拡大）、ミスト（`.alpha`）、破片（葉っぱテクスチャ・回転・色相ばらつき）。
  - 水：ジェット（`.alpha`・`stretchFactor 4.8`・白青→深いアクアの色温度カーブ）、泡（泡のノイズテクスチャ・`.alpha`）、水滴（加算・`acc y=-3.2` の重力放物線・`stretchFactor 2.4`）、ミスト（`.alpha`）。
- `ARMagicTextures`：11 枚の手続き型 CGImage（すべて実行時生成・同梱画像なし）。`warm()` を AR 画面の Coordinator 初期化時にバックグラウンドで実行。

### 変更 `ios/BlowMagic/ARPlacement.swift`
- Coordinator に `magicVfx:ARMagicVfxRig?`。
- `simulation.step` 後に、口元座標（`origin`、フォールバックは `bounds.local(CreatureMesh.muzzleLocal(...))`）を渡して `vfx.update(power:effect:origin:)`。
- 球ノード経路は `if !vfxOwned { for p in simulation.particles { … } }` に。`particleShapes[p.effect]=sphere` 等の既存部分は不変（泡・氷・花は従来どおり球）。
- 配置解除・中断・キャラ切替で `magicVfx` を破棄（`detach` / `nil`）、次の対象エフェクトで再生成。
- `init` で `ARMagicTextures.warm()` をバックグラウンド実行。

### 変更 `ios/BlowMagic/CreatureStage.swift`
- AR ワールドモードのライト：`attenuationStartDistance=0.08 / End=1.4 / Falloff=2`、位置を口元の 0.12 前方＋0.03 上へ。強度・色は `MagicVfxCore.mouthGlow(...)`。
- LIVE ステージモードも `MagicVfxCore.mouthGlow` に統一（`520 * pow(state.power, 1.5)` を撤去、`magicIntensity` の平滑化は維持）。`magicColors` 定数を削除。
- `updateWorld` の戻り値（新 VFX の口元位置）は従来どおり口元ソケット。

### Xcode プロジェクト
- `ios/BlowMagic.xcodeproj/project.pbxproj` に `ARMagicVfx.swift`（`…02C`）と `MagicVfxCore.swift`（`…02D`）を FileReference / BuildFile / Group / Sources に追加。

### テスト・ツール
- 新規 `tests/vfx/main.swift`（12,163 checks）：レイヤー名・個数・birthRate ゲート/上限/単調性/NaN・定常ライブ上限・mouthGlow の上限/脈動/色味/NaN 安全性/旧650との比。
- 新規 `tests/no037_vfx_contract.py`（25 checks）：リグ配置・球経路の限定・層名とテーブル一致・SceneKit 設定・手続き型テクスチャ・ライト置換・pbxproj・テスト配線・プレビュー存在。
- `tests/run-no007.sh` 末尾に No.037 の Swift コアテストと契約を追記。
- `tests/no024_contract.py` の「iOS cast light responds from the first breath」を `MagicVfxCore.mouthGlow(...)` 参照へ更新（同じ意図：静止時0・power^1.5 で立ち上がる）。
- 新規 `tools/lab/ar_vfx_preview.py`：出荷コードと同じ数式のデスクトップ・シミュレーションで Before/After 比較画像を生成（`downloads/ar-magic-vfx/`）。
- 上記プレビュー一式と README はワークスペース `downloads/ar-magic-vfx/` に出力済み。

## 60fps 負荷見込み
- 定常ライブ粒子：炎 136 / 風 65 / 水 136（`liveCap = 160`）。旧方式は最大 96 個の `SCNSphere` ノード（1ノード=1描画・CPU で毎フレーム座標更新）。
- 新方式は 4 システム＝最大4ドローコール／エフェクト。Swift 側は 12 個の `birthRate` 代入のみ（毎フレーム）。粒子シミュレーションは SceneKit 内。
- テクスチャ生成は初回のみ（128²×8 + 256² + 64²×3 ≈ 21万 px）を AR 画面表示時にバックグラウンドで `warm()`。

## 検証

### ローカル（Linux）
- `bash tests/run-no007.sh`（Swift/Kotlin コア・同期・rig・パリティ・CPU比較を除く全契約）**PASS**：
  - 追加：`VFX core Swift 12163 PASS`／`No.037 AR VFX contract: 25/25 PASS`
  - 既存：no022b 54、no023k 22、no023k_icon 35、no024 25、no025 27、no025b 22、no026d 22、no026d_audio 1818、no028 64、no029 50、performance 24、edition 17、pro 44、home_settings 11、localization 212×12、ar_capture 12、dev_metrics、recording_smooth 18、recording_audio 42 — すべて PASS
- `swiftc -parse`：変更・新規 Swift 4 ファイル エラー 0
- プレビュー：`python3 tools/lab/ar_vfx_preview.py --out downloads/ar-magic-vfx`（`tools/lab/ar_vfx_preview.py` は **デスクトップ再現**であり実機描画ではない）

### CI（`native.yml` workflow_dispatch）
- Run **51152725295**（`b536df9`）：ios-and-core の simulator build でコンパイルエラー
  → `SCNParticleSystem` に `isEmitting` は存在しない（SceneKit は `birthRate = 0` で停止）→ `birthRate` 制御へ修正（`772b83f`）。
- Run **51153732274**（`772b83f`）：**success**（ios-and-core / android とも success）— https://github.com/signlinkjp/blow-magic/actions/runs/51153732274
  - ios-and-core：Core/sync/rig/parity テスト（No.037 の VFX コアテスト・契約を含む）、CPU比較、**iOS simulator build**、**iPhone arm64 build**、artifact まで全ステップ success。
  - android：初回は Maven Central の HTTP 429（Too Many Requests）で `:app:checkDebugAarMetadata` が失敗 → failed ジョブ再実行で success（Android 側は今回未変更）。

## 未検証・残課題
- 実機での見た目（SceneKit パーティクルの大きさ・密度・向き・加色の出方、ゼブラが消えているか）は **TestFlight で要確認**。
  数値は `tools/lab/ar_vfx_preview.py` のデスクトップ再現で合わせたもので、`isLocal` 依存のスケール等は実機で微調整があり得る。
- 通常カメラ（LIVE MAGIC）の 2D Canvas エフェクト（`MagicScreen.swift`）と Android 版 AR の球表現は今回未変更（対象は iOS AR の SceneKit 描画）。
- TestFlight 発火・main マージはトモアキさんの見た目確認後に実行する。

## 1.0.2 として審査提出（2026-12-23 11:40 JST）

- 版上げ：`ios/project.yml` と `ios/BlowMagic.xcodeproj/project.pbxproj` の `MARKETING_VERSION` を `1.0.1` → `1.0.2`（コミット `1f797ba`）。実装（VFX）は `30f5d2d` のまま不変。
- TestFlight：`ios-testflight.yml` **Run 51229471790**（ref `feat/vfx-fire-wind-realism`、head `1f797ba`）**success**
  - 入力：`signing=manual` / `marketing_version=1.0.2` / `build_number=21` / **`internal_beta=no`** / `upload=yes`（ログ `bundle=jp.signlink.BlowMagic version=1.0.2 build=21 conditions=''`）
  - ASC実測：**Build 21** = `51fd3b93-ca41-4874-a948-46f6f0a99553`、`processingState: VALID`、`expired: false`、`usesNonExemptEncryption: false`、uploaded `2026-12-22T18:39:08-08:00`（11:39:08 JST）、preReleaseVersion `1.0.2`。
- App Store **1.0.2**：ID `44f40938-c0f0-49a7-8e1d-a183c5c0af78` / **`WAITING_FOR_REVIEW`** / **`releaseType: AFTER_APPROVAL`** / Build 21 紐付け済み。公開中 `1.0.1` は `READY_FOR_SALE` のまま。
- Review Submission：ID `e868cda8-3b9a-4d2c-a8a4-c107735cb749` / **`WAITING_FOR_REVIEW`** / submittedDate `2026-12-23T02:40:28.276Z`（11:40:28 JST）。
- 引き継ぎ：説明文・プロモ文・キーワード・スクリーンショット（ja 3枚・en-US 3枚、全 COMPLETE）・審査連絡先は 1.0.1 からコピー済み。
- What's New（ja / en-US）を更新：炎・風・水のAR魔法エフェクト刷新と、口元ライティング（白飛び解消）の記載。
- 審査メモに「1.0.2の変更」（炎・風・水エフェクト刷新／口元ライティング調整）を追記。IAP `6848696392` は承認済みのため未操作。
