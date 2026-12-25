# AR MAGIC!! No.050 — Build 34: 読み込み中メーター最小表示・再取り込みで本体が消える真因修正・パネル上フレーム・カスタムピンチ

2026-12-25 / ブランチ `fix/magic-mouth-042`（基点 `abfce8d` = 1.0.3 Build 33 記録）
**ASC変更・審査提出は未実施（実機確認待ち）。**

## トモアキさんの Build 33 実機テスト（2026-12-25 18:05 画面収録 68.4秒・588×1280・30fps）

> ・読み込み中メーターが出ていなかった
> ・ファイル切替後、影と白い口リングだけ残って本体が消える
> ・再表示された時ドラゴンが画面下（半透明パネルの後ろ）に潜って見切れる

追加の要望（同日）:
> アップロードしたやつも、既存のドラゴンや恐竜と一緒で、指で直接サイズ変更や、位置変更出来る設計にしてください。そうすれば簡単じゃないですか⁇

### 画面収録の実測（ffmpeg 全フレーム展開：1fps / 4fps / 15fps / 30fps＋画素計測）

| 時刻 | 画面 |
|---|---|
| 0–9秒 | 👀 ビューイングモード。**Ashwing（`custom-dragon-2.glb`）が標準フレーム（足元 66%）で表示**、泡も口元から発射。正常 |
| 9–13秒 | パネルを開いて MY MAGIC CREATURE →「ファイルを選ぶ」。ピッカー（13.17秒に閉じる）→ **13.6秒**完了コールバック |
| 13.67–13.73秒 | **読み込み中カードは実は出ていた**（6%「ファイルを読み込み中…」→72%「3Dモデルを解析中…」）が、**2フレーム（67ms）だけ**で人間には見えない。Ashwing のデコードは約0.15秒 |
| 13.767秒 | 取り込み成功：新しいドラゴンが**ちょうど1フレームだけ**描画される（＋◎位置を戻す が消える＝`liveOffset = .zero`） |
| 13.800秒〜 | **本体が消える**。白い口リング（24pt＋暖色ドット＋ハロー）と影だけ残る。以降 48 秒間ずっと同じ。リング位置 (273,655) は取り込み前の口アンカーの投影のまま＝**アンカー/ハンドルは生きているのに SceneKit だけ描かない** |
| 42秒〜 | 口リングから魔法（泡）だけが宙から出る |
| 56–60.5秒 | 同じファイルをもう一度選ぶ。読み込みカード（60.07秒、1フレーム）→ 60.5秒にドラゴン再表示、今度は**消えない**（このときは ◎位置を戻す は出ていない＝`liveOffset == .zero`） |
| 61–68秒 | ドラゴンがパネル越しに下半分（足元 66%）→「パネルの後ろに潜って見切れる」 |

- パネル上端の実測：**52%**（665/1280px）。設定パネルは `maxHeightFactor 0.40` ＋ 余白・セーフエリアで上端が約52%に来る。
- Ashwing の画面上の高さは約 **13.9%**（奥行=尻尾 9.37m が最大辺のためソルバが引く）。足元66%だと **52%〜66%＝まるごとパネルの後ろ**。
- カスタム1回目と2回目の違い：**取り込み直前に長押し移動していた**（◎ が 13.25秒に表示、成功と同時に消える＝`liveOffset` が非0→0）。2回目は `liveOffset == 0` のまま。

## 真因と修正

### 1) 再取り込みで本体が消える（Build 33 の回帰）— `CreatureStage.swift`

- **真因**：`adoptCustom` は初回に `custom-mesh` を**取り込みプレビューシーンから `removeFromParentNode()` で持ち出して**ステージの rig へ付け替える。
  以後、同じ `SCNScene` がもう一度 `adoptCustom` に渡ると（SwiftUI の representable 再生成、パネル/読み込みカード表示による再構成、
  2回目の configure、ステージを失ったビュー）、プレビューシーン側には `custom-mesh` がもう無いため guard が外れ、
  `sceneView.scene=nil; sceneView.isPlaying=false; customScene=nil` で**SCNView を空にしていた**。
  口リング（`handle.customView` / アンカー）は別インスタンス側の生きている状態を見ていたため「影とリングだけ残る」。
- **修正**：
  - 取り込みメッシュをシーンごとに保持する 1 件キャッシュ `adoptedMesh` / `customMeshNode(for:)`（新規取り込みで差し替え＝リークなし）。
  - `adoptCustom` は**メッシュ解決を最初**に行い、見つからない時は**現在のステージを一切壊さずに return**（`scene=nil` にしない）。
  - `configure` は `customScene !== custom || customStage == nil` で再 adopt（同じシーンでもステージが無ければ作り直す）。

### 2) 読み込み中メーター — `MagicScreen.swift`

- カード自体は出ていたが **67ms** しか見えていなかった（CPU のデコードが速すぎる）。
- **修正**：`loadingMinimumVisible = 0.55秒` の最小表示（`customLoadShownAt` と `customLoadHideWork`、新規取り込みでキャンセル）＋
  カードを `.zIndex(100)` で最前面に固定（中央・非ブロッキングは従来どおり）。進捗 6→32→45→72→90%・工程表示・安全表示は No.049 のまま。

### 3) パネル展開時の初期位置 — `CustomStagePlacement.swift` / `CreatureStage.swift`

