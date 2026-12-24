# AR MAGIC!! No.040 — ARの炎が画面いっぱいになる問題の修正（炎の被覆ガード）

2026-12-24 / ブランチ `feat/vfx-max-power-slider`（基点 `dbf6bac` = 1.0.3 (Build 23)）
**ASC変更・App Store審査提出は未実施（トモアキさん確認後に Build 24 発火）。**

## 指示（原文・2026-12-24 21:56 添付の画面収録 `ScreenRecording_12-24-2026 21-52-57…mp4`）

> ARマジックあとひといきです。
> このモードの炎を使うと画面、目一杯炎だらけになるのを修正してくれれば、
> 審査提出後に自動公開して、大幅アップグレードとして出せます‼️

## 画面収録の分析（1fpsコンタクトシート＋点火前後10fps＋フル解像度フレーム）

- モード：**AR MAGIC（ヘッダー「〈 通常カメラ」＋「配置を戻す」＝ARモード）**、キャラ **🦖 T-REX（kind=2）**、
  設定値は「大きさ 0.95×／上下の向き 20°／左右の向き 57°」、迫力スライダーは既定の **MAX 200%**、
  炎の大きさは既定（T-Rex 標準 → `FlameStyle.scale = 1.80`）。
- 6.30s：T-REX の頭が見えている（口元は画面上端のあたり）。
- **6.37s（発射ボタンを押して約0.07〜0.13秒後）には、カメラ領域がほぼ全面白飛び**。
  6.43〜6.57s は白（白〜薄黄）で埋まり、T-REX の顔も背景も見えない。7.2s 以降も薄い白〜橙の膜が残る。
- 同じ収録内の他5魔法（泡＝薄紫の膜、花＝桃色、風、氷＝青白い筋、水）もMAXで大きいが、
  炎だけが **不透明な白〜橙の壁** になる。
- 参考：2026-12-23 23:48 の通常カメラ（LIVE MAGIC・1.0.2）の T-REX 炎（Large）は
  **口元から細い黄橙の炎の筋**（画面の1割程度）で、顔も背景もはっきり見えている。
  No.039 が目指した「通常モードの炎クオリティ」はこの見た目。

### 原因（4つの掛け算＋加算グロー）

AR の炎リグは `content`（拡大率 `0.45 × 0.95 × 1.35 = 0.577`）の子で、**口元はレンズから約1m**
（アンカー 1.52m、モデルが手前へ約0.65m）。その距離で

| 要因 | Build 23 の値 | 効果 |
| --- | --- | --- |
| ① 炎の大きさゲイン | `迫力 size 2.00 × FlameStyle T-Rex 1.80 = 3.60` | 炎スプライトの実寸 0.083m → **0.30m**（レンズ前1mで画面高の13%、0.5mでは26%） |
| ② `halo` 加算グロー | `60/s × 0.45s = 43個`（MAXで1.6倍密度）、サイズ `flame比 1.4×`、不透明度 `0.54` | 加算で重なり **画面全体を飽和** |
| ③ 飛行距離 | `velocity 3.0 × speedScale 1.15 = 3.45 local/s`（= 2.0 m/s）、`damping 0.35` | 寿命0.62sで **約1.1m 飛び、レンズを突き抜ける**（粒子がカメラ平面上で巨大化） |
| ④ 炎の不透明度カーブ | `[0.95, 0.85, 0.55, 0]`（f=0.35/0.72でまだ 85%/55%） | 古い粒子も明るいまま残り、**約90枚が白く積み上がる**。LIVE は `pow(a,2.6)·0.86+0.06a`（f=0.25で0.45、f=0.5で0.17）と早く消える |
| ⑤ 炎の色 | colorRamp が白始まり `[白, (1,.93,.82), …]` | 加算で G/B も飽和して **白** に転ぶ |

## 変更内容（iOS AR の炎のみ。LIVE・他5魔法・Android は不変）

### 1) `MagicVfxCore.swift` — 炎の被覆ガード `fireLayerGain`

- 炎の `flame` / `halo` だけに掛かる **上限付きの合成ゲイン**（単調性は維持）：

  ```
  gain_flame = min(1.70, (1 + 0.30·(迫力−1)) × (1 + 0.30·(炎の大きさ−1)))
  gain_halo  = 0.60 × gain_flame
  ```
  - MAX 200% + T-Rex 標準：`1.30 × 1.24 = 1.612`（Build 23: 3.60 → **0.45倍**）
  - MAX 200% + T-Rex 大：`1.82 → 1.70` にクランプ／ドラゴン MAX：`1.30`／標準ドラゴン：`1.00`
  - 50%〜200%、小/標準/大で単調に変化（迫力の差は密度1.6倍・広がり1.35倍・速さ1.15倍も併用）。
  - 他レイヤー（core/smoke/sparks）と他5魔法は `1` を返す（不変）。
- `halo` レイヤー：`birthRate 60 → 36`、`lifeSpan 0.45 → 0.42`（MAXで24個、Build 23 は43個）。
  MAX の炎の定常粒子数 **242**（≤ `liveCap 280`）。
- `fireHaloOpacity = 0.60`：AR の halo 不透明度は LIVE の a² フェード `[0.54, 0.23, 0.04, 0]` × 0.60。

