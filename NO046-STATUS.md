# AR MAGIC!! No.046 — 出荷前ラスト3点：モデル調整の明記・長押し移動・口先ノズル（Build 30）

2026-12-25 / ブランチ `fix/magic-mouth-042`（基点 `ebb1c5b` = 1.0.3 Build 29）
**ASC変更・審査提出は未実施（トモアキさんの実機確認待ち）。**

## 指示（原文・2026-12-25 IMG_5236＋実機フィードバック）

> ・「モデル調整(指で直接可能首のみ推奨)」をどこかに明記
>
> ・基本ど真ん中に恐竜がいるので、恐竜、ドラゴン自体を長押しで画面上に配置する場所を変えれるようにしてください。
>
> ・通常カメラモードの恐竜、顔面から炎が出てるのを、口先から出てるように見えるようにしてください。

## 1) モデル調整ヘッダーに「指で直接可能・首のみ推奨」を明記

- 共有スタイル `ModelAdjustDisclosureStyle`（LIVE / AR 両方の `DisclosureGroup(tr("モデル調整"))`）の
  太字タイトルの直下に、`Text(tr("指で直接可能・首のみ推奨"))`（caption2 semibold・2行折り返し・
  `minimumScaleFactor(0.6)`）を追加。既存の高さ 48pt のプレート・グラデーション・アイコン・シェブロンは不変。
- 12言語へ翻訳追加（`localization/catalog.json` 241→244件・Swift `BlowMagicApp.swift`・Android `MainActivity.kt`）:
  - `指で直接可能・首のみ推奨` / Direct by finger · neck only recommended / 可直接用手指操作・建议仅调颈部 / …
  - 新規キーは計3件（下記の `長押しドラッグで位置を移動`、`位置を戻す` を含む）。
- 特大文字（XXXL/AX1）での収まりは HTML モックで12言語 × 48ケースを実測 → **横溢れ・文字切れ 0件**
  （`downloads/ar-magic-build30-preview/overflow-check.json`）。

## 2) 長押しドラッグで恐竜・ドラゴンの画面上の位置を移動（LIVE）

- 純粋コア **`LiveStageMove`**（`MagicVfxCore.swift`）:
  - **長押し 0.40秒**（`longPressSeconds`）・回転ドラッグ開始と同じ **10pt** しきい値（`dragThresholdPoints`）
  - オフセット上限 **幅の±42% / 高さの±30%**（`clampX` / `clampY`）
  - `offset(start, translation, anchor)`＝つかんだ瞬間のオフセット＋（現在の移動量−つかんだ時の移動量）。
    長押し中に指が少々ずれても、つかんだ瞬間に恐竜が飛ばない。
  - `worldOffset(offsetX, offsetY, cameraYaw, cameraPitch, distance, fov, viewHeight)`＝画面 pt をカメラ平面の
    ワールド移動へ（`2·d·tan(fov/2)/viewHeight`、right/up 基底）。
- LIVE のジェスチャー（`MagicScreen.swift` の `Color.clear` 上の `DragGesture(minimumDistance:0)`）:
  - `armLongPress()` が押下時に 0.40 秒の `DispatchWorkItem` を1回だけ予約。指が動かず回転もピンチも始まっていなければ
    `liveMoving = true`・`moveStartOffset = liveOffset`・`moveAnchor = liveTranslation`、軽い触覚 `.panelToggle`。
  - `liveMoving` 中の移動は `liveOffset` を `LiveStageMove.offset` で更新（クランプ込み）。
  - **既存操作は不変**: 10pt を超える1本指ドラッグ＝体／顔の回転（No.041）、ピンチ＝大きさ、タップ＝狙い点。
    回転が始まったら長押しタイマーはキャンセル（`cancelLongPress()`）。ピンチが先なら長押しはキャンセル、
    移動中（`liveMoving`）はピンチを無視。離した時に `liveMoving` ならタップ扱いにしない（`didManipulate`）。
  - カスタム持ち込み3D（`customScene`）と静止画（`customImage`）の既存ジェスチャーには触れない。
