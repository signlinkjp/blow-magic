# BLOW MAGIC!! No.018 — 実機検証ビルド準備

基点（アプリコード変更なし）: ef0d8af6b4b6e4a9f62b1ab5fd8474d11882aec3
No.017 CI: https://github.com/signlinkjp/blow-magic/actions/runs/47775492383
両OS・全既存テスト成功。No.018は配布準備・資料のみ。新CI結果と成果物は別途確認する。

## 成果物（CI成功時）
- Android: debug署名APK。apksigner検証・15 WAV同梱確認、SHA256/コミット記録。Android 8以降（minSdk 26）、ARにはARCore対応機が必要。ログインしたGitHub ActionsのArtifactsから取得。公開リポジトリ上の開発用成果物、保持3日。正式リリース署名ではない。以前のデバッグ鍵と違う場合は上書きできないため、データ消失を伴うアンインストールは自動実行しない。
- iOS: iphoneos arm64向け未署名.app ZIP（IPAではなく、そのまま実機インストール不可）。iOS 16以降、ARKit対応端末。Xcodeでユーザーが承認したApple Teamとプロビジョニングを使用して実機へDebugビルドする。Apple ID、証明書、秘密鍵、App Store Connect API鍵をこの公開CIやZIPに入れない。TestFlight用署名・アップロードは未実施。
- Source: git archive + 15 WAVを両OS用ディレクトリに同梱した復元用ZIP、コミットとSHA256。CIで元の音源ハッシュ照合後に作成。生成成果物は3日保持。期限後はソースと生成スクリプトから再作成できる。

## 実機インストール手順
iOS: ZIP解凍、ios/BlowMagic.xcodeprojをMacのXcodeで開き、Signing & Capabilitiesで承認済みTeamを選択し、実機を選びRun。Bundle ID jp.signlink.blowmagic.prototype（現行、変更には承認が必要）。Developer Mode等は端末指示に従う。DebugでPROプレビューを使用可能。テスト前に写真・カメラ・マイクの権限を確認。既存アプリを削除しない。
Android: APKを対応端末に転送し、信頼できる配布元であることをSHA256で確認してインストール。または adb install -r BlowMagic-Android-debug.apk。署名不一致の場合は中止し、既存データを保護。ARCore非対応時はLIVEを使用。

## 受入試験（未実施）
両OSの機種/OS/ビルド/時刻/権限状態を記録し、結果を PASS / FAIL / 未実施 で個別記録。
1. ホーム起動、言語12種、設定保存/復元、FREE/PROプレビュー、通常カメラ/ARの往復10回。
2. 前後カメラ、口元/相手顔追跡、手動指定、6魔法、ドラゴン/恐竜、息・長押し・キャンセル、マイク拒否、音量/効果音、連続切替。
3. AR平面認識、配置、回り込み、サイズ/向き、顔選択と消失、背景移行・復帰、AR非対応時の導線。
4. LIVE/AR写真各5枚、動画各10回（最大15秒）、現実背景と魔法/キャラ合成、UI/顔枠なし、音声トラックなし、保存拒否と復帰。実ファイルの寸法・時間・コーデックを確認。
5. No.016対No.017/018で同じ端末、照度・輝度・電源・環境・試験時間を揃えて3回測定。ホーム5分、LIVE待機5分、LIVE発射5分、AR発射5分、録画反復、AR連続20分。FPS/フレーム時間p95、CPU/GPU、メモリ、温度状態、電池減少、録画欠落、異常終了を記録。Debug数値は正式Release性能と区別する。目標値は実測値ではない。
6. 実機で問題が出た場合は再現手順・映像・ログ（個人の顔や秘密情報は共有前に除去）・修正コミットを記録。

現状のversion 0.5.0 build 4、Android versionCode 4、Bundle IDは維持。正式課金未接続、公開プライバシーポリシー未整備、ストア提出不可。実機試験なしで「出荷可能」と判定しない。
