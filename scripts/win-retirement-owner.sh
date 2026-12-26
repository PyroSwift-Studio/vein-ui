#!/usr/bin/env bash
# Portable tests for exact native patch header; no SDK, Blood, window or GPU.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
patch="$root/patches/blood-v0.0.22-win-present-witness"
cd "$work"
git apply --include=pkg/ui/win/retirement_owner.h "$patch.patch"
expected="$(awk '$2=="pkg/ui/win/retirement_owner.h" {print $1}' "$patch.after.sha256")"
if command -v sha256sum >/dev/null 2>&1; then
    actual="$(sha256sum pkg/ui/win/retirement_owner.h | awk '{print $1}')"
else
    actual="$(shasum -a 256 pkg/ui/win/retirement_owner.h | awk '{print $1}')"
fi
[[ -n "$expected" && "$actual" == "$expected" ]]
"${CC:-cc}" -std=c11 -O2 -Wall -Wextra -Werror -I pkg/ui/win "$root/fixtures/win-host/retirement_owner_test.c" -o "$work/test"
"$work/test"
