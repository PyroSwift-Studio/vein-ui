#!/bin/bash
# Opt-in shared line/frame helpers after exact pinned native text and offsets.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
[[ $# == 1 ]] || { echo "usage: $0 <staged Blood workspace>" >&2; exit 2; }
cd "$1"
p="$repo/patches/blood-v0.0.22-native-layout"
shasum -a 256 -c "$p.before.sha256"
git apply --check "$p.patch"
git apply "$p.patch"
shasum -a 256 -c "$p.after.sha256"
shasum -a 256 "$p.patch"
