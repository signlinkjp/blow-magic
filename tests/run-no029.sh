#!/usr/bin/env bash
# No.029 desktop checks: the camera recovery policy, the photo-library decision, the mouth aim
# and the imported-character placement. These are the decisions the device code makes; the
# AVFoundation, Photos and SceneKit calls around them are thin adapters.
#
#   bash tests/run-no029.sh
#   (this Linux sandbox needs SWIFT_SDK=/workspace/sysroot SWIFTC=<toolchain>/usr/bin/swiftc)
set -euo pipefail
cd "$(dirname "$0")/.."
D=$(mktemp -d)
trap 'rm -rf "$D"' EXIT
SWIFTC="${SWIFTC:-swiftc}"
"$SWIFTC" ${SWIFT_SDK:+-sdk "$SWIFT_SDK"} -O \
    ios/BlowMagic/CameraRecovery.swift ios/BlowMagic/PhotoSave.swift \
    ios/BlowMagic/MouthAimCore.swift ios/BlowMagic/MouthOpenCore.swift \
    ios/BlowMagic/CustomStagePlacement.swift \
    tests/no029/main.swift -o "$D/no029"
"$D/no029"
python3 tests/no029_contract.py
