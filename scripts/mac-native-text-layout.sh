#!/bin/bash
# No device, window or display. Compare exact CoreText shape/origin and CPU bitmap output.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
[[ $# == 1 ]] || { echo "usage: $0 <Blood-v0.0.22-directory>" >&2; exit 2; }
pin=$(cd "$1" && pwd)
source=0d07ddcf89721ce27cff19f8a346029fc0f28937
[[ $(uname -s) == Darwin && $(uname -m) == arm64 ]]
[[ $(git -C "$pin/source" rev-parse "$source:pkg/ui") == 7111e3714d6d4dee768ee731dde412490493e1c9 ]]
out=$(mktemp -d /tmp/vein-native-layout.XXXXXX)
mkdir "$out/ws"
echo "Evidence directory: $out"
git -C "$pin/source" archive "$source" pkg/ui pkg/abi pkg/verify | tar -xf - -C "$out/ws"
for patch in constraint-flow overlay-anchors planned-grid composite-semantics environment mac-receipts mac-native-text mac-native-offsets; do
    "$repo/scripts/stage-$patch.sh" "$out/ws"
done
p="$out/ws/pkg/ui/mac"
cp "$p/metal_mac.m" "$p/metal_stock.m"
fixture="$repo/fixtures/mac-native-text-layout"
python3 "$fixture/stock_layout_oracle.py" "$p/metal_stock.m" "$p/stock_layout_oracle.h"
"$repo/scripts/stage-mac-native-layout.sh" "$out/ws"
for mode in normal test; do
    flags=()
    if [[ $mode == test ]]; then flags=(-DUI_METAL_TEST); fi
    xcrun clang -std=c23 -fobjc-arc -Wall -Wextra -Wshadow -Werror -Wstrict-prototypes ${flags[@]+"${flags[@]}"} -fsyntax-only "$p/metal_mac.m"
done
for mode in stock patched; do
    flags=()
    if [[ $mode == stock ]]; then flags=(-DSTOCK); fi
    xcrun clang -std=c23 -fobjc-arc -O1 -ffunction-sections -Wl,-dead_strip ${flags[@]+"${flags[@]}"} -I "$p" "$fixture/probe.m" \
        -framework AppKit -framework Metal -framework QuartzCore -framework CoreText -framework CoreGraphics \
        -framework ImageIO -framework UniformTypeIdentifiers -framework CoreVideo -framework IOSurface -o "$out/$mode"
    "$out/$mode" > "$out/$mode.txt"
done
xcrun clang -std=c23 -fobjc-arc -O1 -Wall -Wextra -Werror -DTEXT_ONLY -I "$p" "$fixture/probe.m" \
    -framework AppKit -framework CoreText -framework CoreGraphics -o "$out/native"
"$out/native" > "$out/native.txt"
cmp "$out/stock.txt" "$out/patched.txt"
cmp "$out/stock.txt" "$out/native.txt"
[[ $(grep -c '^bitmap ' "$out/native.txt") == 24 ]]
grep -q '^TEXT_LAYOUT_OK$' "$out/native.txt"
otool -L "$out/native" | tee "$out/native-link.txt"
! grep -Ei '/Metal\.framework/' "$out/native-link.txt"
shasum -a 256 "$out/"{stock,patched,native}.txt
echo NATIVE_LAYOUT_PARITY_OK
