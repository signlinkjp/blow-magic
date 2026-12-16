# BLOW MAGIC!! No.028 — ドラゴンの発色・カメラの停止・設計書との差分

2026-12-17 / 基点 `fix/blow-magic-no027-import-guard`（`9db4188`、TestFlight 0.5.0 Build 9 と同内容）
作業ブランチ `no028-camera-dragon-quality`。**TestFlight 発火・main マージはしていない。**

トモアキさんの指摘（12-17 03:30 受領）は3点:
1. カメラが作動しない／フリーズする
2. 恐竜の3D品質は良いが、ドラゴンの品質を上げる
3. 設計書どおりに動くよう仕上げる

---

## 1. ドラゴンが白かった原因（最重要）

`assets/creaturelab/models/fire-dragon.glb` は、**色をすべて頂点カラー（COLOR_0）で持っている**。
アルベド画像はほぼ白（平均 200,200,200）で、本来の色は頂点に:

| 部位 | COLOR_0（線形） | 見た目 |
| --- | --- | --- |
| 鱗 Scales | 0.233, 0.038, 0.010 | 深紅 |
| 腹板 Plates | 0.625, 0.282, 0.073 | 琥珀 |
| 翼膜 Membrane | 0.323, 0.051, 0.007 | 赤 |
| 棘 Spike | 0.025, 0.003, 0.003 | ほぼ黒 |

- Android は GLB を Filament で直接読むので、この色が出る（茶色に見えていたのはこれ）。
- iOS は `tools/lab/convert_model.py` で BMC 形式に変換するが、**COLOR_0 を書き出していなかった**ため
  SceneKit では真っ白に描画されていた。No.026-E の記録にある「iOS だけ白飛び／テクスチャ欠け」の正体。

### 直したこと
- `tools/lab/convert_model.py` — BMC **v2** として頂点あたり RGBA float4 の色ブロックを追加。
- `ios/BlowMagic/CreatureLabModel.swift` — v1/v2 両対応で読み込み、`Primitive.colors` に保持。
- `ios/BlowMagic/CreatureStage.swift` / `CreatureLabScreen.swift` — 頂点色があるときだけ
  `SCNGeometrySource(semantic: .color)` を付与（SceneKit は diffuse に乗算する）。
  真っ白（T-Rex は COLOR_0 なし）のときは付与しないので、**恐竜の見た目は1ピクセルも変わらない**。
- 併せて、ドラゴンの材質（鱗・腹板・翼膜・角）は authoring どおりの PBR をそのまま使用。

### 途中で踏んだ罠（記録）
COLOR_0 は **normalized UInt16**（65535 = 1.0）で入っている。最初の実装は生の整数値をそのまま
BMC に書いたため、SceneKit には 0〜1 を大きく超える頂点色が渡り、**塗り分けのある4プリミティブ
（鱗・腹板・翼膜・棘）が iOS のステージから丸ごと消えた**（COLOR_0 を持たない T-Rex は無傷）。
`tools/lab/convert_model.py` で WEIGHTS_0 と同じく成分の最大値で割るよう修正し、simulator の
実描画（Run 49883508099）で赤いドラゴンが出ることを確認した。

なお「UV 空間に色を焼き込む」案は不可: ドラゴンの UV はタイル状（最大 69 倍）で 0〜1 に収まらず、
継ぎ目なく焼けない。

### 見た目（デスクトップPBRプレビュー、アプリと同じ framing 数式）
- 変更前（Build 9 の iOS 実画面）: `downloads/blow-magic-preview/dragon-before-ios-build9.png`
- 変更後: `downloads/blow-magic-preview/dragon-after-desktop.png`
- 頭部の質感: `downloads/blow-magic-preview/dragon-head-desktop.png`（角・眼光・歯・舌・腹板）
- 比較シート: `downloads/blow-magic-preview/dragon-before-after.png`

プレビューは `tools/lab/glb_pbr_preview.py`（Mesa/llvmpipe の OpenGL で、GLB の
テクスチャ・法線・スキン・アニメ・頂点色をそのまま描く）。SceneKit の実描画ではない。

---

## 2. カメラが止まる／固まる原因と対策（iOS）

No.025 で5原因（キューの取り合い・割り込み監視なし・動作中セッションの入力差し替え・
Vision がフレームキューを塞ぐ・録画合成が main）は直していたが、Build 9 の実機でまだ
「カメラが動かない・フリーズする」が出たため、残りを潰した。

