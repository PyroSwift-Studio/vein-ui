#!/bin/bash
# A local, network-free 10k spatial viewport gate against a release archive and its matching source checkout.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
if [[ $# != 1 && !( $# == 2 && $2 == --build-only ) ]]; then echo "usage: $0 <Blood-v0.0.22-directory> [--build-only]" >&2; exit 2; fi
mode=${2:-run}
pin=$(cd "$1" && pwd)
[[ $(uname -s) == Darwin && $(uname -m) == arm64 ]] || { echo 'BLOCKED: this spatial viewport gate requires an arm64 Mac' >&2; exit 2; }
archive=blood-0.0.22-macos-arm64.tar.gz
release=c25990eff1787df0a1be04a66173f5f46c32d0c9c90766ec3b28a70d6f17d5c4
source=0d07ddcf89721ce27cff19f8a346029fc0f28937
ui_tree=7111e3714d6d4dee768ee731dde412490493e1c9
[[ $(shasum -a 256 "$pin/$archive" | cut -d ' ' -f1) == "$release" ]]
grep -Fxq "$release  $archive" "$pin/SHA256SUMS.txt"
[[ $(git -C "$pin/source" rev-parse HEAD) == "$source" ]]
[[ $(git -C "$pin/source" rev-parse "$source:pkg/ui") == "$ui_tree" ]]
mkdir -p "$repo/build"
out=$(mktemp -d "$repo/build/spatial-viewport.XXXXXX")
mkdir "$out/toolchain" "$out/ws"
printf 'Evidence directory: %s\n' "$out"
# Fresh extraction avoids trusting a possibly changed installed std-store; only the pinned Git tree is staged.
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
for fixture in spatial-viewport spatial-paint framework-exam keyed-collection identity; do
    cp -R "$repo/fixtures/$fixture" "$out/ws/fixtures/"
done
mv "$out/ws/fixtures/framework-exam/dashboard.blood" "$out/ws/engine/exam_dashboard.blood"
cat > "$out/ws/workspace.blood" <<'WORKSPACE'
Workspace { members: ["pkg/ui", "pkg/ui/authority", "pkg/ui/doc", "pkg/ui/handoff", "pkg/ui/render_plan", "pkg/ui/tokens", "pkg/abi", "pkg/verify", "engine", "fixtures/spatial-viewport", "fixtures/spatial-paint", "fixtures/framework-exam", "fixtures/keyed-collection", "fixtures/identity"] }
WORKSPACE
(cd "$repo" && shasum -a 256 engine/*.blood fixtures/spatial-viewport/* fixtures/spatial-paint/* fixtures/framework-exam/*.blood fixtures/keyed-collection/*.blood fixtures/identity/*.blood scripts/spatial-viewport.sh scripts/render-replay-offscreen.py scripts/stage-*.sh patches/*) | tee "$out/sources.sha256"
cd "$out/ws"
for item in spatial-viewport/viewport_tests spatial-viewport/oracle_tests spatial-viewport/regression_tests spatial-paint/paint_tests framework-exam/exam_tests keyed-collection/collection_tests identity/identity_tests; do
    "$blood" --db "$out/db" test "fixtures/$item.blood" | tee "$out/${item//\//-}.txt"
done
# This helper is staged only after logical tests. It is not a production API.
cp fixtures/spatial-viewport/staged-native.blood.txt engine/spatial_viewport_native_fixture.blood
cp fixtures/spatial-viewport/native-main.blood.txt fixtures/spatial-viewport/main.blood
"$blood" --db "$out/db" build vein_spatial_viewport.main -o "$out/spatial-viewport" 2>&1 | tee "$out/native-build.txt"
(cd "$repo" && shasum -a 256 -c "$out/sources.sha256")
if [[ "$mode" == --build-only ]]; then
    printf 'Logical/build-only; no native evidence. Offscreen command: python3 %q %q\n' "$repo/scripts/render-replay-offscreen.py" "$out/spatial-viewport"
    exit 0
fi
python3 "$repo/scripts/render-replay-offscreen.py" "$out/spatial-viewport" 2>&1 | tee "$out/native-run.txt"