- `CustomStagePlacement.Frame` を新設（既定引数は従来の `standard`＝No.029 の数値そのまま）。
  - `standard`：足元 0.66・高さ 0.50（👀 ビューイングモード）
  - `abovePanel`（`panelOpen`）：**足元上限 0.50**（パネル上端52%のすぐ上）・**中央 0.33**（上側クリアエリア 0〜52% の中心）・高さ上限 0.34。
    実際の画面高 `screenHeight = 1/(2·halfHeight)` から `feet = min(0.50, 0.33 + screenHeight/2)` を計算。
- LIVE から `panelOpen: displayMode != 2` を渡し、配置キーにも `panel`/`clear` を含めて 👀 切替で再フレーム。
- 実測値：Ashwing は **26%〜40%**（中央 33%）、背の高いモデルは **16%〜50%**（中央 33%）。どちらも上部クリアエリアに収まりパネルに被らない。

### 4) カスタムキャラを指で直接サイズ変更（ピンチ）— `MagicScreen.swift` / `CustomStagePlacement.swift`

- `MagnificationGesture` のガードを `customImage == nil,(creature != 0 || customScene != nil)` に変更（カスタム画像は従来の「大きさ」スライダーのまま）。
- カスタム分岐の先頭に `if pinchActive || suppressTap { suppressTap=true; return }` を追加（ピンチ中の指で口アンカーをスクラブしない・長押しを arm しない）。
- サイズは内蔵と同じ共有 `modelScale`（0.4×〜2.5×）を更新 → `applyCustomStage` のキーに含まれ再配置 →
  **足元基準**で拡大縮小するよう `rigCenterY(feetY:modelScale:) = feetY + 0.5 × modelScale` を導入
  （Build 33 までは中心基準で、拡大すると足元が接地影から浮いていた）。接地影・口アンカー・口元ライト・全6魔法・撮影は追従。
- 0.40秒長押しドラッグ移動（No.049）・表面タップで口アンカー（No.049）はそのまま。

### 先祖返りゼロ（触っていないもの）

No.040–049（クリーンなライブステージ：新規 SCNScene・背景 nil・内蔵同一ライト・bloom/SSAO・露出自動OFF、キャッシュ配置/アンカー、
口先クランプ、自動ソケット/口先推定アンカー、24pt 口リング、読み込み中メーター、長押し移動、自動モード 3/5秒、全6魔法の大きさ、
40%半透明パネル・👀 40pt 小ボタン、内蔵のドラッグ回転・ピンチ・首振り、AR 配置後UI）。内蔵ステージ・AR は無変更。

## 検証

| 種別 | 結果 |
|---|---|
| 全 iOS Swift `swiftc -parse`（BreathDetector を除く） | エラー 0 |
| 新規 `tests/no050/main.swift`（CustomStagePlacement 実数値） | **ALL PASS**（standard 不変・abovePanel の tall/Ashwing・大画面・横向き・degenerate・rigCenterY） |
| 新規 `tests/no050_build34_contract.py` | **23/23 PASS** |
| `bash tests/run-no007.sh` | **EXIT 0**（623 PASS 行。No.049 27/27・No.048 25/25・No.047 21/21・No.046 24/24・No.045 28/28・No.044 31/31・No.041 22/22・No.040 19/19・No.039 20/20・No.038 26/26・No.029 50/50） |
| `bash tests/run-no022.sh` | **EXIT 0** |
| 契約テストの意図的更新 | ビルド番号 33→34（No.041/044/045/046/047/048/049）。`rig.position=SCNVector3(0,Float(customRigY),0)`・`customRigY=CustomStagePlacement.rigCenterY(...)`（足元基準）・`CreatureStageView(...,panelOpen:displayMode != 2)`（No.022b/038）・no029 の「メッシュ無しシーンは壊さず return」への更新 |
| ASC（App ID `6844052754`）ビルド一覧 | 最新は **33 VALID**。**34 は未使用**を確認 |

ログ：`/workspace/ar-magic-build34-work/run-no007-build34.log`・`run-no022-build34.log`

## 発火記録

- Run: https://github.com/signlinkjp/blow-magic/actions/runs/51764514221 (`fix/magic-mouth-042` head `8d98a61`, conclusion **success** — Archive / Export IPA / Upload to TestFlight すべて success)
- ディスパッチ: `signing=manual`, `upload=yes`, `internal_beta=no`, `marketing_version=1.0.3`, `build_number=34`, ref `fix/magic-mouth-042`
- ASC（App ID `6844052754`）: **1.0.3 (Build 34) VALID**（build id `8c3aa019-be20-4271-8985-89dbbdad574f`, uploaded 2026-12-25T01:44:36-08:00 = 18:44 JST）。バージョン紐付け・審査提出は未実施。

## 実機で確認してほしいこと（Build 34 到着後）

1. ファイルを選ぶ → **画面中央に読み込み中カード**（読み込み中…／％／工程／端末内で処理中）がはっきり見え、完了で消える。
2. **1回目・2回目・連続切替のどれでも**ドラゴン本体が表示され続ける（影と口リングだけにならない）。長押し移動した後に取り込み直しても同じ。
3. パネルを開いたまま取り込むと、キャラが**上側クリアエリア（パネルに被らない位置）**に収まる。👀 にすると従来のビューイング配置に戻る。
4. **2本指ピンチ**でカスタムキャラの大きさが変わる（足元と接地影はそのまま）。**0.40秒長押しドラッグ**で位置移動、**表面タップ**で口の位置変更。
5. 内蔵ドラゴン / T-Rex のドラッグ回転・ピンチ・長押し移動・口先炎は従来どおり。
