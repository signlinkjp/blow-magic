# No.022 キャラクター描画試験の進捗

## 実装した範囲

Android の debug ビルドに限り、Filament 1.81.1 の `ModelViewer` / gltfio を用いる独立した `CreatureLabActivity` を追加した。指定済み GLB を端末のアプリ専用外部領域から読み、glTF の材質・テクスチャ・スキンおよび待機アニメーションを Filament に渡す。顎ボーンには待機ポーズから独立した 0–24 度の追加回転を与え、顎ノードのワールド座標を表示する。開発画面にはカメラ・マイク・保存処理を接続していない。

端末で試す場合、debug APK をローカルでビルドし、`adb push trex.glb /sdcard/Android/data/jp.signlink.blowmagic.prototype/files/trex.glb`（`fire.glb`、`ashwing.glb` も同様）、`adb shell am start -n jp.signlink.blowmagic.prototype/jp.signlink.blowmagic.CreatureLabActivity --es model trex.glb` を実行する。画面下のスライダーで顎を操作する。GLB の実データはソースへ同梱しない。

## ローカルで確認したこと

提供済み実データの GLB ヘッダ・宣言サイズ・JSON を読んだ結果：

| モデル | GLB bytes | meshes | skins | textures | animations | 顎ノード |
|---|---:|---:|---:|---:|---:|---|
| T. rex | 4,857,848 | 6 | 1 | 12 | 4 | DEF-jaw |
| Fire Dragon | 3,171,604 | 1 | 1 | 9 | 5 | Jaw |
| Ashwing | 1,942,160 | 1 | 1 | 3 | 6 | jaw |

Android SDK・Gradle と iOS/macOS の Xcode はこの作業環境にないため、コンパイル、アプリ内描画、動画・比較画像、実機性能は**未検証**。Blender 4.3.2 に USD export オペレーターがなく、GLB→RealityKit 用 USDZ の骨格・材質を保持した変換も未完了。画面上の座標は顎ボーンの原点であり、歯の間の正確な発射点は別途計測が必要。

## 未完成

Android の実機起動と PBR/法線マップ/照明の画質検証、iOS RealityKit 試験、AR カメラ合成、息と顎・魔法の連動、口元の正確な発射点、撮影合成、両 OS の回帰テスト、FPS・メモリ・発熱・電池測定。現行の本編描画は変更しておらず、正式採用・出荷の判定はできない。GitHub Actions は実行していない。

Filament は Apache 2.0。候補モデルは配布元の条件に従い、特に Ashwing の生素材を再配布しない。アプリへ将来組み込む場合も出典・改変表記と再配布条件を改めて確認する。
