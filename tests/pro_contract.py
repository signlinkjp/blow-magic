"""No.030: the in-app purchase is a real StoreKit 2 non-consumable, not a switch.

These are source contracts: the purchase itself can only be exercised with a signed build and an
App Store Connect product, which the TestFlight run verifies on device.
"""
import json
import re
from pathlib import Path

root = Path(__file__).resolve().parents[1]


def read(p):
    return (root / p).read_text()


store = read("ios/BlowMagic/ProStore.swift")
screen = read("ios/BlowMagic/ProScreen.swift")
magic = read("ios/BlowMagic/MagicScreen.swift")
ar = read("ios/BlowMagic/ARPlacement.swift")
app = read("ios/BlowMagic/BlowMagicApp.swift")
policy = read("ios/BlowMagic/EditionPolicy.swift")
project = read("ios/BlowMagic.xcodeproj/project.pbxproj")
info = read("ios/BlowMagic/Info.plist")
catalog = json.loads(read("localization/catalog.json"))["strings"]

checks = {
    "product id matches App Store Connect": "jp.signlink.BlowMagic.pro" in store,
    "StoreKit 2 import": "import StoreKit" in store,
    "entitlements read": "Transaction.currentEntitlements" in store,
    "transaction updates observed": "Transaction.updates" in store,
    "every verified transaction is finished": "await transaction.finish()" in store,
    "only a verified transaction grants PRO": store.count("case .pending") == 1
        and store.count("case .verified") >= 2,
    "restore uses AppStore.sync": "try await AppStore.sync()" in store,
    "entitlement is persisted": 'UserDefaults.standard.set(owned' in store,
    "policy reads the stored entitlement": 'UserDefaults.standard.bool(forKey:"magic.proEntitlement")' in policy,
    "price comes from the store": "product.displayPrice" in store and "store.displayPrice" in screen,
    "purchase screen has restore": "await store.restore()" in screen and 'tr("購入を復元")' in screen,
    "purchase screen states one-time purchase": 'tr("買い切りです。サブスクリプションではありません。")' in screen,
    "unlocked from the locked spell tile": "proSheet=true" in magic,
    "unlocked from the AR screen": "proSheet=true" in ar,
    "purchase entry in settings": 'Button(tr("PROについて"))' in app,
    "restore entry in settings": 'Button(tr("購入を復元"))' in app,
    "products are compiled into the app": "ProStore.swift" in project and "ProScreen.swift" in project,
    "no purchase without a signed price": "displayPrice" in screen,
    "encryption declaration unchanged": "ITSAppUsesNonExemptEncryption" in info,
}

# Every string the purchase screens show must exist in all twelve languages.
paywall = [
    "PRO", "PROで解放されるもの", "PROを購入", "購入を復元", "購入を復元しました",
    "購入が見つかりませんでした", "PROは有効です", "買い切り", "¥300（税込・買い切り）",
    "買い切りです。サブスクリプションではありません。", "プライバシーポリシー", "問い合わせ先",
    "商品情報を取得できませんでした。通信環境を確認してください。",
    "購入を確認できませんでした。もう一度お試しください。",
    "購入を完了できませんでした。通信環境を確認して、もう一度お試しください。",
    "購入を確認できませんでした。通信環境を確認して、もう一度お試しください。",
    "購入は承認待ちです。承認されるとPROが有効になります。",
    "購入が完了しました。PROが有効になりました。", "購入を処理しています…", "購入を確認しています…",
]
for key in paywall:
    values = catalog.get(key)
    checks[f"12 languages: {key[:16]}"] = bool(values) and len(values) == 12 and all(v.strip() for v in values)

# No screen may present a price that the App Store did not give it.
hardcoded = re.findall(r'Text\("¥300', screen)
checks["price is never hard-coded as the only option"] = len(hardcoded) == 0

# 1.0.1: PRO is only the external data import (MY MAGIC CREATURE). Every spell and both
# creatures are free, so the paywall must not sell the dragon or the spells any more.
checks["paywall sells only the external data import"] = (
    'benefit("📦", tr("MY MAGIC CREATURE（持ち込み3D）")' in screen
    and 'benefit("🐉"' not in screen and 'benefit("✨"' not in screen
)
checks["paywall states the whole free set"] = (
    '無料版では、恐竜とドラゴン、全6種類の魔法、通常/ARカメラ、写真と動画の保存が使えます。PROでは、手持ちのGLBや画像を読み込んで魔法を放たせられます。' in screen
)
checks["settings free/PRO lines updated"] = (
    '無料版：恐竜・ドラゴン・全6魔法・通常/ARカメラ・写真と動画（音声付き）' in app
    and 'PRO：外部データ読み込み（MY MAGIC CREATURE）' in app
)
checks["free note is translated in twelve languages"] = all(
    key in catalog and len(catalog[key]) == 12 and all(v.strip() for v in catalog[key])
    for key in [
        "無料版では、恐竜とドラゴン、全6種類の魔法、通常/ARカメラ、写真と動画の保存が使えます。PROでは、手持ちのGLBや画像を読み込んで魔法を放たせられます。",
        "無料版：恐竜・ドラゴン・全6魔法・通常/ARカメラ・写真と動画（音声付き）",
        "PRO：外部データ読み込み（MY MAGIC CREATURE）",
    ])

for name, ok in checks.items():
    print(("PASS" if ok else "FAIL") + " " + name)
assert all(checks.values())
print(f"PRO purchase contracts {len(checks)} PASS")
