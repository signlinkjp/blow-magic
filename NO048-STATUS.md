# AR MAGIC!! No.048 — Build 32: MY MAGIC CREATURE 真因修正（背景・白飛び・右ズレ横向き）＋ 魔法カクカク対策

2026-12-25 / ブランチ `fix/magic-mouth-042`（基点 `aae90e3` = Build 31 記録）
**審査提出・ASC バージョン紐付けはまだ行わない（実機確認待ち）。**

トモアキさんの Build 31 実機テスト（2026-12-25 14:42 画面収録 `ScreenRecording_12-25-2026 14-42-33`
25.8秒、588×1280）:

> 全く直ってないですし、魔法もカクカクしてます。

## 画面収録の実測（ffmpeg 全フレーム展開＋画素計測。Build 30 収録 13:37 と比較）

| 時刻 | 画面 |
|---|---|
| 0–10.4秒 | ホーム → LIVE MAGIC。**内蔵 T-Rex はカメラ映像の上に正しく合成**（t=1.2–3.4s は 30fps で滑らかに動く） |
| 10.4→10.8秒 | ファイルピッカーで **`custom-dragon-2.glb`**（14:42 保存 = 13:13 に届いた Ashwing `custom-dragon.glb` の再ダウンロード同一ファイル）を選択。**瞬時に画面全体が濃紺 (12,18,26) に変わる**＝カメラ映像が消える |
| 10.8–25.8秒 | 背景は (12,18,26) のまま**一度も変わらない**（Build 30 は 30秒かけて (18,24,32)→(58,79,111) と明るくなった＝露出自動調整。Build 31 の `wantsExposureAdaptation=false` は効いている） |
| 10.8–25.8秒 | 白いドラゴンが**画面右端に横向き（顔が右・尻尾が左へ長く伸びる）**で出現し、右半分は画面外。**純白 (255,255,255)** で陰影だけ。接地影と発射位置は画面中央のまま |
| 19.4秒〜 | 👀 ビューイングモード。魔法（泡）を発射。**30fps 収録のうち 194 フレーム中 170 フレームが完全な同一フレーム**＝描画更新は 6 秒で約13回（**約2fps**）。Build 30 の収録も同じ（4.5 秒で 8 更新） |

### 幾何の実測（デコーダで焼き込んだ Ashwing 9,152頂点と照合）

`custom-dragon.glb` の実寸: x −1.868…1.825 / y −0.004…3.249 / z −7.079…2.290（奥行 9.37m＝尻尾）。
スクリーン収録のシルエットに、この頂点群を `CustomStagePlacement.solve` の値（スケール 1/3.253＝0.3074、
カメラ距離 9.409、FOV42 vertical、rigY −0.656）で投影し当てはめると:

| 項目 | 実測 |
|---|---|
| レンダリングされた姿勢 | **Y軸まわり約 148–153°**（純粋なヨー。ピッチ・ロール0が最良） |
| 画面オフセット | **右へ +219〜236 px（+1.24〜1.33 ワールド）／下へ +77 px（−0.43）** |
| 見かけの大きさ | ソルバの **約0.77倍** |
| 接地影（rig 原点） | x≈294（画面中央）・y≈845 = `feetY` のソルバ値どおり |
| 口アンカー投影（発射開始点） | 実測 ≈(280, 700〜730) = 意図した投影点 (294, 730) どおり |

→ **カメラ・スケール・接地影・口投影はすべて「意図した変換」なのに、GPU に描かれるモデルだけが約150°回転＋右へ飛んでいる。**
Build 30 と Build 31 の収録が同じ 148.1°・+219px・+77px に一致する（決定的）。

## 真因（コードと実測の突き合わせ）

1. **背景（カメラが濃紺で消える）** — ライブ画面が、取り込みプレビュー用の `CustomImportRender.scene` の
   **SCNScene をそのまま SCNView に貼っている**。このシーンは `background.contents = UIColor(0.05,0.08,0.12)`
   （＝画素 (12,18,26) と一致）を持ち、Build 31 の `custom.background.contents = nil` は実機では
   クリアされなかった（フレームは 25 秒間ずっと同色）。内蔵ステージは「新しい SCNScene を最初から
   background nil で作る」のでカメラが透ける（同じ収録 t=10.4 の T-Rex で実証）。
