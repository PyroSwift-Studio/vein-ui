#!/bin/bash
# Integrated native rendering qualification gate (#43) for all six portable asset adapters.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
if [[ $# != 1 && !( $# == 2 && ( $2 == --test-only || $2 == --build-only ) ) ]]; then
    echo "usage: $0 <Blood-v0.0.22-directory> [--test-only|--build-only]" >&2
    exit 2
fi
mode=${2:-run}
pin=$(cd "$1" && pwd)
if [[ $(uname -s) != Darwin || $(uname -m) != arm64 ]]; then
    echo 'BLOCKED: native-assets Mac Metal lane requires an arm64 Mac; Windows D3D12 (#3) and Linux Vulkan (#4) are BLOCKED.' >&2
    exit 2
fi
archive=blood-0.0.22-macos-arm64.tar.gz
release=c25990eff1787df0a1be04a66173f5f46c32d0c9c90766ec3b28a70d6f17d5c4
source=0d07ddcf89721ce27cff19f8a346029fc0f28937
ui_tree=7111e3714d6d4dee768ee731dde412490493e1c9
[[ $(shasum -a 256 "$pin/$archive" | cut -d ' ' -f1) == "$release" ]]
grep -Fxq "$release  $archive" "$pin/SHA256SUMS.txt"
[[ $(git -C "$pin/source" rev-parse HEAD) == "$source" ]]
[[ $(git -C "$pin/source" rev-parse "$source:pkg/ui") == "$ui_tree" ]]

# Portability guard: engine/*.blood and assets/*.blood must stay host-agnostic.
if grep -rnE 'ui\.Window|ui\.WindowHost|MacReceiptHost|vein_host_mac|blood_mac_' "$repo/engine/"*.blood "$repo/assets/"*.blood; then
    echo "FAIL: engine/*.blood and assets/*.blood must remain 100% portable without Window/Mac host references" >&2
    exit 1
fi

mkdir -p "$repo/build"
out=$(mktemp -d "$repo/build/native-assets.XXXXXX")
mkdir "$out/toolchain" "$out/ws"
printf 'Evidence directory: %s\n' "$out"
tar -xzf "$pin/$archive" -C "$out/toolchain"
blood="$out/toolchain/blood"
export BLOOD_STD_STORE="$out/toolchain/std-store"
export BLOOD_OBJ_CACHE="$out/obj-cache" BLOOD_PKG_CACHE="$out/pkg-cache" BLOOD_NO_VERDICT_CACHE=1
export BLOOD_TEST_TIMEOUT_MS="${BLOOD_TEST_TIMEOUT_MS:-180000}"
{
    echo "archive_sha256=$release source=$source ui_tree=$ui_tree"
    shasum -a 256 "$blood" "$BLOOD_STD_STORE/sysroot.k2" | awk '{ print $1 }'
    "$blood" --version
    uname -m; sw_vers; xcrun clang --version
} | tee "$out/pin.txt"
[[ $(shasum -a 256 "$blood" | cut -d ' ' -f1) == ebe937efe9b4639d2767c8978a81a69ca41f9a3b7ffab14624a953df24d551c4 ]]
[[ $(shasum -a 256 "$BLOOD_STD_STORE/sysroot.k2" | cut -d ' ' -f1) == a3a0b3f0030d78f3f2c8b5f44d7ee8c0202586e443aa8e42e998e649ab2a5d48 ]]

git -C "$pin/source" archive "$source" pkg/ui pkg/abi pkg/verify pkg/image pkg/svg pkg/xml pkg/color | tar -xf - -C "$out/ws"
"$repo/scripts/stage-constraint-flow.sh" "$out/ws" | tee "$out/constraint-flow-patch.txt"
"$repo/scripts/stage-overlay-anchors.sh" "$out/ws" | tee "$out/overlay-anchors-patch.txt"
"$repo/scripts/stage-planned-grid.sh" "$out/ws" | tee "$out/planned-grid-patch.txt"
"$repo/scripts/stage-composite-semantics.sh" "$out/ws" | tee "$out/composite-semantics-patch.txt"
"$repo/scripts/stage-environment.sh" "$out/ws" | tee "$out/environment-patch.txt"
"$repo/scripts/stage-gif-accessors.sh" "$out/ws" | tee "$out/gif-accessor-patch.txt"
"$repo/scripts/stage-mac-receipts.sh" "$out/ws" | tee "$out/mac-receipts-patch.txt"
"$repo/scripts/stage-mac-input.sh" "$out/ws" | tee "$out/mac-input-patch.txt"

mkdir -p "$out/ws/fixtures"
cp -R "$repo/engine" "$out/ws/engine"
cp -R "$repo/assets" "$out/ws/assets"
cp -R "$repo/host_mac" "$out/ws/host_mac"
cp -R "$repo/fixtures/native-assets" "$out/ws/fixtures/native-assets"
cat > "$out/ws/workspace.blood" <<'WORKSPACE'
Workspace { members: ["pkg/ui", "pkg/ui/authority", "pkg/ui/doc", "pkg/ui/handoff", "pkg/ui/render_plan", "pkg/ui/tokens", "pkg/abi", "pkg/verify", "pkg/image", "pkg/svg", "pkg/xml", "pkg/color", "engine", "assets", "host_mac", "fixtures/native-assets"] }
WORKSPACE

cd "$out/ws"
xcrun clang -std=c23 -fobjc-arc -Wall -Wextra -Wshadow -Werror -Wstrict-prototypes -fsyntax-only \
    pkg/ui/mac/ui_abi.h pkg/ui/mac/metal_mac.m pkg/ui/mac/shell_mac.m

"$blood" --db "$out/db" test fixtures/native-assets/native_asset_tests.blood | tee "$out/tests.txt"

if [[ "$mode" == --test-only ]]; then
    echo "Test-only run passed."
    exit 0
fi

"$blood" --db "$out/db" build vein_native_assets.main -o "$out/native_assets" | tee "$out/native_build.txt"
otool -L "$out/native_assets" > "$out/native-libs.txt"

(cd "$repo" && shasum -a 256 \
    assets/*.blood \
    engine/package.blood engine/identity.blood engine/presented.blood engine/resources.blood engine/pacing.blood \
    host_mac/package.blood host_mac/receipt.blood host_mac/resource_bridge.blood \
    fixtures/native-assets/package.blood fixtures/native-assets/asset_consumer.blood \
    fixtures/native-assets/native_asset_tests.blood fixtures/native-assets/native_main.blood \
    fixtures/native-assets/verify_assets.py fixtures/static-assets/fixture.png \
    scripts/native-assets.sh) | tee "$out/sources.sha256"
(cd "$repo" && shasum -a 256 -c "$out/sources.sha256")

if [[ "$mode" == --build-only ]]; then
    printf 'Build-only passed. Verify command: python3 %q %q\n' "$repo/fixtures/native-assets/verify_assets.py" "$out/native_assets"
    exit 0
fi

python3 "$repo/fixtures/native-assets/verify_assets.py" "$out/native_assets" --repo "$repo" --out-dir "$out/artifacts" | tee "$out/native-run.txt"
