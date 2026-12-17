# BLOW MAGIC!! No.029 — カメラ・保存・口の向き・持ち込み3Dの出荷ブロッカー

2026-12-17 / ブランチ `no028-camera-dragon-quality`（基点 `c79e031` = No.028-D）
**TestFlight 発火・main マージはしていない。**

トモアキさんの実機画面収録（`ScreenRecording_12-17-2026 20-31-45`、48秒）と 12-17 21:04 の指示:

> ・カメラの正常稼働 / ・魔法の正常稼働 / ・データファイル読み込み後の画面内不具合なく実装 /
> ・アプリによるカメラ、動画の保存 — 以上が整って初めて出荷出来る

動画から確認した現象:

| 時刻 | 画面 |
| --- | --- |
| 0–21秒 | AR MAGIC で配置・録画（●録画中）。この間も MediaControls に「カメラ映像を取得できません」 |
| 27秒 | 録画停止 → 「写真ライブラリへの追加許可が必要です」（許可ダイアログは出ていない） |
| 30秒 | LIVE MAGIC（インカメ）「カメラ準備中」＋ 同じフレームで停止 |
| 33–39秒 | 「カメラ切替中」＋「カメラ映像を取得できません」のままフレーム固定 |

---

## 1. カメラが止まる（最重要）

### 原因（ファイル・関数）

`Capture.swift` の旧実装に、**止まったまま戻れない経路が2つ**あった。

1. **所有権の競合** — `MagicScreen.onDismiss` が `capture.start()` を呼び、同じ瞬間に
   `ARPlacementScreen.onDisappear` が `capture.stop()` を呼んでいた。`start()` は
   `guard !isActive else { return }` で「すでに active」なら何もしない設計だったため、
   stop が後から来ると active=false・セッション停止・再開要求なし、で固定。
   その後のカメラ切替は `switchCamera()` の `if isActive { requestCamera() }` が偽になり
   「カメラ切替中」を出したまま何も起きない — 動画 30秒→33秒の並びと一致。
2. **interruption のラッチ** — `AVCaptureSessionWasInterrupted` で `interrupted = true` にし、
   解除は `AVCaptureSessionInterruptionEnded` だけ。AR（自前 ARSession）や他アプリが
   カメラを握っている間、iOS はこの通知を必ずは出すとは限らず、`heartbeat()` は
   `interrupted` の間は復帰処理を丸ごとスキップしていた。よって「カメラ準備中／切替中」で永久停止。

加えて、`cameraStatus` を消していたのが `AVCaptureSessionDidStartRunning`（= isRunning になった
だけ）だったため、**実際にはフレームが来ていないのに「準備完了」に見える**状態も作れた。

### 直したこと

新規 `ios/BlowMagic/CameraRecovery.swift`（AVFoundation 非依存の純粋な状態機械）に判断を集約:

- 入力は「画面が欲しいモード（off / audioOnly / live）」と「セッションが running か」と
  「最後のフレーム時刻」だけ。出力は `none / stop / start / restart / rebuild / wait` の1つ。
- **interruption はタイムスタンプ＋猶予**（`grace(reason:)`: ビデオ使用中 1.6秒、音声 0.5秒、
  その他 1.2秒）。猶予を過ぎたら通知が来なくても再試行する。
- 無音 1.0秒（初回フレームは 1.8秒）で `restart`、バックオフ 0.30→0.60→1.20→2.40秒、
  4回失敗で `rebuild`。
- `Capture.swift`:
  - `desiredMode` を1か所（`setMode`）だけが決める。`start()` は
    `if isActive && desired == .live { return }` で、止まっていれば必ず要求し直す。
  - `rebuildSession()` は旧セッションを空にしてから **新しい `AVCaptureSession` に差し替え**、
    `previewSession`（新規 @Published）として公開。`CameraPreview.updateUIView` が
    `view.preview.session !== session` を見て貼り替える。
  - セッション監視（interrupted / ended / runtime error / didStartRunning）は
    セッション差し替えのたびに貼り直す（`installSessionObservers`）。
  - 「準備完了」を消すのは **実フレームが来たとき**（`statusReady`）。
  - 監視タイマーは 1秒ごとに `heartbeat()→reconcile()` をセッションキューで実行。
    セッションAPIはすべてこのキューだけ（main からは触らない）。
  - `MagicScreen` の AR 復帰は `capture.resumeAfterAR()` に変更。AR 終了から
    **0.55秒後**（`CameraRecovery.arHandoff`）に起動し、`AVCaptureSessionWasInterrupted`
    の理由が「ビデオ使用中」なら 1.6秒猶予してから再試行する。
  - `ARPlacementScreen` は共有 `Capture` を stop しない（戻るボタン・onDisappear から削除）。
    バックグラウンド時のみ停止し、復帰で `startAudioOnly()`。
  - `MediaControls` は「カメラ映像を取得できません」ではなく `cameraNote`
    （「カメラを準備中」「カメラ切替中」etc）を出す。AR の未配置時は「床をタップして配置」。

