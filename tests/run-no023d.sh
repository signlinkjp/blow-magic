#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
bash tests/run-no023c.sh
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
swiftc ios/BlowMagic/CustomCreaturePreflight.swift ios/BlowMagic/CustomStaticMesh.swift tests/no023d/main.swift -o "$tmp/test"
"$tmp/test"
