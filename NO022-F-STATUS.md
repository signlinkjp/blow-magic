# No.022-F 本編3Dの枠収めとCI撮影パイプライン — 現在地

最終更新: 2026-12-12 / ブランチ `feat/blow-magic-no022f-framing-and-lab`（`9457ccb` から分岐）
**push・TestFlight発火は未実施。ユーザー承認後に push して `no022-lab.yml` を1回走らせる。**

## 結論

LIVE MAGIC の3Dキャラクターが、縦長スマホでも**翼・尻尾まで含めた全体が画面枠内に収まる**ように
なった。これまでは Fire Dragon の翼幅が画面幅の **183〜188%** で左右に切れ、T. rex も左端が
画面外（x = −74〜−225px）だった。カメラ距離と立ち位置を**画面の縦横比から解く共通ソルバ**に
変え、両OSが同じ数値を適用する。

| 画面 | 修正前（固定カメラ 4.2m・左寄せ） | 修正後（共通ソルバ） |
|---|---|---|
| T. rex 390×844 | 幅 65.4% / 高さ 42.5% / 左端 −74px（切れ） | 幅 85.0% / 高さ 54.4% / x 29〜361px |
| T. rex 1080×2400 | 幅 67.2% / 高さ 42.5% / 左端 −225px（切れ） | 幅 85.0% / 高さ 53.0% / x 81〜999px |
| Fire Dragon 390×844 | 幅 183.1% / 高さ 40.8%（両翼が切れ） | 幅 85.0% / 高さ 22.0% / x 29〜361px |
| Fire Dragon 1080×2400 | 幅 188.0% / 高さ 40.8%（両翼が切れ） | 幅 85.0% / 高さ 21.5% / x 81〜999px |
| 横向き 2400×1080 | — | T. rex 高さ 72.1%、Dragon 高さ 72.0%（高さで決まる） |

幅は「見える幅の85%以下」、高さは72%以下、水平は中央、縦は箱の中心を画面の55%に置く。
縦長画面では幅が、横長画面では高さが制約になるので、端末ごとの表を持たずに全画面形状へ追従する。
口元ソケットの投影（魔法の出る位置）は同じ行列から出るので、新しい距離・位置に自動で追従する。

## 実装

### 1. 共通フレーミングソルバ（両OS同一の数値）

`CreatureStageCore.kt` / `CreatureStageCore.swift`

- `Bounds`（モデル空間の min/max）と `Framing`（解いたカメラ・配置・画面占有率・`fits`）を追加。
- `framing(bounds:camera:frame:width:height:)` が、正規化（高さ1）→ 8隅の投影 → 距離の反復（10回・
  許容1e-4）→ 水平中央寄せ → 縦位置合わせを2巡し、`MAX_WIDTH_FRACTION = 0.85`、
  `MAX_HEIGHT_FRACTION = 0.72`、`CENTER_Y_FRACTION = 0.55`、`TOP_MIN_FRACTION = 0.06`、
  `BOTTOM_MAX_FRACTION = 0.88`、距離 1.6〜20m の範囲で解く。GPU不要の純粋な算術。
- `Frame.offsetX` の既定を `-0.45`（固定の左寄せ）から `0`（ソルバが決める）へ変更。
- カメラの基準値（ヨー22°・ピッチ8°・42°・注視点0.54）はそのまま。距離だけが画面ごとに決まる。

`CreatureStageView.kt`（Android）/ `CreatureStage.swift`（iOS）

- 読み込み時にモデルの実バウンズを取り、`framing` の結果を `rootMatrix(frame) × 正規化行列` として
  ルートへ適用。カメラ距離も解決値を使う。ビューポートが変わったときだけ再計算し、毎フレームは
  キャッシュを使回す（描画ループに追加の計算は無い）。
- Android: `asset.boundingBox`（ノード変換込み）→ `Bounds.centred(...)`。
- iOS: `pose.boundsMin/Max` → `Bounds.of(...)`。カメラは `resolved.camera` から配置し、
  口元アンカーの投影も同じカメラで行う（SceneKitのカメラと数値が一致）。

