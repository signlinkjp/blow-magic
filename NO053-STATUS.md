# AR MAGIC!! No.053 — Build 37: 取り込み3Dが画面に出ない回帰の根治（clone adopt・layout 再配置・ウォッチドッグ・可視エラー）

2026-12-25 / ブランチ `fix/magic-mouth-042`（基点 `ec3285c` = Build 36 記録）
**ASC変更・審査提出は未実施（トモアキさんの実機確認待ち）。**

## トモアキさんの Build 36 実機テスト（2026-12-25 20:43:18 画面収録 36.9秒・588×1280・30fps・1107フレーム）

ffmpeg で全フレームを展開し、画素計測で確認した事実:

| フレーム / 時刻 | 画面 |
|---|---|
| n=1–37（0–1.2秒） | LIVE MAGIC（通常カメラ・パネル展開）。3D合成トグル OFF、MY MAGIC CREATURE 展開、モデルなし |
| n=38–135 | ファイルピッカー（最近使った項目）→ 閉じる |
| n≈147–164（4.9–5.5秒） | 読み込み中カード。**n=150 で 72%「3Dモデルを解析中…」→ n=155–164 で 90%「シーンを準備中…」** |
| n=165 以降 | カードが消え、**カメラのみ**。モデル・接地影・リングの類は一切なし。**1フレームの発光もない**（n=152–163 のカード表示中も含め確認） |
| n=410–427 / n=720–740 | 同じ取り込みをさらに2回（計3回）。**3回とも 90% まで進み、同じく何も出ない** |
| パネル | 取り込み前後で同じ内容（追跡設定・3D合成 OFF・MY MAGIC CREATURE 案内・ファイルを選ぶボタン）。エラー文言なし |

- パネルは `maxHeightFactor 0.40` で既に上限（実測 337pt / cap 341pt）。**エラー文言・「3Dを読み込みました…」は
  ボタンの下（スクロール外）にあり、画面からは一切見えない**（18:05 Build 33 の成功時も同じく見えていなかった）。
- 読み込み中カードの表示時間（約0.55秒）は `loadingMinimumVisible` と一致。

## 切り分け（「どこまで進んでいるか」は録画から確定できる）

1. **カードが 90% に到達している** = `loadProgress(token,0.90)` が呼ばれた。これは
   `CustomStaticMesh.decode(bytes)` 成功 → `CustomImportRender.scene(mesh)` が **非nil の SCNScene を返した後**
   にしか置かれない。→ **読み込み・デコード・シーン構築は成功している**。
2. **取り込み位置の数値検証（tests/no053/main.swift・実モデルの bounds）**:
   - Ashwing（`custom-dragon.glb` / `custom-dragon-2.glb`）: x −1.868…1.825, y −0.0045…3.2494, z −7.0788…2.2896
     - abovePanel（パネル展開）: `rig.position=(0, 1.223, 0)` `rig.scale=0.307` `camera.position=(0, 0, 9.367)`
       投影ボックス **x 29.8%…70.2% / y 21.7%…41.3%**
     - standard（👀）: y 51.8%…68.9%
   - CC0 黒ドラゴン（`custom-dragon-cc0-black.glb`）: x −0.9493…0.9485, y −0.6989…0.7005, z −0.8399…0.8405
     - abovePanel: `rig.position=(0, 0.576, 0)` `rig.scale=0.715` `camera.position=(0, 0, 4.412)`
       投影ボックス **x −0.2%…100% / y 13.2%…48.0%**
     - standard: y 34.4%…68.5%
   → **ソルバの配置はどちらも画面内**。数値の上では「画面外に飛んでいる」ことはない。
3. → 残るのは **ステージ（CreatureStageUIView）に取り込んだシーンが載っていない** ことだけ。

## 真因

Build 34 の `adoptedMesh` キャッシュは「同じ SCNScene を再 adopt すると preview シーンに custom-mesh が無い」問題を
塞いだが、**キャッシュに持っているノードそのものをステージへ移していた**（`mesh.removeFromParentNode()` →
`rig.addChildNode(mesh)`）。記録が示すのは次のどちらか（両方同じ帰結）:

- SwiftUI が取り込みの前後で `CreatureStageView` を作り直すと、新しい `CreatureStageUIView` が
  `makeUIView → configure → adoptCustom` で **同じキャッシュノードを旧ビューの rig から奪い取る**。
  旧ビュー（画面に出ていた方）は中身が空になり、新ビューは **`makeUIView` 直後で bounds が 0** のため
  `applyCustomStage()` の `bounds.width>1 && bounds.height>1` ガードで配置を捨てる。
- 同じ理由で、bounds が確定する前の最初の配置は捨てられ、**ステージのカメラが原点（モデルの内側）に残る**。
  モデルは 1 フレームも描かれず（内側からの片面ポリゴンは不可視）、接地影も原点・カメラの背後で見えない。
- さらに、`onMain` の `guard !capture.media.busy`（取りこぼし）は `customMessage=""` で**無言**に捨て、
  取り込み失敗の理由もパネルの折り返しの下にしか出ないため、画面は「何も起きない」に見えた。

Build 33（18:05 収録）で起きた「1フレームだけ描けて消える」も、同じ「SwiftUI がビューを作り直す」揺れの
初期の現れ（当時はメッシュが preview シーンから消えていて再 adopt が失敗し、SCNView を空にしていた）。
Build 34 のキャッシュはそれを「奪い合い」に変えただけで、**配置（placement）が再実行されない穴**は残っていた。

