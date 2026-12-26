#!/bin/bash
# Local, network-free #20 Mac Desktop Resource & Latency Gate against Blood v0.0.22.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
if [[ $# -lt 1 || $# -gt 3 ]]; then
    echo "usage: $0 <Blood-v0.0.22-directory> [--soak-seconds N]" >&2
    exit 2
fi
pin=$(cd "$1" && pwd)
soak_seconds=15
if [[ $# -eq 3 ]]; then
    if [[ "$2" != "--soak-seconds" ]]; then
        echo "usage: $0 <Blood-v0.0.22-directory> [--soak-seconds N]" >&2
        exit 2
    fi
    soak_seconds="$3"
elif [[ $# -eq 2 ]]; then
    echo "usage: $0 <Blood-v0.0.22-directory> [--soak-seconds N]" >&2
    exit 2
fi

[[ $(uname -s) == Darwin && $(uname -m) == arm64 ]] || { echo 'BLOCKED: desktop-gate Mac lane requires an arm64 Mac' >&2; exit 2; }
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
out=$(mktemp -d "$repo/build/desktop-gate.XXXXXX")
mkdir "$out/toolchain" "$out/ws"
printf 'Evidence directory: %s\n' "$out"
tar -xzf "$pin/$archive" -C "$out/toolchain"
blood="$out/toolchain/blood"
export BLOOD_STD_STORE="$out/toolchain/std-store"
export BLOOD_OBJ_CACHE="$out/obj-cache" BLOOD_PKG_CACHE="$out/pkg-cache" BLOOD_NO_VERDICT_CACHE=1
export BLOOD_TEST_TIMEOUT_MS="${BLOOD_TEST_TIMEOUT_MS:-240000}"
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
# Gate-only read-only native idle witness, not staged for product builds.
(
    cd "$out/ws"
    diag="$repo/patches/blood-v0.0.22-mac-gate-idle"
    shasum -a 256 -c "$diag.before.sha256"
    git apply --check "$diag.patch"
    git apply "$diag.patch"
    shasum -a 256 -c "$diag.after.sha256"
    shasum -a 256 "$diag.patch"
) | tee "$out/mac-gate-idle-patch.txt"

mkdir -p "$out/ws/fixtures"
cp -R "$repo/engine" "$out/ws/engine"
cp -R "$repo/host_mac" "$out/ws/host_mac"
cp -R "$repo/fixtures/desktop-gate" "$out/ws/fixtures/desktop-gate"
cat > "$out/ws/workspace.blood" <<'WORKSPACE'
Workspace { members: ["pkg/ui", "pkg/ui/authority", "pkg/ui/doc", "pkg/ui/handoff", "pkg/ui/render_plan", "pkg/ui/tokens", "pkg/abi", "pkg/verify", "engine", "host_mac", "fixtures/desktop-gate"] }
WORKSPACE

cd "$out/ws"
xcrun clang -std=c23 -fobjc-arc -Wall -Wextra -Wshadow -Werror -Wstrict-prototypes -fsyntax-only \
    pkg/ui/mac/ui_abi.h pkg/ui/mac/metal_mac.m pkg/ui/mac/shell_mac.m

"$blood" --db "$out/db" test fixtures/desktop-gate/gate_tests.blood | tee "$out/gate_tests.txt"
"$blood" --db "$out/db" build vein_desktop_gate.main -o "$out/desktop_gate_native" | tee "$out/native_build.txt"

python3 "$repo/fixtures/desktop-gate/test_soak_runner.py" 2>&1 | tee "$out/soak_receipt_tests.txt"

gate_rc=0
python3 "$repo/fixtures/desktop-gate/soak_runner.py" \
    "$out/desktop_gate_native" \
    --soak-seconds "$soak_seconds" \
    --json-out "$out/telemetry.json" | tee "$out/gate_run.txt" || gate_rc=$?

(cd "$repo" && shasum -a 256 \
    engine/package.blood engine/identity.blood engine/collection.blood engine/presented.blood engine/geometry.blood engine/input.blood engine/focus_modal.blood engine/text_ime.blood engine/pacing.blood engine/resources.blood \
    host_mac/package.blood host_mac/receipt.blood host_mac/input_bridge.blood host_mac/ime_clipboard.blood host_mac/resource_bridge.blood \
    fixtures/desktop-gate/package.blood fixtures/desktop-gate/gate_tests.blood fixtures/desktop-gate/stress_100_cycles.blood fixtures/desktop-gate/soak_runner.py fixtures/desktop-gate/test_soak_runner.py \
    scripts/desktop-gate.sh) | tee "$out/sources.sha256"
(cd "$repo" && shasum -a 256 -c "$out/sources.sha256")

exit "$gate_rc"