- 3Dへの反映（`CreatureStage.swift`）:
  - `CreatureStageHandle.setStageOffset(x:y:)` に保持し、非同期で生成されるコントローラにも採用
    （`built.setStageOffset(...)`）。
  - `CreatureStageController.setStageOffset` が `LiveStageMove.worldOffset` → `Mat4.translation` を作り、
    `applyUserTransform()` で **creatureRoot の transform に前置き**（`offset * user * rootMatrix * normaliseMatrix`）。
    `renderer()` の `stageMatrix` も `om * um * root * normaliseMatrix` に。
  - 結果、**口先の投影（`creatureRoot.simdWorldTransform` を project）・口の向き・口元ライト・接地影・
    写真/動画スナップショット（off-screen SCNRenderer）がすべて一緒に移動**する。
    実ポーズ投影での検証: T-Rex の口先は +100/−60pt のオフセットで (+109, −65)pt（口先が手前のため約9%大きめ）、
    ドラゴンは (+103, −62)pt（約3%）。体の中心はカメラの狙い平面どおり指の移動量に一致
    （`downloads/ar-magic-build30-preview/offset-check.txt`）。
- **位置を戻す**:
  - LIVE のモデル調整パネル内に案内 `長押しドラッグで位置を移動`（hand アイコン）と `位置を戻す` ボタン
    （`liveOffset == .zero` では無効化）。
  - 移動中は `体 / 顔` ピルの左に丸い `位置を戻す` ボタン（`viewfinder` アイコン・44pt・アクセシビリティラベル）。
    文字を出さないので12言語の AX1 でも溢れない。
- **AR は不変**: AR は元からタップ即配置＋`↩` リセットで自由に置けるため、既存の配置・リセットには触れていない。

## 3) LIVE 炎が「顔面から出ている」問題 → 口先ノズル（`FireNozzle`）

- 監査結果（座標系）: `CreatureStageController.mouthRay()` は No.043 の口先アンカー（上唇先端 0.75 / 下唇 0.25）を
  `creatureRoot.simdWorldTransform` 経由で `sceneView.projectPoint` しており、`MagicScreen` の Canvas は同じ全面
  座標（`.ignoresSafeArea()`・同一サイズ）。実機フレーム IMG_5236 でも炎の芯は口先の点に一致。**座標ズレはない**。
- 根本原因（実機録画 12-03-49 の 50.5–51.0秒）: 根元の大きさ。T-Rex 大＋迫力200%の Build 29 の実測値（`dump`）:
  - 点火コーン: `s = 95.6pt` → 根元パフ **96×148pt**（k=2 で 191×292pt）
  - 初速粒子: 半径 19.9–42.6pt → 口径 `r·2.45` で **直径 114–245pt**、その加算グロー半径 **最大 214pt**
  - 頭部の幅より大きく、点火の瞬間から顔全体を光球が覆っていた。
- 修正 **`FireNozzle`**（`MagicVfxCore.swift`・数値は `tests/vfx` で実測）:
  1. **押し出し**: `forwardPush(flame) = 10pt × min(1.9, flame)`（標準 10pt・T-Rex 大 19pt）。口の向き
     `ray.direction`（長さ ≤1、正面向きでは自動的に縮む）に沿って点火点を前へ。`FireNozzle.push`。
  2. **涙型の根元**: 方向付き発火の粒子（`nozzle: effect == .fire && castAxis != nil`）は
     `emergence(f)`（根元 **20%** → 寿命 34% で **100%**）を **本体半径とグロー半径** の両方に乗算。
     下流では Build 29 と同じ全サイズ・同じ迫力。
  3. **グロー半径を半分に**: 粒子グローの見た目が本体パフの約2倍幅（直径）になっていたため、
     方向付き発火のみ `FireNozzle.glowScale = 0.5` をグロー半径に乗算（`glowStrength=0.54` の式は不変）。
     これで光が炎の周囲にとどまり、顔へ逆流しない。
  4. **点火コーン**: 方向付き炎のみ `s × coneScale(0.42)`、幅 `s·(0.42+0.34k)`・長さ `s·(1.30+0.62k)` の
     細→太の円錐に。T-Rex 大 MAX: 根元 **17×52pt** → 先端 **44×102pt**（従来 96×148 → 191×292pt）。点火グローも同じ s で縮小。
  - 非方向付き（持ち込み3D・静止画・無キャラの自由狙い）と他5魔法（風・泡・氷・水・花）は不変。他5魔法も
    同じ `mouthRay()` の点から発射される（オフセット移動にも追従）。
  - ドラゴン標準 MAX: コーン 41×63 → 7×22pt、根元グロー 92 → 9pt（`glowRootNew`）。粒子は根元20%→下流で同サイズ。

## 4) 先祖返りガード（契約テスト）

- No.038 `tests/no038_vfx_max_contract.py`: No.046 の式変更に伴い、同一意味の式文字列へ2箇所だけ更新
  （`s` に `(fireNozzle ? coneScale : 1)` が入る／`offset * user`・`om * um`）。
