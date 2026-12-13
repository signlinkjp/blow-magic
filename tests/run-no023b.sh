#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
swiftc ios/BlowMagic/BreathDetector.swift ios/BlowMagic/CustomCreaturePreflight.swift ios/BlowMagic/CustomStaticMesh.swift tests/no023b/main.swift -o "$tmp/swift-test"
"$tmp/swift-test"
kotlinc android/app/src/main/java/jp/signlink/blowmagic/BreathDetector.kt android/app/src/main/java/jp/signlink/blowmagic/CustomJson.kt android/app/src/main/java/jp/signlink/blowmagic/CustomCreaturePreflight.kt android/app/src/main/java/jp/signlink/blowmagic/CustomStaticMesh.kt tests/No023BTest.kt -include-runtime -d "$tmp/test.jar"
java -jar "$tmp/test.jar"
