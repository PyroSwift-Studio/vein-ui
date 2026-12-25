#!/bin/bash
# A local, network-free 10k-node virtualized Mac inspector gate against Blood v0.0.22.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
if [[ $# != 1 ]]; then echo "usage: $0 <Blood-v0.0.22-directory>" >&2; exit 2; fi
pin=$(cd "$1" && pwd)
[[ $(uname -s) == Darwin && $(uname -m) == arm64 ]] || { echo 'BLOCKED: mac-inspector requires an arm64 Mac' >&2; exit 2; }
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
out=$(mktemp -d "$repo/build/mac-inspector.XXXXXX")
mkdir "$out/toolchain" "$out/ws"
printf 'Evidence directory: %s\n' "$out"
tar -xzf "$pin/$archive" -C "$out/toolchain"
blood="$out/toolchain/blood"
export BLOOD_STD_STORE="$out/toolchain/std-store"
export BLOOD_OBJ_CACHE="$out/obj-cache" BLOOD_PKG_CACHE="$out/pkg-cache" BLOOD_NO_VERDICT_CACHE=1 BLOOD_TEST_TIMEOUT_MS=180000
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
cp -R "$repo/fixtures/mac-inspector" "$out/ws/fixtures/mac-inspector"
cat > "$out/ws/workspace.blood" <<'WORKSPACE'
Workspace { members: ["pkg/ui", "pkg/ui/authority", "pkg/ui/doc", "pkg/ui/handoff", "pkg/ui/render_plan", "pkg/ui/tokens", "pkg/abi", "pkg/verify", "engine", "host_mac", "fixtures/mac-inspector"] }
WORKSPACE

cd "$out/ws"
xcrun clang -std=c23 -fobjc-arc -Wall -Wextra -Wshadow -Werror -Wstrict-prototypes -fsyntax-only \
    pkg/ui/mac/ui_abi.h pkg/ui/mac/metal_mac.m pkg/ui/mac/shell_mac.m

"$blood" --db "$out/db" test fixtures/mac-inspector/inspector_10k_tests.blood | tee "$out/inspector_10k_tests.txt"
"$blood" --db "$out/db" build vein_mac_inspector.main -o "$out/mac_inspector_native" | tee "$out/native_build.txt"

python3 - "$out/mac_inspector_native" <<'PY' | tee "$out/native_run.txt"
import re
import resource
import subprocess
import sys
import time

exe = sys.argv[1]
proc = subprocess.Popen([exe], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
rss_samples_kb = []
while proc.poll() is None:
    ps = subprocess.run(["ps", "-o", "rss=", "-p", str(proc.pid)], capture_output=True, text=True)
    val = ps.stdout.strip()
    if val.isdigit():
        rss_samples_kb.append(int(val))
    time.sleep(0.05)

out, err = proc.communicate()
print(out, end="")
if err:
    print(err, end="", file=sys.stderr)
peak_rss = resource.getrusage(resource.RUSAGE_CHILDREN).ru_maxrss
baseline_rss = rss_samples_kb[0] * 1024 if rss_samples_kb else peak_rss
live_max_rss = max(rss_samples_kb) * 1024 if rss_samples_kb else peak_rss
print(f"RSS_TELEMETRY baseline_rss_bytes={baseline_rss} live_max_rss_bytes={live_max_rss} peak_rss_bytes={peak_rss} samples={len(rss_samples_kb)} exit={proc.returncode}")
if proc.returncode != 0:
    raise SystemExit(proc.returncode)

markers = ["COLD_1 ", "ASYNC_QUERY_2 ", "BURST_3 ", "IDLE_4 ", "MAC_INSPECTOR_NATIVE_OK"]
pos = 0
for m in markers:
    pos = out.find(m, pos)
    if pos < 0:
        raise SystemExit(f"missing or out-of-order marker: {m}")
    pos += len(m)

pts = [int(x) for x in re.findall(r"presented_ns=(\d+)", out)]
if len(pts) != 2 or pts[0] <= 0 or pts[1] <= pts[0]:
    raise SystemExit(f"unexpected presented_ns milestones: {pts}")

cold_count = int(re.search(r"COLD_1 .*count=(\d+)", out)[1])
cold_real = int(re.search(r"COLD_1 .*realized=(\d+)", out)[1])
cold_ns = int(re.search(r"COLD_1 .*cold_ns=(\d+)", out)[1])
stale_rej = int(re.search(r"ASYNC_QUERY_2 .*stale_rejected=(\d+)", out)[1])
filt_cnt = int(re.search(r"ASYNC_QUERY_2 .*filtered_count=(\d+)", out)[1])
burst_frames = int(re.search(r"BURST_3 .*frames=(\d+)", out)[1])
peak_real = int(re.search(r"BURST_3 .*peak_realized=(\d+)", out)[1])
dt_p50 = int(re.search(r"BURST_3 .*dt_p50_ns=(\d+)", out)[1])
dt_p95 = int(re.search(r"BURST_3 .*dt_p95_ns=(\d+)", out)[1])
dt_p99 = int(re.search(r"BURST_3 .*dt_p99_ns=(\d+)", out)[1])
dt_max = int(re.search(r"BURST_3 .*dt_max_ns=(\d+)", out)[1])
jank16 = int(re.search(r"BURST_3 .*jank_16_7ms=(\d+)", out)[1])
jank33 = int(re.search(r"BURST_3 .*jank_33_3ms=(\d+)", out)[1])
st_p95 = int(re.search(r"BURST_3 .*step_p95_ns=(\d+)", out)[1])
st_p99 = int(re.search(r"BURST_3 .*step_p99_ns=(\d+)", out)[1])

assert cold_count >= 10000 and cold_real <= 24 and peak_real <= 28
assert stale_rej >= 1 and 0 < filt_cnt < cold_count
assert burst_frames == 48
assert 0 < peak_rss <= 512 * 1024 * 1024
print(
    f"VERIFIED Mac 10k inspector: records={cold_count} peak_realized={peak_real} "
    f"cold_ms={cold_ns/1e6:.2f} dt_p50_ms={dt_p50/1e6:.2f} dt_p95_ms={dt_p95/1e6:.2f} "
    f"dt_p99_ms={dt_p99/1e6:.2f} dt_max_ms={dt_max/1e6:.2f} "
    f"step_p95_ms={st_p95/1e6:.2f} step_p99_ms={st_p99/1e6:.2f} "
    f"jank_16_7ms={jank16} jank_33_3ms={jank33} peak_rss_mib={peak_rss/(1024*1024):.2f}"
)
PY

(cd "$repo" && shasum -a 256 \
    engine/package.blood engine/identity.blood engine/collection.blood engine/presented.blood engine/geometry.blood engine/input.blood engine/focus_modal.blood engine/text_ime.blood engine/pacing.blood \
    host_mac/package.blood host_mac/receipt.blood host_mac/input_bridge.blood host_mac/ime_clipboard.blood \
    fixtures/mac-inspector/package.blood fixtures/mac-inspector/inspector_10k_tests.blood fixtures/mac-inspector/native_main.blood \
    scripts/mac-inspector.sh) | tee "$out/sources.sha256"
(cd "$repo" && shasum -a 256 -c "$out/sources.sha256")