### 2. iOSの頂点バウンズをノード変換込みに

`CreatureLabPose.computeBounds()` は、これまでメッシュの**ローカル座標**をそのまま読んでいた。
T. rex の眼球・角膜メッシュは独自のスケールと回転を持つため、Android（Filament の
`asset.boundingBox`）と **約2%（高さ 0.4237 対 0.4158）ずれ**、接地線も 0.0078 下がっていた。
各ノードのワールド行列を掛けてから min/max を取るように変更し、両OSが同じ箱で正規化する。
逆バインド行列の向き（`9457ccb` の素コピー）は変更していない。

### 3. 起動インテントとドロップダウンの同期（Android）

`MainActivity.kt` の `--es stage trex|dragon` 起動時に、`3D合成` スイッチだけでなく
`modelChoice`（「🐉 ドラゴン」「🦖 恐竜」）の選択位置も合わせる（`setSelection(totalStage-1, false)`）。
非PROビルドのように項目が無い場合は選択を変えない。

### 4. CI撮影パイプラインの安定化（`.github/workflows/no022-lab.yml`）

- **iOS**: 起動前に `simctl privacy grant microphone`（camera は対応していれば。失敗は無視）で
  権限ダイアログを出さない。`simctl launch` は3回までリトライし、`set +e` で途中終了しない。
  成否にかかわらず `log show`（アプリログ）をアーティファクトへ保存。
- **Android**: 起動直後に `am force-stop com.google.android.apps.nexuslauncher` と `input keyevent 4`
  で「Pixel Launcher isn't responding」ANRダイアログを消す。`am start -W` は3回までリトライ。
  `screenrecord` は**バックグラウンド起動 → `pkill -INT screenrecord` → `adb pull`**、解像度・
  ビットレートを `--size 540x1200 --bit-rate 2000000` に落としてエミュレータ落ちを避ける。
  `logcat -d`、最終画面、`dumpsys window windows` を必ず保存。
- **検証ゲート**: `tools/lab/verify_captures.py`（新規）で「PNGが存在し、復号でき、単色ベタ塗りでない
  （輝度標準偏差 ≥ 1.5・色数 ≥ 16、短辺300px以上）」「MP4が実体のあるファイル」を確認。
  存在だけの `test -s` は廃止。両ジョブに `pillow` を追加。
- 新ブランチでも承認後の push で起動できるよう、`push.branches` に本ブランチを追加。

## ローカル検証（全PASS）

| 検査 | 結果 |
|---|---|
| `tests/no022b_contract.py`（ソース契約、フレーミング配線6件を追加） | 39 PASS |
| `tests/edition_contract.py` / `home_settings_contract.py` / `ar_capture_contract.py` | 10 / 10 / 12 PASS |
| `tests/performance_contract.py` / `dev_metrics_contract.py` | 23 PASS / PASS |
| `tests/localization_contract.py`（12言語・新規文言なし） | 141メッセージ×12言語 PASS |
| `tests/no022c_bmc.py`（T. rex 84・Dragon 55 ジョイント） | PASS（要 `convert_model.py`） |
| `tests/CreatureStageTest.kt`（Kotlin、フレーミング単体テスト追加） | 118/118 PASS、`stage-digest=48724.648`（従来と同一） |
| `tools/lab/check_stage_parity.py`（定数・ダイジェスト） | ALL PASS |
| YAML解析・`bash -n`（両ジョブの全スクリプト） | PASS |
| `git diff --check` | PASS |

未検証（この環境に無いもの）: macOSでの `xcodebuild` とSwiftの型検査（Swift 6.0.3 frontend の
`-parse` は全ファイル通過）、AndroidのGradleビルド、実機・シミュレータ・エミュレータの実描画、
顔・材質・顎の見た目、FPS・発熱。**絵の良否は人が確認する必要がある。**

## 承認後にやること

1. このブランチを push（`no022-lab.yml` の変更を含むため、push で両OSのジョブが1回起動する）。
2. アーティファクト `BLOW-MAGIC-No022B-Android-render` / `-iOS-render` の
   `01-stage-trex.png`（立ち姿）、`02-stage-trex-cast.png` / `.mp4`（息で顎が開き魔法が出る）、
   `03-stage-dragon-cast.png`（ドラゴンが翼まで収まっているか）を確認。