## 2. 写真・動画が保存できない

### 原因

`MagicMedia.save()` が `PHPhotoLibrary.requestAuthorization(for: .addOnly)` を1回呼び、
`authorized/limited` 以外は自前の文言「写真ライブラリへの追加許可が必要です」を出して終了するだけだった。
- `.denied / .restricted`（過去に一度「許可しない」を選んだ端末はここで固定）から抜ける手段が
  アプリ内に無い（設定アプリへの導線なし）。
- `.readWrite`（フルアクセス）側が許可されていても見ていなかった。
- `Info.plist` に `NSPhotoLibraryUsageDescription` が無く、フルアクセスを扱う前提が欠けていた。
- 保存成功は小さな caption だけで、トーストが無い。
- 動画は保存前に実ファイルの存在を確認していなかった。

CI（simulator の media smoke）は `simctl privacy grant photos-add` 済みのため通っており、
**端末の許可状態だけが原因として残る**構造だった。

### 直したこと

- 新規 `ios/BlowMagic/PhotoSave.swift`: `PhotoAccess`（notDetermined/restricted/denied/
  authorized/limited）と `PhotoSave.step(addOnly:readWrite:)` → `requestAddOnly` /
  `requestReadWrite` / `write(level)` / `blocked`。
- `MagicMedia` は add-only を先に、ダメならフルアクセスを要求し、両方ダメなら
  `settingsHint` を立てる。`MediaControls` がアラートで
  **「写真の保存が許可されていません。設定アプリで許可してください。」＋「端末のアプリ設定を開く」**
  （`UIApplication.openSettingsURLString`）を出す。
- 成功時は画面上部にカプセルの**トースト「写真アプリに保存しました」**（2.6秒）＋ハプティクス。
- `NSPhotoLibraryUsageDescription` を `Info.plist` に追加（add-only キーは既存）。
- 保存失敗時は `NSLog` に `PHPhotoLibrary` のエラーを残す。
- どの結末でも `busy=false` に戻る（写真ボタン・録画ボタンが固まらない）。
- 12言語カタログに新文言を1件追加（Swift辞書・Kotlinリスト・catalog.json の3か所）。

## 3. インカメの魔法が一定方向

### 原因

`MagicScreen.MagicParticles.step` のインカメ分岐が
`vx = ランダム横、vy = -(speed+乱数)` だけで、**常に上向き**だった。Vision の口元座標は
「発射位置」にしか使っていなかった。

### 直したこと

- 新規 `ios/BlowMagic/MouthAimCore.swift`。向きは姿勢角の符号規約に頼らず、**顔のジオメトリ**から:
  - 鼻先は顔の最も手前の点なので、顔ボックスの中心からどちらへずれて投影されるかが
    そのままヨー（左右）とピッチ（上下）になる。
  - 口角2点を結ぶ線の角度がロール（首かしげ）。
  - デッドゾーン（±0.10 / ±0.08）、クランプ（下向き 0.8 = 約37°まで）、口角ロールは 0.55倍、
    指数平滑（時定数 0.16秒・最小ステップ 0.08）で 10Hz の顔パスでも暴れない。
- `Capture` の Vision パスで `nose` / `outerLips` から上の入力を組み、`MouthSample.direction`
  （画像座標の単位ベクトル。口の点と同じ座標系）として publish。
- `MagicParticles` は `direction` があれば `atan2` の角度＋±0.30rad の広がりで速度を作る。
  インカメで口を認識できていれば**口の向きに飛び**、顔が真っ直ぐなら従来どおり上へ。
  背面カメラの「口元へ飛ばす」挙動（flight）は不変。

## 4. データファイル読み込み後の画面内不具合

### 原因

`CustomImportRender.scene` は「プレビュー用」の画作り（カメラ z=4、親ノードを
-0.22 rad 傾け +0.45 rad ヨー、最長辺で 1.6 単位に正規化、原点中心、暗い背景）を作り、
`CreatureStageUIView.configure` はそれを**そのまま**ライブ画面に貼っていた。結果:

