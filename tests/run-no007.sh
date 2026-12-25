#!/usr/bin/env bash
# No.007 full local verification: core tests (Swift/Kotlin), sync checks, rig/animation checks,
# performance, and the cross-language parity digest.
set -euo pipefail
cd "$(dirname "$0")/.."
SWIFTC="${SWIFTC:-swiftc}"
KOTLINC="${KOTLINC:-kotlinc}"
JAVA="${JAVA:-java}"
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT

echo "== Swift core (creature mesh, emitter + main)"
"$SWIFTC" ${SWIFT_SDK:+-sdk "$SWIFT_SDK"} ios/BlowMagic/BreathDetector.swift tests/main.swift -o "$D/swift-test"
"$D/swift-test" | tee tests/no007-swift-results.txt | tail -1

echo "== Kotlin core (DetectorTest)"
"$KOTLINC" android/app/src/main/java/jp/signlink/blowmagic/BreathDetector.kt tests/DetectorTest.kt \
  -include-runtime -d "$D/kotlin-test.jar"
"$JAVA" -jar "$D/kotlin-test.jar" | tee tests/no007-kotlin-results.txt | tail -1

echo "== Shared mouth/pose sync checks"
"$KOTLINC" android/app/src/main/java/jp/signlink/blowmagic/BreathDetector.kt tests/SyncTest.kt \
  -include-runtime -d "$D/sync.jar"
"$JAVA" -jar "$D/sync.jar" | tee tests/no007-sync-results.txt | tail -1

echo "== Swift rig/animation checks"
"$SWIFTC" ${SWIFT_SDK:+-sdk "$SWIFT_SDK"} ios/BlowMagic/BreathDetector.swift tests/rig/main.swift -o "$D/rig-swift"
"$D/rig-swift" | tee tests/no007-rig-swift.txt | tail -2

echo "== Kotlin rig/animation checks"
"$KOTLINC" android/app/src/main/java/jp/signlink/blowmagic/BreathDetector.kt tests/RigTest.kt \
  -include-runtime -d "$D/rig.jar"
"$JAVA" -jar "$D/rig.jar" | tee tests/no007-rig-kotlin.txt | tail -2

echo "== Performance (desktop JVM)"
"$KOTLINC" android/app/src/main/java/jp/signlink/blowmagic/BreathDetector.kt tests/Performance.kt \
  -include-runtime -d "$D/perf.jar"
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

# AR world simulation (No.010)
"$SWIFTC" ${SWIFT_SDK:+-sdk "$SWIFT_SDK"} ios/BlowMagic/BreathDetector.swift ios/BlowMagic/WorldMagicCore.swift tests/ar/main.swift -o "$D/ar-swift"
"$D/ar-swift"
"$KOTLINC" android/app/src/main/java/jp/signlink/blowmagic/BreathDetector.kt android/app/src/main/java/jp/signlink/blowmagic/WorldMagicCore.kt tests/WorldMagicTest.kt -include-runtime -d "$D/ar-kotlin.jar"
"$JAVA" -jar "$D/ar-kotlin.jar"

# No.011 ephemeral face selection and direction math
"$SWIFTC" ${SWIFT_SDK:+-sdk "$SWIFT_SDK"} ios/BlowMagic/BreathDetector.swift ios/BlowMagic/WorldMagicCore.swift tests/ar-target/main.swift -o "$D/ar-target-swift"
"$D/ar-target-swift"
"$KOTLINC" android/app/src/main/java/jp/signlink/blowmagic/BreathDetector.kt android/app/src/main/java/jp/signlink/blowmagic/WorldMagicCore.kt tests/ARTargetTest.kt -include-runtime -d "$D/ar-target.jar"
"$JAVA" -jar "$D/ar-target.jar"

# No.012 source contracts; actual camera output and codecs require physical device tests.
python3 tests/ar_capture_contract.py

# No.013 home/navigation source contracts
python3 tests/home_settings_contract.py

