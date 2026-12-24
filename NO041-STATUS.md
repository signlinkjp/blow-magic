# AR MAGIC!! No.041 — 配置後の上部UI整理＋2キャラ直接手操作（Build 25 準備）

2026-12-25 / ブランチ `feat/vfx-max-power-slider`（基点 `7921fb6` = 1.0.3 (Build 24)）
**TestFlight 発火・ASC変更・App Store 審査提出は未実施（トモアキさん確認後に Build 25 発火）。**

## 指示（原文・2026-12-25 04:06 予約実行 / 参照 `IMG_5218` = Build 24 実機・22:34）

> 四時過ぎたらクレジット復活するので、その時に、キャラ配置後は添付写真の上の表記は外して、
> 戻せるように近くに導線残しといてください / ・2キャラを全てのモードで、直接手でサイズコントロールや、
> 体の向きや、顔の向きを変えれるようにしてください。

## 実査：頭・首ボーンは独立している（両キャラ）

`assets/creaturelab/models/*.glb`（iOS は `tools/lab/convert_model.py` で `.bmc` 化）のノード階層を確認：

| キャラ | 頭ボーン | 首ボーン（親→子） | 顎 |
| --- | --- | --- | --- |
| 🦖 T-REX | `DEF-head` | `DEF-neck.01` → `DEF-neck.02` → `DEF-neck.03` → `DEF-neck.04` → `DEF-head` | `DEF-jaw` |
| 🐉 ドラゴン | `Head` | `Neck1` → `Neck2` → `Neck3` → `Neck4` → `Head` | `Jaw` |

`CreatureLabPose.StageCue` は head / neck を独立に回転できる（`headYaw/headPitch` + `neckYaw/neckPitch`）。
→ **「構造上分離されていない」ケースではなく、顔の向き（頭・首ボーン）を直接回転できる**。

## 1) 配置後の上部オーバーレイ撤去（AR）

- 配置後は画面上部の大きな黒帯（`〈 通常カメラ` / `AR MAGIC` / `↩ 配置を戻す` / `配置しました。長押しで発射`）を撤去。
  - 左上：小さな戻るカプセル（`〈 通常カメラ`、`.caption` + 黒0.72のCapsule、高さ44）。
  - 右側：目アイコンの並びに **丸い「配置を戻す」アイコンボタン**（`arrow.uturn.backward`、44×44、accessibilityLabel 配置を戻す）。
  - `配置しました。長押しで発射` は表示しない（`status` の値は従来どおり内部で保持）。`顔を認識中です` 等の他の status だけ
    2.4秒の短いトースト（Capsule）で出す。
- 配置前（タップ待ち）は従来のコンパクトな `ここに置く` 案内カード＋案内文を維持（左上カプセル＋右上に `AR MAGIC`）。
- 目アイコンの非表示切替（displayMode 2 = viewing）では、従来どおり操作パネル・戻る・ピル・戻すボタンを隠し、目アイコンのみ。
- displayMode 0 のパネル内の `配置を戻す` ボタンは従来どおり残る（重置導線の予備）。

## 2) 2キャラを全モード（LIVE / AR）で直接手操作

### 共通（`MagicVfxCore.swift` → `MagicModelAdjust`、unit test `tests/vfx`）

- `magic.headYaw` / `magic.headPitch`（@AppStorage、LIVE ⇔ AR 共有、0°が正面）: 左右 ±45°、上下 ±20°。
- `headCue(yawDeg,pitchDeg)`: head に全量、最後の首ボーンに `headNeckShare = 0.38`（`CreatureStageCore.neckShare` と同値）。
  上下はユーザー向き（＋＝上向き）をボーン右軸用に反転。
- `headDragYaw/headDragPitch`: 体ドラッグと同じ感度（0.45°/pt、0.20°/pt）。右ドラッグ＝右向き、上ドラッグ＝上向き。
- `arEmitterAim(directionX/Y/Z)`: ARの頭の向き（content空間）→ `arOrientation` の (yaw, pitch)。

### 操作（両モード共通の考え方）

| 操作 | 効果 |
| --- | --- |
| ピンチ | 大きさ（LIVE は新規追加 `MagnificationGesture`、AR は既存ピンチ） |
| 1本指ドラッグ | `[◈ 体 | ☺ 顔]` ピルで切替：体の向き（左右ヨー・上下ピッチ）／顔の向き（頭・首ボーン） |
| 2本指回転（AR） | 体の左右（従来どおり） |
| タップ（LIVE） | 従来どおり狙い点の指定／顔選択（ドラッグ・ピンチ中は発火しない） |
| モデル調整パネル | 既存の 大きさ/上下/左右 に加え、**顔の左右 / 顔の上下** スライダー（各 0°）とヒント行 |

