#!/usr/bin/env bash
# The Android half of the No.022 lab render.
#
# `reactivecircus/android-emulator-runner` runs every line of its `script:` input in its own
# `/bin/sh -c`, so a block written inline loses every variable, function and `set` flag from the
# line before it. No.022-F's inline block died at `mkdir -p "$OUT"` for exactly that reason
# (run 48862501920). Keeping the whole capture in this one file gives it a real shell, and the
# workflow's single line `script: bash tools/lab/android-render.sh` never has to change again —
# every later fix to the Android capture is a change to this file.
#
# What run 48866964693 and run 48876786634 taught it:
#   * nothing may hang. Every adb call is bounded by `timeout`, so a wedged emulator ends its
#     line instead of eating the job's 55 minutes (the first of those runs was cancelled with
#     only two PNGs).
#   * `adb shell screenrecord` on this software-rendered emulator wedges the emulator. The
#     recording goes last and bounded; the screenshots are the render the run is judged on.
#   * disabling the launcher removed the "Pixel Launcher isn't responding" dialog but handed the
#     screen to FallbackHome ("Pixel is starting…") and the Filament surface then reported
#     `FrameEvents: updateAcquireFence: Did not find frame` — 40 times — so the 3D layer was
#     never composited and only the UI and the 2D magic were captured. The launcher now stays
#     enabled and only the dialog's own button is tapped.
set -u
set -o pipefail

PACKAGE=jp.signlink.blowmagic.prototype
ACTIVITY=$PACKAGE/jp.signlink.blowmagic.MainActivity
APK=${APK:-android/app/build/outputs/apk/debug/app-debug.apk}
OUT=${CAPTURE_DIR:-${RUNNER_TEMP:-/tmp}/render-artifacts/android}
RECORD=${RECORD:-1}

mkdir -p "$OUT"
say() { printf '[android-render] %s\n' "$*"; }
# No adb call may run longer than this; a hung emulator must not take the job with it.
adbs() { timeout 90 adb "$@"; }

