#!/usr/bin/env bash
# No.024 quality-boost checks that run without Xcode, a phone or a GPU.
#
#   bash tests/run-no024.sh
#
# = everything No.023-K already proved (shared numeric tests, release-candidate and icon
#   contracts, the shipping AR shader on Mesa) + the No.024 sprite/lighting contract +
#   a desktop sprite sheet and flame sketch so the new look can be looked at before CI.
#
# The iOS and Android app builds and the real captures are the `no022-lab` CI run; nothing here
# replaces them.
set -euo pipefail
cd "$(dirname "$0")/.."

bash tests/run-no023k.sh
python3 tests/no024_contract.py
python3 tools/lab/no024_sprites.py --out downloads/blow-magic-quality-boost/local
echo "ALL No.024 LOCAL CHECKS PASSED"
