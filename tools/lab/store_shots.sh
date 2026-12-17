#!/usr/bin/env bash
# No.030: capture the App Store screenshots from the shipping screen.
#
# The App Store needs 6.7"/6.9" iPhone screenshots and the app is iPhone-only, so this runs on a
# macOS runner after `xcodebuild -sdk iphonesimulator` has produced BlowMagic.app. It is kept as a
# script because the workflow file needs the `workflows` permission, which the CI account does not
# hold; `notes/blow-magic-store-shots-workflow.patch` adds the one step that calls it.
#
#   bash tools/lab/store_shots.sh <path to BlowMagic.app> <output dir>
set -uo pipefail
cd "$(dirname "$0")/../.."

APP="${1:?path to BlowMagic.app}"
OUT="${2:?output directory}"
mkdir -p "$OUT"
BUNDLE=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Info.plist")
# The shipping plist requires ARKit, which the simulator does not have; only this copy is relaxed.
/usr/libexec/PlistBuddy -c 'Delete :UIRequiredDeviceCapabilities' "$APP/Info.plist" || true

UDID=$(python3 tools/lab/pick_simulator.py)
echo "store simulator: $UDID"
xcrun simctl boot "$UDID" || true
xcrun simctl bootstatus "$UDID" -b
xcrun simctl install "$UDID" "$APP"

# A permission alert would land in the picture instead of the screen.
xcrun simctl privacy "$UDID" grant camera "$BUNDLE" || true
xcrun simctl privacy "$UDID" grant microphone "$BUNDLE" || true
xcrun simctl privacy "$UDID" grant photos-add "$BUNDLE" || true
# The status bar of a device in a store screenshot: 9:41, full battery, real signal.
xcrun simctl status_bar "$UDID" override --time '9:41' --batteryState charged \
  --batteryLevel 100 --wifiBars 3 --cellularBars 4 || true

shot() {
  local name="$1"; shift
  local wait="${WAIT:-6}"
  xcrun simctl launch "$UDID" "$BUNDLE" "$@" > /dev/null
  sleep "$wait"
  xcrun simctl io "$UDID" screenshot "$OUT/$name.png"
  xcrun simctl terminate "$UDID" "$BUNDLE" > /dev/null 2>&1
  sleep 1
}

# One set per App Store localization: the app's own language switch (`magic.language`) and the
# `-storeShots` fixture (no camera on the simulator) are launch arguments, so the same build
# produces the Japanese and the English set. `-AppleLocale ja_JP` asks StoreKit for the Japanese
# storefront price on the purchase screen.
for lang in ja en; do
  if [ "$lang" = ja ]; then LOCALE=ja_JP; else LOCALE=en_US; fi
  WAIT=8 shot "$lang-01-home" -storeShots -AppleLocale "$LOCALE" -AppleLanguages "($lang)" -magic.language "$lang"
  WAIT=12 shot "$lang-02-live-trex-cast" -storeShots -AppleLocale "$LOCALE" -AppleLanguages "($lang)" -magic.language "$lang" -stage trex -stageCast
  WAIT=14 shot "$lang-03-live-dragon-cast" -storeShots -AppleLocale "$LOCALE" -AppleLanguages "($lang)" -magic.language "$lang" -stage dragon -stageCast
  WAIT=10 shot "$lang-04-pro" -storeShots -AppleLocale "$LOCALE" -AppleLanguages "($lang)" -magic.language "$lang" -proSheet
done

python3 - "$OUT" <<'PY'
import glob, sys
from PIL import Image
for path in sorted(glob.glob(sys.argv[1] + '/*.png')):
    print(path, Image.open(path).size)
PY
