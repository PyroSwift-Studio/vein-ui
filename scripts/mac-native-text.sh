#!/bin/bash
# Text-only old/new/native parity. No Metal device, drawable, window, or system settings.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
[[ $# == 1 || ( $# == 2 && $2 == --field-offsets ) ]] || { echo "usage: $0 <Blood-v0.0.22-directory> [--field-offsets]" >&2; exit 2; }
pin=$(cd "$1" && pwd)
source=0d07ddcf89721ce27cff19f8a346029fc0f28937
[[ $(uname -s) == Darwin && $(uname -m) == arm64 ]]
[[ $(git -C "$pin/source" rev-parse "$source:pkg/ui") == 7111e3714d6d4dee768ee731dde412490493e1c9 ]]
out=$(mktemp -d /tmp/vein-native-text.XXXXXX)
mkdir "$out/ws"
echo "Evidence directory: $out"
git -C "$pin/source" archive "$source" pkg/ui pkg/abi pkg/verify | tar -xf - -C "$out/ws"
for patch in constraint-flow overlay-anchors planned-grid composite-semantics environment mac-receipts; do
    "$repo/scripts/stage-$patch.sh" "$out/ws"
done
p="$out/ws/pkg/ui/mac"
cp "$p/metal_mac.m" "$p/metal_stock.m"
"$repo/scripts/stage-mac-native-text.sh" "$out/ws"
extra=()
if [[ ${2:-} == --field-offsets ]]; then
    "$repo/scripts/stage-mac-native-offsets.sh" "$out/ws"
    extra=(-DTEST_OFFSETS)
fi
xcrun clang -std=c23 -fobjc-arc -Wall -Wextra -Wshadow -Werror -Wstrict-prototypes -fsyntax-only "$p/metal_mac.m"
probe="$repo/fixtures/mac-native-text/probe.m"
for mode in stock patched; do
    flags=()
    if [[ $mode == stock ]]; then flags=(-DSTOCK); fi
    xcrun clang -std=c23 -fobjc-arc -O1 -ffunction-sections -Wl,-dead_strip ${extra[@]+"${extra[@]}"} ${flags[@]+"${flags[@]}"} -I "$p" "$probe" \
        -framework AppKit -framework Metal -framework QuartzCore -framework CoreText -framework CoreGraphics \
        -framework ImageIO -framework UniformTypeIdentifiers -framework CoreVideo -framework IOSurface -o "$out/$mode"
    "$out/$mode" > "$out/$mode.txt"
done
xcrun clang -std=c23 -fobjc-arc -O1 -Wall -Wextra -Werror -DTEXT_ONLY ${extra[@]+"${extra[@]}"} -I "$p" "$probe" \
    -framework AppKit -framework CoreText -framework CoreGraphics -o "$out/native"
"$out/native" > "$out/native.txt"
cmp "$out/stock.txt" "$out/patched.txt"
grep '^text ' "$out/stock.txt" > "$out/stock-metrics.txt"
grep '^text ' "$out/native.txt" > "$out/native-metrics.txt"
cmp "$out/stock-metrics.txt" "$out/native-metrics.txt"
if [[ ${2:-} == --field-offsets ]]; then
    grep -v '^context_bytes ' "$out/native.txt" > "$out/native-comparable.txt"
    cmp "$out/stock.txt" "$out/native-comparable.txt"
    echo NATIVE_OFFSETS_PARITY_OK
fi
otool -L "$out/native" | tee "$out/native-link.txt"
! grep -Ei '/Metal\.framework/' "$out/native-link.txt"
printf 'native-context '; grep '^context_bytes ' "$out/native.txt"
printf 'renderer rows=%s standalone matching metric rows=%s\n' "$(wc -l < "$out/stock.txt" | tr -d ' ')" "$(wc -l < "$out/native-metrics.txt" | tr -d ' ')"
shasum -a 256 "$out/"{stock,patched,native}.txt
echo NATIVE_TEXT_PARITY_OK
