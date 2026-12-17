# BLOW MAGIC!! No.030 — 本体無料＋PRO ¥300（StoreKit 2）と初回提出の仕込み

2026-12-17 / ブランチ `no028-camera-dragon-quality`（基点 `ae830af` = No.029）
**TestFlight 発火・main マージ・審査提出はこの記録を書いた時点では未実施。**

トモアキさんの決定（handoff plan）:
- 本体は無料、アプリ内課金は **PRO ¥300（Non-Consumable）**、将来の大型アップデートで ¥500。
- 無料：恐竜・基本魔法2〜3種・通常/ARカメラ・写真/動画。
- PRO：ドラゴン・全6魔法・MY MAGIC CREATURE。

---

## 1. いままでの実装との差（最重要）

No.029 までの `EditionPolicy` は **購入の無い「PROプレビュー」**で、しかも切り分けが決定と**逆**だった。

| | No.029 まで | No.030 |
| --- | --- | --- |
| 恐竜 | PRO | **無料** |
| ドラゴン | 無料 | **PRO** |
| 魔法 | 6種すべて無料 | 泡・炎・花が無料、風・氷・水が **PRO** |
| 動画保存 | PRO | **無料**（写真と同じ。15秒上限は据え置き） |
| MY MAGIC CREATURE | 無料 | **PRO** |
| 課金 | なし（DEBUGのトグルだけ） | **StoreKit 2 の買い切り購入＋復元** |

`ios/BlowMagic/EditionPolicy.swift` は純粋な真偽表のまま（Swift と Kotlin が同じ表をコンパイルする）。

## 2. 追加したもの

- `ios/BlowMagic/ProStore.swift` — StoreKit 2。`jp.signlink.BlowMagic.pro` の取得、`product.purchase()`、
  `Transaction.updates` の監視、`Transaction.currentEntitlements` での再確認、`AppStore.sync()` による復元。
  **検証済み（`.verified`）の取引だけ**が `magic.proEntitlement` を立てる。返金・取り消しは次の確認で消える。
- `ios/BlowMagic/ProScreen.swift` — 購入画面。価格は `product.displayPrice`（ASC の価格がそのまま出る）、
  買い切り表記、復元ボタン、承認待ち・失敗の文言、プライバシーポリシーと問い合わせ先。12言語。
- `MagicScreen` / `ARPlacement` — ドラゴンを選ぶと購入画面、鍵のかかった魔法タイルも購入画面、
  MY MAGIC CREATURE は PRO の案内に差し替え。設定に「PROについて」「購入を復元」。
- `docs/privacy.md` — App Store のプライバシーポリシーURL用（ja/en）。
- `localization/catalog.json` に31文言を追加し、Swift/Kotlin の写しを `tools/lab/sync_pro_catalog.py` で再生成。
- 版を **1.0**（`MARKETING_VERSION`）に更新。ホーム・設定の「開発版」表記を v1.0 に。

## 3. 検証

- `bash tests/run-no007.sh`（Swift/Kotlin/契約）: Edition Swift 45 / Kotlin 34 PASS、
  Edition and lifecycle contracts 16 PASS、Localization 217×12 PASS、No.029 44/44 PASS。
- `tests/pro_contract.py`（新規・40項目）: 商品ID・`.verified` のみが権利を立てること・復元・価格の出所・
  12言語の購入画面文言・Xcodeプロジェクトへの収録を確認。
- `tests/edition_contract.py`: ドラゴンがPRO、恐竜が無料、魔法がindex単位でゲートされていることを確認。

## 4. 残り（提出まで）

1. macOS CI（`no027-a2-verification.yml`）でシミュレータビルドと新しい購入画面を通す。
2. Build 12（marketing 1.0）を TestFlight へ1回発火。
3. App Store Connect の 1.0 メタデータ・スクショ・無料価格・配信地域・カテゴリ・年齢・審査詳細。
4. IAP `jp.signlink.BlowMagic.pro`（¥300・非消耗型）の作成と審査用スクショ。
5. App Privacy の公開（初回アプリは Safari 操作が必要）と審査提出。
