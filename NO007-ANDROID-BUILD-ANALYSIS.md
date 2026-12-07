# No.007 Android ビルド障害の原因分析と修正記録

対象: `BLOW-MAGIC-v0.5.0-No006-source.zip` の `tests/no006-android-build.log` / `-retry.log` / `-gradle-diagnostic.log`

## 1. 記録されていた症状

```
Plugin [id: 'com.android.application', version: '8.7.3', apply: false] was not found in any of the following sources:
- Gradle Core Plugins (plugin is not in 'org.gradle' namespace)
- Included Builds (No included builds contain this plugin)
- Plugin Repositories (could not resolve plugin artifact 'com.android.application:com.android.application.gradle.plugin:8.7.3')
  Searched in the following repositories: Google / MavenRepo / Gradle Central Plugin Repository
```

ソースのコンパイルには到達していない（`Build file .../android/build.gradle.kts line: 1` で停止）。

## 2. 切り分け結果

| 項目 | 確認内容 | 判定 |
|---|---|---|
| Gradle のバージョン | 8.9。AGP 8.7.3 の要求は Gradle 8.9 以上。No.006 の記録と同じ | 問題なし |
| Android Gradle Plugin | 8.7.3 は Google Maven に実在（`gradle-8.7.3.pom` を取得して HTTP 200 を確認） | 問題なし |
| JDK との互換性 | No.006 の daemon ログは JDK 21.0.13。Gradle 8.9 は JDK 21 で動作し、AGP 8.7.3 の要件は JDK 17 以上 | 問題なし |
| プラグイン管理設定 | `settings.gradle.kts` の `pluginManagement { repositories { google(); mavenCentral(); gradlePluginPortal() } }`、`dependencyResolutionManagement` の `FAIL_ON_PROJECT_REPOS` も妥当 | 問題なし |
| Maven / Google Maven への接続 | 同じ環境で `curl` は POM を取得できた（200）。しかし Gradle の JVM は `HTTP_PROXY`/`HTTPS_PROXY` 環境変数を読まない | **ここが原因** |
| DNS・通信・プロキシ・証明書 | ログに証明書・TLS 例外は無い。TLS 検証失敗なら別種の例外になる | 証明書ではない |
| 開発環境固有の通信制限 | 外向き通信が転送プロキシ経由のみの環境では、Gradle は「どのリポジトリにも無い」という同じ文面で失敗する | **ここが原因** |

### 再現実験（原因の確定）

Gradle の JVM にだけ到達不能なプロキシ（127.0.0.1:9）を指定して実行すると、**No.006 のログと同一の文面**で失敗した。

```
Plugin [id: 'com.android.application', version: '8.7.3', apply: false] was not found ...
    Google / MavenRepo / Gradle Central Plugin Repository
```

`--debug` を付けると本当の原因が現れる。

```
Caused by: ResourceException: Could not get resource 'https://dl.google.com/dl/android/maven2/com/android/application/com.android.application.gradle.plugin/8.7.3/com.android.application.gradle.plugin-8.7.3.pom'.
Caused by: HttpRequestException: Could not GET '...'
Caused by: HttpHostConnectException: Connect to 127.0.0.1:9 failed: Connection refused
```

つまり「プラグインが見つからない」ではなく「**Gradle から Google Maven に到達できていない**」であり、既定のエラー表示では転送層の失敗が隠れる。

## 3. 解消手順（安全性を下げない）

1. Gradle を実行する環境から `dl.google.com` / `repo.maven.apache.org` / `plugins.gradle.org` へ到達できるようにする。
   - 直接到達できる環境（今回の Linux 作業環境はこれ）では追加設定不要。
   - プロキシ必須の環境では、TLS 検証を無効化せず、プロキシを明示する:
     `~/.gradle/gradle.properties` に
     `systemProp.https.proxyHost=…` / `systemProp.https.proxyPort=…`
     （認証付きなら `systemProp.https.proxyUser` / `proxyPassword`）。
     プロキシが TLS を検査する場合は、その CA 証明書を JVM のトラストストアに追加する（`-Djavax.net.ssl.trustStore=…`）。
2. 依存解決が通ると、No.006 では到達していなかった**実コードの不具合**が現れた。
   - `MagicMedia.kt`: `private val tick=object:Runnable{…}` が再帰型推論エラー（Kotlin 2.0.21 で `Type checking has run into a recursive problem`）。
     → `private val tick:Runnable=object:Runnable{…}` と型を明示して解消。
   - `packageDebug` が `?/.android/debug.keystore` を要求（この作業環境では `user.home` が `?` になるため）。
     → 環境側の問題。`JAVA_TOOL_OPTIONS=-Duser.home=…` と debug.keystore で解消。GitHub Actions の ubuntu-latest では発生しない。

## 4. ビルド結果（この環境）

```
環境: Linux x86_64 / JDK 17.0.21 (Temurin) / Gradle 8.9 / AGP 8.7.3 / Kotlin 2.0.21 / compileSdk 35 / build-tools 35.0.0
コマンド: gradle --no-daemon assembleDebug testDebugUnitTest
結果: BUILD SUCCESSFUL
成果物: app/build/outputs/apk/debug/app-debug.apk (43,849,628 bytes)
  package=jp.signlink.blowmagic.prototype versionCode=4 versionName=0.5.0 minSdk=26 targetSdk=35
  署名: debug 証明書（apksigner verify 通過）
```

ログ: `tests/no007-android-build-success.log`（成功）, `tests/no007-android-build-failure-repro.log`（原因再現）

## 5. iOS

- この環境に macOS / Xcode が無いため、**iOS アプリ全体のビルドは未実施**。
- `signlinkjp` に `blow-magic` リポジトリは存在しない（26リポジトリを確認）。`.github/workflows/native.yml` は
  `if: github.event.repository.private == false` で公開リポジトリのみ実行する設計。
- 公開リポジトリの新規作成は「ユーザー名義でソースを公開する」行為のため、トモアキさんの承認が必要。承認後の手順:
  1. 公開リポジトリを作成し、このソースを push（`native.yml` 同梱）
  2. Actions の `Native verification (public repository only)` を手動実行
  3. `ios-and-core` ジョブが macos-14 で `xcodebuild -sdk iphonesimulator CODE_SIGNING_ALLOWED=NO build` を実行
  4. 公開リポジトリの Actions は無料枠の対象（課金なし）
- 参考として、Swift 4ファイルは `swiftc -parse` で構文エラー0を確認済み（型検査・リンクは未実施）。
