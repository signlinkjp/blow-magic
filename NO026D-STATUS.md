# BLOW MAGIC!! No.026-D — 全6魔法の高精細仕上げ・PBR/接地影・AR高精細モデルの配布版統合

基点: `feat/blow-magic-no026-quality-balance`（`829f38d`、チャッピー No.026-C）。このブランチは
`feat/blow-magic-quality-boost`（No.025-B、`d011ccf`）の直系の続きなので、統合は fast-forward で
競合なし。`main` へのマージと TestFlight 発火は行っていない。

## 何を変えたか

### 1. 全6魔法の描画（出荷される SwiftUI Canvas / Android Canvas）

両OSに同じ数値を書き、`tests/no026d_contract.py` が一致を強制する。

| 魔法 | No.026-D の内容 |
|---|---|
| 🌪️ 風 | 息の速さで帯の長さが伸びる（`len=r*(2.05+0.85*speed)`、`speed=|vx|/240` を0.45〜1.5に制限）。3本の帯は両端が透明に消えるグラデーション＋ごく薄い外殻、さらに1本の長い尾（`len*1.55`）で流れる方向を出す。 |
| 🫧 泡 | 本体の塗りを 0.30→0.15 に下げ、膜の内側にレンズ弧（半径0.62r）と底のコースティックを追加。縁は 0.10r→0.085r と細く、発光係数は 0.13→0.09。 |
| 🔥 炎 | 発光係数 0.44→0.54、グロー半径 `(2.15+f*2.3)*flame`。T-REX の1.80倍は炎の本体・グロー・着火コーンすべてに掛かり、他の5魔法の着火位置は拡大しない（No.026-B の規則を維持）。根元にキャッシュ済みグローによる熱いフレアを追加し、火柱が口元から浮かないようにした。 |
| 🧊 氷 | 六角の半透明ファセット（0.46r）を下地に敷き、6本の光条・磨かれた光沢線（`sin(age*3.1+seed)` で明滅）・瞬く星（`sin(age*3.4+seed*1.7)`）を重ねた。 |
| 💧 水 | 落下速度で雫が伸びる（`abs(vy)/1100`、幅 `0.95-0.16*stretch`、高さ `1+0.40*stretch`）。本体の不透明度を下げ、先端のリム光と底のコースティックで液体感を出す。発光係数 0.15→0.09。 |
| 🌸 花 | 花びらの片面を折り返す陰影（`quadTo(w*0.95, 0, 0, -r*0.64)`）と縁の暗色（`153,10,56`）、2本目の脈を追加。回転は従来どおり年齢で変化。 |

着火点の光（口元のオーブ）も素材別にした: 炎0.55 / 氷0.40 / 風0.30 / 泡・水0.24 / 花0.30。

GPUプレビュー用の共通シェーダー（`tools/lab/magic_shader.py` → Metal/AGSL/GLES3 の3コピー）にも
同じ方向の調整（風の先端、泡の内弧とコースティック、炎の根元フレア、氷のファセットと光沢、水の
コースティック、花の折り目と縁）を入れて再生成した。出荷経路は Canvas 側。

### 2. 恐竜・ドラゴンの PBR 質感と接地影

- **iOS（SceneKit）**: 環境マップ強度 1.35→1.45、キーライト 1750→1950、リム 700→820、下からの
  バウンス 260→320、アンビエント 190→175、SSAO 0.6→0.72、ブルーム 0.42→0.38。
- **Android（Filament）**: キー 96,000→108,000、リム 34,000→40,000、下からのバウンスライトを新設
  （14,000、色 `0.92,0.74,0.58`）、間接光 22,000→24,000。
- **接地影**: iOS は 1枚のテクスチャに「濃い芯（0.40）＋広い靄（0.26）」の2ローブを焼き、平面を
  1.5m 四方→1.85×1.35m の楕円に。Android は 2D 層の影を二層（`0x33000000` の広い靄＋
  `0x4D000000` の芯）にし、持ち込み3D（`stageKind==99`）にも同じ影を付けた。ソフトウェア代替
  クリーチャーの影も同じ二層に揃えた。