- No.041 / No.044 / No.045 のビルド番号チェックを 29 → 30 に更新。
- No.040/041/042/043/044/045 の機能トークンはすべて維持（下記テストで PASS）。
- 12言語カタログ: 244件 × 12言語（変更3キーを含む）。

## 5) 検証

- 全 Swift ファイル `swiftc -parse` エラー0
- `bash tests/run-no007.sh` 全PASS（EXIT 0・506 PASS行 / `downloads/ar-magic-build30-preview/run-no007-final-build30.log`）:
  - VFX core **36,691 PASS**（No.046 の長押し・クランプ・オフセット・worldOffset・ノズルの実数チェック追加）
  - No.037 25/25・No.038 26/26・No.039 20/20・No.040 19/19・No.041 22/22・No.043 16/16・No.044 31/31・No.045 28/28・**No.046 24/24 新規**
  - localization catalog 244 × 12 PASS
- `bash tests/run-no022.sh` 全PASS（EXIT 0 / `run-no022-final-build30.log`）
- 12言語 × XXXL/AX1 × LIVE（移動後）/AR: 48ケース **0件**（`overflow-check.json`）
- 実ポーズ投影のオフセット検証（`offset-check.txt`）
- ASC実測（App ID `6844052754`）: 使用済み最新 **Build 29 VALID** → 未使用 **30** を `ios/project.yml` /
  `ios/BlowMagic.xcodeproj/project.pbxproj` に反映（`1.0.3 (Build 30)`）

## 確認用プレビュー（`downloads/ar-magic-build30-preview/`）

- `contact-build30-ui.png` — HTML/CSS モック（ヘッドレス Chromium）：
  ① LIVE モデル調整ヘッダー「指で直接可能・首のみ推奨」／② LIVE 長押し移動後（案内＋位置を戻す＋ピル横の◎リセット・恐竜が右へ移動）／
  ③ AR 同じヘッダー／④ LIVE 特大文字 AX1（案内2行折り返し・溢れ0）
- `live_flame_nozzle_before_after.png` — LIVE 恐竜 T-Rex（大・迫力200%）とドラゴン（標準・迫力200%）の
  点火 0.25秒後／0.75秒後の Before（Build 29）→ After（Build 30）。実 Swift コアの実測値ダンプと LIVE 描画式による
  シミュレーション（実機スクショではありません）。T-Rex Before は白い光球が顔全体を覆い、After は頭が抜けて
  口先の外から炎が伸びる。ドラゴンも根元が小さく口先から出る。
- 個別 PNG（`live-default.png`・`live-moved.png`・`ar-subtitle.png`・`live-moved-ax1.png`・`ar-ax1.png`）、
  `overflow-check.json`、`offset-check.txt`、`tools/lab/nozzle-numbers.json`
- 再現:
  - `LD_LIBRARY_PATH=/workspace/.browser-libs/usr/lib/x86_64-linux-gnu:/workspace/.browser-libs2/usr/lib/x86_64-linux-gnu:$LD_LIBRARY_PATH CHROMIUM_PATH=/workspace/.cache/ms-playwright/chromium-1255/chrome-linux64/chrome /workspace/.toolchain/node/bin/node tools/lab/ar_build30_ui_mock.js --out /workspace/downloads/ar-magic-build30-preview`
  - `python3 tools/lab/ar_build30_ui_sheets.py /workspace/downloads/ar-magic-build30-preview`
  - `swiftc ios/BlowMagic/MagicVfxCore.swift tools/lab/fire_nozzle_build30_dump.swift`（main.swift として）→ `tools/lab/nozzle-numbers.json` → `python3 tools/lab/ar_build30_nozzle_preview.py`

## TestFlight

- `ios-testflight.yml`（`signing=manual`, `upload=yes`, `internal_beta=no`, `marketing_version=1.0.3`, `build_number=30`）を
  `fix/magic-mouth-042`（`31e4a3a`）へ push 後に **1回だけ**ディスパッチ:
  - Run: https://github.com/signlinkjp/blow-magic/actions/runs/51721910682 （run id `51721910682`）
  - 結果: **completed / success**（Set up job 〜 Install provisioning profile の初期ステップ通過 →
    Archive → Verify archive → Export options → Export IPA → **Upload to TestFlight (internal only)** すべて success）
  - ASC 実測: **Build 30 = VALID**（2026-12-24T20:12:40-08:00 アップロード）
- 審査提出・ASC のバージョン紐付けは未実施（実機確認待ち）。