| # | 原因 | 対策 |
| --- | --- | --- |
| 1 | **3Dキャラを初めてONにした瞬間、BMC 4MB の解析と6.8万頂点の SceneKit 構築を main thread で実行**（実測感で約1秒の停止） | 解析と構築を worker queue へ。main では結果を adopt するだけ。世代トークンで古い結果を破棄。起動時に両キャラを `preload()` |
| 2 | **`heartbeat` が「session.isRunning が true のまま無音」しか救えなかった** → 実際に止まったセッション（メディアサービスリセット・熱・入力差し替え失敗）は復帰不能だった | 「active なのに stopped」を検知して `requestCamera()`。3回連続で無音なら `rebuildSession()` で device から作り直す |
| 3 | 録画・写真のたびに main thread で **1080p の CIImage→CGImage 変換**と**画面3倍スケールの `sceneView.snapshot()`** を実行（毎フレーム 50〜90ms） | カメラの `CVPixelBuffer` をそのまま encode queue へ渡し、変換はそこで実施。snapshot は出力サイズ相当まで drawable scale を落として復元 |
| 4 | 3D表示中も Vision（1回 40〜60ms）を 10Hz で回していた | 3D表示中は 6Hz に。`setAnalysisRate` で明示 |
| 5 | レンダースレッドが `sceneView.bounds`（UIKit）を読んでいた | `stageSize` 経由に統一 |

`Capture.swift` / `CreatureStage.swift` / `MagicScreen.swift` / `BlowMagicApp.swift`。

> 実機での再現確認はまだ。CI（simulator）ではカメラ自体が無いため、セッション復帰の
> 実地確認は実機のみ。ソース契約 `tests/no028_contract.py` で構造は固定した。

---

## 3. 設計書との突き合わせ（`docs/NO023-MAGIC-AND-CUSTOM-CREATURES.md` と No.018-A 指示）

| 項目 | 状態 | 備考 |
| --- | --- | --- |
| 6魔法（風・泡・炎・氷・水・花）共有ID 0–5 | 適合 | `no026d_contract` 22/22 |
| 息で量・速度・大きさ・強さが変わり、止めると減衰 | 適合 | No.025/026 から不変 |
| 顔追跡・口元追跡・タップ照準・前後カメラ | 適合 | 顔パスは3D表示中 6Hz に（No.028） |
| ドラゴン／T-REX の PBR・顎リグ・口内発射原点 | 適合 | No.024 で口元投影を修正済み。No.028 でドラゴンの発色を復旧 |
| ドラゴンの目・歯・舌・角 | 適合 | 画像確認済み（`dragon-head-desktop.png`） |
| まばたき | 一部 | ドラゴンに瞼ボーンが無いため、頭の沈みのみ。目の閉止は不可（素材仕様） |
| 接地影（二層） | 適合 | `no026d_contract` |
| FREE/PRO（無料=ドラゴン・写真、PRO=恐竜・動画） | 適合 | `EditionPolicy` |
| 12言語 | 適合 | `localization_contract` 全キー解決 |
| 音源15種・音量・無音15秒動画 | 適合 | `no026d_audio` |
| 持ち込み3D（GLB 30MB、スキン・アニメ先頭フレーム・複数パーツ・向き） | 適合 | `no025b_contract` |
| AR 配置・ピンチ/回転/移動・保存後の共有 | 適合 | `no026d_contract`／`ar_capture_contract` |
| 撮影に UI・顔枠を入れない | 適合 | 合成はカメラ＋魔法＋3Dのみ |
| **ハプティクス（発射時の振動）** | **未実装** | 設計チェックリストで OPEN のまま。Tセットの「バイブ」にも未対応 |
| 持ち込み3Dの AR 配置 | 未対応 | 既知の残件（No.026-E から継続） |
| 持ち込み3Dのアニメ再生 | 未対応 | 先頭フレーム固定（仕様として明記） |
| ドラゴンの画面内サイズ | 仕様どおり | 翼を切らずに全体を収める枠（幅85%・高さ72%）のため画面高の約2割。**翼端を画面外に出せば大きくできるが設計ゲートに反する**ため、比較画像のみ用意 |

---

## 4. 検証

