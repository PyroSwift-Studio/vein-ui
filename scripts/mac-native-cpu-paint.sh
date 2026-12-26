#!/bin/bash
# Explicit diagnostic build; native run opens/closes only its own noninteractive window.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
[[ $# == 1 || ( $# == 2 && $2 == --confirm-owned-window ) ]] || { echo "usage: $0 <Blood-v0.0.22-directory> [--confirm-owned-window]" >&2; exit 2; }
pin=$(cd "$1" && pwd)
source=0d07ddcf89721ce27cff19f8a346029fc0f28937
[[ $(uname -s) == Darwin && $(uname -m) == arm64 ]]
[[ $(git -C "$pin/source" rev-parse "$source:pkg/ui") == 7111e3714d6d4dee768ee731dde412490493e1c9 ]]
out=$(mktemp -d /tmp/vein-mac-cpu-host.XXXXXX)
mkdir "$out/ws"
echo "Evidence directory: $out"
git -C "$pin/source" archive "$source" pkg/ui pkg/abi pkg/verify | tar -xf - -C "$out/ws"
for patch in constraint-flow overlay-anchors planned-grid composite-semantics environment mac-receipts mac-native-text mac-native-offsets mac-native-layout mac-input mac-a11y mac-native-cpu-host mac-native-cpu-paint; do
    "$repo/scripts/stage-$patch.sh" "$out/ws"
done
p="$out/ws/pkg/ui/mac"
xcrun clang -std=c23 -fobjc-arc -Wall -Wextra -Wshadow -Werror -Wstrict-prototypes -fsyntax-only "$p/shell_mac.m" "$p/metal_mac.m" "$p/a11y_mac.m"
xcrun clang -std=c23 -fobjc-arc -Wall -Wextra -Werror -O1 -I"$p" "$repo/fixtures/mac-native-cpu-paint/probe.m" "$p/shell_mac.m" "$p/metal_mac.m" "$p/a11y_mac.m" \
    -framework Cocoa -framework Metal -framework QuartzCore -framework CoreText -framework CoreGraphics -framework ImageIO -framework UniformTypeIdentifiers \
    -framework Carbon -framework CoreVideo -framework IOSurface -o "$out/cpu-host"
shasum -a 256 "$out/cpu-host"
if [[ ${2:-} == --confirm-owned-window ]]; then
    "$out/cpu-host" 2>&1 | tee "$out/native.txt"
    grep -q '^MAC_CPU_HOST_OK accepted_bitmap_not_receipt read_only no_metal native_close$' "$out/native.txt"
fi
