#!/bin/bash
# Compile the pinned native adapter and run a private Metal offscreen specimen.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
[[ $# == 1 ]] || { echo "usage: $0 <Blood-v0.0.22-directory>" >&2; exit 2; }
pin=$(cd "$1" && pwd)
[[ $(uname -s) == Darwin && $(uname -m) == arm64 ]] || { echo 'BLOCKED: Mac ARM64 only'; exit 2; }
source=0d07ddcf89721ce27cff19f8a346029fc0f28937
ui_tree=7111e3714d6d4dee768ee731dde412490493e1c9
[[ $(git -C "$pin/source" rev-parse HEAD) == "$source" ]]
[[ $(git -C "$pin/source" rev-parse "$source:pkg/ui") == "$ui_tree" ]]
font_pin="$repo/fixtures/text-quality/fonts-macos-25F84.sha256"
if [[ $(sw_vers -buildVersion) != 25F84 ]] || ! shasum -a 256 -c "$font_pin"; then
    echo 'BLOCKED: this host font/OS pin differs; establish a separate verified local specimen profile.' >&2
    exit 2
fi
mkdir -p "$repo/build"
out=$(mktemp -d "$repo/build/text-quality.XXXXXX")
mkdir "$out/src"
echo "Evidence directory: $out"
git -C "$pin/source" archive "$source" pkg/ui | tar -xf - -C "$out/src"
{
    echo "source=$source ui_tree=$ui_tree"
    sw_vers
    uname -m
    xcrun clang --version
    shasum -a 256 /System/Library/Fonts/Menlo.ttc /System/Library/Fonts/HelveticaNeue.ttc
} | tee "$out/pin.txt"
(cd "$repo" && shasum -a 256 fixtures/text-quality/* scripts/text-quality.sh) | tee "$out/sources.sha256"
git -C "$repo" rev-parse HEAD 'HEAD^{tree}' | tee "$out/git.txt"
p="$out/src/pkg/ui/mac"
xcrun clang -std=c23 -Wall -Wextra -Werror -fobjc-arc -DUI_METAL_TEST -I"$p" \
    "$repo/fixtures/text-quality/mac-specimen.m" "$p/metal_mac.m" "$p/shell_mac.m" "$p/a11y_mac.m" \
    -framework Cocoa -framework Metal -framework QuartzCore -framework CoreText \
    -framework ImageIO -framework UniformTypeIdentifiers -framework Carbon \
    -framework CoreVideo -framework IOSurface -o "$out/text-quality" > "$out/build.txt" 2>&1 ||
    { cat "$out/build.txt"; exit 1; }
status=0
"$out/text-quality" "$out" > "$out/native.txt" 2>&1 || status=$?
cat "$out/native.txt"
echo "native_exit=$status" | tee "$out/exit.txt"
# Record actual CoreText fallback URLs, never copy fonts or read user font directories.
awk -F '\t' '$1=="FONT" {print $3}' "$out/native.txt" | sort -u | while IFS= read -r f; do
    [[ "$f" == /System/Library/* || "$f" == /Library/Apple/System/Library/* ]] || { echo 'Unexpected non-system font'; exit 1; }
    shasum -a 256 "$f"
done | tee "$out/resolved-fonts.sha256"
if [[ "$status" == 0 ]]; then
    diff -u "$font_pin" "$out/resolved-fonts.sha256" ||
        { echo 'BLOCKED: actual fallback font set differs from the pinned specimen'; exit 2; }
fi
(cd "$repo" && shasum -a 256 -c "$out/sources.sha256")
exit "$status"