| 種別 | 結果 |
| --- | --- |
| Python 契約 15本（no022b / no023k / no023k_icon / no024 / no025 / no026d / no026d_audio / performance / edition / localization / home_settings / ar_capture / dev_metrics / no025b / custom_import_parity） | 全 PASS（no025 は No.028 の3経路に合わせて更新） |
| `tests/no022c_bmc.py`（BMC v2 の実ファイル検証、trex 84 / dragon 55 ボーン） | PASS |
| `tests/no028_contract.py`（新規、COLOR_0・main thread 作業・セッション復帰・T-Rex 不変） | 17/17 PASS |
| `tests/run-no025b.sh`（持ち込み3D） | CI regression job で PASS |
| CI 実描画（`no027-a2-verification.yml` / simulator + emulator） | Run **49883508099** = regression / android-render / ios-render すべて success。iOS simulator の `03-stage-dragon-cast.png` に**赤いドラゴン**が実描画、Android の `03-stage-dragon-cast.png` も赤（従来から）。T-Rex・持ち込みGLB・media smoke（写真/動画保存）PASS |
| CI on HEAD（`49893597497`） | regression success / android-render success（Android のカメラ監視込みで APK・テスト・撮影ゲート通過）。ios-render は *media smoke の待ち合わせ* でタイムアウト（同じ iOS ソースは 49883508099 で PASS 済み、`git diff 123e103..HEAD -- ios/` は空）。simulator のフレークとして記録 |
| 実機（iPhone） | **未実施**。カメラ復帰・録画時の負荷・ドラゴンの見え方は実機でしか判定できない |
| Android のカメラ監視（新規） | ソースのみ。`android-render` ジョブで APK ビルドとユニットテストは PASS |

---

## 5. 成果物（`downloads/blow-magic-preview/`）

| ファイル | 内容 |
| --- | --- |
| `dragon-before-ios-build9.png` | 変更前: Build 9 の iOS 実画面（白いドラゴン） |
| `dragon-after-ios.png` | 変更後: iOS simulator の実描画（赤いドラゴン＋炎） |
| `dragon-head-desktop.png` | 変更後の頭部（角・眼光・歯・舌・腹板）。PBR プレビュー |
| `dragon-after-desktop.png` / `dragon-detail-desktop.png` | 変更後の全身・翼膜ディテール。PBR プレビュー |
| `trex-reference-ios.png` / `trex-cast-ios.png` | T-REX の実画面（変化なしの確認） |
| `dragon-before-after.png` | 上記4点の比較シート |

## 6. Android のカメラ監視（No.028 追加）

`MainActivity` に 2.5 秒周期の監視を追加。`previewStreamState` が 3 回続けて STREAMING でなく、
カメラ許可があり、エラー表示がなく、撮影中でもない場合だけ `startCamera()` で再バインドする。
最初の版は1回のサンプルで即再バインドしたため media smoke の録画を中断させた（16KB）。
3回待ち＋撮影中スキップに変更して CI が通ることを確認した。

## 8. No.028-B ドラゴンのフレーミング（トモアキさん指示 12-17「ドラゴンをもっと大きく」）

### 何が問題だったか
`CreatureStageCore.framing` は「翼を切らずに全体を収める」ゲート（幅85%・高さ72%）で解いていた。
ドラゴンのシルエットは **幅 7.98 × 高さ 3.80 × 奥行 8.18**（翼幅が体高の約2.3倍）なので、
翼幅が先にゲートに当たり、胴体は画面高の **約18%（設計上の箱で22%）** しか出ていなかった。
T-REX（54%）と並べると明確に見劣りする。

### 変更（`FramingGuide`）
- クリーチャーごとに「測る箱（focus）」とゲートを持たせた。既定 `WHOLE` は従来どおり全体。
- ドラゴン（`DRAGON`）は **胴体＋首＋頭の箱** `x[-1.0,1.0] y[0,3.49] z[-2.0,2.5628]` で測り、
  幅92%・高さ **33.5%**（No.028-Bの40%からNo.028-Dで引き調整）・中心y 0.52。
  翼端（|x|>1）と尻尾（z<-2）は枠外に出る。
  数値は `fire-dragon.glb` の頂点から測り、`tests/no028_contract.py` が GLB と突き合わせる。
- **「以前より小さくはしない」**：focus で解いた胴体の投影高が、従来の全体フィットのそれより
  小さいときは従来解を返す。横画面（2400x1080）は従来と完全一致。iPad縦（768x1024）は
  全体フィットの29.7%より大きい33.5%で、No.028の従来値（29.7%）より大きい。
- 適用は iOS `CreatureStage.applyFraming`（`FramingGuide.forCreature(spec.key)`）と
  Android `CreatureStageView.framingFor`（`if (kind == DRAGON) DRAGON else WHOLE`）。
- `Framing` に `fullLeft/fullTop/fullWidthFraction/fullHeightFraction`（全体シルエットの実測）を追加。

### 数値（390x844、iOS と同じ数式）
| | 変更前（No.028） | No.028-B | No.028-D（今回） |
| --- | --- | --- | --- |
| camera distance | 7.08 | 3.05 | **3.74** |
| 胴体＋頭（focus箱）の画面高 | 18.7% | 40.0%（約2.1倍） | **33.5%（約1.79倍）** |
| 全体シルエット幅 | 85% | 205%（翼端が左右へ） | **165%**（翼の付け根〜中腹は画面内、翼端は左右へ） |
| 口元の画面y | — | 0.397 | **0.425**（炎の余白あり） |
| focus箱の下端の画面y | 0.63 | 0.720 | **0.687**（操作パネルのすぐ上） |
| T-REX | distance 2.56 / 85% / 54.4% | 完全一致（不変） | **完全一致（不変）** |

