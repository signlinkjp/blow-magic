#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
python3 tools/lab/magic_shader.py --check
swiftc ios/BlowMagic/CustomImageLayout.swift tests/no023h/main.swift -o "$tmp/swift-test"
"$tmp/swift-test"
kotlinc android/app/src/main/java/jp/signlink/blowmagic/CustomImageLayout.kt tests/No023HLayoutTest.kt -include-runtime -d "$tmp/test.jar"
java -jar "$tmp/test.jar"