# No.014 localization catalog parity and completeness
python3 tests/localization_contract.py

# No.015 enhanced breath tests. No.031 removed the microphone from the iOS app, so only the
# Android detector is left to test (the Kotlin port still has it).
"$KOTLINC" android/app/src/main/java/jp/signlink/blowmagic/BreathDetector.kt android/app/src/main/java/jp/signlink/blowmagic/EnhancedBreathDetector.kt tests/BreathEnhancedTest.kt -include-runtime -d "$D/breath-enhanced.jar"
"$JAVA" -jar "$D/breath-enhanced.jar"

# No.016 edition truth table and lifecycle source contracts
"$SWIFTC" ${SWIFT_SDK:+-sdk "$SWIFT_SDK"} ios/BlowMagic/EditionPolicy.swift tests/edition/main.swift -o "$D/edition-swift"
"$D/edition-swift"
"$KOTLINC" android/app/src/main/java/jp/signlink/blowmagic/EditionPolicy.kt tests/EditionTest.kt -include-runtime -d "$D/edition.jar"
"$JAVA" -jar "$D/edition.jar"
python3 tests/edition_contract.py
python3 tests/pro_contract.py

# No.017 allocation and lifecycle source contracts
python3 tests/performance_contract.py

# No.019 debug-only instrumentation source contracts (device profiler still required).
python3 tests/dev_metrics_contract.py

# No.029: the camera recovery policy, the photo-library decision, the mouth aim and the
# imported-character placement (desktop decisions + source contract).
bash tests/run-no029.sh

# No.034: smooth recording (30 fps pacing, admission before the overlay render, one Core Image
# composite straight into the writer buffer, offscreen SceneKit snapshots, idempotent preview).
python3 tests/recording_smooth_contract.py

# No.037: AR fire / wind / water refresh — shared layer table and bounded mouth light (desktop
# Swift core test) plus the source contract for the SceneKit rig.
echo "== No.037 AR VFX core and contract"
"$SWIFTC" ${SWIFT_SDK:+-sdk "$SWIFT_SDK"} ios/BlowMagic/MagicVfxCore.swift tests/vfx/main.swift -o "$D/vfx-swift"
"$D/vfx-swift"
python3 tests/no037_vfx_contract.py

# No.038: all-six MAX VFX + 迫力 slider + モデル調整 (size / pitch / yaw) + instant AR placement.
echo "== No.038 VFX MAX, model adjust, instant AR placement"
"$SWIFTC" ${SWIFT_SDK:+-sdk "$SWIFT_SDK"} ios/BlowMagic/ARPlacementPolicy.swift tests/ar-fast/main.swift -o "$D/ar-fast"
"$D/ar-fast"
python3 tests/no038_vfx_max_contract.py

# No.039: AR fire parity with LIVE, AR size back to 1.0.2 presence, AR direction controls.
echo "== No.039 AR fire parity / size / direction"
python3 tests/no039_ar_parity_contract.py

# No.040: AR fire coverage guard (bounded flame/halo gain, LIVE a^2.6 fade, shorter reach).
echo "== No.040 AR fire coverage guard"
python3 tests/no040_ar_fire_guard_contract.py

# No.041: AR post-placement UI cleanup + direct hand control (pinch size, drag body / face, head bones).
echo "== No.041 hand control / AR post-placement UI"
python3 tests/no041_hand_control_contract.py

# No.043: mouth tip (口先) anchor + natural AR fire palette.
echo "== No.043 mouth tip + AR fire palette"
python3 tests/no043_mouth_tip_contract.py

# No.044: 自動モード (AutoShowCore) + bold モデル調整 header + 魔法の大きさ for all six spells.
echo "== No.044 auto mode / bold モデル調整 / all-spell size"
python3 tests/no044_auto_mode_contract.py

# No.045: longer auto exhale (1.75 s / 2.45 s) + compact translucent settings panel + 👀 mini buttons.
echo "== No.045 longer exhale / compact translucent panel / eye-mode mini buttons"
python3 tests/no045_build29_contract.py

