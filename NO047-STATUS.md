# AR MAGIC!! No.047 — Build 31: MY MAGIC CREATURE（ファイル読み込み）不具合修正

2026-12-25 / ブランチ `fix/magic-mouth-042`（基点 `1941934` = Build 30 記録）
**審査提出・ASC バージョン紐付けはまだ行わない（実機確認待ち）。**

トモアキさんの Build 30 実機テスト（2026-12-25 13:37 画面収録 `ScreenRecording_12-25-2026 13-37-56`
43.5秒、588×1280）:

> ・長押ししたら配置変えれました。
> ・ファイル読み込んでも機能しませんでした。
> そこだけ直せばいけます。

## 画面収録のフレーム解析（ffmpeg で 2fps/30fps 展開して確認）

| 時刻 | 画面 |
|---|---|
| 0–7.8秒 | LIVE MAGIC 通常カメラ（背面）。フルパネルの MY MAGIC CREATURE → 「ファイルを選ぶ（GLB / PNG / JPEG）」→ ファイルピッカー（最近使った項目: `custom-dragon-2.glb` / `custom-dragon-cc0-black.glb` / `custom-dragon.glb`）→ 1件タップ |
| 7.85秒 | ピッカーが閉じて約0.05秒後、**画面全体が濃紺のベタ塗りに変わり、カメラ映像が消える**（画素 (11,17,25) ≈ 取り込みシーンのプレビュー背景 `UIColor(red:0.05,green:0.08,blue:0.12)`） |
| 7.93秒 | 右端に**白っぽいドラゴンが横向き（顔が右・尻尾が左）で出現**、右半分は画面外。接地影の中心は画面中央 x=294 のまま（カメラとリグの原点は中央） |
| 8–43秒 | 背景の色が (11,17,25)→(60,81,112) と**約30秒かけて明るくなる**（SceneKit の露出自動調整がオンのまま）。35秒時点でドラゴンは**真っ白に白飛び**（画素 253） |
| 14秒〜 | 自動モード（3秒ごと）で泡を発射。泡は画面中央 (294, ≈700) から（`customMouth()` の anchor [0.5,0.65,0.5] の投影点＝モデルの口ではない） |
| 19.4秒 | 👀 ビューイングモードへ。以降も同じ |

読み込み自体は成功している（`CustomStaticMesh.decode` → `CustomImportRender.scene` → `customScene` 反映、
`customMouth()` も有効）。**「機能しない」の実体は、取り込み直後に (1) カメラ映像が背景色に覆われて
真っ暗になり、(2) 露出が自動で上がり続けて白飛びし、(3) モデルが横向き・標準外サイズで現れる、の3点。**

## 原因と修正（カスタム取り込み経路のみ・最小差分）

### 1. 背景が透明になっていない — `CreatureStage.swift` `adoptCustom`
- 旧: `custom.background.contents=UIColor.clear`
- 新: `custom.background.contents=nil`
- ビルトインの `buildScene` は `scene.background.contents = nil` で透明（12-03 の実機収録でも T-Rex＋カメラが重なって映る）。
  `UIColor.clear` では取り込みシーンのプレビュー背景（濃紺）がカメラの上に不透明に描かれていた。

### 2. 露出自動調整がオンのまま — `CreatureStage.swift` `applyCustomStage`
- 追加: `camera.wantsExposureAdaptation=false`（`wantsHDR=true` の直後）
- `SCNCamera.wantsExposureAdaptation` の既定値は **true**（HDR 有効時のみ作用）。ビルトインの `addCamera` は
  `camera.wantsExposureAdaptation = false` を設定済みだが、カスタムステージのカメラには無かった。
  これが「約30秒かけて背景が明るくなり、キャラが真っ白に飛ぶ」現象そのもの。

### 3. 取り込みモデルに共有「モデル調整」の保存値がそのまま掛かっていた — `MagicScreen.swift` `onMain`
- 追加: 3D 取り込み成功時に `modelScale = MagicModelAdjust.scaleDefault` / `modelPitch = MagicModelAdjust.pitchDefault` / `modelYaw = 0` へリセット
- `magic.modelScale` / `magic.modelPitch` / `magic.modelYaw` は `@AppStorage` で LIVE・AR・内蔵キャラと共有。
  AR や LIVE の内蔵キャラで設定した 左右の向き / 上下の向き / 大きさ が、新しく取り込んだ GLB にも
  そのまま適用され、**正面向き(0°)・標準サイズで取り込まれない**。
