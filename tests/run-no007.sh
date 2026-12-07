#!/usr/bin/env bash
# No.007 full local verification: core tests (Swift/Kotlin), sync checks, rig/animation checks,
# performance, and the cross-language parity digest.
set -euo pipefail
cd "$(dirname "$0")/.."
SWIFTC="${SWIFTC:-/workspace/tools/swiftbin/swiftc}"
KOTLINC="${KOTLINC:-kotlinc}"
JAVA="${JAVA:-java}"
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
export LD_LIBRARY_PATH="/workspace/swiftbin:/workspace/swiftlibs:${LD_LIBRARY_PATH:-}"
export PATH="/workspace/swiftbin:$PATH"

echo "== Swift core (BreathDetector + main)"
"$SWIFTC" ios/BlowMagic/BreathDetector.swift tests/main.swift -o "$D/swift-test" 2>/dev/null
"$D/swift-test" | tee tests/no007-swift-results.txt | tail -1

echo "== Kotlin core (DetectorTest)"
"$KOTLINC" android/app/src/main/java/jp/signlink/blowmagic/BreathDetector.kt tests/DetectorTest.kt \
  -include-runtime -d "$D/kotlin-test.jar" 2>/dev/null
"$JAVA" -jar "$D/kotlin-test.jar" | tee tests/no007-kotlin-results.txt | tail -1

echo "== Shared mouth/pose sync checks"
"$KOTLINC" android/app/src/main/java/jp/signlink/blowmagic/BreathDetector.kt tests/SyncTest.kt \
  -include-runtime -d "$D/sync.jar" 2>/dev/null
"$JAVA" -jar "$D/sync.jar" | tee tests/no007-sync-results.txt | tail -1

echo "== Swift rig/animation checks"
"$SWIFTC" ios/BlowMagic/BreathDetector.swift tests/rig/main.swift -o "$D/rig-swift" 2>/dev/null
"$D/rig-swift" | tee tests/no007-rig-swift.txt | tail -2

echo "== Kotlin rig/animation checks"
"$KOTLINC" android/app/src/main/java/jp/signlink/blowmagic/BreathDetector.kt tests/RigTest.kt \
  -include-runtime -d "$D/rig.jar" 2>/dev/null
"$JAVA" -jar "$D/rig.jar" | tee tests/no007-rig-kotlin.txt | tail -2

echo "== Performance (desktop JVM)"
"$KOTLINC" android/app/src/main/java/jp/signlink/blowmagic/BreathDetector.kt tests/Performance.kt \
  -include-runtime -d "$D/perf.jar" 2>/dev/null
"$JAVA" -jar "$D/perf.jar" | tee tests/no007-performance.txt

echo "== Cross-language parity digest"
S=$(grep -o 'digest=[0-9.]*' tests/no007-rig-swift.txt | cut -d= -f2)
K=$(grep -o 'digest=[0-9.]*' tests/no007-rig-kotlin.txt | cut -d= -f2)
echo "swift=$S kotlin=$K" | tee tests/no007-parity.txt
python3 - "$S" "$K" <<'PY' | tee -a tests/no007-parity.txt
import sys
a, b = float(sys.argv[1]), float(sys.argv[2])
ok = abs(a - b) < 1e-3
print("PARITY", "PASS" if ok else "FAIL", "delta=%.9f" % abs(a - b))
raise SystemExit(0 if ok else 1)
PY
echo "== all No.007 checks done"
