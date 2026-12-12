#!/usr/bin/env bash
# No.025-B local checks for the shipped "MY MAGIC CREATURE" importer.
#
#   bash tests/run-no025b.sh
#
# 1. builds the fixture set (tools/lab/custom_fixtures.py)
# 2. compiles and runs the Swift importer on those bytes
# 3. compiles and runs the Kotlin importer on the same bytes
# 4. requires the two platforms to agree, fixture by fixture
# 5. runs the source contract and the catalog check
#
# On a Linux sandbox the Swift compiler needs SWIFT_SDK=/workspace/sysroot and a
# SWIFTC pointing at the toolchain (tests/run-no022.sh documents the same two variables).
set -euo pipefail
cd "$(dirname "$0")/.."

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

python3 tools/lab/custom_fixtures.py --out tests/fixtures/custom >/dev/null

swift_args=()
if [ -n "${SWIFT_SDK:-}" ]; then swift_args+=(-sdk "$SWIFT_SDK"); fi
"${SWIFTC:-swiftc}" "${swift_args[@]}" -O \
  ios/BlowMagic/CustomCreaturePreflight.swift ios/BlowMagic/CustomStaticMesh.swift \
  ios/BlowMagic/CustomCreatureImport.swift tests/custom_import/main.swift -o "$tmp/custom-swift"
"$tmp/custom-swift" tests/fixtures/custom > "$tmp/swift.txt"
cat "$tmp/swift.txt"

kotlin_sources=(
  android/app/src/main/java/jp/signlink/blowmagic/CustomJson.kt
  android/app/src/main/java/jp/signlink/blowmagic/CustomCreaturePreflight.kt
  android/app/src/main/java/jp/signlink/blowmagic/CustomStaticMesh.kt
  tests/custom_import/main.kt
)
# kotlinc is a shell script that needs a JVM; when the caller gives an explicit java, derive
# JAVA_HOME from it so a sandbox without `java` on PATH still runs the Android half.
if [ -n "${JAVA:-}" ]; then export JAVA_HOME="$(dirname "$(dirname "$JAVA")")"; fi
"${KOTLINC:-kotlinc}" "${kotlin_sources[@]}" -include-runtime -d "$tmp/custom.jar"
"${JAVA:-java}" -jar "$tmp/custom.jar" tests/fixtures/custom > "$tmp/kotlin.txt"
cat "$tmp/kotlin.txt"

python3 tests/custom_import_parity.py --swift "$tmp/custom-swift" --kotlin "$tmp/custom.jar" --java "${JAVA:-java}"

# the older decode tests still describe the strict reader
python3 tests/no025b_contract.py
python3 tests/localization_contract.py
if command -v "${SWIFTC:-swiftc}" >/dev/null 2>&1; then
  "${SWIFTC:-swiftc}" "${swift_args[@]}" ios/BlowMagic/CustomCreaturePreflight.swift \
    ios/BlowMagic/CustomStaticMesh.swift tests/no023c/main.swift -o "$tmp/no023c"
  "$tmp/no023c" | tail -1
  "${SWIFTC:-swiftc}" "${swift_args[@]}" ios/BlowMagic/CustomCreaturePreflight.swift \
    ios/BlowMagic/CustomStaticMesh.swift tests/no023d/main.swift -o "$tmp/no023d"
  "$tmp/no023d" | tail -1
else
  echo "note: no Swift compiler on PATH — the Swift halves were skipped"
fi
echo "ALL No.025-B LOCAL CHECKS PASSED"
