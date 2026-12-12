#!/usr/bin/env bash
# Run only against a locally built/installed DEBUG app. No CI dispatch or signing.
set -euo pipefail
os=${1:?ios or android}
out=${2:?output directory}
mkdir -p "$out"
effects=(wind bubble fire ice water petals)
if [[ "$os" == ios ]]; then
  udid=${SIM_UDID:?booted simulator UDID}
  bundle=${BUNDLE_ID:-jp.signlink.BlowMagic}
  xcrun simctl privacy "$udid" grant microphone "$bundle" || true
  xcrun simctl privacy "$udid" grant camera "$bundle" || true
  for mode in cpu batch; do
    flag=0; [[ "$mode" == batch ]] && flag=1
    for i in 0 1 2 3 4 5; do
      xcrun simctl terminate "$udid" "$bundle" 2>/dev/null || true
      launch_output=$(SIMCTL_CHILD_BLOW_MAGIC_LAB_EFFECT="$i" SIMCTL_CHILD_BLOW_MAGIC_BATCH="$flag" SIMCTL_CHILD_BLOW_MAGIC_GPU=0 xcrun simctl launch "$udid" "$bundle" -stage none)
      pid=${launch_output##* }; [[ "$pid" =~ ^[0-9]+$ ]]
      sleep 4
      xcrun simctl io "$udid" screenshot "$out/$mode-${effects[i]}-01.png"
      sleep 2
      xcrun simctl io "$udid" screenshot "$out/$mode-${effects[i]}-02.png"
      xcrun simctl spawn "$udid" log show --last 30s --predicate "processIdentifier == $pid AND eventMessage CONTAINS \"MAGIC_BATCH\"" > "$out/$mode-${effects[i]}.log"
      if [[ "$mode" == batch ]]; then grep -q 'MAGIC_BATCH_FRAME backend=metal' "$out/$mode-${effects[i]}.log"; fi
    done
  done
  xcrun simctl terminate "$udid" "$bundle" 2>/dev/null || true
  xcrun simctl launch "$udid" "$bundle" -customTextureLab
  sleep 5
  xcrun simctl io "$udid" screenshot "$out/custom-texture.png"
  xcrun simctl spawn "$udid" log show --last 30s --predicate 'process == "BlowMagic" AND eventMessage CONTAINS "CUSTOM_TEXTURE_LAB"' > "$out/custom-texture.log"
  grep -q 'CUSTOM_TEXTURE_LAB_LOADED' "$out/custom-texture.log"
elif [[ "$os" == android ]]; then
  package=${PACKAGE_ID:-jp.signlink.blowmagic.prototype}
  adb shell pm grant "$package" android.permission.CAMERA || true
  adb shell pm grant "$package" android.permission.RECORD_AUDIO || true
  for mode in cpu batch; do
    flag=false; [[ "$mode" == batch ]] && flag=true
    for i in 0 1 2 3 4 5; do
      adb shell am force-stop "$package"
      adb logcat -c
      adb shell am start -W -n "$package/jp.signlink.blowmagic.MainActivity" --ez fromHome true --ei magic_lab_effect "$i" --ez gpu_batch "$flag" --ez gpu_magic false
      sleep 4
      adb exec-out screencap -p > "$out/$mode-${effects[i]}-01.png"
      sleep 2
      adb exec-out screencap -p > "$out/$mode-${effects[i]}-02.png"
      adb logcat -d -s MagicBatch:V > "$out/$mode-${effects[i]}.log"
      if [[ "$mode" == batch ]]; then grep -q 'MAGIC_BATCH_FRAME backend=es3' "$out/$mode-${effects[i]}.log"; fi
    done
  done
  adb shell am force-stop "$package"
  adb logcat -c
  adb shell am start -W -n "$package/jp.signlink.blowmagic.CustomTextureLabActivity"
  sleep 6
  adb exec-out screencap -p > "$out/custom-texture.png"
  adb logcat -d -s CreatureStage:V Filament:V > "$out/custom-texture.log"
  grep -q 'CUSTOM_TEXTURE_LAB_LOADED' "$out/custom-texture.log"
  grep -q 'STAGE_FIRSTFRAME' "$out/custom-texture.log"
else
  echo "Unsupported OS: $os" >&2; exit 2
fi
# Image content still needs visual/ROI review. A successful log alone is not a pass.
python3 - "$out" <<'PY'
from pathlib import Path
from PIL import Image
import sys
p=Path(sys.argv[1]);shots=sorted(p.glob('*.png'))
assert len(shots)==25, len(shots)
for f in shots:
 im=Image.open(f).convert('RGB');assert im.width>100 and im.height>100,f
 assert max(b-a for a,b in im.getextrema())>30,f
print('25 nonflat images; visual/ROI and recording parity review REQUIRED')
PY
