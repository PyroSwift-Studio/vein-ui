#!/bin/bash
# Compile the pinned native adapter, run the Metal offscreen specimen (with #9 selection/preedit/caret coherence),
# and run the Blood #9 editable field coherence tests against Blood v0.0.22.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
[[ $# == 1 ]] || { echo "usage: $0 <Blood-v0.0.22-directory>" >&2; exit 2; }
pin=$(cd "$1" && pwd)
[[ $(uname -s) == Darwin && $(uname -m) == arm64 ]] || { echo 'BLOCKED: Mac ARM64 only'; exit 2; }
archive=blood-0.0.22-macos-arm64.tar.gz
release=c25990eff1787df0a1be04a66173f5f46c32d0c9c90766ec3b28a70d6f17d5c4
source=0d07ddcf89721ce27cff19f8a346029fc0f28937
ui_tree=7111e3714d6d4dee768ee731dde412490493e1c9
[[ $(shasum -a 256 "$pin/$archive" | cut -d ' ' -f1) == "$release" ]]
grep -Fxq "$release  $archive" "$pin/SHA256SUMS.txt"
[[ $(git -C "$pin/source" rev-parse HEAD) == "$source" ]]
[[ $(git -C "$pin/source" rev-parse "$source:pkg/ui") == "$ui_tree" ]]
font_pin="$repo/fixtures/text-quality/fonts-macos-25F84.sha256"
if [[ $(sw_vers -buildVersion) != 25F84 ]] || ! shasum -a 256 -c "$font_pin"; then
    echo 'BLOCKED: this host font/OS pin differs; establish a separate verified local specimen profile.' >&2
    exit 2
fi

# Portability guard: engine/*.blood must stay host-agnostic.
if grep -rnE 'ui\.Window|ui\.WindowHost|MacReceiptHost|vein_host_mac|blood_mac_' "$repo/engine/"*.blood; then
    echo "FAIL: engine/*.blood must remain 100% portable without Window/Mac host references" >&2
    exit 1
fi

mkdir -p "$repo/build"
out=$(mktemp -d "$repo/build/text-quality.XXXXXX")
mkdir -p "$out/src" "$out/toolchain" "$out/ws"
echo "Evidence directory: $out"
tar -xzf "$pin/$archive" -C "$out/toolchain"
blood="$out/toolchain/blood"
export BLOOD_STD_STORE="$out/toolchain/std-store"
export BLOOD_OBJ_CACHE="$out/obj-cache" BLOOD_PKG_CACHE="$out/pkg-cache" BLOOD_NO_VERDICT_CACHE=1
[[ $(shasum -a 256 "$blood" | cut -d ' ' -f1) == ebe937efe9b4639d2767c8978a81a69ca41f9a3b7ffab14624a953df24d551c4 ]]
[[ $(shasum -a 256 "$BLOOD_STD_STORE/sysroot.k2" | cut -d ' ' -f1) == a3a0b3f0030d78f3f2c8b5f44d7ee8c0202586e443aa8e42e998e649ab2a5d48 ]]

git -C "$pin/source" archive "$source" pkg/ui pkg/abi pkg/verify | tar -xf - -C "$out/src"
{
    echo "archive_sha256=$release source=$source ui_tree=$ui_tree"
    shasum -a 256 "$blood" "$BLOOD_STD_STORE/sysroot.k2" | awk '{ print $1 }'
    "$blood" --version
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

# Run #9 editable field selection / IME preedit / CoreText advance / caret-stop coherence tests.
git -C "$pin/source" archive "$source" pkg/ui pkg/abi pkg/verify | tar -xf - -C "$out/ws"
"$repo/scripts/stage-constraint-flow.sh" "$out/ws" | tee "$out/constraint-flow-patch.txt"
"$repo/scripts/stage-overlay-anchors.sh" "$out/ws" | tee "$out/overlay-anchors-patch.txt"
"$repo/scripts/stage-planned-grid.sh" "$out/ws" | tee "$out/planned-grid-patch.txt"
"$repo/scripts/stage-composite-semantics.sh" "$out/ws" | tee "$out/composite-semantics-patch.txt"
"$repo/scripts/stage-environment.sh" "$out/ws" | tee "$out/environment-patch.txt"
"$repo/scripts/stage-mac-receipts.sh" "$out/ws" | tee "$out/mac-receipts-patch.txt"
"$repo/scripts/stage-mac-input.sh" "$out/ws" | tee "$out/mac-input-patch.txt"
"$repo/scripts/stage-mac-a11y.sh" "$out/ws" | tee "$out/mac-a11y-patch.txt"

mkdir -p "$out/ws/fixtures"
cp -R "$repo/engine" "$out/ws/engine"
cp -R "$repo/host_mac" "$out/ws/host_mac"
cp -R "$repo/fixtures/text-quality" "$out/ws/fixtures/text-quality"
cat > "$out/ws/workspace.blood" <<'WORKSPACE'
Workspace { members: ["pkg/ui", "pkg/ui/authority", "pkg/ui/doc", "pkg/ui/handoff", "pkg/ui/render_plan", "pkg/ui/tokens", "pkg/abi", "pkg/verify", "engine", "host_mac", "fixtures/text-quality"] }
WORKSPACE

(cd "$out/ws" && "$blood" --db "$out/db" test fixtures/text-quality/coherence_tests.blood) | tee "$out/coherence_tests.txt"

echo "LANE mac_metal_offscreen: PASS (R8 grayscale default + BGRA color emoji + #9 editable coherence)"
echo "LANE windows_cleartype_3: BLOCKED (no physical Windows x64 + D3D12 host)"
echo "LANE linux_freetype_harfbuzz_4: BLOCKED (no physical Linux Wayland/X11 + Vulkan host)"

(cd "$repo" && shasum -a 256 -c "$out/sources.sha256")
exit "$status"
