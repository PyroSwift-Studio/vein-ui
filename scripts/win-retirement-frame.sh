#!/usr/bin/env bash
# Portable one-flight admission checks; no native SDK, window or GPU.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
patch="$root/patches/blood-v0.0.22-win-present-witness"
cd "$work"
git apply --include=pkg/ui/win/retirement_owner.h --include=pkg/ui/win/retirement_frame.h "$patch.patch"
for file in retirement_owner.h retirement_frame.h; do
    expected="$(awk -v f="pkg/ui/win/$file" '$2==f {print $1}' "$patch.after.sha256")"
    if command -v sha256sum >/dev/null 2>&1; then actual="$(sha256sum "pkg/ui/win/$file" | awk '{print $1}')"
    else actual="$(shasum -a 256 "pkg/ui/win/$file" | awk '{print $1}')"; fi
    [[ -n "$expected" && "$actual" == "$expected" ]]
done
"${CC:-cc}" -std=c11 -O2 -Wall -Wextra -Wshadow -Werror -I pkg/ui/win "$root/fixtures/win-host/retirement_frame_test.c" -o "$work/test"
"$work/test"
