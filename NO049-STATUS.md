# AR MAGIC!! No.049 — Build 33: 読み込み中メーター・カスタムキャラ長押し移動・口の位置アンカー

2026-12-25 / ブランチ `fix/magic-mouth-042`（基点 `f1a84a3` = 1.0.3 Build 32）
**ASC変更・審査提出は未実施（実機確認待ち）。**

## トモアキさんの Build 32 実機テスト（2026-12-25 16:19 画面収録 50.6秒・588×1280・30fps）

> 読み込みに時間がかかります。
> ・読み込み中などのメーターつけた方がいいかもしれないですね。
> ・長押しで位置を変える事が出来ませんでした。
> 口の位置から炎が出せなかったですね。直してください

### 画面収録の実測（ffmpeg 全フレーム展開＋画素計測）

- **読み込まれていたのは `custom-dragon-cc0-black.glb`**（18,217頂点・単一メッシュ・骨格なし・
  bounds ±0.949 × ±0.700 × ±0.840）。ソルバの投影（scale 0.7146 / カメラ距離 4.412 / rigY −0.042 /
  FOV42 vertical / 393×852pt）が実測シルエット [31,556]×[452,848]px と一致（実測 [70,500]×[460,845]）。
  **Build 32 の新ステージ（カメラ透過・内蔵同一ライト・色・フレームレート）は意図どおり**。
  30fps 収録 1,516 フレーム中ほぼ同一フレームは5枚のみ＝カクカクは解消済み。
- **口マーカー（白いリング）は指に正確に追従していた**：17.4→18.0秒の表面ドラッグは
  デコーダ実頂点へのレイキャストで anchor [0.6167, 0.5915, 0.6585] → 再投影 (356.2, 620.4)px
  （実測リング (356, 620)px、往復誤差 0.4px）。45.0秒のリング (351.5, 629.5) から 45.25秒の炎芯
  ≈(345, 585)（粒子が 0.25 秒で上へ ≈60px）＝**発射点はアンカーに完全一致**。
  ただしトモアキさんが置いたアンカーは竜の**頬（口先ではなく）**だった（口先頂点の投影は (295, 650)px）。
  既定アンカーがバウンディングボックス中心 [0.5, 0.65, 0.5] で、16pt の細いリングでは
  「どこにタップすれば口になるか」が分からないため。
- **長押し移動はカスタム経路に未接続**：LIVE ジェスチャーが `customScene != nil` で毎回 return
  （アンカーのスクラブのみ）、`armLongPress()` も `customScene == nil` を要求。`setStageOffset` は
  内蔵コントローラだけを動かしていた。一方でモデル調整パネルには
  「長押しドラッグで位置を移動」の案内が出ていた（効かないのに表示）。
- **読み込み中メーターは無し**：MY MAGIC CREATURE の読み込みは、折りたたみ/スクロールで
  見えない可能性のあるパネル内テキスト「読み込み中…」だけ。内蔵キャラの worker ロード中も無表示。

## 1) 読み込み中メーター（12言語）

- `MagicScreen`: `@State customLoading / customLoadProgress / customLoadIs3D`、工程キャプション
  `customLoadStepKey`（`ファイルを読み込み中…` → `3Dモデルを解析中…` → `シーンを準備中…`）。
- 読み込み worker から `loadProgress(token, …)` を main へ（0.06 開始 → 0.32 読み終わり →
  0.45 解析 → 0.72 デコード完了 → 0.90 シーン構築 → 0.62/0.90 画像経路）。`invalidateImport()`・
  `onMain`（成功・失敗・busy・古い token）で即クリア。
- 画面中央に半透明カード（`allowsHitTesting(false)`）：スピナー＋「読み込み中…」＋％、オレンジの
  進行バー、工程キャプション、安全表示「端末内で処理中・外部には送信しません」。
- 内蔵キャラ切替の worker ロード中は小さなカプセル「3Dモデルを準備中…」（2Dフォールバックは従来どおり）。
- 新規キー5件を 12言語カタログ・Swift・Kotlin へ追加（244→249件）。
  12言語 × AX1含む4ケース＝**48ケース横溢れ0**（`downloads/ar-magic-build33-preview/overflow-check.json`）。

