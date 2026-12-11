# No.022-B 本編統合 — 現在地

最終更新: 2026-12-08 / 基点ブランチ `feat/blow-magic-no022-renderer`（`main` は未変更）

## 結論

No.022-A の「ラボ（debug専用の試験画面）」を、**本編の LIVE MAGIC 画面そのもの**に統合した。

- Android: `MainActivity`（確認用カメラ＋魔法）に Filament の実描画ビュー `CreatureStageView` を
  カメラプレビューと 2D 魔法レイヤーの間に常駐させ、`3D合成` スイッチで実キャラクターを出す。
- iOS: `MagicScreen`（LIVE MAGIC）に SceneKit の `CreatureStageView` を同じ位置に入れた。
- どちらも **実マイクの息検知**（`AudioRecord` / `AVAudioEngine`）の出力がそのまま
  3D の顎・口内発射・翼/尻尾に届く。疑似入力は使っていない。
- 写真・動画は「カメラ → 3Dキャラ → 魔法」の3層で合成して保存する。

**まだ「絵」での確認は取れていない。** 実機・エミュレータ・シミュレータでの描画画像・動画・
カメラ合成・FPS/メモリ/発熱は未検証で、実描画を取るまで完成判定にしない（下記「未検証」）。
GitHub Actions は **1回も発火していない**（承認待ち）。

## 何が繋がったか

### 1. 共通の演技レイヤー（両OSで同じ数値）

`CreatureStageCore.kt` / `CreatureStageCore.swift`（新規・プラットフォーム非依存）

| 機能 | 中身 |
|---|---|
| 息 → 力 | `smoothPower`（立ち上がり 9/s、戻り 5.5/s、0.02 未満は 0）|
| 顎の独立開閉 | `CreatureLabRig.jawDegrees`（待機の呼吸 1.5±1.5°＋息で最大 40°/32°）|
| 魔法終了後の呼吸復帰 | `settle` が 1.35 秒で 1→0。顎は待機の呼吸へ戻る |
| 視線・顔追跡 | `aimDegrees`（画面内の相手の口元 → ヨー ±26°・ピッチ ±12°、3% の不感帯、追従は 7.5/s の減衰）|
| まばたき | `blinkCue`（4.3 秒周期・0.15 秒の閉眼＋2回に1回は 0.72 の追いまばたき。息が強い間は抑制）|
| 連動 | まばたきで頭 2.4° の沈み、翼 1.7°、尻尾 1.1° が同時に動く |
| 口内の発射点 | `mouthWorld`（上唇=頭ボーン空間・下唇=顎ボーン空間の実測中点）→ カメラ行列で画面座標へ |
| 配置 | `rootMatrix` / `viewMatrix` / `projectionMatrix` / `project`（カメラは 4.2m・42°・ヨー22°）|

ボーンの回転軸は、**読み込み時に「モデル空間の上・右」に相当するボーンローカル軸を実測**
（`inverseDirection`）してから回すので、エクスポート側のボーンの向きに依存しない。

### 2. Android（本編）

- `android/app/src/main/java/jp/signlink/blowmagic/CreatureStageView.kt`（新規・製品コード）
  - Filament 1.74 + gltfio。透明な TextureView（`clearColor` alpha=0 / `isOpaque=false`）で
    カメラプレビューの上に描く。PBR材質・テクスチャ・GPUスキニング・同梱の待機クリップ。
  - 毎フレーム: アニメ適用 → 前フレームの自作ボーン回転を戻す → 頭/首/顎/翼/尻尾/目に演技を適用 →
    口元ワールド座標を Filament の実際の projection×view で画面座標へ射影 → `MagicView` に渡す。
  - `snapshotBitmap(w,h)` は描いたフレームを Bitmap として返す（写真・動画の合成用）。
- `MainActivity.kt`
  - `3D合成` スイッチが **実3D** を出す（モデルが無いときは従来のソフトウェア描画へ自動フォールバック）。
  - `refreshPower()` → `stage.setPower()`（実マイク。`sfx.blocksMic()` の抑止もそのまま）
  - 顔検出の口元 → `stage.setAim()`、`MagicView` の発射点は `stageMouth()`（3Dの口）を使用。
  - `composite()` が「カメラ → 3D → 魔法」の順で重ねる（3D 層は撮影サイズへ `fillRect` で
  アスペクトフィル。ユニットテストあり）。接地影は 2D の楕円を足元の射影位置に描く。
