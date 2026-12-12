#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
bash tests/run-no023h.sh
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
swiftc ios/BlowMagic/ARPlacementPolicy.swift tests/no023i/main.swift -o "$tmp/swift-test"
"$tmp/swift-test"
kotlinc android/app/src/main/java/jp/signlink/blowmagic/ARPlacementPolicy.kt tests/No023IPolicyTest.kt -include-runtime -d "$tmp/test.jar"
java -jar "$tmp/test.jar"
