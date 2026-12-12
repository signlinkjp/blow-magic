#!/usr/bin/env bash
# No.025 checks that run without Xcode, a phone or a GPU.
#
#   bash tests/run-no025.sh
#
# = everything No.024 proved (sprites, lighting, HUD, the shader copies, the No.023-K release
#   contract) + the No.025 flame-size table and camera-recovery contract + a desktop sketch of the
#   six flame sizes (dragon/T-Rex x 小/標準/大) so the range can be judged before a CI run.
#
# The iOS and Android app builds and the real captures are the `no022-lab` CI run; nothing here
# replaces them. The compiler-dependent parts of run-no023k (swiftc/kotlinc) need a Mac or a
# machine with the Kotlin compiler; on a bare runner those steps are skipped with a note.
set -euo pipefail
cd "$(dirname "$0")/.."

if command -v swiftc >/dev/null 2>&1 && command -v kotlinc >/dev/null 2>&1; then
  bash tests/run-no024.sh
else
  echo "note: swiftc/kotlinc not on PATH — running the source contracts only"
  for contract in no023k_contract no023k_icon_contract no024_contract; do
    python3 "tests/${contract}.py"
  done
  python3 tests/no022b_contract.py
  python3 tests/performance_contract.py
  python3 tests/localization_contract.py
  python3 tests/edition_contract.py
  python3 tests/home_settings_contract.py
  python3 tests/ar_capture_contract.py
  python3 tests/dev_metrics_contract.py
fi

python3 tests/no025_contract.py
python3 tools/lab/no025_flame.py --out downloads/blow-magic-quality-boost-v2/local
echo "ALL No.025 LOCAL CHECKS PASSED"
