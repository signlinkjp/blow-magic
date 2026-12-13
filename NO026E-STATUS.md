# BLOW MAGIC!! No.026-E — 持ち込み3Dの対応拡充・審査提出前点検・出荷前仕上げ

基点: `main` `0c739eb`（No.026-D / Build 6）。作業ブランチ `feat/blow-magic-no026e-import-and-ship`。
統合: `feat/blow-magic-no026d-ar-controls`（`1d9fea9`、AR自由操作と撮影後の共有）。

## 何を変えたか

### 1. チャッピーの AR 自由操作・共有（`1d9fea9`）の監査と統合

- iOS: 0.1〜5倍ピンチ、回転、ドラッグ終了位置への再配置、サイズ／向き／リセットの常時表示、`ShareLink` による保存後の共有。`UIGestureRecognizerDelegate` で「ピンチ＋回転の同時」「顔モード中の回転・移動の禁止」を制御。撮影中（`media.busy`）は操作を止める。
- Android: 同じ範囲のピンチ／回転／移動、`SeekBar` の双方向同期、`ACTION_SEND`＋`ClipData`＋`FLAG_GRANT_READ_URI_PERMISSION` による共有、MediaStore の保存 URI を保持。
- 監査で見つけた不備を修正: **`tr("共有")` / `tr("共有できませんでした")` / `tr("リセット")` が12言語カタログに無く、`localization_contract.py` が落ちていた**。3文言×12言語を `localization/catalog.json`・`BlowMagicApp.swift`・`MainActivity.kt` に追加。ARサイズ上限を 3x→5x に広げたことに合わせ、`no023k_contract.py` の該当チェックを 5x に更新。

### 2. 持ち込み3Dの対応拡充（本題）

`CustomStaticMesh`（iOS Swift / Android Kotlin）を、実際のキャラクター書き出しが含む構造まで拡張した。両OSで同じ判定・同じ焼き込み結果になる。

- **node ツリー**: scene → 子ノードを再帰し、`matrix` または T/R/S を合成（深さ64・循環検出・最大256ノード）。
- **スキニング**: `skins[].joints` + `inverseBindMatrices`（MAT4）を読み、`inverse(meshNode) × globalJoint × inverseBind` を合成。`JOINTS_0`（u8/u16）と `WEIGHTS_0`（float / normalized u8・u16）に対応し、重みは正規化。最大128ボーン。
- **アニメーション**: 最初のクリップの先頭キーフレーム（`translation` / `rotation` / `scale`、`CUBICSPLINE` は値の位置を考慮）を各ノードの TRS に差し込み、**そのポーズでスキンを焼いて静的メッシュにする**。両OSで同一の絵にするため、毎フレームのCPUスキンは行わない（UIにも「先頭フレームのポーズで表示」と明記）。
- **複数パーツ／複数マテリアル**: 13プリミティブ級のモデルもパーツ単位で保持。各パーツが自分の `baseColorFactor` / metallic / roughness と埋め込みPNG（最大2048px・8MB・color type 2/6）を持つ。iOS は SceneKit の子ノード、Android は複数プリミティブ・複数マテリアルの canonical GLB として描画。
- **上限**: 30MB / 頂点30万 / 三角形40万 / ノード256 / ボーン128 / パーツ64。宣言された accessor カウントを先に検査し、巨大宣言ファイルには `modelTooComplex` を返す。
- **未対応は理由付き**: Draco等の拡張・外部URI・壊れたコンテナ・PNG以外のテクスチャ等は従来どおり明示的な理由。`rigged` / `animated` / `multipleNodes` / `multipleMeshes` / `multiplePrimitives` は**廃止**（対応したため）。`malformed` / `textureUnsupported` / `modelTooComplex` の文言を実態に合わせ、12言語を更新。
- **拡大縮小・回転・魔法発射位置**: 持ち込み3Dに「向き」スライダー（−180〜180°）を追加し、iOS は `custom-mesh` ノードの `eulerAngles.y`、Android は `modelMatrix × rotationY` で回転。口アンカーはモデルのローカル座標のまま `convertPosition` / `project` するので回転に追従する。向きは保存スロットにも保存・復元する（iOS `CustomSavedAsset.yaw` は旧スロットで nil、Android はスロット形式 `0x424d4332`、旧 `0x424d4331` も読める）。
- **軽量化**: 読み込みは1回のデコードで「対応判定」と「ジオメトリ構築」を兼ねる（従来は diagnose→decode→scene で最大3回）。実測 12.3MB・20万頂点のGLBが Linux 上で Swift 0.14秒 / Kotlin 0.24秒。

