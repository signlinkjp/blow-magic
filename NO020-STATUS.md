# No.020 — TestFlight 内部検証配布の準備状況

基点: `feat/blow-magic-no019-device` の `0b340d4`。作業ブランチ `feat/blow-magic-no020-distribution`。
No.019までの3Dキャラクター・AR魔法・音源15種・撮影/保存・軽量化/高速化/省電力対策は変更しない。
この版で変えたのは配布構成（Info.plist、プライバシーマニフェスト、内部検証用ログ、TestFlight ワークフロー）だけ。

## 1. 追加・変更したもの

| ファイル | 内容 |
| --- | --- |
| `ios/BlowMagic/Info.plist` | 生成 Info.plist をやめ実ファイル化。カメラ/マイク/写真追加の日本語説明、`ITSAppUsesNonExemptEncryption=false`、`UIRequiredDeviceCapabilities=[arm64, arkit]`、`UILaunchScreen`、縦固定、表示名 `BLOW MAGIC!!` |
| `ios/BlowMagic/PrivacyInfo.xcprivacy` | 追跡なし・収集データなし・UserDefaults（`CA92.1`）のみ |
| `ios/BlowMagic/ARPlacement.swift` | 開発ログを `#if DEBUG \|\| BLOWMAGIC_INTERNAL_METRICS` に。内部ビルドでは `os.Logger`（subsystem `jp.signlink.blowmagic`, category `BlowMagicDev`）と `Documents/BlowMagicDevMetrics.txt` へ5秒ごとに出力。画面・保存物・通信には出さない |
| `ios/BlowMagic/EditionPolicy.swift` | `BLOWMAGIC_INTERNAL_BETA` のときだけ PRO（恐竜・15秒動画）を有効化。App Store ビルドでは常に無効 |
| `ios/BlowMagic/BlowMagicApp.swift` | 内部検証ビルドのホーム表記を「開発用PROプレビュー」に |
| `.github/workflows/ios-testflight.yml` | 手動実行のみ。`signing=none/manual/automatic`、`upload=no/yes`、`internal_beta`、`build_number`、`bundle_id` を入力に取る。Archive→検証→IPA→（指定時のみ）TestFlight 内部アップロード |
| `ios/project.yml`, `ios/BlowMagic.xcodeproj/project.pbxproj` | `GENERATE_INFOPLIST_FILE=NO` / `INFOPLIST_FILE=BlowMagic/Info.plist`、`PrivacyInfo.xcprivacy` を Resources に追加 |
| `tests/dev_metrics_contract.py`, `tests/edition/main.swift` | 新しい条件付きコンパイルと内部ビルドの真偽表に合わせて更新 |

## 2. 配布条件の現状（2026-12-07 20:30 JST 時点）

| 項目 | 状態 |
| --- | --- |
| ブランチ / 基点 | `feat/blow-magic-no019-device` / `0b340d4` を確認 |
| Apple Developer Program | 有効（Team `TGBNH8WJV6`、Account Holder 島袋友聡） |
| App Store Connect API | 有効（Key `A3HP7J8LCK`、全 API 呼び出し成功） |
| 配布証明書 | `9NQH4S4YRU` Apple Distribution: Tomoaki Shimabukuro、有効期限 2027-12-02。新規作成・失効はしない |
| Bundle ID | **未登録**（`jp.signlink.blowmagic.prototype` も `jp.signlink.BlowMagic` も ASC に存在しない） |
| ASC アプリレコード | **未作成**（`/v1/apps` に BLOW MAGIC なし。API では作成できないため ASC 画面での登録が必要） |
| Provisioning Profile | **なし**（Bundle ID 登録後に App Store 用を発行） |
| Version / Build | プロジェクトは `0.5.0` / `4`。TestFlight 用は実行時に上書き（既定 `0.5.0` / `1`） |
| アプリアイコン | **なし**（`Assets.xcassets` 自体が未作成。1024px アイコンがないとアップロード検証で落ちる） |
| GitHub Secrets | **確認不可**（連携トークンに Secrets 読み取り権限がなく 403）。TestFlight 用の秘密情報は未登録の可能性が高い |
| TestFlight 内部テスター | 既存の内部グループは他アプリ分のみ。BLOW MAGIC のグループはアプリレコード作成後に作る |
| 権限説明文 | カメラ・マイク・写真追加の日本語3種を設定済み。英語版（`en.lproj/InfoPlist.strings`）は未作成 |
| 暗号化輸出 | `ITSAppUsesNonExemptEncryption=false` を設定済み |
| プライバシーマニフェスト | 追加済み（UserDefaults `CA92.1`、追跡・収集なし） |
| 正式IPA生成条件 | 署名は `manual`（配布証明書＋App Store プロファイル）。プロファイル発行後に生成可能 |

## 3. TestFlight ビルドの実行方法

ASC アプリレコードとプロファイル、GitHub Secrets が揃った後、Actions →
「BLOW MAGIC iOS TestFlight (internal)」→ Run workflow。

```
signing=manual
bundle_id=（ASC アプリレコードと同じ Bundle ID。空ならプロジェクト値）
marketing_version=（空なら 0.5.0）
build_number=1
internal_beta=yes
upload=yes   # アップロードまで行う場合。既定は no
```

`signing=none` は秘密情報なしで Archive と Info.plist 検証だけを行う確認用。
`upload=yes` は ASC アプリレコードがないと altool で失敗する。

## 4. 性能ログの取り方（TestFlight 内部検証）

`internal_beta=yes` でビルドすると、AR 描画中5秒ごとに次の1行を出す。

```
BlowMagicDev AR fps=.. minInstantFps=.. targetFps=.. memoryKiB=.. thermal=.. batteryDeltaPercent=.. windowSec=5.0
```

取り出し方は2通り。**Mac がなくても iPhone だけで取得できる**。

1. **iPhone のみ（推奨）**: 内部ビルドは `UIFileSharingEnabled` と `LSSupportsOpeningDocumentsInPlace` を付けてあるので、
   「ファイル」App →「このiPhone内」→「BLOW MAGIC!!」→ `BlowMagicDevMetrics.txt` を開く/共有する。
   512KB を超えると次の記録開始時に作り直す。通常画面・撮影画像・動画には一切出ない。
2. **Mac がある場合**: Console.app でデバイスを選び `BlowMagicDev` を検索、または `log collect --device-name <端末名>`。

CPU/GPU 使用率、起動時間、息から発射までの反応時間、精密な電池消費は従来どおり外部計測。

## 5. 未検証

- 実機での全シナリオ（両OS、5/15/30分連続、比較画像・動画）
- 署名済み Archive / IPA の生成と TestFlight アップロード（ASC アプリレコード待ち）
- TestFlight ビルドでの `BlowMagicDev` ログ取得（実機と配布ビルドが必要）
