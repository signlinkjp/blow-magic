# AR MAGIC!! No.036 — 1.0.1 無料/PRO仕様変更（全6魔法・ドラゴン無料／PROは外部データ読み込み）

2026-12-22 / ブランチ `feat/ar-magic-recording-audio-and-mic`（基点 `8191bd7` = 1.0.1 Build 19）

## トモアキさん指示（原文）

- 「ARマジック無料モードは魔法全部使えるようにして、データ読み込みモードは使えないようにしてください。Proモードは、外部データ読み込んで使えるようにしてください。その後審査提出してください。合格後に差し替える自動公開にしてください。」
- 追加確定：「ドラゴンも無料で良いです🙆」

## 最終仕様（1.0.1）

- **無料モード**：🦖 T-REX・🐉 ドラゴン（両方無料）＋ 全6魔法（🌪️ 風・🫧 泡・🔥 炎・🧊 氷・💧 水・🌸 花）＋ 通常/ARカメラ ＋ 写真・動画（効果音＋マイク音声つき）
- **PROモード（¥300 買い切り）**：外部データ読み込み（MY MAGIC CREATURE の GLB / PNG / JPEG 読み込み）専用。未購入時はロック表示＋「PROで解放する」→ PRO購入画面。

## 変更点

- `ios/BlowMagic/EditionPolicy.swift` / `android/.../EditionPolicy.kt`
  - `freeMagics = [0,1,2,3,4,5]`（全6魔法）。`creature(1)`（ドラゴン）も無料に。`customCreature(pro)` は従来どおり PRO 限定。
- `ios/BlowMagic/MagicScreen.swift` / `ARPlacement.swift`
  - キャラ Picker のドラゴンから「PRO」表記・未購入時ロック（PRO画面誘導）を撤去。両キャラを無料で選択可能。
  - 魔法タイルは `MagicEditionAccess.magic(index)` が全インデックス true のため、全6魔法がロックなしで選択可能。
  - MY MAGIC CREATURE パネルは従来どおり `MagicEditionAccess.custom` で、未購入時は説明＋「PROで解放する」ボタンのみ（ファイル選択・保存・呼び出しは非表示）。
- `ios/BlowMagic/ProScreen.swift`
  - PROの特典表示を「📦 MY MAGIC CREATURE（持ち込み3D）」のみに変更（ドラゴン・全6魔法の特典行を削除）。
  - 無料版の説明文を「恐竜とドラゴン、全6種類の魔法、通常/ARカメラ、写真と動画の保存が使えます。PROでは、手持ちのGLBや画像を読み込んで魔法を放たせられます。」に更新。
- `ios/BlowMagic/BlowMagicApp.swift`（設定画面）
  - FREE / PRO 行を新仕様に更新。遊び方に MY MAGIC CREATURE は PRO の説明を追加。
- `android/.../MainActivity.kt` / `ARPlacementActivity.kt`
  - ドラゴンの PRO ロック・「 PRO」表記を撤去、設定画面の FREE / PRO 文言を更新。PROダイアログのタイトルを `AR MAGIC!! PRO` に修正。
- `localization/catalog.json`（212メッセージ × 12言語）と Swift/Kotlin 埋め込みカタログを再生成（`tools/lab/sync_101_free_spec.py`）。
  - 新規3キー：無料版の設定行・PROの設定行・PRO画面の無料版説明。
  - 旧仕様の8キー（3種類の魔法・ドラゴンはPRO等）を削除。
- テスト更新：`tests/edition/main.swift`、`tests/EditionTest.kt`、`tests/edition_contract.py`、`tests/pro_contract.py`（新仕様の契約を追加）。

## 検証

- Swift `EditionPolicy` テスト: `Edition Swift 45 PASS`
- Kotlin `EditionPolicy` テスト: `Edition Kotlin 34 PASS`
- Python ソース契約テスト: localization（212×12）、edition（17）、pro（44）、ar_capture（12）、home_settings（11）、performance（24）、dev_metrics、no023k（22）、no024（25）、no025（27）、no025b（22）、no026d（22）、no028（64）、no029（50）、recording_audio（42）、recording_smooth（18）すべて PASS。
- `swiftc -parse`: 変更した Swift 5ファイル エラー0。
- macOS ビルド確認: `native.yml`（workflow_dispatch）の結果は下記 CI 欄。

## CI

- `native.yml` Run **51005343786**（headSha `452081a`）: **success**
  - https://github.com/signlinkjp/blow-magic/actions/runs/51005343786
  - ios-and-core: Core/sync/rig/parity テスト（Swift/Kotlin Edition含む）、CPU比較、iOS simulator build（署名なし）、iPhone arm64 build（署名なし）すべて success。
  - android: Gradle assembleDebug + testDebugUnitTest success。