### 3. 検証素材

- `tests/fixtures/custom` を再生成。`rigged-simple.glb`・`animated-simple.glb`・`multi-primitive.glb`・`multi-mesh-nodes.glb`・`skinned-character-lab.glb` を追加し、`reject-rigged` / `reject-animated` / `reject-multi-*` を削除。
- `skinned-character-lab.glb`（3.2KB、スキン＋アニメ＋2マテリアル＋PNG）を `assets/creaturelab/custom-lab.glb` と `ios/BlowMagic/models/custom-lab.glb` に配置し、CI の取り込み経路で描画させる（`tools/lab/convert_model.py` の複製元も変更）。
- **ユーザー持ち込みの天狗GLB**（`attachments/2026-12-13/04_Tengu-….glb`、12.3MB・77ノード・75ボーン・3アニメ・13プリミティブ・87,244三角形）は、公開リポジトリへ**入れずに**ローカルで両実装に通した（下記）。

## 検証結果

### ローカル

- `bash tests/run-no025b.sh` → **ALL PASS**（fixture 24件、Swift/Kotlin パリティ23件一致、契約 21/21、12言語 181文言）
- `tests/run-no023c.sh` 20/20、`tests/run-no023d.sh` 13/13、`tests/run-no023b.sh`（Swift/Kotlin 23/23）、`tests/run-no023i.sh` 18/18、`tests/run-no023k.sh` 22/22
- その他の契約: `no022b_contract` 54、`no023k_icon` 35、`no024` 25、`no025` 27、`no026d_contract` 22、`no026d_audio` 1,818通り、`edition` 10、`home_settings` 10、`performance` 23、`ar_capture` 12、`dev_metrics` 3、`localization` 181×12
- **天狗GLB**: Swift `parts=13 vertices=200,223 triangles=87,244 0.14s` / Kotlin 同一バウンズ（`lo=[-0.5432,-0.0667,-0.2561] hi=[0.5398,1.7368,0.4369]`）。焼いたポーズを OBJ 経由でラスタライズし、腕・脚・羽・装束が崩れないことを目視確認（`downloads/blow-magic-no026e/tengu-three-quarter.png`）。
- **Android canonical GLB 往復**: 天狗 → 5.9MB の13パーツGLB → 再デコードで頂点・三角形・バウンズ完全一致。

### 実描画 CI（`no022-lab.yml` は未編集）

| Run | 結果 | 内容 |
|---|---|---|
| 49056287926 | iOS failure / Android failure | iOS `CreatureStage.swift` の hitTest クロージャ型エラー、Android `MainActivity.kt` のカタログ行が UI ブロックへ誤挿入（構文エラー）。修正して再実行。 |
| **49056536240** | **両OS success** | iOS: simulator/device ビルド成功、stage 118/118・パリティ PASS、`CUSTOM_IMPORT ok bytes=3204 vertices=9 triangles=9 scene=1` を3回記録、01〜03 の実描画スクショ。Android: APK ビルド＋ユニットテスト20件0失敗、`04-stage-custom.png` にスキン＋アニメ＋2マテリアルの持ち込みモデルが Filament で描画。 |

取得物: `downloads/blow-magic-no026e/ios/shots/`、`downloads/blow-magic-no026e/android/android/`。

## 出荷前点検（軽量化・セキュリティ）

- 外部通信: `AndroidManifest.xml` は `INTERNET` / `ACCESS_NETWORK_STATE` を `tools:node="remove"`、出荷ソースに `HttpURLConnection`/`OkHttp`/`Socket`/`URL(` なし（`no023k_contract` PASS）。iOS `Info.plist` に ATS 例外なし、`PrivacyInfo.xcprivacy` は追跡なし・収集データなし。
- 権限: CAMERA / RECORD_AUDIO / NSPhotoLibraryAddUsageDescription のみ。読み込みは端末内ファイルのみで、外部送信・クラウド変換なし。
- 容量: 追加コードは約1,000行、同梱fixtureは 1.4KB→3.2KB。既存アセット・音源・モデルは不変（release APK は No.023-F の 41.7MB から実質増なし）。
- 問い合わせ先: アプリ内にメールアドレスを埋め込まない方針のまま（ストア側 `t.maks.ts@gmail.com`）。

## No.026-E2 — 天狗プレビューの指摘を受けた修正（Build 8 向け）

