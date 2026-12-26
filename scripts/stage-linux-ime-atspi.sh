#!/bin/bash
# Apply only to a disposable, verified Blood v0.0.22 archive after stage-linux-host.sh.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
[[ $# == 1 ]] || { echo "usage: $0 <staged Blood workspace>" >&2; exit 2; }
cd "$1"
if command -v shasum >/dev/null 2>&1; then
    sha256_check() { shasum -a 256 -c "$1"; }
    sha256_print() { shasum -a 256 "$1"; }
else
    sha256_check() { sha256sum -c "$1"; }
    sha256_print() { sha256sum "$1"; }
fi
before="$repo/patches/blood-v0.0.22-linux-ime-atspi.before.sha256"
after="$repo/patches/blood-v0.0.22-linux-ime-atspi.after.sha256"
patch="$repo/patches/blood-v0.0.22-linux-ime-atspi.patch"
sha256_check "$before"
git apply --check "$patch"
git apply "$patch"
sha256_check "$after"
sha256_print "$patch"