- `android/app/build.gradle.kts`: Filament を `debugImplementation` → **`implementation`**、
  モデルGLBを `main` の assets に移動（debug限定を解除）。

### 3. iOS（本編）

- `ios/BlowMagic/CreatureStage.swift`（新規・製品コード）
  - `CreatureStageView`（UIViewRepresentable）＋ SceneKit。透明背景・影なしライト・
    ソフトな接地影プレーン・`CreatureStageCore` のカメラ。
  - `CreatureStageController` が息/狙いを受け、`CreatureLabPose` に `StageCue`（頭・首・まばたき・翼・尻尾）を渡す。
  - `mouthPoint()` は SceneKit の `projectPoint` で射影（描いたカメラと必ず一致）。
  - `snapshot(size:)` で 3D だけの画像を返し、`MagicScreen` が魔法レイヤーと重ねて `MagicMedia` に渡す。
- `ios/BlowMagic/CreatureLabPose.swift`: `StageCue` と、モデル空間の上/右に相当するボーン軸を追加。
- `ios/BlowMagic/MagicScreen.swift`: ステージビューを追加、息・狙い・発射点を接続、写真/動画の合成。
- `BlowMagicApp.swift`: ワークフロー用の起動引数 `-stage trex|dragon -stageCast` を追加（`#if DEBUG` 内）。
- `ios/BlowMagic.xcodeproj/project.pbxproj`: 新規2ファイルをターゲットへ追加（ID 24桁）。

### 4. 検証

```
bash tests/run-no022.sh      # 既存ラボ＋No.022-B ステージ＋パリティ＋契約
bash tests/run-no007.sh      # コア・同期・AR・性能・各契約（既存）
(cd android && gradle testDebugUnitTest)   # JUnit 18件
(cd android && gradle assembleDebug)       # APK 78,111,002 B
python3 tests/no022b_contract.py           # 33項目
python3 tools/lab/check_stage_parity.py    # 定数21＋演技ダイジェスト
```

結果: Kotlin 39/39・Swift 39/39、演技ダイジェスト 48724.648 / 48724.646、
JUnit 19（Rig 9＋ステージ 10）、既存契約すべて PASS。

注意: この作業環境は同時に走るプロセス数の上限に当たり、Gradle の `testDebugUnitTest` タスクが
「unable to create native thread」で落ちることがあった。同じテストを JUnit から直接実行すると
**19件すべて PASS**（`downloads/blow-magic-no022-b/test-results/junit-console.txt`）。
APK のビルド（`assembleDebug`）は成功している。CI ではそのまま `testDebugUnitTest` が走る。

## 未検証（合格扱いしていない）

1. **実描画の絵**: 実機・エミュレータ・シミュレータでのスクリーンショット／動画はゼロ。
2. **カメラ合成**: 3Dキャラとカメラ映像のアラインメント（位置・大きさ・透視）は目視未確認。
3. **写真・動画の合成経路**: ユニットテスト・契約テストのみ。実ファイルの見た目は未確認。
4. **実マイク→顎**: 数式と配線は検証済みだが、実際の息でどこまで開くかの体感・感度は未確認。
5. **FPS・メモリ・発熱・電池**: 未測定（エミュレータはソフトウェアGPUなので参考値にもならない）。
6. **まばたき**: モデルに瞼が無いため眼球メッシュの圧縮＋頭の沈みで代替。見え方は未確認。
7. **口内（歯間）の発射点**: 上唇・下唇の実測中点であり、歯の隙間そのものではない。
8. **APKサイズ**: 78.1MB（Filament と GLB 7.8MB を製品ビルドに含めたため）。
   リリース時のサイズは要判断（No.019 までの 77.2MB から +0.9MB、debugビルド）。
9. **iOS の型チェック**: Linux では SwiftUI/SceneKit を型検査できないため、構文検査のみ。
   実ビルドは CI か Xcode で確認が必要。
10. **AR MAGIC（`ARPlacementScreen`）側**: 今回は LIVE MAGIC のみ統合。AR 配置画面は
    従来のソフトウェア描画のまま（No.022-C 候補）。