トモアキさんから「仕上がりマズイ・認識できない」と指摘のあった `BLOW-MAGIC-No026E-tengu-import-preview.png` を調査した。

- **プレビュー画像側の問題（原因A）**: その画像は検証用の簡易 Python ラスタライザで、パーツごとの固定パレット色（テクスチャを読まない）・画家の算法（Zバッファなし）で描いていた。深度順が崩れて背中側の面が手前に出ており、「後ろ向き・ベタ塗り」に見えていた。
- **アプリ本体側の実バグ（原因B）**: 天狗の素材は **Material_7 / 9 / 10 / 12 が `doubleSided: true`**（着物・羽扇・袖などの単面シート）。decoder が `doubleSided` を捨てていたため、SceneKit / Filament の既定バックフェイスカリングで **着物と羽扇が丸ごと消え、下のベタ塗りボディだけが見えていた**。さらに NORMAL を三角形の巻き順から再計算していたため、片面サーフェスの法線が内向きになり陰影も不自然だった。
- **修正**: ①`doubleSided` をパーツに保持し iOS `SCNMaterial.isDoubleSided` / Android canonical GLB の `"doubleSided": true` へ伝搬。②`NORMAL`（float / normalized i8・i16）を読み、スキン行列・ノード行列の回転成分で変換して正規化。無い場合のみ巻き順から算出。③fixture `double-sided-normals.glb` とパリティ検査（normals / doubleSided の一致）を追加。④CI 用 `skinned-character-lab.glb` の目パーツを「カメラに背を向けた巻き順＋doubleSided」に変更し、フラグを落とすと描画から消える回帰テストにした。
- **再レンダリング**: three.js（ヘッドレス Chromium）で **元GLB** と **アプリのデコーダ出力（canonical GLB）** を同じ照明・カメラで描画し、並べて一致を確認。`downloads/blow-magic-no026e/BLOW-MAGIC-No026E2-raw-vs-import.png`、`…-tengu-import-3q.png`（正面3/4・顔と羽扇・和柄テクスチャ）を参照。
- なお天狗の Idle 先頭フレームは羽扇を顔の前に構えるポーズのため、真正面では顔が扇で隠れる。これは素材どおり（元GLBも同一）。3/4 では赤い顔・白髪・黒眉が確認できる。
- 追加で iOS の `baseColorFactor` を線形→表示色（sRGB）へ変換（`CustomStaticScene.displayColor`）。従来は線形値をそのまま `UIColor` に入れており、暗くベタ寄りに見える一因だった。

### No.026-E2 の実描画 CI

| Run | 結果 | 内容 |
|---|---|---|
| 49061013696 | 両OS success | 修正初回。Android のスクショは SurfaceView が合成されず白背景（既知のエミュレータ問題）だったが、**アプリ自身が描いた stage-probe** に持ち込みモデルが写り、カメラに背を向けた巻き順の目パーツも描画＝`doubleSided` が効いていることを確認。iOS は `CUSTOM_IMPORT ok bytes=3220 … scene=1`、stage 118/118。 |
| 49062873984 | 両OS success | iOS色変換後の最終確認。同じく `scene=1`、stage 118/118、Android の stage-probe に持ち込みモデル（`opaque=17% colours=313 frames=40`）。 |

`downloads/blow-magic-no026e/BLOW-MAGIC-No026E2-android-import-stage-probe.png` が、Filament が実際に描いた持ち込みモデル（アプリ内ビットマップ）。

## 出荷（TestFlight）

| Build | Run | 状態 |
|---|---|---|
| 0.5.0 (7) | 49058477706（main, 1dcd92e） | `VALID` / `IN_BETA_TESTING`（BLOW MAGIC 内部）。※着物が消える doubleSided バグを含む |
| **0.5.0 (8)** | **49064313973（main, 0c9d802）** | **`VALID` / `IN_BETA_TESTING`（BLOW MAGIC 内部）**。doubleSided・法線・iOS色変換の修正入り |

## 残っていること

- **アニメーションの再生**はしない（先頭フレームのポーズ固定）。再生するには両OSでスキニングをGPU化する別工程が必要。
- **持ち込み3Dは LIVE MAGIC 画面のみ**。AR配置画面（`ARPlacementActivity` / `ARPlacementScreen`）は内蔵キャラ専用のまま。
- iOS の「持ち込みモデルが画面に出ている絵」は、`no022-lab.yml` に1ステップ追加が必要（本人のSafariコミット承認待ち）。現状は `CUSTOM_IMPORT ok … scene=1` のログで SceneKit 構築までを確認。
