#!/bin/bash
# A local, network-free precise displayed-shape picking gate against a release archive and its matching source checkout.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
if [[ $# != 1 && !( $# == 2 && ( $2 == --build-only || $2 == --tests-only ) ) ]]; then
    echo "usage: $0 <Blood-v0.0.22-directory> [--build-only|--tests-only]" >&2
    exit 2
fi
mode=${2:-run}
pin=$(cd "$1" && pwd)
[[ $(uname -s) == Darwin && $(uname -m) == arm64 ]] || { echo 'BLOCKED: this spatial pick gate requires an arm64 Mac' >&2; exit 2; }
archive=blood-0.0.22-macos-arm64.tar.gz
release=c25990eff1787df0a1be04a66173f5f46c32d0c9c90766ec3b28a70d6f17d5c4
source=0d07ddcf89721ce27cff19f8a346029fc0f28937
ui_tree=7111e3714d6d4dee768ee731dde412490493e1c9
[[ $(shasum -a 256 "$pin/$archive" | cut -d ' ' -f1) == "$release" ]]
grep -Fxq "$release  $archive" "$pin/SHA256SUMS.txt"
[[ $(git -C "$pin/source" rev-parse HEAD) == "$source" ]]
[[ $(git -C "$pin/source" rev-parse "$source:pkg/ui") == "$ui_tree" ]]
mkdir -p "$repo/build"
out=$(mktemp -d "$repo/build/spatial-pick.XXXXXX")
mkdir "$out/toolchain" "$out/ws"
printf 'Evidence directory: %s\n' "$out"
tar -xzf "$pin/$archive" -C "$out/toolchain"
blood="$out/toolchain/blood"
export BLOOD_STD_STORE="$out/toolchain/std-store"
export BLOOD_OBJ_CACHE="$out/obj-cache" BLOOD_PKG_CACHE="$out/pkg-cache" BLOOD_NO_VERDICT_CACHE=1
{
    echo "archive_sha256=$release source=$source ui_tree=$ui_tree"
    shasum -a 256 "$blood" "$BLOOD_STD_STORE/sysroot.k2" | awk '{ print $1 }'
    "$blood" --version
    uname -m; sw_vers; xcrun clang --version
} | tee "$out/pin.txt"
[[ $(shasum -a 256 "$blood" | cut -d ' ' -f1) == ebe937efe9b4639d2767c8978a81a69ca41f9a3b7ffab14624a953df24d551c4 ]]
[[ $(shasum -a 256 "$BLOOD_STD_STORE/sysroot.k2" | cut -d ' ' -f1) == a3a0b3f0030d78f3f2c8b5f44d7ee8c0202586e443aa8e42e998e649ab2a5d48 ]]
git -C "$pin/source" archive "$source" pkg/ui pkg/abi pkg/verify | tar -xf - -C "$out/ws"
for patch in constraint-flow overlay-anchors planned-grid composite-semantics environment; do
    "$repo/scripts/stage-$patch.sh" "$out/ws" | tee "$out/$patch-patch.txt"
done
mkdir "$out/ws/fixtures"
cp -R "$repo/engine" "$out/ws/engine"
for fixture in spatial-pick spatial-viewport spatial-paint framework-exam keyed-collection identity; do
    cp -R "$repo/fixtures/$fixture" "$out/ws/fixtures/"
done
mv "$out/ws/fixtures/framework-exam/dashboard.blood" "$out/ws/engine/exam_dashboard.blood"
cat > "$out/ws/workspace.blood" <<'WORKSPACE'
Workspace { members: ["pkg/ui", "pkg/ui/authority", "pkg/ui/doc", "pkg/ui/handoff", "pkg/ui/render_plan", "pkg/ui/tokens", "pkg/abi", "pkg/verify", "engine", "fixtures/spatial-pick", "fixtures/spatial-viewport", "fixtures/spatial-paint", "fixtures/framework-exam", "fixtures/keyed-collection", "fixtures/identity"] }
WORKSPACE
(cd "$repo" && shasum -a 256 engine/*.blood fixtures/spatial-pick/* fixtures/spatial-viewport/* fixtures/spatial-paint/* fixtures/framework-exam/*.blood fixtures/keyed-collection/*.blood fixtures/identity/*.blood scripts/spatial-pick.sh scripts/render-replay-offscreen.py scripts/stage-*.sh patches/*) | tee "$out/sources.sha256"
cd "$out/ws"
if [[ "$mode" == --tests-only ]]; then
    "$blood" --db "$out/db" test "fixtures/spatial-pick/pick_tests.blood" | tee "$out/spatial-pick-pick_tests.txt"
    "$blood" --db "$out/db" test "fixtures/spatial-pick/regression_tests.blood" | tee "$out/spatial-pick-regression_tests.txt"
    exit 0
fi
for item in spatial-pick/pick_tests spatial-pick/regression_tests spatial-viewport/viewport_tests spatial-viewport/oracle_tests spatial-paint/paint_tests framework-exam/exam_tests keyed-collection/collection_tests identity/identity_tests; do
    "$blood" --db "$out/db" test "fixtures/$item.blood" | tee "$out/${item//\//-}.txt"
done
if [[ -f fixtures/spatial-pick/staged-native.blood.txt && -f fixtures/spatial-pick/native-main.blood.txt ]]; then
    cp fixtures/spatial-pick/staged-native.blood.txt engine/spatial_pick_native_fixture.blood
    cp fixtures/spatial-pick/native-main.blood.txt fixtures/spatial-pick/main.blood
    "$blood" --db "$out/db" build vein_spatial_pick.main -o "$out/spatial-pick" 2>&1 | tee "$out/native-build.txt"
    (cd "$repo" && shasum -a 256 -c "$out/sources.sha256")
    if [[ "$mode" == --build-only ]]; then
        printf 'Logical/build-only; no native evidence. Offscreen command: python3 %q %q\n' "$repo/scripts/render-replay-offscreen.py" "$out/spatial-pick"
        exit 0
    fi
    python3 "$repo/scripts/render-replay-offscreen.py" "$out/spatial-pick" 2>&1 | tee "$out/native-run.txt"
fi