## 修正（No.053）

### 1. `CreatureStage.swift` — ノードを奪わない・必ず配置する・取り込みから届く
- `customMeshNode(for:)`（シーンごとのキャッシュ）はそのまま。`adoptCustom` は
  **`guard let adopted=mesh.clone() as? SCNNode else { return }`** で複製を採用し、キャッシュのノードは
  プレビューシーンに残したままにする（`mesh.removeFromParentNode()` を廃止）。ジオメトリ・マテリアルは共有されるので
  複製コストはほぼ無く、**どのビューが採用しても他ビューのステージは空にならず、再 adopt は何度でも成功する**。
- `configure` の先頭で `handle.customView=self` を設定（採用前でもハンドルから生きたビューに届く）。
- `override func didMoveToWindow()` を追加し、ウィンドウに載った時点で `applyCustomStage()`（`layoutSubviews` は
  従来どおり実行）。
- `placeCustomNow() -> Bool`（`customStageKey=""` → `applyCustomStage()` → `customHasBounds && sceneView.scene != nil`）と
  `adoptCustomNow(_:)`（同一シーンなら adopt を省いて再配置）を追加。`CreatureStageHandle` から転送。

### 2. `MagicScreen.swift` — ウォッチドッグと可視エラー
- 3D 取り込み成功から **0.45秒後**に `stage.placeCustomNow()` で画面に出ているか確認。出ていなければ
  `stage.adoptCustomNow(scene)` でシーンを渡し直して再確認。それでも載らなければ `customStageFailed=true`。
- `capture.media.busy` で取りこぼした場合も `customStageFailed=true`（無言で捨てない）。
- **画面上部（パネルの折り返しとは無関係）にオレンジの帯**を追加:
  `customIssue` があれば `tr(issue.message)`、`customStageFailed` なら `tr("3Dを表示できませんでした")`（既存カタログキー・12言語）。
  `.padding(.top,84)`・`.zIndex(110)`・`allowsHitTesting(false)`。読み込み中は出さない。
- `customStageFailed` は `beginImport` / `invalidateImport` / 成功時 / `removeCustom` でクリア。

### 3. 先祖返りゼロ（触っていないもの）
No.040–052: 透明背景・内蔵同一ライト・白飛び防止・キャッシュ配置・読み込み中メーター（最小0.55秒）・
再adoptキャッシュ（No.050 の4項目は不変）・パネル上フレーム（abovePanel）・2本指ピンチ（足元基準）・
0.40秒長押し移動・表面タップ口指定・口先外向きレイ＋口先ノズル・口マーカー撤去（No.052）・👀 40pt ボタン・
自動3/5秒・全6魔法サイズ・`🌐 言語 (Language)`。

## 検証
- 全 iOS Swift `swiftc -parse`（33ファイル、BreathDetector を除く）: **エラー0**。
- 新規 `tests/no053/main.swift`（実モデル bounds での配置数値: rig.position / rig.scale / camera.position / 投影ボックス）: **ALL PASS**。
- 新規 `tests/no053_build37_contract.py`: ソース契約（clone adopt・layout/didMoveToWindow 再配置・ウォッチドッグ・可視エラー・版上げ）。
- `bash tests/run-no007.sh`: EXIT 0 / `bash tests/run-no022.sh`: EXIT 0（後述の実行ログ参照）。
- 意図的な既存契約更新: 版上げ 36→37（No.041/044/045/046/047/048/049/050/051/052）、
  `tests/no029_contract.py` と `tests/no050_build34_contract.py` の adoptCustom のノード移動アサートを clone 採用へ差し替え。

## 発火記録

- 発火前に ASC（App ID `6844052754`）のビルド一覧で **37 が未使用**（最新 36 VALID）を確認。
- Run: https://github.com/signlinkjp/blow-magic/actions/runs/51783268775 — `fix/magic-mouth-042` head `c8eefae`、conclusion **success**
  （Archive / Verify archive / Export IPA / Upload to TestFlight すべて success、21:17 JST 完了）。
- ディスパッチ: `signing=manual`, `upload=yes`, `internal_beta=no`, `marketing_version=1.0.3`, `build_number=37`, ref `fix/magic-mouth-042`（1回のみ・event workflow_dispatch）。
  ログの "Resolve version and bundle ID" で `MV="1.0.3"` `BN="37"` を確認。
- ASC: **1.0.3 (Build 37) VALID**（build id `74f1ca9d-002e-4e7f-9930-ec4a16be0665`, uploaded 2026-12-25T04:18:13-08:00 = 21:18:13 JST）。
- バージョン紐付け・審査提出は未実施（実機確認待ち）。

## 実機で確認してほしいこと（Build 37 到着後）

1. 「ファイルを選ぶ」→ 読み込み中カード（90% まで進む）→ 消えた直後に **ドラゴン本体がパネルの上のクリアエリアに表示される**（1回目・2回目・連続切替とも）。
2. 万一表示できない場合は画面上部にオレンジの帯（「3Dを表示できませんでした」など理由）が出る → 出たら文言を教えてください（もう無言で消えません）。
3. 表面タップで口位置・1本指ドラッグ回転・2本指ピンチ・0.40秒長押し移動・口先からの炎は Build 36 のまま。
