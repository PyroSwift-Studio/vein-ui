#!/bin/bash
# Opt-in read-only CPU surface after the exact pinned Mac text/input/a11y staging.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
[[ $# == 1 ]] || { echo "usage: $0 <staged Blood workspace>" >&2; exit 2; }
cd "$1"
p="$repo/patches/blood-v0.0.22-native-cpu-paint"
shasum -a 256 -c "$p.before.sha256"
git apply --check "$p.patch"
git apply "$p.patch"
shasum -a 256 -c "$p.after.sha256"
shasum -a 256 "$p.patch"
