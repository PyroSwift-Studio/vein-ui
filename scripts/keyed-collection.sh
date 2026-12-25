#!/bin/bash
# A local, network-free replay gate against a release archive and its matching source checkout.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
if [[ $# != 1 ]]; then echo "usage: $0 <Blood-v0.0.22-directory>" >&2; exit 2; fi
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
out=$(mktemp -d "$repo/build/keyed-collection.XXXXXX")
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
"$repo/scripts/stage-constraint-flow.sh" "$out/ws" | tee "$out/constraint-flow-patch.txt"
"$repo/scripts/stage-overlay-anchors.sh" "$out/ws" | tee "$out/overlay-anchors-patch.txt"
"$repo/scripts/stage-planned-grid.sh" "$out/ws" | tee "$out/planned-grid-patch.txt"
"$repo/scripts/stage-composite-semantics.sh" "$out/ws" | tee "$out/composite-semantics-patch.txt"
"$repo/scripts/stage-environment.sh" "$out/ws" | tee "$out/environment-patch.txt"
mkdir "$out/ws/fixtures"
cp -R "$repo/fixtures/identity" "$repo/fixtures/constraint-flow" "$repo/fixtures/anchored-overlays" "$repo/fixtures/composite-semantics" "$repo/fixtures/responsive-grid" "$repo/fixtures/keyed-collection" "$repo/fixtures/environment" "$out/ws/fixtures/"
cp -R "$repo/engine" "$out/ws/engine"
cat > "$out/ws/workspace.blood" <<'WORKSPACE'
Workspace { members: ["pkg/ui", "pkg/ui/authority", "pkg/ui/doc", "pkg/ui/handoff", "pkg/ui/render_plan", "pkg/ui/tokens", "pkg/abi", "pkg/verify", "engine", "fixtures/identity", "fixtures/constraint-flow", "fixtures/anchored-overlays", "fixtures/composite-semantics", "fixtures/responsive-grid", "fixtures/keyed-collection", "fixtures/environment"] }
WORKSPACE
cd "$out/ws"
for file in fixtures/keyed-collection/collection_tests.blood fixtures/environment/environment_tests.blood fixtures/composite-semantics/semantic_tests.blood fixtures/responsive-grid/responsive_tests.blood fixtures/anchored-overlays/overlay_tests.blood fixtures/constraint-flow/flow_tests.blood fixtures/identity/identity_tests.blood pkg/ui/kit/overlays_tests.blood pkg/ui/kit/tabs_tests.blood pkg/ui/slab_layout_tests.blood pkg/ui/memo_layout_tests.blood pkg/ui/a11y_tests.blood pkg/ui/gpu_abi_tests.blood pkg/ui/phase0_contract_tests.blood pkg/ui/slab_tests.blood; do
    echo "TEST $file" | tee -a "$out/tests.txt"
    "$blood" --db "$out/db" test "$file" | tee -a "$out/tests.txt"
done
cp fixtures/keyed-collection/collection_tests.blood "$out/collection-positive.blood"
for negative in fixtures/keyed-collection/negative/*.blood.txt; do
    name=$(basename "$negative" .blood.txt)
    case "$name" in
        *-clone) expected=not_copyable ;;
        *-copy) expected=invalid_copy ;;
        *-unclosed) expected=linear_not_consumed ;;
        *) echo "Unknown negative: $name" >&2; exit 1 ;;
    esac
    cp "$negative" fixtures/keyed-collection/collection_tests.blood
    result=0
    "$blood" --db "$out/db" test fixtures/keyed-collection/collection_tests.blood > "$out/$name.txt" 2>&1 || result=$?
    cat "$out/$name.txt"
    printf 'exit=%s\n' "$result" | tee -a "$out/$name.txt"
    [[ "$result" == 2 ]]
    grep -q "rejected $expected:" "$out/$name.txt"
    grep -q 'picked=1 executed=0 passed=0 failed=0 skipped=0 refused=1' "$out/$name.txt"
done
cp "$out/collection-positive.blood" fixtures/keyed-collection/collection_tests.blood
"$blood" --db "$out/db" build vein_keyed_collection.main -o "$out/collection-bench" | tee "$out/bench-build.txt"
python3 - "$out/collection-bench" <<'BENCH' | tee "$out/bench.txt"
import resource
import subprocess
import sys
p = subprocess.run([sys.argv[1]], capture_output=True, text=True)
print(p.stdout, end="")
print(p.stderr, end="")
print(f"process_peak_rss_bytes={resource.getrusage(resource.RUSAGE_CHILDREN).ru_maxrss} exit={p.returncode}")
sys.exit(p.returncode)
BENCH
(cd "$repo" && shasum -a 256 engine/*.blood fixtures/environment/*.blood fixtures/keyed-collection/*.blood fixtures/keyed-collection/negative/*.blood.txt fixtures/composite-semantics/*.blood fixtures/responsive-grid/*.blood fixtures/anchored-overlays/*.blood fixtures/constraint-flow/*.blood fixtures/identity/*.blood patches/blood-v0.0.22-flow* patches/blood-v0.0.22-anchors* patches/blood-v0.0.22-composite* patches/blood-v0.0.22-planned-grid* scripts/stage-constraint-flow.sh scripts/stage-overlay-anchors.sh scripts/stage-planned-grid.sh scripts/stage-composite-semantics.sh scripts/keyed-collection.sh patches/blood-v0.0.22-environment* scripts/stage-environment.sh) | tee "$out/sources.sha256"
(cd "$repo" && shasum -a 256 -c "$out/sources.sha256")
