#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
swiftc ios/BlowMagic/CustomCreaturePreflight.swift ios/BlowMagic/CustomStaticMesh.swift tests/no023c/main.swift -o "$tmp/test"
"$tmp/test"
