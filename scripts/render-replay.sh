#!/bin/bash
# A local, network-free replay gate against a release archive and its matching source checkout.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
if [[ $# != 1 && !( $# == 2 && $2 == --build-only ) ]]; then echo "usage: $0 <Blood-v0.0.22-directory> [--build-only]" >&2; exit 2; fi
mode=${2:-run}
pin=$(cd "$1" && pwd)
[[ $(uname -s) == Darwin && $(uname -m) == arm64 ]] || { echo 'BLOCKED: this replay gate requires an arm64 Mac' >&2; exit 2; }
archive=blood-0.0.22-macos-arm64.tar.gz
release=c25990eff1787df0a1be04a66173f5f46c32d0c9c90766ec3b28a70d6f17d5c4
source=0d07ddcf89721ce27cff19f8a346029fc0f28937
ui_tree=7111e3714d6d4dee768ee731dde412490493e1c9
[[ $(shasum -a 256 "$pin/$archive" | cut -d ' ' -f1) == "$release" ]]
grep -Fxq "$release  $archive" "$pin/SHA256SUMS.txt"
[[ $(git -C "$pin/source" rev-parse HEAD) == "$source" ]]
[[ $(git -C "$pin/source" rev-parse "$source:pkg/ui") == "$ui_tree" ]]
mkdir -p "$repo/build"
out=$(mktemp -d "$repo/build/render-replay.XXXXXX")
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
git -C "$pin/source" archive "$source" pkg/ui pkg/abi pkg/verify pkg/image pkg/svg pkg/xml pkg/color | tar -xf - -C "$out/ws"
"$repo/scripts/stage-constraint-flow.sh" "$out/ws" | tee "$out/constraint-flow-patch.txt"
"$repo/scripts/stage-overlay-anchors.sh" "$out/ws" | tee "$out/overlay-anchors-patch.txt"
"$repo/scripts/stage-planned-grid.sh" "$out/ws" | tee "$out/planned-grid-patch.txt"
"$repo/scripts/stage-composite-semantics.sh" "$out/ws" | tee "$out/composite-semantics-patch.txt"
"$repo/scripts/stage-environment.sh" "$out/ws" | tee "$out/environment-patch.txt"
"$repo/scripts/stage-gif-accessors.sh" "$out/ws" | tee "$out/gif-accessor-patch.txt"
mkdir "$out/ws/fixtures"
cp -R "$repo/fixtures/render-replay" "$out/ws/fixtures/render-replay"
cp -R "$repo/engine" "$out/ws/engine"
cp "$repo/fixtures/render-replay/staged-model.blood.txt" "$out/ws/engine/render_replay_fixture_model.blood"
cp "$repo/fixtures/render-replay/staged-native.blood.txt" "$out/ws/engine/render_replay_fixture_native.blood"
cp -R "$repo/assets" "$out/ws/assets"
cat > "$out/ws/workspace.blood" <<'WORKSPACE'
Workspace { members: ["pkg/ui", "pkg/ui/authority", "pkg/ui/doc", "pkg/ui/handoff", "pkg/ui/render_plan", "pkg/ui/tokens", "pkg/abi", "pkg/verify", "engine", "assets", "pkg/image", "pkg/svg", "pkg/xml", "pkg/color", "fixtures/render-replay"] }
WORKSPACE
(cd "$repo" && shasum -a 256 engine/*.blood assets/*.blood fixtures/render-replay/*.blood fixtures/render-replay/*.blood.txt fixtures/render-replay/negative/*.blood.txt scripts/render-replay.sh scripts/render-replay-offscreen.py) | tee "$out/sources.sha256"
cd "$out/ws"
"$blood" --db "$out/db" test fixtures/render-replay/replay_tests.blood | tee "$out/tests.txt"
# One former bypass at a time: neither a different Window nor a FakeShell
# preparation can reach a production offscreen forwarding API.
cp fixtures/render-replay/replay_tests.blood "$out/positive.blood"
for negative in fixtures/render-replay/negative/*.blood.txt; do
    name=$(basename "$negative" .blood.txt)
    cp "$negative" fixtures/render-replay/replay_tests.blood
    result=0
    "$blood" --db "$out/db" test fixtures/render-replay/replay_tests.blood > "$out/$name.txt" 2>&1 || result=$?
    cat "$out/$name.txt"
    printf 'exit=%s\n' "$result" | tee -a "$out/$name.txt"
    [[ "$result" == 2 ]]
    case "$name" in
        cross-window|fakeshell-window) expected='rejected dot_call: present_offscreen' ;;
        private-scene) expected='rejected sealed_field_write: scene' ;;
        *) echo "Unknown negative: $name" >&2; exit 1 ;;
    esac
    grep -q "$expected" "$out/$name.txt"
    grep -q 'picked=1 executed=0 passed=0 failed=0 skipped=0 refused=1' "$out/$name.txt"
done
cp "$out/positive.blood" fixtures/render-replay/replay_tests.blood
"$blood" --db "$out/db" build vein_render_replay.main -o "$out/render-replay" 2>&1 | tee "$out/native-build.txt"
# This executable opens only the fixture's native Headless window.
(cd "$repo" && shasum -a 256 -c "$out/sources.sha256")
if [[ "$mode" == --build-only ]]; then
    printf 'Logical/build-only; no native evidence. Offscreen command: python3 %q %q\n' "$repo/scripts/render-replay-offscreen.py" "$out/render-replay"
    exit 0
fi
python3 "$repo/scripts/render-replay-offscreen.py" "$out/render-replay" --out-dir "$out/artifacts-1" 2>&1 | tee "$out/native-run.txt"
python3 "$repo/scripts/render-replay-offscreen.py" "$out/render-replay" --out-dir "$out/artifacts-2" > "$out/native-run-2.txt" 2>&1
cmp -s "$out/artifacts-1/replay_bundle.json" "$out/artifacts-2/replay_bundle.json"
cmp -s "$out/artifacts-1/replay_trace.json" "$out/artifacts-2/replay_trace.json"
cmp -s "$out/artifacts-1/semantic_snapshot.json" "$out/artifacts-2/semantic_snapshot.json"
cmp -s "$out/artifacts-1/geometry_resource_snapshot.json" "$out/artifacts-2/geometry_resource_snapshot.json"
cmp -s "$out/artifacts-1/offscreen.bgra" "$out/artifacts-2/offscreen.bgra"
cmp -s "$out/artifacts-1/offscreen.png" "$out/artifacts-2/offscreen.png"
printf 'Determinism check across independent runs: PASS (JSON/BGRA/PNG byte-identical)\n' | tee -a "$out/native-run.txt"
