#!/usr/bin/env bash
# No.022 creature-lab verification that does not need a device and does not spend CI jobs.
#
#   bash tests/run-no022.sh
#   (this Linux sandbox needs SWIFT_SDK=/workspace/sysroot SWIFTC=<toolchain>/usr/bin/swiftc)
#
# Covers: the GLB -> BMC1 converter, the Swift rig maths on the converted models, the
# Kotlin/Swift constant parity, and the existing source contracts.
# The Android unit tests run through Gradle:
#   (cd android && gradle testDebugUnitTest)
set -euo pipefail
cd "$(dirname "$0")/.."
D=$(mktemp -d)
trap 'rm -rf "$D"' EXIT

echo "== convert the rigged GLBs for the iOS side"
python3 tools/lab/convert_model.py assets/creaturelab/models/trex.glb "$D/trex.bmc"
python3 tools/lab/convert_model.py assets/creaturelab/models/fire-dragon.glb "$D/fire-dragon.bmc"
mkdir -p ios/BlowMagic/models
cp "$D/trex.bmc" "$D/fire-dragon.bmc" ios/BlowMagic/models/

echo "== Swift rig maths on the converted models"
"${SWIFTC:-swiftc}" ${SWIFT_SDK:+-sdk "$SWIFT_SDK"} -O ios/BlowMagic/CreatureLabMath.swift ios/BlowMagic/CreatureLabModel.swift \
       ios/BlowMagic/CreatureLabPose.swift tests/lab/main.swift -o "$D/lab"
"$D/lab" | tee tests/no022-swift-lab.txt | tail -3

echo "== Kotlin/Swift measured-value parity"
python3 tools/lab/check_parity.py | tee tests/no022-parity.txt | tail -3

echo "== existing source contracts"
for f in tests/ar_capture_contract.py tests/home_settings_contract.py tests/localization_contract.py \
         tests/edition_contract.py tests/performance_contract.py tests/dev_metrics_contract.py; do
    python3 "$f" | tail -1
done

echo "== all No.022 lab checks done"