## 2) カスタムキャラ（MY MAGIC CREATURE）の長押しドラッグ位置移動

- LIVE ジェスチャーのカスタム分岐：押しっぱなし0.40秒で `armLongPress()` → `liveMoving` →
  `LiveStageMove.offset` で `liveOffset` 更新（クランプ±42%幅/±30%高さ）。10pt 超のドラッグは
  従来どおり表面アンカーのスクラブ。タップ（動かさず離す）は離した位置の表面点を口アンカーに設定
  （軽い触覚）。
- `CreatureStageHandle.setStageOffset` → `customView?.setStageOffset` → `applyCustomAdjust()` が
  `LiveStageMove.worldOffset`（カメラ yaw/pitch 0、ソルバのカメラ距離/FOV、`bounds.height`）で
  rig と接地影を移動し、`applyAnchorWorld()` で**口アンカーも再変換**（口元ライト・全6魔法・
  写真/動画スナップショットが追従）。
- `位置を戻す` の丸ボタン（◎）はカスタムでも表示。取り込み・キャラ切替・取り除きで `liveOffset = .zero`。
- 内蔵 T-Rex / Dragon の長押し移動・体/顔ドラッグ・ピンチは不変。

## 3) 口の位置から炎が出るように（アンカー根本修正）

- **ヒットテスト**：`customAnchor(at:)` を `searchMode .all` にし、全ヒットから**メッシュに属する
  最短の面**を採用、`hit.worldCoordinates` を `mesh.convertPosition(_, from:nil)` でメッシュ空間へ。
  旧 `.firstFoundOnly` は接地影など他ノードが手前にあると nil になっていた。
- **画面外での無言発射停止を解消**：`customMouth()` は手前（z 0…1）のアンカーが画面端の外に
  投影された場合、画面内へクランプして返す（旧実装は nil → power 0 で一切発射されない）。
- **インポート時の自動アンカー**（`CustomStaticMesh.mouthAnchor`）：
  1. 骨格に breath/mouth 系ソケットがあれば、スキンと同じアニメ0フレーム行列でその位置を評価
     （Ashwing `custom-dragon.glb` の `breath_socket` → anchor [0.5058, 0.7246, 0.9939]。
     口先 y72% / z99.4%）。
  2. 無ければ静的メッシュのヒューリスティック：中央帯（幅±20%以内・高さ35〜70%）の最も +Z の頂点
     （黒ドラゴン `custom-dragon-cc0-black.glb` → [0.5022, 0.5196, 1.0000]＝口先。投影 (295, 650)px）。
  見つかれば取り込み時の `customXYZ` に採用（無ければ従来の [0.5,0.65,0.5]＝キャンセル/フォールバック）。
- **マーカー視認性**：カスタム3D の口マーカーを 24pt 白リング（線2.5）＋暖色の中心ドット＋
  ゆっくり脈動するハローに拡大（従来は 16pt・線1.5）。
- 表面タップ→アンカー→投影→発射点の往復は実測 0.4px 以内（上記）。回転（左右の向き）・拡大・
  自動モードの揺れ・長押し移動後も `applyAnchorWorld()` と rig 変換で追従。

## 先祖返りゼロ（No.040〜048 の不変確認）

`tests/no048_build32_contract.py`（25/25）を含む全契約テストが PASS。
`git diff` で No.048 のクリーンステージ（`SCNScene()` 新規・background nil・環境1.45・key1950/rim820/
bounce320/ambient175・bloom/SSAO・exposureAdaptation off・bounds キャッシュ・1ティック1回の口投影）、
No.046 長押し/ノズル、No.045 40%透過・👀40pt、No.044 自動モード3/5秒・全6魔法大きさ、
No.041 手操作・AR配置後UI、No.040 AR炎ガード、🌐 言語 の各行が残存することを固定化。

## 検証

