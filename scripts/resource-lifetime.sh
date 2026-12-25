#!/bin/bash
# A local, network-free resource & recoverable surface lifetime gate against Blood v0.0.22.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
if [[ $# != 1 ]]; then echo "usage: $0 <Blood-v0.0.22-directory>" >&2; exit 2; fi
pin=$(cd "$1" && pwd)
[[ $(uname -s) == Darwin && $(uname -m) == arm64 ]] || { echo 'BLOCKED: resource-lifetime requires an arm64 Mac' >&2; exit 2; }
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
out=$(mktemp -d "$repo/build/resource-lifetime.XXXXXX")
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
cp -R "$repo/host_mac" "$out/ws/host_mac"
cp -R "$repo/fixtures/resource-lifetime" "$out/ws/fixtures/resource-lifetime"
cat > "$out/ws/workspace.blood" <<'WORKSPACE'
Workspace { members: ["pkg/ui", "pkg/ui/authority", "pkg/ui/doc", "pkg/ui/handoff", "pkg/ui/render_plan", "pkg/ui/tokens", "pkg/abi", "pkg/verify", "engine", "host_mac", "fixtures/resource-lifetime"] }
WORKSPACE

cd "$out/ws"
"$blood" --db "$out/db" build vein_resource_lifetime.main -o "$out/resource_lifetime_native" | tee "$out/native_build.txt"
"$blood" --db "$out/db" test fixtures/resource-lifetime/resource_tests.blood | tee "$out/resource_tests.txt"

"$out/resource_lifetime_native" | tee "$out/native_run.txt"
python3 - "$out/native_run.txt" <<'PY'
from pathlib import Path
import re
import sys

log = Path(sys.argv[1]).read_text()
markers = [
    "RESOURCE_LIVE_1 ",
    "RESIZE_REPLACE_2 ",
    "HIDE_SUSPEND_3 ",
    "ADOPT_RECREATE_4 ",
    "WINDOW_RECREATE_5 ",
    "SIM_DEVICE_LOSS_6 ",
    "TEARDOWN_ZERO_LEAKS_7 ",
    "RESOURCE_LIFETIME_NATIVE_OK",
]
pos = 0
for m in markers:
    pos = log.find(m, pos)
    if pos < 0:
        raise SystemExit(f"missing or out-of-order marker: {m}")
    pos += len(m)

times = [int(x) for x in re.findall(r"presented_ns=(\d+)", log)]
if len(times) != 6 or any(t <= 0 for t in times) or not all(times[i] < times[i + 1] for i in range(5)):
    raise SystemExit(f"unexpected presented_ns sequence: {times}")

m = re.search(r"TEARDOWN_ZERO_LEAKS_7 allocated=(\d+) reclaimed=(\d+) gpu_uploads=(\d+) gpu_reclaimed=(\d+) warm_alloc_delta=(\d+) explicit_errors=(\d+)", log)
if not m:
    raise SystemExit("missing teardown telemetry line")
alloc, recl, gpu_up, gpu_rel, warm_alloc, errs = map(int, m.groups())
if alloc == 0 or alloc != recl or gpu_up != gpu_rel or warm_alloc != 0 or errs < 4:
    raise SystemExit(f"resource leak or allocation regression: {m.groups()}")

print(f"VERIFIED native Mac resource lifetime: presented_ns={times}, leases={alloc}/{recl}, gpu={gpu_up}/{gpu_rel}, warm_alloc_delta={warm_alloc}, explicit_errors={errs}")
PY

shasum -a 256 \
    engine/package.blood engine/identity.blood engine/presented.blood engine/resources.blood \
    host_mac/package.blood host_mac/receipt.blood host_mac/resource_bridge.blood \
    fixtures/resource-lifetime/package.blood fixtures/resource-lifetime/resource_tests.blood fixtures/resource-lifetime/native_main.blood \
    | tee "$out/sources.sha256"
(cd "$repo" && shasum -a 256 -c "$out/sources.sha256")
