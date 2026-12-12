#!/usr/bin/env bash
# No.023-F checks that run without a Mac or a phone.
#
#   bash tests/run-no023f.sh
#
# Needs: python3 + numpy + Pillow + Mesa EGL (render/GLB labs), swiftc (No.023-B..D
# Swift contracts), and for the Kotlin half either kotlinc on PATH or the local
# toolchain under ../.tools (JAVA_HOME + kotlinc). The Android Gradle build is not
# driven from here because it needs the offline SDK cache; run it separately:
#   gradle -p android --offline assembleDebug testDebugUnitTest
set -euo pipefail
cd "$(dirname "$0")/.."

echo "== one shader body, three native copies"
python3 tools/lab/magic_shader.py --check

echo "== six-effect Mesa render (No.023-E vs No.023-F)"
python3 tools/lab/render_lab.py --out downloads/blow-magic-no023f

echo "== shipping Android ES3 shader on a real GLES 3.2 context"
python3 tools/lab/es3_lab.py

echo "== textured GLB UV-convention parity"
python3 tools/lab/glb_lab.py

echo "== No.023-B/C/D Swift + Kotlin contracts"
bash tests/run-no023b.sh
bash tests/run-no023d.sh

echo "ALL No.023-F LOCAL CHECKS PASSED"