- 画面中央に浮き、下半分が操作パネルの裏に入る（UI重なり）
- 約13°傾き・26°よそ向きで立つ（向き）
- 接地影が無い（地面接地）
- 口アンカーがタップした面とずれる
- 撮影のたびに `sceneView.snapshot()` を**画面3倍スケール**で main thread 実行（記録中のカクつき）

### 直したこと

- 新規 `ios/BlowMagic/CustomStagePlacement.swift`: 高さ1ワールド単位に正規化し、
  足元を画面高の 66%、高さを 50%、幅92%・真横90°回転も収まるよう距離を後退、カメラは正対。
- `CreatureStageUIView`:
  - `adoptCustom()` で GLB シーンの**プレビュー用カメラ・傾いた親から mesh を外し**、
    自前の `custom-rig` ＋ `custom-stage-camera` に付け替え。背景は透明のまま。
  - `applyCustomStage()` が上記ソルバで配置。向きスライダーは**モデル中心**で回転。
  - 接地影（`CreatureStageLighting.shadowImage()`）を足元に追加。
  - `customSnapshot(size:)` は出力サイズ相当まで `contentScaleFactor` を落として撮り、戻す。
  - mesh の無いシーンは解放（`sceneView.scene=nil`）。
  - レイアウト変更（回転・サイズ変更）で配置を再計算。

---

## 検証

| 種別 | 結果 |
| --- | --- |
| `tests/no029`（Swift 純粋ロジック 64項目：カメラ復帰・保存権限マトリクス・口向き・配置） | 64/64 PASS（ローカル） |
| `tests/no029_contract.py`（ソース契約 44項目） | 44/44 PASS |
| `tests/no028_contract.py`（既存契約、No.029 の設計変更に合わせて2項目を更新） | 64/64 PASS |
| `tests/run-no007.sh`（既存の全ローカル回帰＋No.029） | 全 PASS（Swift/Kotlin/parity/AR/契約/12言語） |
| `tests/localization_contract.py` | 184文言 × 12言語 PASS |
| CI `no027-a2-verification.yml` Run **50053244257** | regression: 旧契約3項目の文言で fail（修正済み）／ android-render **success**（APK・単体テスト・実描画）／ ios-render **success**（simulator ビルド・5枚のスクショ・media smoke PASS・unsigned IPA ビルド） |
| CI 最終 Run **50057378062**（`0457e6a`） | **regression success / android-render success / ios-render success**。simulator の実描画で `04-stage-custom.png` に持ち込みGLBが新配置で描画、`03-stage-dragon-cast.png` は赤いドラゴン＋炎、media smoke（写真・動画の保存）PASS、unsigned IPA ビルド success |
| 実機（iPhone） | **未実施**。カメラ復帰・許可ダイアログ・インカメの向き・持ち込み3Dの見え方は実機でのみ判定できる |

## 追加で直したもの（検証中に見つかった実バグ）

- **起動できないカメラでの再構築ループ**: simulator のように「デバイスはあるが起動しない」環境では
  `AVCaptureSessionRuntimeError` が即座に返る。当初はそこで `rebuildSession()` を即実行していたため、
  新しいセッションを作り続けるループになっていた（CI の simulator で発覚）。runtime error は
  **6秒待ってから** watchdog に任せ、3秒以内の再構築は拒否するよう制限。
- **CI の持ち込み3D撮影が効いていなかった**: `-customGLB` の取り込みを `onAppear` 内で即実行して
  いたため、`-stage` の `creature` 変更による `onChange(of: creature)` のクリアと競合し、結果が
  捨てられていた（04-stage-custom.png が T-REX のまま＝従来から同じ）。1テンポ遅らせ、
  取り込みの成否を `CUSTOM_LAB` ログに出すようにした。

## 実機で確認してほしいこと（ビルド後）

1. AR MAGIC → 〈通常カメラ で「カメラ準備中」が数秒で消え、映像が戻る（インカメ・アウトカメ両方）
2. インカメで口を認識させ、顔を左右・上下に向けると魔法の飛ぶ向きが変わる
3. 写真→「許可」→ 「写真アプリに保存しました」のトースト、動画も同様
   （すでに「許可しない」になっている場合は、アラートの「端末のアプリ設定を開く」から写真を許可）
4. MY MAGIC CREATURE で GLB を読み込み、キャラがパネルの上に正対して立ち、足元に影があり、
   向きスライダーで中心回転する