launcher_down() {
  # A dialog (usually "Pixel Launcher isn't responding") is dismissed by tapping its own button.
  # Disabling the launcher instead brings FallbackHome over the app and stops the Filament
  # surface from being composited, so the launcher only ever loses the dialog.
  timeout 60 adb shell am force-stop com.google.android.apps.nexuslauncher >/dev/null 2>&1
  local xml bounds
  timeout 60 adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1 || return 0
  xml=$(timeout 30 adb exec-out cat /sdcard/ui.xml 2>/dev/null) || return 0
  [ -n "$xml" ] || return 0
  bounds=$(printf '%s' "$xml" | python3 -c '
import re, sys
xml = sys.stdin.read()
for label in ("Wait", "\u5f85\u6a5f", "Close app", "\u30a2\u30d7\u30ea\u3092\u9589\u3058\u308b", "OK"):
    m = re.search(r"text=\"%s\"[^>]*bounds=\"[\\[(\\d+),(\\d+)\\]\\[(\\d+),(\\d+)\\]\"" % re.escape(label), xml)
    if m:
        x1, y1, x2, y2 = (int(g) for g in m.groups())
        print((x1 + x2) // 2, (y1 + y2) // 2)
        break
' 2>/dev/null)
  if [ -n "$bounds" ]; then
    say "tapping a system dialog at $bounds"
    # shellcheck disable=SC2086
    timeout 30 adb shell input tap $bounds >/dev/null 2>&1
  fi
  return 0
}

dump_log() {
  local name=$1
  adbs logcat -d -t 500 > "$OUT/logcat-$name.txt"
  adbs logcat -d | grep -iE 'filament|swiftshader|EGL|GLES|OpenGL|vulkan|BlowMagic|blowmagic' \
    > "$OUT/logcat-gfx-$name.txt"
  say "log $name: $(wc -c < "$OUT/logcat-$name.txt") bytes, gfx $(wc -c < "$OUT/logcat-gfx-$name.txt")"
}

# Tap the middle of a labelled button, found in a uiautomator dump rather than guessed from pixels.
tap_text() {
  local label=$1 bounds xml
  timeout 60 adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1 || return 1
  xml=$(timeout 30 adb exec-out cat /sdcard/ui.xml 2>/dev/null) || return 1
  bounds=$(printf '%s' "$xml" | LABEL="$label" python3 -c '
import os, re, sys
xml = sys.stdin.read()
label = os.environ["LABEL"]
m = re.search(r"text=\"%s\"[^>]*bounds=\"[\\[(\\d+),(\\d+)\\]\\[(\\d+),(\\d+)\\]\"" % re.escape(label), xml)
if m:
    x1, y1, x2, y2 = (int(g) for g in m.groups())
    print((x1 + x2) // 2, (y1 + y2) // 2)
' 2>/dev/null)
  [ -n "$bounds" ] || return 1
  say "tapping $label at $bounds"
  # shellcheck disable=SC2086
  timeout 30 adb shell input tap $bounds >/dev/null 2>&1
}

# The app draws the creature into its own stage bitmap before the compositor sees it, so its 写真
# button answers a question the screenshots cannot: did Filament render the creature at all? When
# `FrameEvents: updateAcquireFence: Did not find frame` keeps the 3D layer off the screen, this is
# the only picture of it the emulator can give.
photo_probe() {
  local name=$1 shot
  say "photo probe ($name)"
  timeout 60 adb shell rm -rf /sdcard/Pictures/BlowMagic /sdcard/DCIM/BlowMagic >/dev/null 2>&1 || true
  tap_text "写真" || say "no 写真 button on screen"
  sleep 8
  timeout 60 adb shell find /sdcard -type f -name '*.jpg' -newermt '-3 minutes' 2>/dev/null \
    > "$OUT/gallery-$name.txt" || true
  shot=$(grep -m1 -E '/Pictures/|/DCIM/' "$OUT/gallery-$name.txt" | tr -d '\r')
  if [ -n "$shot" ]; then
    timeout 60 adb pull "$shot" "$OUT/app-photo-$name.jpg" || say "pull failed"
  else
    say "the app wrote no photo"
  fi
}

say "waiting for the device"
timeout 240 adb wait-for-device || say "device never appeared"
for _ in 1 2 3 4 5 6 7 8 9 10 11 12; do
  [ "$(adbs shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ] && break
  sleep 5
done
launcher_down
adbs logcat -c || true

say "installing $APK"
if ! adbs install -r "$APK"; then
  say "install failed"
  exit 1
fi

for permission in CAMERA RECORD_AUDIO; do
  adbs shell pm grant "$PACKAGE" "android.permission.$permission" || say "grant $permission refused"
done
adbs shell settings put system screen_off_timeout 600000 || true
adbs shell settings put global window_animation_scale 0 || true
adbs shell settings put global transition_animation_scale 0 || true

# A start that loses the launcher dialog is retried instead of ending the capture.
launch() {
  local attempt
  for attempt in 1 2 3; do
    if timeout 60 adb shell am start -W -n "$ACTIVITY" "$@" >/dev/null; then
      return 0
    fi
    say "launch attempt $attempt failed"
    adbs shell am force-stop "$PACKAGE" || true
    launcher_down
    sleep 3
  done
  return 1
}

capture() {
  adbs exec-out screencap -p > "$OUT/$1"
  say "captured $1 ($(wc -c < "$OUT/$1") bytes)"
  if [ ! -s "$OUT/$1" ]; then
    say "$1 is empty; taking the foreground window and surface list instead"
    adbs shell dumpsys window windows > "$OUT/windows-after-$1.txt" || true
    adbs shell dumpsys SurfaceFlinger --list > "$OUT/surfaces-after-$1.txt" || true
  fi
}

# 1) the creature standing in the live screen, breathing on its own
launch --ez fromHome true --es stage trex || say "trex launch failed"
say "pid: $(adbs shell pidof "$PACKAGE" | tr -d '\r')"
# The rigged GLB and its PBR shaders take a while on the emulator's software GL, so the first
# shot is late and there are three of them to catch the model once it is up.
sleep 18
launcher_down
capture 01a-stage-trex-early.png
sleep 15
capture 01-stage-trex.png
sleep 12
capture 01b-stage-trex.png
photo_probe trex
dump_log trex

# 2) a cast: jaw open, magic leaving the 3D mouth
adbs shell am force-stop "$PACKAGE" || true
launch --ez fromHome true --es stage trex --ez stagecast true || say "trex cast launch failed"
sleep 8
capture 02-stage-trex-cast.png
sleep 4
capture 02b-stage-trex-cast.png
dump_log trex-cast

# 3) the other creature
adbs shell am force-stop "$PACKAGE" || true
launcher_down
launch --ez fromHome true --es stage dragon --ez stagecast true || say "dragon launch failed"
sleep 10
capture 03-stage-dragon-cast.png
sleep 6
capture 03b-stage-dragon-cast.png
dump_log dragon

# counters: not a benchmark, just the numbers this run actually had
adbs shell dumpsys gfxinfo "$PACKAGE" > "$OUT/gfxinfo.txt" || true
adbs shell dumpsys meminfo "$PACKAGE" > "$OUT/meminfo.txt" || true
adbs shell dumpsys window windows > "$OUT/windows.txt" || true
adbs shell dumpsys SurfaceFlinger --list > "$OUT/surfaces.txt" || true

# One last picture of whatever is on screen tells a dialog apart from a stuck app.
adbs exec-out screencap -p > "$OUT/99-final-screen.png" || true

# The recording goes last, so a wedged encoder cannot cost the screenshots above. The workflow's
# gate treats a missing recording as WARN.
if [ "$RECORD" = 1 ]; then
  adbs shell rm -f /sdcard/stage-trex.mp4 || true
  if timeout 60 adbs shell screenrecord --size 540x1200 --bit-rate 2000000 --time-limit 8 /sdcard/stage-trex.mp4; then
    timeout 60 adbs pull /sdcard/stage-trex.mp4 "$OUT/02-stage-trex-cast.mp4" || say "pull failed"
  else
    say "screenrecord refused; screenshots are the record"
  fi
  adbs shell rm -f /sdcard/stage-trex.mp4 || true
fi

adbs shell am force-stop "$PACKAGE" || true
# The launcher was never disabled, so nothing has to be restored.

ls -l "$OUT" || true
exit 0