横画面は従来解（2400x1080: 1.87 / 71.6% / 71.9%）。iPad縦（768x1024）は33.5%・全体幅102%。

### No.028-D 引き調整（トモアキさん指示 12-17「もう少し引いて翼も見せたい」）
- No.028-Bの40%では翼の付け根〜中腹がまだ画面外だったため、`DRAGON_MAX_HEIGHT_FRACTION`
  だけを **0.40 → 0.335** に変更（Swift/Kotlin 同値）。focus箱・幅92%・中心y 0.52・T-REX・
  バイブは一切触れていない。
- 結果（390x844）: distance 3.05→3.74、胴体＋頭 40.0%→**33.5%**、全体シルエット幅 205%→**165%**。
  胴体箱の画面yは [298,580] px（40%時は [270,608] px）、翼端は左右へ約32%ずつはみ出す。
- 拡大率（テスト実測、No.028の全体フィットのfocus箱投影高に対する比）: 390x844=1.74倍、
  1080x2400=1.78倍、1179x2556=1.74倍、iPad縦=1.13倍（1倍以上で従来より大きい）、横画面=1.00倍（従来解）。

### テスト
- `tests/stage/main.swift`（Swift 141/141）と `tests/CreatureStageTest.kt`（Kotlin 131/131）：
  縦画面で胴体が画面高の **33〜34%** に入ること、拡大率が **1.7〜1.85倍**に入ること、
  縦画面で翼が画面外に出ること、頭と口元が枠内であること、
  T-REX のフレーミングが従来と1e-9で一致すること、非縦画面で従来より小さくならないこと。
- `android/.../CreatureStageCoreTest.kt`（gradle）も `heightFraction` が 0.33〜0.34 であることを検査。
- `tools/lab/check_stage_parity.py` にドラゴンのガイド定数を追加（iOS/Android のドリフト検出）。
- `tests/no028_contract.py`（64/64 PASS）が `dragonMaxHeightFraction` の 33〜34% と両テストの範囲を固定。

## 9. No.028-C バイブ（Tセット準拠、トモアキさん指示）

- `HapticCore`（Swift/Kotlin 同一実装）：イベント表 `cue(event, power)` と、
  息の連続値を「開始→ピーク1回→終了」に落とす `Session`（開始0.12・終了0.05・
  ピーク0.80・再発火0.35秒）。強さは息の強さに比例。
- プレイヤー：iOS `MagicHaptics`（`UIImpactFeedbackGenerator` を強さで使い分け、
  success/warning/error は `UINotificationFeedbackGenerator`、`UISelectionFeedbackGenerator` は選択）。
  Android `MagicHaptics`（`Vibrator` の `VibrationEffect.createOneShot` を振幅＝強さで、
  Vibrator の無い端末は `HapticFeedbackConstants`）。
- 設定：`@AppStorage("magic.haptic")` / `prefs "haptic"`、12言語「バイブ」＋
  「端末が振動しない設定のときは振動しません。」、「操作設定を初期値へ戻す」でONへ復帰。
- 振動する瞬間：発動（start/peak/end）／魔法切替／カメラ切替／3D合成ON・OFF／
  操作パネル切替／シャッター／録画開始・停止（音名→ハプティクスの共通変換）／保存成功・失敗。
- 息の連続入力では鳴り続けない（エッジ検出＋再発火制限）。3D表示中や撮影中も同じ。

## 10. 残り・次の判断

1. 実機で「3D ON→カメラ」「録画中の操作」「通話割り込み後の復帰」を確認（No.028 から継続）。
2. バイブの体感（強さ・長さ）は実機でしか決められない。数値は共有コアで固定してあるので、
   実機の感想に合わせて `HapticCore.cue` の1表を直せば両OSに同時に効く。
3. ドラゴンの大きさは 33.5%（変更前の約1.8倍）。これで翼の付け根と中腹も見える。
   さらに寄せる／引くなら `DRAGON_MAX_HEIGHT_FRACTION`（現在0.335）を増減するだけで、
   テストの範囲（33〜34%、1.7〜1.85倍）も一緒に動かす。
4. `no028_contract` を CI の契約リストに足す1行が GitHub App の workflows 権限で push できない。
   トモアキさん側の追記が必要（`.github/workflows/no027-a2-verification.yml`）。
