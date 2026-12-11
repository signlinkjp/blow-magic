#!/usr/bin/env bash
# Four revisions on one CI runner. CPU-only JVM probe, never device FPS/GPU evidence.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
refs=(ef0d8af6b4b6e4a9f62b1ab5fd8474d11882aec3 fbc2061d9cd362d47f8bed688f14163627c8e898 b7fae183dd355a35cb6a915726b9d8617cc7c355 HEAD)
labels=(No017 No018A No018B No018C)
for i in "${!refs[@]}"; do
  ref="${refs[$i]}"; label="${labels[$i]}"
  git show "$ref:android/app/src/main/java/jp/signlink/blowmagic/BreathDetector.kt" > "$tmp/BreathDetector.kt"
  git show "$ref:tests/Performance.kt" > "$tmp/Performance.kt"
  kotlinc "$tmp/BreathDetector.kt" "$tmp/Performance.kt" -include-runtime -d "$tmp/bench.jar"
  echo "=== $label $ref ==="
  java -jar "$tmp/bench.jar" | grep -E 'average_ms=|Desktop JVM'
done
