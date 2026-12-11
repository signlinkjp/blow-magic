#!/usr/bin/env bash
# The Android half of the No.022 lab render.
#
# `reactivecircus/android-emulator-runner` runs every line of its `script:` input in its own
# `/bin/sh -c`, so a block written inline loses every variable, function and `set` flag from the
# line before it. No.022-F's inline block died at `mkdir -p "$OUT"` for exactly that reason
# (run 48862501920: `mkdir: cannot create directory '': No such file or directory`), and the
# function calls would have failed next. Keeping the whole capture in this one file gives it a
# real shell: one process, real variables, real error handling. The workflow's single line
# `script: bash tools/lab/android-render.sh` therefore never needs to change again.
#
# It draws the shipping LIVE MAGIC screen with the real 3D creature and leaves the captures in
# $RUNNER_TEMP/render-artifacts/android for the workflow's upload and capture gate.
set -u
set -o pipefail

PACKAGE=jp.signlink.blowmagic.prototype
ACTIVITY=$PACKAGE/jp.signlink.blowmagic.MainActivity
APK=${APK:-android/app/build/outputs/apk/debug/app-debug.apk}
OUT=${CAPTURE_DIR:-${RUNNER_TEMP:-/tmp}/render-artifacts/android}

mkdir -p "$OUT"
say() { printf '[android-render] %s\n' "$*"; }

adb wait-for-device

# The emulator raises "Pixel Launcher isn't responding" right after boot; left alone that dialog
# is what the first screenshot shows instead of the LIVE screen.
adb shell am force-stop com.google.android.apps.nexuslauncher || true
adb shell input keyevent 4 || true
adb logcat -c || true

say "installing $APK"
if ! adb install -r "$APK"; then
  say "install failed"
  exit 1
fi

for permission in CAMERA RECORD_AUDIO; do
  adb shell pm grant "$PACKAGE" "android.permission.$permission" || say "grant $permission refused"
done
adb shell settings put system screen_off_timeout 600000 || true
adb shell settings put global window_animation_scale 0 || true
adb shell settings put global transition_animation_scale 0 || true

# A start that races the launcher dialog is retried instead of ending the capture.
launch() {
  local attempt
  for attempt in 1 2 3; do
    if adb shell am start -W -n "$ACTIVITY" "$@"; then
      return 0
    fi
    say "launch attempt $attempt failed"
    adb shell am force-stop "$PACKAGE" || true
    adb shell am force-stop com.google.android.apps.nexuslauncher || true
    adb shell input keyevent 4 || true
    sleep 3
  done
  return 1
}

capture() {
  adb exec-out screencap -p > "$OUT/$1"
  say "captured $1 ($(wc -c < "$OUT/$1") bytes)"
}

# A foreground, full-size, high-bitrate screenrecord has taken the emulator down before, and a
# background one only finishes its file when it is stopped with SIGINT. Small size and bitrate,
# background, SIGINT, pull. When the encoder refuses altogether the screenshots above are still
# the record of the render, so a missing recording is reported and not fatal.
record() {
  local name=$1 seconds=$2 recorder
  adb shell rm -f "/sdcard/$name" || true
  adb shell screenrecord --size 540x1200 --bit-rate 2000000 --time-limit "$((seconds + 5))" "/sdcard/$name" &
  recorder=$!
  sleep "$seconds"
  adb shell pkill -INT screenrecord || true
  wait "$recorder" || true
  adb pull "/sdcard/$name" "$OUT/$name" || say "no recording for $name"
  adb shell rm -f "/sdcard/$name" || true
}

# 1) the creature standing in the live screen, breathing on its own
launch --ez fromHome true --es stage trex || say "trex launch failed"
sleep 20
capture 01-stage-trex.png

# 2) a cast: jaw open, magic leaving the 3D mouth, 10 s recording
adb shell am force-stop "$PACKAGE" || true
launch --ez fromHome true --es stage trex --ez stagecast true || say "trex cast launch failed"
sleep 6
capture 02-stage-trex-cast.png
record 02-stage-trex-cast.mp4 10

# 3) the other creature
adb shell am force-stop "$PACKAGE" || true
launch --ez fromHome true --es stage dragon --ez stagecast true || say "dragon launch failed"
sleep 8
capture 03-stage-dragon-cast.png
record 03-stage-dragon-cast.mp4 8

# counters: not a benchmark, just the numbers this run actually had
adb shell dumpsys gfxinfo "$PACKAGE" > "$OUT/gfxinfo.txt" || true
adb shell dumpsys meminfo "$PACKAGE" > "$OUT/meminfo.txt" || true
adb shell dumpsys window windows > "$OUT/windows.txt" || true
adb logcat -d > "$OUT/logcat.txt" || true
# One last picture of whatever is on screen tells a dialog apart from a stuck app.
adb exec-out screencap -p > "$OUT/99-final-screen.png" || true
adb shell am force-stop "$PACKAGE" || true

ls -l "$OUT" || true
exit 0
