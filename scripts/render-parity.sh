#!/bin/bash
# A local, network-free #41 explicit fallback policy & CPU-oracle/Metal-offscreen parity gate against Blood v0.0.22.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
if [[ $# != 1 && !( $# == 2 && $2 == --build-only ) ]]; then
    echo "usage: $0 <Blood-v0.0.22-directory> [--build-only]" >&2
    exit 2
fi
mode=${2:-run}
pin=$(cd "$1" && pwd)
[[ $(uname -s) == Darwin && $(uname -m) == arm64 ]] || { echo 'BLOCKED: render-parity requires an arm64 Mac' >&2; exit 2; }
archive=blood-0.0.22-macos-arm64.tar.gz
release=c25990eff1787df0a1be04a66173f5f46c32d0c9c90766ec3b28a70d6f17d5c4
source=0d07ddcf89721ce27cff19f8a346029fc0f28937
ui_tree=7111e3714d6d4dee768ee731dde412490493e1c9
[[ $(shasum -a 256 "$pin/$archive" | cut -d ' ' -f1) == "$release" ]]
grep -Fxq "$release  $archive" "$pin/SHA256SUMS.txt"
[[ $(git -C "$pin/source" rev-parse HEAD) == "$source" ]]
[[ $(git -C "$pin/source" rev-parse "$source:pkg/ui") == "$ui_tree" ]]

# Portability guard: engine/*.blood must stay host-agnostic.
if grep -rnE 'ui\.Window|ui\.WindowHost|MacReceiptHost|vein_host_mac|blood_mac_' "$repo/engine/"*.blood; then
    echo "FAIL: engine/*.blood must remain 100% portable without Window/Mac host references" >&2
    exit 1
fi

mkdir -p "$repo/build"
out=$(mktemp -d "$repo/build/render-parity.XXXXXX")
mkdir "$out/toolchain" "$out/ws"
printf 'Evidence directory: %s\n' "$out"
tar -xzf "$pin/$archive" -C "$out/toolchain"
blood="$out/toolchain/blood"
export BLOOD_STD_STORE="$out/toolchain/std-store"
export BLOOD_OBJ_CACHE="$out/obj-cache" BLOOD_PKG_CACHE="$out/pkg-cache" BLOOD_NO_VERDICT_CACHE=1
export BLOOD_TEST_TIMEOUT_MS="${BLOOD_TEST_TIMEOUT_MS:-120000}"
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

mkdir "$out/ws/fixtures"
cp -R "$repo/fixtures/render-parity" "$out/ws/fixtures/render-parity"
cp -R "$repo/engine" "$out/ws/engine"
cp "$repo/fixtures/render-parity/staged_native.blood.txt" "$out/ws/engine/render_parity_fixture_native.blood"
cp -R "$repo/assets" "$out/ws/assets"
cat > "$out/ws/workspace.blood" <<'WORKSPACE'
Workspace { members: ["pkg/ui", "pkg/ui/authority", "pkg/ui/doc", "pkg/ui/handoff", "pkg/ui/render_plan", "pkg/ui/tokens", "pkg/abi", "pkg/verify", "engine", "assets", "pkg/image", "pkg/svg", "pkg/xml", "pkg/color", "fixtures/render-parity"] }
WORKSPACE

(cd "$repo" && shasum -a 256 \
    engine/*.blood assets/*.blood \
    fixtures/render-parity/*.blood fixtures/render-parity/staged_native.blood.txt fixtures/render-parity/cpu_oracle.py \
    scripts/render-parity.sh) | tee "$out/sources.sha256"

cd "$out/ws"
"$blood" --db "$out/db" test fixtures/render-parity/parity_tests.blood | tee "$out/tests.txt"
"$blood" --db "$out/db" build vein_render_parity.main -o "$out/render-parity" 2>&1 | tee "$out/native-build.txt"
(cd "$repo" && shasum -a 256 -c "$out/sources.sha256")

if [[ "$mode" == --build-only ]]; then
    printf 'Logical/build-only; no native evidence. Offscreen oracle command: python3 %q %q\n' "$repo/fixtures/render-parity/cpu_oracle.py" "$out/render-parity"
    exit 0
fi

python3 "$repo/fixtures/render-parity/cpu_oracle.py" "$out/render-parity" --out-dir "$out/artifacts-1" 2>&1 | tee "$out/native-run.txt"
python3 "$repo/fixtures/render-parity/cpu_oracle.py" "$out/render-parity" --out-dir "$out/artifacts-2" > "$out/native-run-2.txt" 2>&1
cmp -s "$out/artifacts-1/parity_bundle.json" "$out/artifacts-2/parity_bundle.json"
cmp -s "$out/artifacts-1/offscreen.bgra" "$out/artifacts-2/offscreen.bgra"
cmp -s "$out/artifacts-1/offscreen.png" "$out/artifacts-2/offscreen.png"
cmp -s "$out/artifacts-1/cpu_oracle.png" "$out/artifacts-2/cpu_oracle.png"
cmp -s "$out/artifacts-1/oracle_diff.json" "$out/artifacts-2/oracle_diff.json"
printf 'Determinism check across independent runs: PASS (JSON/BGRA/PNG byte-identical)\n' | tee -a "$out/native-run.txt"
