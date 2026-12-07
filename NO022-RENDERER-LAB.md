# No.022-A 3D描画エンジン 集中実装 — 現在地

最終更新: 2026-12-08 05:00 JST / 基点ブランチ `feat/blow-magic-no022-renderer`（`11a484d`、公開リポジトリにpush済み。`main` は未変更）

## 結論

Android は **Filament + gltfio の実描画ラボ**、iOS は **SceneKit の実描画ラボ** として、
骨格アニメーション・PBR材質・テクスチャ・顎の独立開閉・口元3D座標・息連動の魔法発射までを
実装し、**両OSとも GitHub Actions 上でビルドとテストが通った**。
ただし **実機／エミュレータ／シミュレータ上での「絵」の確認はまだ取れていない**（下記「未検証」）。
未検証を合格扱いにはしていない。

## 実装したもの

### Android（debugビルド限定 / 製品画面には一切触れない）

- `android/app/src/debug/java/jp/signlink/blowmagic/CreatureLabActivity.kt`
  - Filament 1.74.0（`filament-utils-android` 経由で gltfio 同梱）を直接初期化。
    `AssetLoader` →`ResourceLoader` →`Animator` の経路で GLB を読み、PBR材質・テクスチャ・
    法線マップ・GPUスキニング・同梱の待機クリップ（`01_Idle` / `Idle`）をそのまま描画。
  - 指向性キーライト（2048px シャドウマップ、PCF）＋リムライト＋SHの環境光、ブルーム。
  - 顎ボーン `DEF-jaw` / `Jaw` を毎フレーム「アニメ適用後」に上書きし、息の強さで 0〜最大角まで開閉。
  - 上唇（頭ボーン空間）と下唇（顎ボーン空間）の実測オフセットから**口元のワールド座標**を毎フレーム算出。
  - 口元から発射方向（頭ボーンのforward実測値）へ、決定的な火花（`CreatureLabRig.burst/step`）を
    自前の emissive 球24個で飛ばす。`lab-set.glb`（自作・地面プレート）で影受け。
  - 首・尻尾・翼に微小な二次運動（呼吸・揺れ）。
  - カメラ合成モード（`--ez camera true`）: CameraX のプレビュー上に半透明 TextureView で描画。
  - CI用に `--es shots <dir>` で 3状態（通常／顎全開／魔法）を自動撮影して保存する機能を内蔵。
- `android/app/src/main/java/jp/signlink/blowmagic/CreatureLabRig.kt`（プラットフォーム非依存）
- `android/app/src/test/java/.../CreatureLabRigTest.kt`（JVMユニットテスト9件、全PASS）
- `tools/lab/make_effects_glb.py`（火花球24個＋地面プレートのGLBを自作生成）

### iOS（debugビルド限定）

- `ios/BlowMagic/CreatureLabMath.swift` / `CreatureLabModel.swift` / `CreatureLabPose.swift`
  - GLBをiOS向けの軽量コンテナ **BMC1** に変換して読み込む（`tools/lab/convert_model.py`）。
    SceneKit は glTF を読めないため、accessor/stride/画像抽出などの危険な処理をオフライン（Python）に寄せ、
    Swift側は素直な読み取りだけにした。変換は Xcode のビルドフェーズ
    「Convert creature models (No.022 lab)」で自動実行される。
  - ポーズ評価（線形/スラープ補間）・顎の追加回転・首/尻尾/翼の二次運動・口元/照準ソケット・
    火花の飛翔まで、Android と同じ数式。
- `ios/BlowMagic/CreatureLabScreen.swift`
  - SceneKit で PBR材質（baseColor / normal / metalness-roughness(ORM) / occlusion / emission）、
    テクスチャ、`SCNSkinner` によるGPUスキニング、待機クリップの毎フレーム骨格更新。
  - キーライト（deferred shadow, 2048, 16サンプル）＋リム＋アンビエント＋環境マップ、
    カメラのブルーム/SSAO。
  - 顎の独立開閉、口元からの火花、まばたき近似（**モデルに瞼が無いため眼球メッシュを縦に潰す近似**）、
    視線、地面の影、カメラ合成モード（`AVCaptureVideoPreviewLayer` の上に透過 SCNView）。
  - 起動引数 `-creatureLab trex|fire-dragon`、`-labJaw 0..1`、`-labCamera` でラボを直接起動。
    アプリ入口の `WindowGroup { MagicHome() }` は変更せず、ホーム画面側から分岐（No.013契約テスト維持）。