- 取り込み後は従来どおり モデル調整スライダーで調整できる（共有仕様は不変・No.038/No.044 の契約も維持）。

### 触っていないもの（先祖返りゼロ）
- No.040（AR 炎被覆ガード）・No.041（AR 配置後UI・手操作）・No.042/`0824191`（口の向き発射・画面外フォールバック）・
  No.043/Build 27（口先・自然炎色・`🌐 言語 (Language)`）・No.044（太字モデル調整・自動モード3/5秒・全6魔法の大きさ）・
  No.045/Build 29（吐息延長 1.75/2.45秒・40%半透明パネル・👀 40pt 小ボタン）・No.046/Build 30（副題
  「指で直接可能・首のみ推奨」・長押しドラッグ位置移動・LIVE 炎の口先ノズル）。
- `CustomCreatureImport.swift` / `CustomCreaturePreflight.swift` / `CustomStaticMesh.swift` は変更なし。

## 検証

| 種別 | 結果 |
|---|---|
| 全 Swift `swiftc -parse`（55ファイル） | エラー 0 |
| `bash tests/run-no007.sh` | **EXIT 0**（527 PASS 行、VFX core 36,691 PASS、No.029 50/50、No.034 18/18、No.037 25/25、No.038 26/26、No.039 20/20、No.040 19/19、No.041 22/22、No.043 16/16、No.044 31/31、No.045 28/28、No.046 24/24、**No.047 21/21 新規**） |
| `bash tests/run-no022.sh` | **EXIT 0** |
| デコーダ再検証（現ソースを swiftc でビルドし `tests/custom_import/main.swift` を実行） | `custom-dragon.glb` issue なし（9,152頂点・11,992三角形・bounds −1.868,−0.004,−7.079…1.825,3.249,2.29）／`custom-dragon-cc0-black.glb` issue なし（18,217頂点・18,984三角形） |
| 契約テスト更新 | No.041/044/045/046 のビルド番号期待値を 30→31。`ios/project.yml`・`project.pbxproj` を `1.0.3 (Build 31)` に更新 |
| ASC（App ID 6844052754）ビルド一覧 | 最新は **30 VALID**（他 21–29）。**31 は未使用** を確認 |
| GitHub Actions `ios-testflight.yml` 発火（signing=manual / upload=yes / internal_beta=no / marketing_version=1.0.3 / build_number=31） | 結果は下の「発火記録」へ |

## 発火記録

- Run: https://github.com/signlinkjp/blow-magic/actions/runs/51729615318 （`fix/magic-mouth-042` head `fd0ab6e`、signing=manual / upload=yes / internal_beta=no / marketing_version=1.0.3 / build_number=31）
- 結果: **success**（archive / export / Upload to TestFlight すべて success）。
- ASC（App ID `6844052754`）: **1.0.3 (Build 31) VALID**（uploaded 2026-12-25T05:13:54Z 前後）。バージョン紐付け・審査提出は未実施。

## 実機で確認してほしいこと（Build 31 到着後）
1. MY MAGIC CREATURE →「ファイルを選ぶ」で GLB を読み込むと、**カメラ映像がそのまま見え、その上にキャラが正対・標準サイズで立つ**こと。
2. 明るさが勝手に上がったり、キャラが白飛びしたりしないこと。
3. 口の位置を表面タップ→「魔法を放つ」でその位置から出ること。
4. 取り込み後に モデル調整（左右・上下・大きさ）で従来どおり回転・拡大できること。

## 残る不確実性（正直な注記）
- 収録ではモデルが画面中央 (x=294) から約 370px 右へずれて描かれていたが、コード上の `mesh.position = -(lo+hi)/2`
  とリグ回転（中心回り）は数学的に中央のはずで、**保存済みモデル調整の値だけでは説明できない水平ずれ**の再現は
  この環境（SceneKit 実行不可・実機なし）では特定できなかった。可能性が高いのは共有モデル調整の保存値（向き≈+90°）だが、
  Build 31 でももし「横向き・ずれ」が残る場合は、実機の `モデル調整` の値と併せて報告してほしい
  （次の一手: `CustomStaticScene.bounds(of:)` の SceneKit 実測値をログ出力して切り分け）。
