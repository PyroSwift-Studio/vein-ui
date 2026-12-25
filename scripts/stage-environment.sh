#!/bin/bash
# Apply only to a disposable, verified Blood v0.0.22 archive after verified constraint-flow, anchored-overlay and planned-grid, composite patches.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
[[ $# == 1 ]] || { echo "usage: $0 <staged Blood workspace>" >&2; exit 2; }
cd "$1"
before="$repo/patches/blood-v0.0.22-environment.before.sha256"
after="$repo/patches/blood-v0.0.22-environment.after.sha256"
patch="$repo/patches/blood-v0.0.22-environment.patch"
shasum -a 256 -c "$before"
git apply --check "$patch"
git apply "$patch"
shasum -a 256 -c "$after"
shasum -a 256 "$patch"

# Shared input kernel (native and WASM). Do not stage browser code here.
wheel="$repo/patches/blood-v0.0.22-wheel-residual"
shasum -a 256 -c "$wheel.before.sha256"
git apply --check "$wheel.patch"
git apply "$wheel.patch"
shasum -a 256 -c "$wheel.after.sha256"
shasum -a 256 "$wheel.patch"