3. 枠の収まり・頭の位置・接地影・口元の魔法の出位置を人が判定し、必要なら
   `MAX_WIDTH_FRACTION` / `CENTER_Y_FRACTION` の数値だけを調整して再撮影する。

## 実描画の結果（2026-12-12）

`no022-lab.yml` を1回走らせ、両OSのスクリーンショットを取得した。使用ブランチ
`feat/blow-magic-no022f-framing-and-lab`（最終 `7765713`）。

### iOS: 成功（枠収めを目視で確認）

Run `48881168320` の `ios-render` が success、`tools/lab/verify_captures.py` は 4/4 PASS
（`01-stage-trex.png` / `02-stage-trex-cast.png` / `03-stage-dragon-cast.png` は 1206×2622、
`02-stage-trex-cast.mp4` は実体あるMP4）。

- **ドラゴン**: 左右の翼端がともに画面内に収まり、左右に約8%ずつの余白。022-F 前の
  「翼幅183〜188%で左右が切れる」状態は解消している（`03-stage-dragon-cast.png`）。
- **T. rex**: 頭〜脚が枠内、幅は画面の約85%（仕様の `MAX_WIDTH_FRACTION = 0.85` どおり）。
  録画の9秒付近ではキャスト動作で前に踏み込み、頭部左端がわずかに画面外へ出る
  （枠計算は静止姿勢基準。気になる場合はキャスト時のルート移動量の話）。
- 黒背景と「カメラ利用不可」表示はシミュレータにカメラが無いためで、3D合成自体は実描画。
- 作業中の落とし穴: 022-E/F で Bundle ID が `jp.signlink.BlowMagic` に変わったのに
  ラボが旧 `jp.signlink.blowmagic.prototype` を起動していて、`FBSOpenApplicationServiceErrorDomain 4`
  で1枚も撮れなかった。ワークフローはビルドした Info.plist から ID を読む形にしてある。

### Android: ジョブとゲートは PASS、ただし3D層が絵に出ない（未達）

Run `48881168320` の `android-render` は success、5枚のPNGが3/3ゲートを PASS。しかし絵は
**LIVE MAGIC のUI＋2Dの魔法（泡）＋エミュレータの壊れたカメラ映像**で、Filament の
3Dキャラクターが写らない。

- アプリ側ログに `FrameEvents: updateAcquireFence: Did not find frame` が各ステージで
  16〜52回。Filament の `TextureView` が SurfaceFlinger にフレームを渡せておらず、
  透明なまま（下のカメラ映像が見える）＝3D層だけが合成されていない。
- Filament 自体は起動している（`OpenGL ES 3.0 (SwiftShader 4.0.0.1)`、feature level 1、
  エラーなし）。同じ画面で UI と2D魔法は正常描画。アプリのクラッシュではない。
- ランチャーを `pm disable-user` すると FallbackHome（「Pixel is starting…」）が前面に出て
  状況が悪化したので、ANR ダイアログは `uiautomator` でボタンをタップして消す方式に変更した。
- 撮影スクリプトは `tools/lab/android-render.sh` に分離した（`android-emulator-runner` は
  `script:` を1行ずつ別シェルで実行するため、変数・関数をインラインで書くと落ちる）。
  今後 Android 側の撮影を直すのにワークフローの貼り替えは不要。

**Android の実描画確認は未達**。次に試す価値がある順:
1. 実機で確認する（アーティファクト同梱の `BlowMagic-No022B-debug.apk`、署名なしdebug）。
2. エミュレータの GPU 指定を変える（`emulator-options` の `-gpu swiftshader_indirect` →
   `guest` / `swiftshader`）。ワークフロー1行の変更なので要承認。
3. アプリ側に「ステージのビットマップをPNGで書き出す」デバッグ項目を足す（ただし
   スナップショットも同じ `TextureView` のバッファを読むため、効く保証はない）。