- `tests/lab/main.swift`（デスクトップ検証17項目、全PASS）

### 実測キャリブレーション（GLBから計測、両OSで同一値）

| 項目 | T. rex (Animal Animator) | Fire Dragon (vinish.dev) |
|---|---|---|
| 顎ボーン / 頭ボーン | `DEF-jaw` / `DEF-head` | `Jaw` / `Head` |
| 顎の回転軸（ボーンローカル） | +X、**開くのは負方向** | +X、**開くのは正方向** |
| 追加開閉の上限 | 40° | 32° |
| 上唇（頭ローカル） | (-0.01512, 0.17682, -0.02466) | (-0.00071, -0.16042, 0.59593) |
| 下唇（顎ローカル） | (-0.01472, 0.12439, -0.00160) | (0.00011, -0.19851, 0.38961) |
| 口元（実測ワールド, rest） | (-0.06338, 0.28422, 0.47683) | (-0.00030, 2.84704, 2.47677) |
| 発射方向（頭ローカル） | (-0.05449, 0.99797, -0.03283) | (-0.00238, -0.16217, 0.98676) |

検証: この値で再構成した口元は rest ポーズで実測点と一致（T. rex: 誤差 < 1e-3、Swift側は
待機クリップの首上げ分だけYが +0.03 ずれることをテストで明示的に許容）。

## 検証できたこと（証拠）

1. **ローカル（この環境）**
   - `gradle assembleDebug testDebugUnitTest` 成功。`CreatureLabRigTest` 9件 PASS。
   - APK内容検証（`tools/lab/verify_apk.py`）: 音源15・`assets/models/{trex,fire-dragon,lab-set}.glb`・
     dex に `CreatureLabActivity` を確認。**Ashwing は含まれない**ことをアサート。
   - Swift ライグ数学 17項目 PASS（Linux swiftc。コンテナ読込・骨格・口元・顎方向・息カーブ・火花）。
   - 既存の契約テスト（`tests/*contract*.py`）すべて PASS。
2. **GitHub Actions（`native.yml` を `feat/blow-magic-no022-renderer` に対して workflow_dispatch）**
   - Run 47904357366（commit `11a484d`）: **android success**（APK生成・ユニットテスト）、
     **ios-and-core success**（シミュレータビルド＋iPhone arm64 署名なしビルド＋全既存テスト）。
   - 生成物: `BlowMagic-Android-debug.apk`（77,193,768 B）、`BlowMagic-iphoneos-UNSIGNED.zip`
     （7,970,241 B、中に `BlowMagic.app/models/trex.bmc`・`fire-dragon.bmc`・音源15 を確認）。

## 未検証（合格扱いしていない）

- **実描画の絵**: エミュレータ／シミュレータ／実機でのスクリーンショット・動画は未取得。
  この環境にAndroidエミュレータ（KVMなし）もmacOSも無く、専用CIワークフローの追加が
  GitHubの権限で拒否されたため（下記）。アプリは描画コードを含めてビルド・リンクは通っているが、
  **実際に意図どおり描けるかは未確認**。
- PBRの見た目（テクスチャの色空間、法線マップの強さ、金属/粗さの割り当て）、影の品質、
  ブルームの強さは実画面での調整が必要。
- カメラ合成（両OS）は実機のカメラでのみ意味を持つ。コードは実装済み・未確認。
- まばたきは近似（T. rexのみ眼球スケール、Fire Dragonは瞼が無く無効）。
- 口元座標は「上唇と下唇の中点」で、歯の間の正確な発射点ではない。
- 性能（FPS・メモリ・発熱・電池）、30分連続、息検知→発射の反応時間はすべて未測定。
- 既存アプリ（No.019合格版）の回帰は既存テストの範囲のみ。実機回帰は未実施。

## ブロック: 専用CIワークフローを追加できない

`.github/workflows/no022-lab.yml`（Androidエミュレータ＋iOSシミュレータでスクリーンショットを撮る
専用ワークフロー。完成形は `/workspace/work-dragon/no022-lab.yml.keep`）は、GitHub App に
`workflows` 権限が無いため push が拒否される:

