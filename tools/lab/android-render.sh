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
#     screen to FallbackHome ("Pixel is starting…") and only the UI and the 2D magic were
#     captured. The launcher now stays enabled and only the dialog's own button is tapped.
#   * the `FrameEvents: updateAcquireFence: Did not find frame` lines that were read as "Filament
#     never hands a frame to SurfaceFlinger" are benign: Google's tracker (349781042) says the log
#     only means a surface being rendered into was not presented, and it was removed in Android 14.
#     The missing 3D layer was the Filament viewport: UiHelper hands `onResized(0, 0)` to a
#     TextureView whose desired size was never set, and a zero-size viewport draws nothing.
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
  adbs logcat -d | grep -iE 'filament|swiftshader|EGL|GLES|OpenGL|vulkan|BlowMagic|blowmagic|CreatureStage' \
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

# Same, but the label only has to appear inside the button's text: the photo button reads
# "📷 写真" in the dump, so an exact match for "写真" never found it (run 48881168320).
tap_text_contains() {
  local label=$1 bounds xml
  timeout 60 adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1 || return 1
  xml=$(timeout 30 adb exec-out cat /sdcard/ui.xml 2>/dev/null) || return 1
  bounds=$(printf '%s' "$xml" | LABEL="$label" python3 -c '
import os, re, sys
xml = sys.stdin.read()
label = os.environ["LABEL"]
m = re.search(r"text=\"[^\"]*%s[^\"]*\"[^>]*bounds=\"[\\[(\\d+),(\\d+)\\]\\[(\\d+),(\\d+)\\]\"" % re.escape(label), xml)
if m:
    x1, y1, x2, y2 = (int(g) for g in m.groups())
    print((x1 + x2) // 2, (y1 + y2) // 2)
' 2>/dev/null)
  [ -n "$bounds" ] || return 1
  say "tapping $label at $bounds"
  # shellcheck disable=SC2086
  timeout 30 adb shell input tap $bounds >/dev/null 2>&1
}

# The app logs its own Filament stage under the CreatureStage tag. A -s dump keeps those lines
# whole (the 500-line tail used before had rotated them away) and is what a missing model, a
# zero viewport or a failing swap chain shows up in.
dump_app_log() {
  local name=$1 pid
  pid=$(adbs shell pidof "$PACKAGE" 2>/dev/null | tr -d '\r')
  if [ -n "$pid" ]; then
    timeout 90 adb logcat -d --pid="$pid" > "$OUT/logcat-app-$name.txt" 2>/dev/null || true
  fi
  timeout 90 adb logcat -d -s CreatureStage:V Filament:V CreatureLab:V UiHelper:V \
    > "$OUT/logcat-stage-$name.txt" 2>/dev/null || true
  say "stage log $name: $(wc -c < "$OUT/logcat-stage-$name.txt" 2>/dev/null || echo 0) bytes"
}

# The app writes what the 3D view itself drew into files/probe (debug build, so run-as reads it).
pull_probe() {
  local name=$1 prefix=${2:-}
  timeout 60 adb exec-out run-as "$PACKAGE" cat "files/probe/$name" > "$OUT/app-probe-$prefix$name" 2>/dev/null || true
  if [ "$(head -c 1 "$OUT/app-probe-$prefix$name" 2>/dev/null | od -An -tx1 | tr -d ' \n')" != "89" ]; then
    rm -f "$OUT/app-probe-$prefix$name"
    say "no app probe $prefix$name"
  else
    say "app probe $prefix$name $(wc -c < "$OUT/app-probe-$prefix$name") bytes"
  fi
}

# The app draws the creature into its own stage bitmap before the compositor sees it, so its 写真
# button answers a question the screenshots cannot: did Filament render the creature at all? When
# the 3D layer is missing, `-es stageprobe 1` (files/probe/*.png via run-as) is the dependable
# route: the LIVE MAGIC screen animates every frame, so `uiautomator dump` never sees an idle
# state and the button tap below can find nothing (runs 48881168320 and 48889015472).
photo_probe() {
  local name=$1 shot
  say "photo probe ($name)"
  timeout 60 adb shell rm -rf /sdcard/Pictures/BlowMagic /sdcard/DCIM/BlowMagic >/dev/null 2>&1 || true
  tap_text_contains "写真" || say "no 写真 button on screen"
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

# 2) the built-in creature standing in the live screen, breathing on its own
#    `stageprobe 1` asks the app to write what its own 3D view drew (files/probe/*.png).
adbs shell am force-stop "$PACKAGE" || true
launcher_down
launch --ez fromHome true --es stage trex --es stageprobe 1 || say "trex launch failed"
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
for probe in stage-probe-1.png stage-probe-2.png stage-probe-3.png; do pull_probe "$probe"; done
dump_app_log trex
dump_log trex

# 3) a cast: jaw open, magic leaving the 3D mouth
#    No.023-G: the cast shot is the flame shot. `magic_lab_effect 2` is the debug-only effect
#    switch the app already reads (0..5, 2 = 炎), and `stageprobe` asks for the view's own bitmap
#    so the real GLB still leaves evidence even when the emulator's compositor stops taking
#    frames. Both are read only by a debuggable build; the workflow file is unchanged.
adbs shell am force-stop "$PACKAGE" || true
launch --ez fromHome true --es stage trex --ez stagecast true --ei magic_lab_effect 2 --ez stageprobe true || say "trex cast launch failed"
sleep 8
capture 02-stage-trex-cast.png
sleep 4
capture 02b-stage-trex-cast.png
for probe in stage-probe-1.png stage-probe-2.png stage-probe-3.png; do pull_probe "$probe" cast-; done
dump_app_log trex-cast
dump_log trex-cast

# 4) the other creature
adbs shell am force-stop "$PACKAGE" || true
launcher_down
launch --ez fromHome true --es stage dragon --ez stagecast true --ei magic_lab_effect 2 --ez stageprobe true || say "dragon launch failed"
sleep 10
capture 03-stage-dragon-cast.png
sleep 6
capture 03b-stage-dragon-cast.png
for probe in stage-probe-1.png stage-probe-2.png stage-probe-3.png; do pull_probe "$probe" dragon-; done
dump_app_log dragon
dump_log dragon

# 4b) No.026-D: all six magics, one launch each, on the same 3D T-REX.
#     The effect switch `magic_lab_effect` is the debug-only extra the app already reads (0..5).
#     This is the only way the workflow can show six effects without editing `.github/workflows/`:
#     the capture script is part of the repository.
for effect in 0 1 2 3 4 5; do
  adbs shell am force-stop "$PACKAGE" || true
  launcher_down
  launch --ez fromHome true --es stage trex --ez stagecast true --ei magic_lab_effect "$effect" >/dev/null 2>&1 || say "effect $effect launch failed"
  sleep 14
  capture "05-effect-$effect.png"
  sleep 3
  capture "05b-effect-$effect.png"
  say "effect $effect captured"
done
dump_app_log effects

# 5) the shipped importer: the bundled fixture is read through the same import path a user's
#    file takes (bounded read -> preflight reasons -> strict decode -> canonical GLB -> Filament),
#    and the screenshots show the imported character in the LIVE MAGIC screen. No.025-B.
adbs shell am force-stop "$PACKAGE" || true
launcher_down
launch --ez fromHome true --es stage trex --ez customlab true --ez stagecast true --ei magic_lab_effect 2 --es stageprobe 1 || say "custom import launch failed"
say "pid: $(adbs shell pidof "$PACKAGE" | tr -d '\r')"
sleep 25
launcher_down
capture 04-stage-custom.png
sleep 20
capture 04b-stage-custom.png
sleep 20
capture 04c-stage-custom.png
sleep 20
capture 04d-stage-custom.png
for probe in stage-probe-1.png stage-probe-2.png stage-probe-3.png; do pull_probe "$probe" custom-; done
dump_app_log custom
dump_log custom

# 6) A/B: the debug-only render lab draws the same GLBs through the same Filament path on an
#    opaque surface, in a window of its own. Its own PNGs say whether the creature renders at all
#    on this emulator, which tells a renderer problem apart from a compositing one. Best effort:
#    the captures above are already on disk and the gate does not depend on this.
lab_probe() {
  say "render lab (opaque, same Filament path)"
  adbs shell am force-stop "$PACKAGE" >/dev/null 2>&1 || true
  timeout 60 adb shell am start -W -n "$PACKAGE/jp.signlink.blowmagic.CreatureLabActivity" \
    --es model trex --es shots lab >/dev/null 2>&1 || { say "lab launch failed"; return 0; }
  sleep 20
  timeout 90 adb logcat -d -s CreatureLab:V Filament:V CreatureStage:V > "$OUT/logcat-lab.txt" 2>/dev/null || true
  local name first
  for name in 01-idle.png 02-jaw-open.png 03-magic.png; do
    timeout 60 adb exec-out run-as "$PACKAGE" cat "files/lab/$name" > "$OUT/lab-$name" 2>/dev/null || true
    first=$(head -c 1 "$OUT/lab-$name" 2>/dev/null | od -An -tx1 | tr -d ' \n')
    if [ "$first" = "89" ]; then
      say "lab shot $name $(wc -c < "$OUT/lab-$name") bytes"
    else
      rm -f "$OUT/lab-$name"
      say "no lab shot $name"
    fi
  done
  adbs shell am force-stop "$PACKAGE" >/dev/null 2>&1 || true
}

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

# The lab goes last: it force-stops the app, so every shipping capture and counter is already on disk.
lab_probe || say "render lab probe skipped"

adbs shell am force-stop "$PACKAGE" || true
# The launcher was never disabled, so nothing has to be restored.

# No.027-A4: isolated workflow explicitly requests a real app camera/encoder save probe.
if [ "${MEDIA_SMOKE:-0}" = 1 ]; then
  adbs logcat -c || true
  launch --ez fromHome true --es stage trex --ez mediaSmoke true || exit 1
  for _ in $(seq 1 40); do
    sleep 3
    adbs logcat -d -s MediaSmoke:I > "$OUT/media-smoke-log.txt" || true
    grep -qE 'PASS camera photo and video|FAIL ' "$OUT/media-smoke-log.txt" && break
  done
  grep -q 'PASS camera photo and video' "$OUT/media-smoke-log.txt" || exit 1
  jpg=$(adbs shell 'ls -t /sdcard/Pictures/BlowMagic/*.jpg' | head -1 | tr -d '\r')
  mp4=$(adbs shell 'ls -t /sdcard/Movies/BlowMagic/*.mp4' | head -1 | tr -d '\r')
  [ -n "$jpg" ] && [ -n "$mp4" ] || exit 1
  adbs pull "$jpg" "$OUT/media-smoke.jpg" || exit 1
  adbs pull "$mp4" "$OUT/media-smoke.mp4" || exit 1
  test -s "$OUT/media-smoke.jpg" && test -s "$OUT/media-smoke.mp4" || exit 1
fi
ls -l "$OUT" || true
exit 0
