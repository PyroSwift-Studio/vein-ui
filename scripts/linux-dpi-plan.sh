#!/bin/bash
# Stage only the exact pinned Linux source and exercise internal adapter arithmetic.
# No Wayland client, compositor or renderer is started by this fixture.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
[[ $# == 1 ]] || { echo "usage: $0 <Blood-v0.0.22-directory>" >&2; exit 2; }
pin=$(cd "$1" && pwd)
source=0d07ddcf89721ce27cff19f8a346029fc0f28937
[[ $(git -C "$pin/source" rev-parse HEAD) == "$source" ]]
mkdir -p "$repo/build"
out=$(mktemp -d "$repo/build/linux-dpi-plan.XXXXXX")
printf 'Evidence directory: %s\n' "$out"
git -C "$pin/source" archive "$source" pkg/ui/linux | tar -xf - -C "$out"
cd "$out"
prefix="$repo/patches/blood-v0.0.22-linux-dpi-plan"
[[ ! -e pkg/ui/linux/wayland_buffer_plan.h ]]
shasum -a 256 -c "$prefix.before.sha256"
GIT_CEILING_DIRECTORIES="$repo/build" git apply --check "$prefix.patch"
GIT_CEILING_DIRECTORIES="$repo/build" git apply "$prefix.patch"
shasum -a 256 -c "$prefix.before.sha256"
shasum -a 256 -c "$prefix.after.sha256"
shasum -a 256 "$prefix.patch"
"${CC:-cc}" --version | head -n 1
"${CC:-cc}" -std=c11 -Wall -Wextra -Werror -Wconversion -fsanitize=undefined \
    -I pkg/ui/linux "$repo/fixtures/linux-dpi/wayland_buffer_plan.c" -o plan
./plan
