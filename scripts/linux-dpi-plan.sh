#!/bin/bash
# Stage only the exact pinned Linux source and exercise internal adapter arithmetic.
# No compositor or renderer is started; --native also compiles/intercepts the native client.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
[[ $# == 1 || ( $# == 2 && $2 == --native ) ]] || { echo "usage: $0 <Blood-v0.0.22-directory> [--native]" >&2; exit 2; }
native=${2:-}
pin=$(cd "$1" && pwd)
source=0d07ddcf89721ce27cff19f8a346029fc0f28937
[[ $(git -C "$pin/source" rev-parse HEAD) == "$source" ]]
mkdir -p "$repo/build"
out=$(mktemp -d "$repo/build/linux-dpi-plan.XXXXXX")
printf 'Evidence directory: %s\n' "$out"
git -C "$pin/source" archive "$source" pkg/ui pkg/abi | tar -xf - -C "$out"
cd "$out"
prefix="$repo/patches/blood-v0.0.22-linux-dpi-plan"
[[ ! -e pkg/ui/linux/wayland_buffer_plan.h ]]
shasum -a 256 -c "$prefix.before.sha256"
GIT_CEILING_DIRECTORIES="$repo/build" git apply --check "$prefix.patch"
GIT_CEILING_DIRECTORIES="$repo/build" git apply "$prefix.patch"
shasum -a 256 -c "$prefix.before.sha256"
shasum -a 256 -c "$prefix.after.sha256"
shasum -a 256 "$prefix.patch"
adapter="$repo/patches/blood-v0.0.22-linux-dpi-native"
GIT_CEILING_DIRECTORIES="$repo/build" git apply --check "$adapter.patch"
GIT_CEILING_DIRECTORIES="$repo/build" git apply "$adapter.patch"
shasum -a 256 -c "$adapter.after.sha256"
shasum -a 256 "$adapter.patch"
shasum -a 256 "$repo/fixtures/linux-dpi/"*.c
compiler=${CC:-cc}
if [[ $native == --native ]]; then compiler=${CC:-clang}; fi
"$compiler" --version | head -n 1
"$compiler" -std=c11 -Wall -Wextra -Werror -Wconversion -fsanitize=undefined \
    -I pkg/ui/linux "$repo/fixtures/linux-dpi/wayland_buffer_plan.c" -o plan
./plan
if [[ $native == --native ]]; then
    [[ $(uname -s) == Linux ]] || { echo "BLOCKED: native lane requires Linux" >&2; exit 2; }
    # Supply private include directories explicitly, or use the installed pkg-config headers.
    flags=${VEIN_LINUX_CPPFLAGS:-}
    if [[ -z $flags ]]; then
        flags=$(pkg-config --cflags wayland-client xkbcommon xcb)
    fi
    read -r -a cppflags <<< "$flags"
    for file in shell_linux.c wayland_linux.c; do
        "$compiler" -std=c23 -Wall -Wextra -Wshadow -Werror "${cppflags[@]}" -fsyntax-only "pkg/ui/linux/$file"
    done
    "$compiler" -std=c23 -Wall -Wextra -Wshadow -Werror -ffunction-sections -fdata-sections \
        -I . "${cppflags[@]}" "$repo/fixtures/linux-dpi/actual_wayland_plan.c" -Wl,--gc-sections -lm -o actual-plan
    ./actual-plan
fi
