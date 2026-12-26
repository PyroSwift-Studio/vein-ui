#!/bin/bash
# A local, network-free portable resource gauge ledger gate against Blood v0.0.22.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
if [[ $# != 1 ]]; then echo "usage: $0 <Blood-v0.0.22-directory>" >&2; exit 2; fi
pin=$(cd "$1" && pwd)
[[ $(uname -s) == Darwin && $(uname -m) == arm64 ]] || { echo 'BLOCKED: resource-gauges requires an arm64 Mac' >&2; exit 2; }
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
out=$(mktemp -d "$repo/build/resource-gauges.XXXXXX")
mkdir "$out/toolchain" "$out/ws"
printf 'Evidence directory: %s\n' "$out"
tar -xzf "$pin/$archive" -C "$out/toolchain"
blood="$out/toolchain/blood"
export BLOOD_STD_STORE="$out/toolchain/std-store"
export BLOOD_OBJ_CACHE="$out/obj-cache" BLOOD_PKG_CACHE="$out/pkg-cache" BLOOD_NO_VERDICT_CACHE=1 BLOOD_TEST_TIMEOUT_MS=120000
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
"$repo/scripts/stage-mac-receipts.sh" "$out/ws" | tee "$out/mac-receipts-patch.txt"
"$repo/scripts/stage-mac-input.sh" "$out/ws" | tee "$out/mac-input-patch.txt"

mkdir -p "$out/ws/fixtures"
cp -R "$repo/engine" "$out/ws/engine"
cp -R "$repo/fixtures/resource-gauges" "$out/ws/fixtures/resource-gauges"
cat > "$out/ws/workspace.blood" <<'WORKSPACE'
Workspace { members: ["pkg/ui", "pkg/ui/authority", "pkg/ui/doc", "pkg/ui/handoff", "pkg/ui/render_plan", "pkg/ui/tokens", "pkg/abi", "pkg/verify", "engine", "fixtures/resource-gauges"] }
WORKSPACE

# Only tracked sources, with an exact Git commit and independently verified manifest.
git -C "$repo" diff --quiet HEAD --
head=$(git -C "$repo" rev-parse HEAD)
(cd "$repo" && shasum -a 256 engine/*.blood fixtures/resource-gauges/*.blood scripts/resource-gauges.* scripts/stage-*.sh patches/*.patch) > "$out/sources.sha256"
(cd "$repo" && shasum -a 256 -c "$out/sources.sha256" >/dev/null)
cd "$out/ws"
"$blood" --db "$out/db" test fixtures/resource-gauges/gauge_tests.blood | tee "$out/tests.txt"
"$blood" --db "$out/db" build vein_resource_gauges.main -o "$out/resource_gauges" | tee "$out/build.txt"
# Alternate the order; all six attempts are preserved, even if one fails.
failed=0
for mode in 0 1 1 0 0 1; do
    i=${i:-0}; i=$((i+1))
    python3 -I "$repo/scripts/resource-gauges.py" "$out/resource_gauges" "$mode" "$head" "$out/sources.sha256" > "$out/trial-$i.json" || failed=1
done
python3 - "$out" <<'PYCODE' || failed=1
import json, pathlib, statistics, sys
out = pathlib.Path(sys.argv[1])
rows = [json.loads((out / f"trial-{i}.json").read_text()) for i in range(1,7)]
off = [r for r in rows if r["enabled"] == 0]
on = [r for r in rows if r["enabled"] == 1]
if len(off) != 3 or len(on) != 3 or any(r["status"] != "PASS" for r in rows):
    raise SystemExit("FAIL: incomplete or failing trial(s)")
if len({r["artifact_sha256"] for r in rows}) != 1 or len({r["heap_allocations"] for r in rows}) != 1 or len({r["cumulative_heap_bytes"] for r in rows}) != 1:
    raise SystemExit("FAIL: artifact mismatch or observer allocation regression")
# Verify repeated checkpoint output, not raw private stderr or real GPU receipt.
if any(r["checkpoints"] != on[0]["checkpoints"] for r in on):
    raise SystemExit("FAIL: non-deterministic gauge output")
summary = {
    "status": "PASS",
    "scope": "portable logical fixture only",
    "samples": rows,
    "elapsed_median_ns_disabled": statistics.median([r["elapsed_ns"] for r in off]),
    "elapsed_median_ns_enabled": statistics.median([r["elapsed_ns"] for r in on]),
    "process_cpu_median_ns_disabled": statistics.median([r["process_cpu_ns"] for r in off]),
    "process_cpu_median_ns_enabled": statistics.median([r["process_cpu_ns"] for r in on]),
    "no_additional_heap_allocations": True,
    "physical_gate": "BLOCKED",
}
(out / "summary.json").write_text(json.dumps(summary, indent=2, sort_keys=True) + "\n")
print("RESOURCE_GAUGES_PORTABLE_OK")
PYCODE
(cd "$repo" && shasum -a 256 -c "$out/sources.sha256" >/dev/null)
exit "$failed"