2. **白飛び** — `adoptCustom` はプレビュー由来のカメラ・親ノード・メッシュは付け替えたが、
   **プレビュー用ライト2灯（omni 1300・減衰なし／ambient 450）をシーンに残したまま**で、
   `lightingEnvironment` も無い。PBR の albedo が (1300+450) で飽和し、濃い茶色の Ashwing が純白に飛ぶ。
   内蔵（環境 1.45 ＋ key1950 / rim820 / bounce320 / ambient175）は同じ収録で正しく色が出ている。
3. **右端・横向き・縮小** — ステージはプレビューシーンを借り物にしたまま、そこへ自前の rig・カメラ・影を
   同居させている。実測では「rig の変換と投影（影・口）は意図どおり、描画だけが 150°回転・右へ偏移・0.77倍」
   という食い違いが Build 30/31 で再現する。これはプレビューシーンの残存状態（プレビュー用カメラ・
   傾いた親ノード・独自の階層）に依存した描画が、ステージの契約（solver / rig）から外れているため。
   スライダー値のせいではない（モデル調整は取り込み時に 0/0/1 へリセット済み、同じ収録の T-Rex も正面向き）。
4. **魔法カクカク** — カスタム表示中、60fps の魔法ティックごとに `mouthPoint()` を2回＋`setPower()`
   1回呼び、そのたびに `scene.rootNode.childNode(recursively:)` の探索・`CustomStaticScene.bounds(of:)`
   （パーツごとに `boundingBox`＋8回の `convertPosition`）・`convertPosition`・`projectPoint` を実行。
   加えて SwiftUI の更新（顔パス 6–10Hz）ごとに `updateUIView→configure→applyCustomStage()` が
   ソルバ再計算＋SceneKit プロパティ8個の再書き込みをしていた。これらがメインスレッドで
   シーン描画と競合する。実測の更新は約2fps（Build 30 も同じで、カスタム読み込み時から）。

## 修正

### 1. カスタム専用の「きれいなライブステージ」を新設 — `CreatureStage.swift` `adoptCustom`
プレビューシーンは使わず、**内蔵 `CreatureStageController.buildScene()`＋`addLighting()`＋`addCamera()`＋
`addContactShadow()` と同一のレシピで新しい `SCNScene()` を作り**、そこへメッシュだけを移す:
- `stage.background.contents = nil`（生まれた時から nil）
- `lightingEnvironment = environmentImage()` / intensity 1.45
- key directional 1950（1.0,0.955,0.90 / −0.75,−0.55）、rim 820（0.55,0.70,1.0 / −0.25,2.4）、
  bounce 320（0.92,0.74,0.58 / 0.85,0.15）、ambient 175（0.35,0.42,0.55）＝内蔵と同値
- 口元 omni（intensity 0・減衰 0.02→0.60）＋ 接地影（`shadowImage()`・alpha・深度書き込みなし・`renderingOrder = -1`）
- カメラは内蔵 `addCamera()` と同値: FOV42 vertical・wantsHDR・**bloom 0.38 / 0.82 / 10**・
  **SSAO 0.72**・exposureAdaptation false・zNear 0.05 / zFar 40（FOV・距離・注視点は solver 値）
- プレビューシーン（濃紺背景・プレビューライト・プレビューカメラ・傾いた親）は二度と SCNView に渡らない
- オフスクリーン撮影（`customSnapshot`）も新ステージを見るよう変更

### 2. 配置・口アンカーのキャッシュ（毎ティックの探索と再計算を撤去）
- `applyCustomStage()` は**入力が変わったときだけ**解く（`bounds サイズ / modelScale / modelPitch / modelYaw / customYaw` の署名キー）
- 形状 bounds は配置時に1回だけ（`CustomStaticScene.bounds(of:)` の呼び出しはファイル内で1か所に）
- 口アンカーは `anchor` 変更時と姿勢変更時にだけ `applyAnchorWorld()` でワールド座標へ変換してキャッシュ
- `customMouth()` は `sceneView.projectPoint(customAnchorWorld)` の1回だけ
- `setCustomPower()` はキャッシュ済みアンカーと、内蔵と同じ**有界の `MagicVfxCore.mouthGlow` テーブル**
  （従来の 650·p² omni を廃止。額の白飛び・ゼブラも防ぐ）