### 2) `ARMagicVfx.swift` — 炎の4層チューニング

- `applyScale`：`let gain = MagicVfxCore.fireLayerGain(effect: item.effect, name: item.layer.name, scale: raw, flame: flame)`
- **flame**：`opacityCurve [0.92, 0.45, 0.17, 0.04, 0]` / times `[0, 0.25, 0.5, 0.75, 1]`
  ＝ LIVE キャンバスの `pow(a,2.6)·0.86+0.06·a` と同じ早いフェード。
  colorRamp を暖色寄りに `[ (1.0,0.86,0.52), (1.0,0.70,0.28), (0.88,0.40,0.14), (0.50,0.20,0.12) ]`（黄→橙→赤）。
  `velocity 3.0 → 2.4`、`damping 0.35 → 0.62`（飛行距離 1.11m → **0.71m**、レンズ手前で止まる）。
- **halo**：`life 0.58 → 0.42`、`opacityCurve [0.32, 0.14, 0.024, 0]`、`velocity 2.4 / damping 0.62`。
- **core**：`velocity 2.2 → 2.0 / damping 0.5 → 0.8`（口元に留まる）。
- **smoke**：`velocity 1.8 → 1.5 / damping 0.45 → 0.9`（炎の後ろに留まる）。
- **sparks**・風/泡/氷/水/花のスペックは不変。LIVE（`MagicScreen.swift`）も不変。

### 3) プレビュー（デスクトップ投影・実機描画ではない）

`tools/lab/ar_fire_guard_preview.py` が同じ数式（層テーブル・スペック・カーブ・手続き型テクスチャ・
`frontDistance 1.05 / frontDrop 1.10 / presence 1.35 / 大きさ0.95 / ピッチ20° / MAX 200% / T-Rex 1.80`）を
縦向き 588×1280・垂直FOV 64° の透視投影で再現。出力は `downloads/ar-magic-vfx-fire-guard/`
（`downloads/` は .gitignore のためローカルのみ）。

| 指標（ピーク時） | Before (Build 23) | After (Build 24) | 変化 |
| --- | --- | --- | --- |
| 明るく覆われた面積（加算輝度≥0.50） | 39.1% | 9.2% | **−76%** |
| 白飛び面積（≥0.97） | 29.4% | 5.9% | **−80%** |
| 平均加算輝度 | 1.213 | 0.202 | −83% |
| 炎ゲイン（MAX + T-Rex 標準） | 3.60 | 1.612 | 0.45× |
| halo ゲイン | 1.80 | 0.967 | 0.54× |

After は「口元から伸びる黄橙の炎の舌（白黄の芯＋橙の縁）」で、T-REX の頭と背景が見える。

## 検証

- `swiftc -parse`：全33ファイル 0エラー（`ios/BlowMagic/*.swift` 33本）。
- `bash tests/run-no007.sh` **全PASS**（`VFX core Swift 36566 PASS`／No.040契約 18/18／No.039 20/20／
  No.037 25/25／No.038 26/26／他既存すべて PASS）。生成物 `tests/no007-performance.txt` 等は revert。
- 新規テスト：`tests/vfx/main.swift`（No.040 ガード値・クランプ・単調性・halo・他層/他魔法の非影響）、
  `tests/no040_ar_fire_guard_contract.py`（配線・スペック値・LIVE/他5魔法の不変・プレビュー）。
- 既存契約の更新：`tests/no037_vfx_contract.py`（炎の色ランプ・smoke damping）、
  `tests/no039_ar_parity_contract.py`（ゲイン呼び出し・halo層 36/0.42・halo不透明度 0.32/0.14/0.024）。

## CI / TestFlight（2026-12-24 22:22 JST）

- コミット `1643af5`（`feat/vfx-max-power-slider`／`1.0.3 (Build 24)`）。
- `gh workflow run ios-testflight.yml -R signlinkjp/blow-magic --ref feat/vfx-max-power-slider -f signing=manual -f upload=yes -f internal_beta=no -f marketing_version=1.0.3 -f build_number=24`
  → **Run 51593814960** https://github.com/signlinkjp/blow-magic/actions/runs/51593814960 **success**
  （ログ `bundle=jp.signlink.BlowMagic version=1.0.3 build=24`、`No errors, 2 warnings, uploading archive`）。
- ASC実測：Build 24 = `c0b9cf69-710c-428e-a499-ffd89b075773` / `processingState: VALID` / uploaded `2026-12-24T05:27:57-08:00`（22:27:57 JST）/ preReleaseVersion `1.0.3`。
  発火前の確認：最新は Build 23（`80db2218-…`, VALID）、24 は未使用。App Store 版は `1.0.2` が `READY_FOR_SALE`（`1.0.3` の App Store バージョンは未作成＝未提出）。
- **App Store 審査提出は未実行**（実機OKまたは即提出の合図待ち）。

## 未検証・注意

- **実機未検証**：SceneKit の実描画（スプライト実寸の絶対値は `isLocal` のスケール依存を含む）は
  TestFlight Build 24 で確認。プレビューは相対比較のためのデスクトップ投影。
- LIVE（通常カメラ）の炎は 1.0.2 のまま不変（参考録画のクオリティ）。LIVE の MAX 200% は今回未変更。
- App Store 審査提出・What's New は Build 24 の実機OK後に実施。
