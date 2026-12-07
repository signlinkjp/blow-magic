#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
swiftc ios/BlowMagic/BreathDetector.swift tests/main.swift -o "$D/swift-test"
"$D/swift-test"
kotlinc android/app/src/main/java/jp/signlink/blowmagic/BreathDetector.kt tests/DetectorTest.kt -include-runtime -d "$D/kotlin-test.jar"
java -jar "$D/kotlin-test.jar"