- `MagicParticles.step()` の口投影は1ティック1回（`customSource`）にし、`draw` のアンカー丸は
  その結果（`customMouthPoint`）を再利用

### 触っていないもの（先祖返りゼロ）
No.040–047（AR 炎ガード／AR 配置後UI・手操作／口の向き発射と画面外フォールバック／口先・自然炎色・
`🌐 言語 (Language)`／太字モデル調整・自動モード3/5秒・全6魔法の大きさ／40%半透明パネル・👀 40pt・
吐息1.75/2.45秒／長押し移動・副題・口先ノズル）。`CustomImportRender`（プレビューシーン生成）・
デコーダ・キャプチャ・AR は不変。

## 検証

| 種別 | 結果 |
|---|---|
| 全 Swift `swiftc -parse` | エラー 0 |
| `bash tests/run-no007.sh` | **EXIT 0**（552 PASS 行、**No.048 25/25 新規**、No.047 21/21・No.038 26/26・No.029 50/50・No.034 18/18・No.044 31/31・No.045 28/28・No.046 24/24・No.041 22/22・No.040 19/19・No.037 25/25） |
| `bash tests/run-no022.sh` | **EXIT 0** |
| 幾何当てはめ（Ashwing 実頂点→スクリーン投影×IoU最適化） | Build 30: 148.1° / +219.1px / +76.6px。Build 31: 147.4–148.3° / +217.5–219px / +76.4px |
| フレーム重複解析（30fps 収録） | 発射中 194 フレーム中 170 が完全一致（≈2fps）。内蔵 T-Rex 表示中は 30fps で連続変化 |
| ASC（App ID `6844052754`）ビルド一覧 | 最新は **31 VALID**。**32 は未使用**を確認 |
| 契約テスト更新 | No.041/044/045/046/047 のビルド番号期待値を 31→32。No.029/038/047/046/022b のカスタム経路文字列を新実装に合わせ更新。`ios/project.yml`・`project.pbxproj` を `1.0.3 (Build 32)` に更新 |

## 発火記録

- Run: https://github.com/signlinkjp/blow-magic/actions/runs/51740970176 （`fix/magic-mouth-042` head `37bc9af`、signing=manual / upload=yes / internal_beta=no / marketing_version=1.0.3 / build_number=32）
- 結果: **success**（archive / export / Upload to TestFlight すべて success）。
- ASC（App ID `6844052754`）: **1.0.3 (Build 32) VALID**（uploaded 2026-12-24T22:43:57-08:00）。バージョン紐付け・審査提出は未実施。

## 実機で確認してほしいこと（Build 32 到着後）
1. MY MAGIC CREATURE →「ファイルを選ぶ」で GLB を読み込むと、**カメラ映像がそのまま見え**、その上に
   キャラが**正面・中央・標準サイズ**で立つこと（接地影の上）。
2. キャラが**白飛びせず、テクスチャの色**が見えること。
3. 口の位置を表面タップ →「魔法を放つ」でそこから出ること。
4. 発射中の魔法が滑らかに動くこと（カクカクが軽減しているか）。
5. 取り込み後に モデル調整（向き・上下・大きさ）で回転・拡大できること。

## 残る不確実性（正直な注記）
- 実機・シミュレータの SceneKit はこの環境（Linux）で動かせないため、新ステージの実描画は未確認。
  ただし内蔵ステージ（同じレシピ・同じ SCNView・同じ収録で正常動作）と同構成に揃えた。
- 「GPU にだけ 150°回転して描かれる」SceneKit 側の内部理由（プレビューシーンのどの状態がどう作用したか）は
  実測までで、SceneKit 内部の再現実験はできていない。借り物のシーンを使わない構成にすることで経路ごと排除した。
- カクカクの改善幅（fps）は実機での再収録で確認が必要。今回の修正は (a) 毎ティックの SceneKit 探索・再計算ゼロ化、
  (b) SwiftUI 更新ごとの再配置ゼロ化、(c) 口元ライトの有界化。Canvas の粒子描画そのもの（迫力 MAX で最大 256 粒子）は
  変えていないので、なお重い場合は次の一手として Canvas 描画の軽量化（粒子スプライトの画像キャッシュ化）を行う。