# No.046 (Build 30): モデル調整 subtitle (指で直接可能・首のみ推奨) + 長押し移動 + 口先ノズル.
echo "== No.046 Build 30 model-adjust subtitle / long-press move / mouth-tip nozzle"
python3 tests/no046_build30_contract.py

# No.047 (Build 31): MY MAGIC CREATURE ファイル読み込み修正 (透明背景 / 露出自動調整OFF / 取り込み時 モデル調整リセット).
echo "== No.047 Build 31 custom GLB import fix (transparent background / exposure adaptation off / adjust reset)"
python3 tests/no047_build31_contract.py

# No.048 (Build 32): MY MAGIC CREATURE 真因修正 (clean built-in-style live stage / cached bounds+anchor / bounded mouth light) + カクカク対策.
echo "== No.048 Build 32 custom GLB clean stage + per-tick cost"
python3 tests/no048_build32_contract.py

# No.049 (Build 33): 読み込み中メーター + カスタムキャラの長押し移動 + 口の位置アンカー (自動ソケット/筒先推定).
echo "== No.049 Build 33 loading meter / custom long-press move / mouth anchor"
"$SWIFTC" ${SWIFT_SDK:+-sdk "$SWIFT_SDK"} ios/BlowMagic/CustomStaticMesh.swift ios/BlowMagic/CustomCreaturePreflight.swift tests/custom_anchor/main.swift -o "$D/custom-anchor"
"$D/custom-anchor"
python3 tests/no049_build33_contract.py

# No.050 (Build 34): 読み込み中メーターの最小表示 + 2回目以降の取り込みで本体が消える真因修正 +
# パネル展開時の配置フレーム (clear upper area) + カスタムキャラのピンチサイズ変更.
echo "== No.050 Build 34 loading meter dwell / re-adoption / panel framing / custom pinch"
"$SWIFTC" ${SWIFT_SDK:+-sdk "$SWIFT_SDK"} ios/BlowMagic/CustomStagePlacement.swift tests/no050/main.swift -o "$D/no050"
"$D/no050"
python3 tests/no050_build34_contract.py

# No.051 (Build 35): カスタム3D 1本指ドラッグ回転 (内蔵と統一) + カスタム口レイ (CustomMouthAim / customMouthRay) で炎を口先から。
echo "== No.051 Build 35 custom rotate drag / custom mouth ray"
"$SWIFTC" ${SWIFT_SDK:+-sdk "$SWIFT_SDK"} ios/BlowMagic/MagicVfxCore.swift tests/no051/main.swift -o "$D/no051"
"$D/no051"
python3 tests/no051_build35_contract.py

# No.052 (Build 36): 口マーカーの丸 (白リング・黄ドット・パルスハロー / 画像の16ptリング) を LIVE 画面から撤去
# (通常・👀・撮影中のすべて)。口位置タップ・自動口アンカー・発射は不変。
echo "== No.052 Build 36 mouth marker ring removed (all views) / tap anchor kept"
python3 tests/no052_build36_contract.py

# No.053 (Build 37): 取り込み3Dが画面に出ない回帰の根治 — メッシュを clone して adopt (別ビューが奪わない)、
# layout / didMoveToWindow での再配置、取り込み後のウォッチドッグ (placeCustomNow / adoptCustomNow)、
# 失敗・取りこぼしを画面上部のオレンジ帯で必ず通知。配置の数値検証 (Ashwing / CC0 黒ドラゴン)。
echo "== No.053 Build 37 imported 3D adoption clone / layout re-placement / watchdog / visible error"
"$SWIFTC" ${SWIFT_SDK:+-sdk "$SWIFT_SDK"} ios/BlowMagic/CustomStagePlacement.swift tests/no053/main.swift -o "$D/no053"
"$D/no053" | tail -2
python3 tests/no053_build37_contract.py
