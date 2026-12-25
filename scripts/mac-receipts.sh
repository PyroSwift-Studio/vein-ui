#!/bin/bash
# A local, network-free native Mac presentation receipt gate against Blood v0.0.22.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
if [[ $# != 1 ]]; then echo "usage: $0 <Blood-v0.0.22-directory>" >&2; exit 2; fi
pin=$(cd "$1" && pwd)
[[ $(uname -s) == Darwin && $(uname -m) == arm64 ]] || { echo 'BLOCKED: mac-receipts requires an arm64 Mac' >&2; exit 2; }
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
out=$(mktemp -d "$repo/build/mac-receipts.XXXXXX")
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
"$repo/scripts/stage-constraint-flow.sh" "$out/ws" | tee "$out/constraint-flow-patch.txt"
"$repo/scripts/stage-overlay-anchors.sh" "$out/ws" | tee "$out/overlay-anchors-patch.txt"
"$repo/scripts/stage-planned-grid.sh" "$out/ws" | tee "$out/planned-grid-patch.txt"
"$repo/scripts/stage-composite-semantics.sh" "$out/ws" | tee "$out/composite-semantics-patch.txt"
"$repo/scripts/stage-environment.sh" "$out/ws" | tee "$out/environment-patch.txt"
"$repo/scripts/stage-mac-receipts.sh" "$out/ws" | tee "$out/mac-receipts-patch.txt"

mkdir -p "$out/ws/fixtures"
cp -R "$repo/engine" "$out/ws/engine"
cp -R "$repo/host_mac" "$out/ws/host_mac"
cp -R "$repo/fixtures/mac-receipts" "$out/ws/fixtures/mac-receipts"
cat > "$out/ws/workspace.blood" <<'WORKSPACE'
Workspace { members: ["pkg/ui", "pkg/ui/authority", "pkg/ui/doc", "pkg/ui/handoff", "pkg/ui/render_plan", "pkg/ui/tokens", "pkg/abi", "pkg/verify", "engine", "host_mac", "fixtures/mac-receipts"] }
WORKSPACE

cd "$out/ws"
xcrun clang -std=c23 -fobjc-arc -Wall -Wextra -Wshadow -Werror -Wstrict-prototypes -fsyntax-only \
    pkg/ui/mac/ui_abi.h pkg/ui/mac/metal_mac.m pkg/ui/mac/shell_mac.m

"$blood" --db "$out/db" test pkg/ui/window_host_tests.blood | tee "$out/window_host_tests.txt"
"$blood" --db "$out/db" test pkg/ui/mac_shell_tests.blood | tee "$out/mac_shell_tests.txt"
"$blood" --db "$out/db" test fixtures/mac-receipts/receipt_tests.blood | tee "$out/receipt_tests.txt"
"$blood" --db "$out/db" build vein_mac_receipts.main -o "$out/mac_receipts_native" | tee "$out/native_build.txt"

"$out/mac_receipts_native" | tee "$out/native_run.txt"
python3 - "$out/native_run.txt" <<'PY'
from pathlib import Path
import re
import sys

log = Path(sys.argv[1]).read_text()
markers = ["PRESENTED_1 ", "RESIZED_2 ", "SCROLLED_3 ", "REORDERED_4 ", "MAC_RECEIPTS_NATIVE_OK"]
pos = 0
for m in markers:
    pos = log.find(m, pos)
    if pos < 0:
        raise SystemExit(f"missing or out-of-order marker: {m}")
    pos += len(m)
times = [int(x) for x in re.findall(r"presented_ns=(\d+)", log)]
if len(times) != 4 or any(t <= 0 for t in times) or not (times[0] < times[1] < times[2] < times[3]):
    raise SystemExit(f"unexpected presented_ns sequence: {times}")
l1 = int(re.search(r"PRESENTED_1 .*lgen=(\d+)", log)[1])
l2 = int(re.search(r"RESIZED_2 .*lgen=(\d+)", log)[1])
if l2 <= l1:
    raise SystemExit(f"expected layer_gen bump on resize: {l1} -> {l2}")
print(f"VERIFIED native Mac receipts: presented_ns={times}, lgen={l1}->{l2}")
PY

shasum -a 256 \
    engine/package.blood engine/identity.blood engine/presented.blood \
    host_mac/package.blood host_mac/receipt.blood \
    fixtures/mac-receipts/package.blood fixtures/mac-receipts/receipt_tests.blood fixtures/mac-receipts/native_main.blood \
    | tee "$out/sources.sha256"
(cd "$repo" && shasum -a 256 -c "$out/sources.sha256")
