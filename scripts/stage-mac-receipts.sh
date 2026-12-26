#!/bin/bash
# Apply only to a disposable, verified Blood v0.0.22 archive after the portable base patches.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
[[ $# == 1 ]] || { echo "usage: $0 <staged Blood workspace>" >&2; exit 2; }
cd "$1"
before="$repo/patches/blood-v0.0.22-mac-receipts.before.sha256"
after="$repo/patches/blood-v0.0.22-mac-receipts.after.sha256"
patch="$repo/patches/blood-v0.0.22-mac-receipts.patch"
shasum -a 256 -c "$before"
git apply --check "$patch"
git apply "$patch"
shasum -a 256 -c "$after"
shasum -a 256 "$patch"
