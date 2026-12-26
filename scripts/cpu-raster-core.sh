#!/usr/bin/env bash
# Portable exact pinned-patch core; no Blood, window, GPU, SDK or system install.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
patch="$root/patches/blood-v0.0.22-win-cpu-tracer"
cd "$work"
git apply --include=pkg/ui/ui_cpu_raster.h "$patch.patch"
expected="$(awk '$2=="pkg/ui/ui_cpu_raster.h"{print $1}' "$patch.after.sha256")"
if command -v sha256sum >/dev/null 2>&1; then
    actual="$(sha256sum pkg/ui/ui_cpu_raster.h | awk '{print $1}')"
else
    actual="$(shasum -a 256 pkg/ui/ui_cpu_raster.h | awk '{print $1}')"
fi
[[ -n "$expected" && "$actual" == "$expected" ]]
"${CC:-cc}" -std=c11 -O2 -Wall -Wextra -Werror -I pkg/ui "$root/fixtures/cpu-raster-core/test.c" -lm -o "$work/test"
"$work/test"
