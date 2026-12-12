# BLOW MAGIC!! No.025-B — 持ち込み3D（MY MAGIC CREATURE）の配布版搭載

基点: No.025 ブランチ `feat/blow-magic-quality-boost`（`70bc0ea`、Cameraフリーズ修正・T-REX炎拡大済み）。`main` へのマージと TestFlight 発火は行っていない。

## 何を変えたか

- **iOS**: `MagicScreen.swift` の `#if DEBUG`（MY MAGIC CREATURE パネル、`.fileImporter`、`applyCustom`）を外し、配布版の画面に常設した。`CustomImportLab`/`CustomSavedAsset` は `CustomCreatureImport.swift`（Foundation のみ）と `CustomStaticScene.swift` の `CustomImportRender` に分け、どちらも Release でコンパイルされる。debug に残したのは従来の `CustomTextureLab` だけ。
- **Android**: `MainActivity` の `if(debugBuild && labEffect==null)` を外し、`CreatureStageView.setDebugTextureFixture()` の「デバッガブルでなければ何もしない」ガードを削除して `setCustomStatic()` に改名。`CustomImportLab` は `CustomCreatureImport.kt`（`CustomImportFile` + 1スロット）へ整理。
- **GLBの受理範囲を実務レベルへ拡張**: 従来の decoder は `POSITION`/`TEXCOORD_0` だけ・accessor の並び固定で、Blender/Tripo/Sketchfab の静的GLB（`NORMAL` 付き、index が16bit、sampler あり、node に TRS）をほぼ全部拒否していた。`CustomStaticMesh` を両OSで書き直し、次を受け付ける:
  - `POSITION` 必須、`NORMAL`/`TANGENT`/`COLOR_0`/`TEXCOORD_1` は読み捨て（法線は自前計算）
  - accessor は任意の並び・8/16/32bit index・byteStride 対応、accessor 同士の重なりは拒否
  - node の translation/rotation/scale は `p' = T + R·(S·p)` で頂点に焼き込み
  - 埋め込み PNG 1枚（≤2048px、8bit、color type 2/6、非インターレース、≤8MB）を base color として使用
  - リグ（`skins`/`JOINTS_0`/`WEIGHTS_0`）・アニメーション・複数 node/mesh/primitive・Draco などの拡張・外部URI は明確な理由で拒否
- **失敗理由の表示**: `CustomCreatureIssue`（17＋`imageUnsupported`）を両OSで同一コード・同一順序で実装し、`tr()` 経由で12言語表示。判定は `CustomCreaturePreflight.diagnose()` が担う。
- **12言語**: 38文言を `localization/catalog.json`／`BlowMagicApp.swift`／`MainActivity.kt` の3か所へ追加（`tools/lab/add_custom_strings.py`）。
- **安全設計の維持**: 30MB上限のチャンク読み、外部通信なし、`CustomSavedAsset` の1スロット原子的置換（iOS は `completeFileProtectionUntilFirstUserAuthentication`＋バックアップ除外、Android は `AtomicFile`＋`noBackupFilesDir`）、読み戻し時の再検証。

## 検証（ローカル）

`bash tests/run-no025b.sh` が全部通る:

- `tools/lab/custom_fixtures.py` が18個の実 `.glb` を生成（受理4、理由14、30MB+1は実行時生成）
- Swift decoder と Kotlin decoder を同じバイト列で実行し、`tests/custom_import_parity.py` が理由コード・頂点数・三角形数・バウンズの一致を要求 → 22件一致
- `tests/no025b_contract.py` 15/15（配布版であること、理由表の一致、通信APIなし、1スロット、上限値、fixture網羅）
- `tests/localization_contract.py` 183文言×12言語
- 既存の `tests/no023c`（20/20）`tests/no023d`（13/13）を新しい受理範囲に合わせて更新
- `tests/no022b_contract.py` から `no025b_contract.py` を呼ぶようにし、`no022-lab.yml` を触らずに CI でも回る

## 実描画（CI）

`no022-lab.yml` は編集していない。Android 側は `tools/lab/android-render.sh` に 5つ目の撮影（`04-stage-custom.png`）を追加し、`assets/custom-lab.glb`（fixture の複製）を**配布版と同じ取り込み経路**で読ませて LIVE MAGIC 画面に描画する。複製は `tools/lab/convert_model.py` がビルド時に置く。

iOS の撮影コマンドはワークフロー内に直書きされているため、ワークフローを編集せずにキャプチャを1枚増やすことはできない。代わりに `-stage` 起動時に同梱 `models/custom-lab.glb` を配布版 importer に通し、`CUSTOM_IMPORT ok bytes=… vertices=… triangles=… scene=1` を NSLog へ出す（`simulator-log.txt` に含まれる）。iOS の絵としての持ち込み3Dキャラ撮影は、ワークフローへ1ステップ追加する本人承認待ち。

## CI実施記録（`no022-lab.yml` は未編集）

| Run | 結果 | 内容 |
|---|---|---|
| 49027542173 | 両OS success | 初回。iOS は各 `-stage` 起動で `CUSTOM_IMPORT ok bytes=1396 vertices=3 triangles=1 scene=1`。Android の取り込み起動は `media` 初期化前に走って落ちた（launcher 表示）。 |
| 49028898235 | 両OS success | `prepare` の lateinit ガードと遅延実行で修正。04 はアプリがまだ前面に出ておらずカメラ映像のみ。配布画面に新セクションが出ていることを確認。 |
| 49032479775 | 両OS success | 04 がドラゴンのまま（force-stop のコメントアウトで activity 再利用）。 |
| 49034346706 | 両OS success | 取り込みは実行された（`CUSTOM_TEXTURE_LAB_LOADED entities=1`）が、この起動は Filament の beginFrame が失敗し stall fallback が stage を隠した。 |
| 49035866519 | 両OS success | `stage trex` で開いた stage に取り込みを載せる方式に変更。アプリ内3Dビューの probe に取り込んだ三角形が描画された（`opaque=15% colours=7`）。画面合成はエミュレータ側で遅延。 |
| 49037713801 (+rerun) | 両OS success | Maven Central 429 で Android ビルドが1回失敗、rerun で success。 |

エミュレータ（SwiftShader）の 3D 合成は起動ごとに不安定で、内蔵 T-REX でも同じ stall が起きる。アプリ自身の 3D ビュー描画（probe）は通っている。

## 残り

- iOS 実描画スクショ（持ち込み3Dキャラ）はワークフロー追記が必要
- 実機での確認: ファイルApp から実データ（Tripo/Blender 出力）を選び、顎の位置合わせと炎の発射位置
- App Store 提出時の説明文に「持ち込み3Dは静的・単一メッシュのみ」を追記するかの判断