```
refusing to allow a GitHub App to create or update workflow
'.github/workflows/no022-lab.yml' without 'workflows' permission
```

既存 `native.yml` の変更も同様に拒否（確認済み）。解除するには、ユーザーが GitHub App の権限に
`workflows` を追加するか、本人がこのファイルを1つ追加する必要がある。追加されれば、
`gh workflow run no022-lab.yml --ref feat/blow-magic-no022-renderer` で
エミュレータ／シミュレータの描画スクリーンショットまで自動取得できる状態にしてある
（push メッセージの `[all]` / `[android]` / `[ios]` で対象を絞り、合計4ジョブを超えない設計）。

## GitHub Actions 消費量と費用

- 実行: 2回（計 **4ジョブ**）— 予算上限ちょうど。
  - Run 47903199086: Android success / iOS failure（既存の No.013 契約テストがアプリ入口の文字列を
    検査しており、ラボ分岐で文言が変わったため。修正して再実行）
  - Run 47904357366: Android success / iOS success
- リポジトリは **Public** のため Actions の分数は無料枠対象外（課金なし）。**$0**。
- Apple署名・TestFlight・ASC送信・mainマージは一切実施していない。

## 追加費用
0円（Filament は Apache-2.0、SceneKit は標準SDK、素材は既存の CC BY 4.0 / 自作のみ）

## 再確認のしかた（この環境で、CIを消費せずに）

```bash
bash tests/run-no022.sh      # 変換・Swiftライグ17項目・Kotlin/Swift値の一致・既存契約テスト
(cd android && gradle testDebugUnitTest assembleDebug)   # Kotlin側ユニットテストとAPK
python3 tools/lab/verify_apk.py android/app/build/outputs/apk/debug/app-debug.apk
```
※このLinuxサンドボックスでは `SWIFT_SDK=/workspace/sysroot SWIFTC=<toolchain>/usr/bin/swiftc`
が必要（macOSのXcode環境ではそのまま `swiftc` で動く）。

## 実機で見るときの起動方法

- Android（debug APK）:
  `adb shell am start -n jp.signlink.blowmagic.prototype/jp.signlink.blowmagic.CreatureLabActivity --es model trex`
  （`--es model fire-dragon`、カメラ合成は `--ez camera true`）。画面下のスライダーが息の強さ。
- iOS（XcodeのDebugビルド）: 起動引数に `-creatureLab trex`（または `fire-dragon`）。
  シミュレータでもスタジオモードは描画できる想定だが、**未確認**。

## 成果物の場所（この作業環境）

- `downloads/blow-magic-no022/blow-magic-no022-debug.apk`（CI生成・commit `11a484d`、77,193,768 B）
- `downloads/blow-magic-no022/blow-magic-no022-iphoneos-UNSIGNED.zip`（CI生成・署名なし、7,970,241 B）
- `downloads/blow-magic-no022/BLOW-MAGIC-No022-source.zip`（復元用ソース、約8.3MB）
- `downloads/blow-magic-no022/test-results/`（KotlinユニットテストXML＋Swiftライグ結果）
- 専用CIワークフロー（権限が付与されれば使える完成版）: `/workspace/work-dragon/no022-lab.yml.keep`

## 形の確認画像（アプリ描画ではない）

`tools/lab/preview_render.py` は、**アプリと同じ数式**（待機クリップのサンプリング→骨格→
顎の実測ヒンジ→スキニング）で頂点を動かし、点で描くオフライン確認ツール。
生成物: `downloads/blow-magic-no022/offline-shape-check.png`

- T. rex: 顎 0°（左）と 40°（右）で口が開き、口元マーカーが歯の間に乗る。照準線は鼻先方向。
- Fire Dragon: 顎 0°（左）と 32°（右）で口が開き、口元マーカーが口に乗る。
- わかったこと: Fire Dragon の `WEIGHTS_0` は 65535=1.0 の正規化整数で入っている
  （正規化しないとスキニングが破綻する）。アプリ側は Filament/SceneKit が正規化するため影響なし。

**これは Filament / SceneKit の描画結果ではない。** 実画面の証拠は依然として未取得。
