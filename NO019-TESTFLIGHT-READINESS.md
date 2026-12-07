# No.019 TestFlight内部検証準備

| 項目 | ソースから確認できる現状 |
| --- | --- |
| iOSプロジェクト | `ios/BlowMagic.xcodeproj`、`ios/project.yml` |
| Bundle ID | `jp.signlink.blowmagic.prototype` |
| Version / Build | `0.5.0` / `4`。App Store Connectの既存ビルドとの重複は未確認 |
| 署名 | Automatic設定。`DEVELOPMENT_TEAM`、証明書、プロビジョニングの利用可否は未確認 |
| iOS生成物 | 署名なしSimulator/arm64ビルド。署名済みIPAは未生成 |
| Android | CIでDebug APKを生成可能。実機インストールは未検証 |

## 内部配布前の確認

1. Apple Developer Programのチーム、Bundle ID登録、App Store Connectアプリ登録と権限、証明書/プロファイルを担当アカウントで確認し、prototype IDの使用可否を決める。
2. App Store ConnectのVersion/Buildを照合し、重複しないBuild番号を決める。TestFlightのテスト情報、内部テスターを設定する。
3. iOS実機に開発署名ビルドを入れ、実機検証手順を開始する。全測定完了は内部検証準備の前提ではない。
4. 上記確認後、別途承認を得てからArchive、正式署名、IPAアップロードとTestFlight内部配布を行う。現時点では実施しない。

Android Debug APKはCI成果物から取得して実機検証する。一般公開・配布用署名は別工程。TestFlight内部検証と正式出荷の判定は区別する。