- **LIVE（`MagicScreen.swift`）**
  - 画面右（目アイコン横）に `AdjustModePill` を表示（3D合成 ON・カスタム持ち込み以外・viewing 以外）。
  - 1本指ドラッグは 10pt を超えたら操作開始（それ未満は従来のタップ扱い）。ピンチ中はドラッグを無視（ピンチ後の誤回転防止）。
  - `stage.setHead(yaw:pitch:)` → `CreatureStageHandle` → `CreatureStageController.setHeadAdjust` →
    描画時の StageCue で `state.headYaw + 手動`、`state.neckYaw + 手動×0.38` を加算（顔追跡の上に手動オフセット）。
  - 持ち込みカスタム（GLB/画像）のアンカー操作は従来どおり。
- **AR（`ARPlacement.swift`）**
  - 右側の目アイコン横に `AdjustModePill` と丸い戻すボタン。
  - 1本指パン：体モード＝従来の `dragYaw/dragPitch`、顔モード＝`headDragYaw/headDragPitch`。
  - 人物を狙う中（faceMode）：体ドラッグ・2本指回転は従来どおり無効、**顔の向きドラッグだけは有効**。
  - 配置後モデルに `detail.setHeadAdjust(...)` → `CreatureStageController.updateWorld` が StageCue を適用
    → 口元（`pose.mouthWorld`）と照準（`pose.aimWorld`）が頭の向きに追従。
  - **魔法の飛ぶ向きも顔の向きに追従**：`worldAim`（content空間の頭の照準）→ `arEmitterAim` → `ARMagicVfxRig.setAim`
    が口元エミッタノードの `simdOrientation` を回す（`isLocal = true` の粒子は local +X 方向へ放出）。
  - 既存の Build 24 炎オーバー防止（`fireLayerGain` 等）は不変。No.038/039/040 の契約文字列も不変。

## 3) 12言語・UI

- 新規カタログキー（7件、ja/en/zh-Hans/zh-Hant/ko/es/fr/de/pt/it/th/vi の12言語、catalog.json + BlowMagicApp.swift + MainActivity.kt の3箇所一致）:
  `体` `顔` `体の向き` `顔の向き` `顔の左右` `顔の上下` `ドラッグで向き・ピンチで大きさ`
  - ピルは短ラベル `体` / `顔`（＋アイコン、accessibilityLabel は `体の向き` / `顔の向き`）。
    欧文で長い「体の向き／顔の向き」を出すと特大文字で横溢れするため、モックの12言語検査で修正済み。
- 追加スクリプト：`tools/lab/add_no041_strings.py`（冪等）。

## 検証

- `swiftc -parse`：`ios/BlowMagic/*.swift` 全33ファイル 0エラー。
- `bash tests/run-no007.sh` **全PASS**（新規 No.041 契約 22/22、VFX core Swift 36583 PASS、既存 No.037/038/039/040 他すべて PASS）。
- 新規：`tests/no041_hand_control_contract.py`（構造・配線・12言語・版数）、`tests/vfx/main.swift` に No.041 の純関数テストを追加。
- UIモック：`tools/lab/ar_build25_ui_mock.js` + `tools/lab/ar_build25_ui_sheets.py`
  → `downloads/ar-magic-build25-preview/`（配置前／配置後／viewing／LIVE・ARの体/顔ドラッグ／特大文字）。
  12言語 × XXXL/AX1 × (LIVE / AR配置後 / AR配置前) の**横溢れ・文字切れ 0件**（`overflow-check.json`）。
- 版数：`1.0.3 (Build 25)`（`ios/project.yml` + `ios/BlowMagic.xcodeproj/project.pbxproj` の `CURRENT_PROJECT_VERSION 24 → 25`）。
  **TestFlight 発火・ASC変更・審査提出はしていない。**

## 未検証・注意（実機で見る点）

- 実機未検証：ARKit のパン／ピンチの実際の同時挙動、SceneKit での頭・首の見え方（±45°/+20°のクランプ値が
  モデルの形状に自然か）、口元エミッタの向き追従（`simdOrientation` × `isLocal` 粒子）の実描画。
- LIVE のタップ狙い指定は「指を離した時」に変更（ドラッグ＝向き操作と両立させるため）。ドラッグ中は狙い点が動かない。
- モック内のクリーチャー／炎は角度説明用のIllustration。パネル下端は実機ではスクロール。