| 種別 | 結果 |
|---|---|
| 全 Swift `swiftc -parse` | エラー 0 |
| 新規 `tests/custom_anchor/main.swift` | **5 PASS / 0 FAIL**（ソケット優先・正規化・クランプ・退化メッシュ nil・NaN フォールバック） |
| `bash tests/run-no007.sh` | **EXIT 0**（No.048 25/25・No.047 21/21・No.046 24/24・No.045 28/28・No.044 31/31・No.043 16/16・No.041 22/22・No.040 19/19・No.039 20/20・**No.049 27/27 新規**） |
| `bash tests/run-no022.sh` | **EXIT 0** |
| 12言語×4ケース横溢れ | **48ケース 0件**（`downloads/ar-magic-build33-preview/overflow-check.json`） |
| 実 GLB の自動アンカー | `custom-dragon.glb` → [0.5058, 0.7246, 0.9939]、`custom-dragon-cc0-black.glb` → [0.5022, 0.5196, 1.0000] |
| レイキャスト検証 | tap (356,620) → anchor [0.6167, 0.5915, 0.6585] → 再投影 (356.2, 620.4) |
| ASC（App ID `6844052754`） | 最新は 32 VALID。**33 は未使用**を確認 |

## 確認用プレビュー（`downloads/ar-magic-build33-preview/`）

- `loading-meter-ja.png` / `loading-meter-ja-ax1.png` — 読み込み中カード（標準・特大文字）
- `builtin-loading-pill-ja.png` / `builtin-loading-pill-ja-ax1.png` — 内蔵キャラ準備中ピル
- `overflow-check.json`（48ケース）、`anchor-measure.txt`（実測）、`run-no007-build33.log`、`run-no022-build33.log`
- 再現：`tools/lab/ar_build33_ui_mock.js`（ヘッドレス Chromium）

## 実機で確認してほしいこと（Build 33 到着後）

1. MY MAGIC CREATURE で GLB を読み込むと、**「読み込み中…」カード（％・工程・安全表示）**が出て、
   完了で消えること。内蔵キャラの初回切替では小さな「3Dモデルを準備中…」が出ること。
2. カスタムキャラを **0.4秒長押し→ドラッグ**で画面内を移動でき、**◎（位置を戻す）**で中央に戻ること。
   内蔵 T-Rex / ドラゴンの長押し移動も今までどおり。
3. 取り込み直後から口マーカー（24pt リング＋ドット）が**竜の口先**に来ていて、「魔法を放つ」で
   口から炎・全6魔法が出ること。口を直したい時は**表面をタップ**（ドラッグでなぞっても可）。
4. 左右の向き・大きさ・長押し移動・自動モードの後も、口マーカーと発射点が一致すること。

## 残る不確実性（正直な注記）

- 実機・シミュレータの SceneKit はこの環境（Linux）で動かせないため、実機での描画・タップは未確認。
  ヒットテストの `.searchMode .all` と `worldCoordinates` 変換、`applyCustomAdjust()` の rig 移動は
  コンパイル未検証（`swiftc -parse` のみ）だが、既存の SceneKit API と同一パターン。
- 静的メッシュの口先ヒューリスティックは「+Z が前向き」のモデル用（glTF 標準の前向き）。
  横向き・後ろ向きのモデルは従来どおり表面タップで指定する。
- Android の `CustomStaticMesh.kt` には自動アンカー（mouthAnchor）は未追加（iOS Build 33 のみ）。

## TestFlight 発火記録

- コミット: `ce8c187`（`fix/magic-mouth-042`・基点 `f1a84a3` = Build 32 記録）
- Run: https://github.com/signlinkjp/blow-magic/actions/runs/51752500184
  （signing=manual / upload=yes / internal_beta=no / marketing_version=1.0.3 / build_number=33）
- 結果: **completed / success**（job `archive` success）
- ASC（App ID `6844052754`）: **1.0.3 (Build 33) VALID**（uploaded 2026-12-25T00:12:26-08:00 = 17:12 JST）
- バージョン紐付け・審査提出は未実施（実機確認待ち）。
