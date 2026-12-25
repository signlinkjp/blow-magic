# AR MAGIC!! No.052 — Build 36: 真ん中の丸（口マーカー）を撤去して出荷準備

2026-12-25 / ブランチ `fix/magic-mouth-042`（基点 `5ba2465` = Build 35 記録）
**ASC変更・審査提出は未実施（トモアキさんの最終OK待ち）。**

## トモアキさんの Build 35 実機テスト（2026-12-25 20:06:31 画面収録 19.0秒・588×1280・30fps）

> 多分真ん中の丸消して、今までの分先祖返りなければ、出荷出来ます。

添付：`ScreenRecording_12-25-2026 20-06-31`（`attachments/2026-12-25/`）

### 画面収録の実測（ffmpeg 1fps 展開、588×1280px）

| 時刻 | 画面 |
|---|---|
| 0.5〜8秒 | 通常カメラ（パネル展開）。取り込み3D（黒ドラゴン）の吻先付近に **白いリング（約38px径＝24pt）＋黄色い中心ドット＋脈動ハロー** が乗っている。3.0秒のリング中心は **(391, 486)**（bbox 372–409 × 467–504） |
| 8秒 | 「魔法を放つ」— 炎は口先（リング位置）から出る。リングは表示されたまま |
| 11〜17秒 | **👀 ビュー（パネル非表示）＋動画撮影中（赤い録画ドット）**。11.0秒のリング中心は **(446, 489)**（bbox 427–464 × 470–508）。ドラゴンを回してもリングは口先に付いて回る |
| 12〜17秒 | 向き回転・ピンチ・長押し移動も動作（Build 35 の修正は効いている）。リングは常にモデル上に出続ける |

- リングの正体は `MagicScreen.swift` の `MagicParticles.draw` 内
  `if showAnchor && power<=0.025 { ... }` のカスタム3D分岐：
  ハロー `18+pulse*3`、白リング `24×24`（lineWidth 2.5）、中心ドット 5pt `RGB(1, 0.82, 0.35)`。
  カスタム画像分岐は `16×16` の白ヘアラインリング。
- プレビューの `Canvas` は `showAnchor:!capture.media.busy` を渡していたため、**通常表示・👀・録画中の画面**すべてにリングが出ていた（エンコード用の撮影 `draw` は既に `showAnchor` 既定 false で映っていなかったが、画面には映っていた）。

## 修正（No.052・LIVE キャンバスのみ最小差分）

- `MagicParticles.draw` から**口マーカーの描画ブロックを丸ごと削除**
  - 取り込み3D：白リング＋黄色ドット＋脈動ハロー
  - 取り込み画像：16pt 白ヘアラインリング
  - 一緒に、リングのためだけにあった `showAnchor` 引数（`draw` の既定引数・プレビュー `Canvas` の指定）と、
    `@State private var customMouthPoint`（リング描画だけが読んでいた毎tick投影の保持）を撤去。
- **口アンカー機能そのものは不変（1行も触っていない）**：
  - `step` の毎tick投影 `let customSource: CGPoint? = custom3D ? stage.mouthPoint() : nil`（`stage.mouthPoint()` 呼び出しは1回/tickのまま）— 発射開始位置と `sourceReady` が使用。
  - 取り込み3Dの**表面タップで口位置を指定**（`stage.customAnchor(at:)` → `customXYZ=anchor`、`onEnded` そのまま）。
  - 取り込み画像のドラッグで口位置指定（`CustomImageLayout.uv` → `customAnchor`、そのまま）。
  - 取り込み時の自動口アンカー（`mesh.mouthAnchor ?? anchor`）、`customMouthRay()` / `CustomMouthAim` / `FireNozzle.push` の口先発射（Build 35）もそのまま。
- **通常・👀・撮影中（プレビュー／写真／動画フレーム）のすべて**が同じ1つの `draw(...)` を通るため、
  どのモードでも丸は一切描かれない（リングを描くコードは iOS ソース全体から消滅）。

### 先祖返りゼロ（触っていないもの）

No.040–051（透明背景・内蔵同一ライト・白飛び防止・キャッシュ軽量化・最小0.55秒読込メーター・再adopt消失根治・パネル上側配置・1本指ドラッグ回転・ピンチ拡大縮小（足元基準）・0.40秒長押し移動・表面タップ口指定・口先外向きレイ＋口先ノズル・40%透過パネル・👀40ptボタン・自動3/5秒・全6魔法サイズ・`🌐 言語 (Language)`）。既存契約は意図的更新（下記）以外すべて不変。

## 検証

| 種別 | 結果 |
|---|---|
| 全 iOS Swift `swiftc -parse`（33ファイル） | **エラー 0** |
| 新規 `tests/no052_build36_contract.py` | **17/17 PASS** |
| `bash tests/run-no007.sh` | **EXIT 0**（673 PASS 行・FAIL 0。No.052 17/17・No.051 20/20・No.050 23/23・No.049 27/27・No.048 25/25・No.047 21/21・No.046 24/24・No.045 28/28・No.044 31/31・No.041 22/22・No.040 19/19・No.039 20/20・No.038 26/26・No.037 25/25・No.029 50/50） |
| `bash tests/run-no022.sh` | **EXIT 0**（ALL PARITY CHECKS PASSED・ソース契約すべて PASS） |
| 契約テストの意図的更新 | ビルド番号 35→36（No.041/044/045/046/047/048/049/050/051 の version-bump 行のみ）。リング撤去に伴い、No.048 の `customMouthPoint` 保持アサートと No.049 のリング存在アサートを No.052 の撤去チェックへ差し替え（他の行は不変） |
| ASC（App ID `6844052754`）ビルド一覧 | 最新は **35 VALID**（20:01 JST）。**36 は未使用**を確認 |

ログ：`/workspace/ar-magic-build36-work/run-no007-build36.log`・`run-no022-build36.log`

## 発火記録

- Run: https://github.com/signlinkjp/blow-magic/actions/runs/51777330522 (`fix/magic-mouth-042` head `6f83b63`, conclusion **success** — Archive / Export IPA / Upload to TestFlight すべて success、20:28:13 JST 完了)
- ディスパッチ: `signing=manual`, `upload=yes`, `internal_beta=no`, `marketing_version=1.0.3`, `build_number=36`, ref `fix/magic-mouth-042`（1回のみ・event workflow_dispatch）
- ASC（App ID `6844052754`）: **1.0.3 (Build 36) VALID**（build id `86f3284c-8c0d-4fb5-b270-7151a2daef5e`, uploaded 2026-12-25T03:28:50-08:00 = 20:28:50 JST）。バージョン紐付け・審査提出は未実施。

## 実機で確認してほしいこと（Build 36 到着後）

1. 通常表示・👀・録画中のどれでも、**キャラクター上に丸（リング・ドット・ハロー）が出ない**。
2. 取り込み3Dは**表面を軽くタップ**すると口位置がそこに移り、「魔法を放つ」で**その位置から**炎が出る（リングは出ない）。
3. 1本指ドラッグ回転・ピンチ拡大縮小・0.40秒長押し移動・自動口アンカー・口先からの発射は Build 35 のまま。
4. 写真・動画の保存結果にも丸は映り込まない。
