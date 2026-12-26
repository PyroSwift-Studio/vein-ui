#!/bin/bash
# Apply only to a disposable, verified Blood v0.0.22 archive after the portable base patches.
# Never mix with scripts/stage-mac-* or scripts/stage-linux-* patches.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
[[ $# == 1 ]] || { echo "usage: $0 <staged Blood workspace>" >&2; exit 2; }
cd "$1"
before="$repo/patches/blood-v0.0.22-win-host.before.sha256"
after="$repo/patches/blood-v0.0.22-win-host.after.sha256"
patch="$repo/patches/blood-v0.0.22-win-host.patch"
sha_check() {
    if command -v shasum >/dev/null 2>&1; then
        shasum -a 256 -c "$1"
    else
        sha256sum -c "$1"
    fi
}
sha_print() {
    if command -v shasum >/dev/null 2>&1; then
        shasum -a 256 "$1"
    else
        sha256sum "$1"
    fi
}
sha_check "$before"
git apply --check "$patch"
git apply "$patch"
sha_check "$after"
sha_print "$patch"
# Follow-on exact OS-statistics witness; preserve the historical RC-21 patch bytes.
witness="$repo/patches/blood-v0.0.22-win-present-witness"
sha_check "$witness.before.sha256"
git apply --check "$witness.patch"
git apply "$witness.patch"
sha_check "$witness.after.sha256"
sha_print "$witness.patch"
