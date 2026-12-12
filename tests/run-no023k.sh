#!/usr/bin/env bash
# No.023-K release-candidate checks. Runs everything that can be verified without Xcode,
# a physical phone or a GPU: shared numeric tests, source contracts, the launcher-icon contract
# and the shipping AR shader rendered on Mesa's software GLES 2.0.
set -euo pipefail
cd "$(dirname "$0")/.."
bash tests/run-no023i.sh
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
swiftc ios/BlowMagic/ARPlacementPolicy.swift tests/no023k/main.swift -o "$tmp/swift-test"
"$tmp/swift-test"
kotlinc android/app/src/main/java/jp/signlink/blowmagic/ARPlacementPolicy.kt tests/No023KPolicyTest.kt -include-runtime -d "$tmp/test.jar"
java -jar "$tmp/test.jar"
python3 tests/no023k_contract.py
python3 tests/no023k_icon_contract.py
if [ -n "${NO023K_OUT:-}" ]; then python3 tools/lab/verify_ar_points.py; fi