### 3. AR高精細3Dの配布版統合（iOS）

`ARPlacement.swift` の高精細スキンドPBRモデル（`CreatureStageController(worldMode:true)`）は
`#if DEBUG || BLOWMAGIC_INTERNAL_METRICS` の中にあり、配布版では手続き的メッシュしか出なかった。
このガードを外し、Release でも読み込む。**安全フォールバックは維持**: モデルが無い / 顎と頭の
ボーンが測れない / ビューが無い場合は `worldCreature==nil` のまま手続きメッシュを描き、
`AR_WORLD_CREATURE fallback reason=model|rig|no-view` を NSLog に出す（成功時は
`AR_WORLD_CREATURE ok`）。開発メトリクス（`ARDevMetrics`）だけは従来どおり
`#if DEBUG || BLOWMAGIC_INTERNAL_METRICS`。AR の環境光も 1.1→1.25 に揃えた。

## 検証（ローカル）

- `python3 tests/no026d_contract.py` — 22/22 PASS（両OSの6魔法の数値一致、PBR値、接地影、
  ARのリリース経路とフォールバック、シェーダー3コピー同期、描画スクリプトの6魔法スイープ）
- `python3 tests/no026d_audio.py` — 6魔法×3キャラ状態（なし/ドラゴン/T-REX）×101段階の息
  = **1,818通り**で、同時発音のピークが 1.0 を超えないこと（最悪値は風/炎＋ループ＋鳴き声の
  1.000）。実機の聴感・音割れは未検証。
- `bash tests/run-no025b.sh` — 持ち込み3D（fixture生成・Swift/Kotlin 同一判定・理由コード・
  30MB上限・1スロット保存）を含め全 PASS、`no025b_contract` 19/19、12言語 183文言。
- `bash tests/run-no022.sh` — リグ数値・ステージ parities・既存契約すべて PASS。
- `bash tests/run-no023k.sh` — ARポリシー（Swift 14/14）、アイコン 35/35、シェーダー同期。
- Kotlin の描画ブロックは Android SDK 無しでも型検査できるよう、Paint/Canvas/Shader の
  スタブに対して単体コンパイル（構文・型エラーなし）。Swift は `swiftc -parse` で3ファイルを
  構文検査（UIKit/SwiftUI の型検査は CI のビルドで行う）。
- Mesa のソフトウェアGLで6魔法のシェーダー見本と炎サイズ表を再生成（`downloads/blow-magic-no026d/local`）。

## 実描画（CI）

Run **49045043796**（workflow_dispatch 1回、`headSha 992ec5f`）で android-render / ios-render とも
**success**。`.github/workflows/` は未編集。

- Android: `tools/lab/android-render.sh` に「6魔法を1つずつ起動して撮る」区間
  （`05-effect-0..5.png`）を追加し、**6魔法すべての実描画**を取得した。3Dはエミュレータの
  SwiftShader が起動約3秒で stall し、Filament からソフトウェア代替クリーチャーへ落ちる
  （`STAGE_FALLBACK render-stall`）ため、写っている恐竜は代替モデル。魔法は出荷2Dキャンバス。
- iOS: 撮影コマンドがワークフロー内に直書きのため6魔法の個別撮影は不可。炎キャスト（T-REX・
  ドラゴン）と立ち姿の3枚。カメラが無く背景が黒いので黒い接地影は写らない。
- スクショと比較シートは `downloads/blow-magic-no026d/`（README に読み方の注意あり）。
  `BLOW-MAGIC-No026D-six-magics-android.png` と
  `BLOW-MAGIC-No026D-before-after-ios.png` が目視用。

## 残り

- 実機での6魔法の見え方（特に泡の透明感・水の雫・花の陰影）と音量の聴感確認
- iOS AR の高精細モデルを配布版で実機確認（負荷・熱・メモリ）
- Android 実機での Filament ライティング（エミュレータでは3Dが代替に落ちて判断できない）
- 実機カメラ上での接地影の見え方（シミュレータは背景が黒く確認不能）
- iOS の6魔法個別スクショを撮るならワークフローへ1ステップ追加（要承認）
