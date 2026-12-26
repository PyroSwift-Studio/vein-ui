#!/bin/bash
# Bounded Linux #20 Workload v1 gate (10,240 records, seed 0x5EED0018, 64x64 texture, §3.1 ceilings)
# across isolated Wayland (Weston headless) & X11 (Xvfb) under Mesa llvmpipe.
# Usage: scripts/linux-gate.sh <Blood-v0.0.22-directory> [--soak-seconds N] [--lane wayland|x11|both]
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
if [[ $# -lt 1 ]]; then echo "usage: $0 <Blood-v0.0.22-directory> [--soak-seconds N]" >&2; exit 2; fi
pin=$(cd "$1" && pwd)
shift

soak_seconds=15
lane=both
while [[ $# -gt 0 ]]; do
    case "$1" in
        --soak-seconds)
            soak_seconds=${2:-15}
            shift 2
            ;;
        --lane)
            lane=${2:-both}
            shift 2
            ;;
        *)
            echo "unknown arg: $1" >&2
            exit 2
            ;;
    esac
done
case "$lane" in wayland|x11|both) ;; *) echo "invalid lane: $lane" >&2; exit 2 ;; esac
[[ "$soak_seconds" =~ ^[1-9][0-9]*$ && "$soak_seconds" -le 7200 ]] || { echo "soak seconds must be 1..7200" >&2; exit 2; }

[[ $(uname -s) == Linux && $(uname -m) == x86_64 ]] || { echo 'BLOCKED: linux-gate requires x86_64 Linux' >&2; exit 2; }

archive=blood-0.0.22-linux-x86_64.tar.gz
release=f2189452575967f00d754e8a9c67dc6a915f9d8e8110b65514dcf52547e20b7b
source=0d07ddcf89721ce27cff19f8a346029fc0f28937
ui_tree=7111e3714d6d4dee768ee731dde412490493e1c9

if command -v shasum >/dev/null 2>&1; then
    sha256_of() { shasum -a 256 "$1" | cut -d ' ' -f1; }
    sha256_list() { shasum -a 256 "$@"; }
    sha256_check() { shasum -a 256 -c "$1"; }
else
    sha256_of() { sha256sum "$1" | cut -d ' ' -f1; }
    sha256_list() { sha256sum "$@"; }
    sha256_check() { sha256sum -c "$1"; }
fi

[[ $(sha256_of "$pin/$archive") == "$release" ]]
grep -Fxq "$release  $archive" "$pin/SHA256SUMS.txt"
[[ $(git -C "$pin/source" rev-parse HEAD) == "$source" ]]
[[ $(git -C "$pin/source" rev-parse "$source:pkg/ui") == "$ui_tree" ]]

# Portability guard: engine/*.blood must stay 100% host-agnostic.
if grep -rnE 'ui\.Window|ui\.WindowHost|MacReceiptHost|LinuxHost|vein_host_mac|vein_host_linux|blood_mac_|blood_linux_' "$repo/engine/"*.blood; then
    echo "FAIL: engine/*.blood must remain 100% portable without Window/Mac/Linux host references" >&2
    exit 1
fi

mkdir -p "$repo/build"
out=$(mktemp -d "$repo/build/linux-gate.XXXXXX")
mkdir -p "$out/ws" "$out/rt"
chmod 700 "$out/rt"
printf 'Evidence directory: %s\n' "$out"

cleanup_children() {
    local kids
    kids=$(jobs -pr 2>/dev/null || true)
    if [[ -n "$kids" ]]; then
        kill $kids 2>/dev/null || true
    fi
}
trap cleanup_children EXIT

blood=${BLOOD_BIN:-"$pin/tc/blood"}
export BLOOD_CC=${BLOOD_CC:-/usr/local/bin/clang-23}
export BLOOD_STD_STORE=${BLOOD_STD_STORE:-"$pin/tc/std-store"}
export LD_LIBRARY_PATH=${LD_LIBRARY_PATH:-/usr/local/lib}
export BLOOD_OBJ_CACHE="$out/obj-cache"
export BLOOD_PKG_CACHE="$out/pkg-cache"
export BLOOD_NO_VERDICT_CACHE=1
export BLOOD_TEST_TIMEOUT_MS=${BLOOD_TEST_TIMEOUT_MS:-240000}

git -C "$pin/source" archive "$source" pkg/ui pkg/abi pkg/verify | tar -xf - -C "$out/ws"
"$repo/scripts/stage-constraint-flow.sh" "$out/ws" > "$out/stage.log"
"$repo/scripts/stage-overlay-anchors.sh" "$out/ws" >> "$out/stage.log"
"$repo/scripts/stage-planned-grid.sh" "$out/ws" >> "$out/stage.log"
"$repo/scripts/stage-composite-semantics.sh" "$out/ws" >> "$out/stage.log"
"$repo/scripts/stage-environment.sh" "$out/ws" >> "$out/stage.log"
"$repo/scripts/stage-linux-host.sh" "$out/ws" >> "$out/stage.log"
"$repo/scripts/stage-linux-ime-atspi.sh" "$out/ws" >> "$out/stage.log"

mkdir -p "$out/ws/fixtures"
cp -R "$repo/engine" "$out/ws/engine"
cp -R "$repo/host_linux" "$out/ws/host_linux"
cp -R "$repo/fixtures/linux-ime-atspi" "$out/ws/fixtures/linux-ime-atspi"
cp "$out/ws/fixtures/linux-ime-atspi/native_main.blood.txt" "$out/ws/fixtures/linux-ime-atspi/native_main.blood"
cat > "$out/ws/workspace.blood" <<'WORKSPACE'
Workspace { members: ["pkg/ui", "pkg/ui/authority", "pkg/ui/doc", "pkg/ui/handoff", "pkg/ui/render_plan", "pkg/ui/tokens", "pkg/abi", "pkg/verify", "engine", "host_linux", "fixtures/linux-ime-atspi"] }
WORKSPACE

python3 -m unittest discover -s "$repo/fixtures/linux-ime-atspi" -p test_linux_cycle_soak.py 2>&1 | tee "$out/harness_tests.txt"

cd "$out/ws"
env -u WAYLAND_DISPLAY -u DISPLAY -u DBUS_SESSION_BUS_ADDRESS XDG_RUNTIME_DIR="$out/rt" \
    "$blood" --db "$out/db" test fixtures/linux-ime-atspi/gate_tests.blood | tee "$out/gate_tests.txt"

"$blood" --db "$out/db" build vein_linux_ime_atspi.main -o "$out/linux_gate_native" | tee "$out/native_build.txt"

(
    cd "$repo"
    sha256_list \
        fixtures/linux-ime-atspi/gate_tests.blood \
        fixtures/linux-ime-atspi/native_main.blood.txt \
        fixtures/linux-ime-atspi/linux_cycle_soak.py \
        fixtures/linux-ime-atspi/test_linux_cycle_soak.py \
        scripts/linux-gate.sh \
        patches/blood-v0.0.22-linux-ime-atspi.patch
) | tee "$out/sources.sha256"
(cd "$repo" && sha256_check "$out/sources.sha256")
(cd "$out" && sha256_list linux_gate_native) > "$out/binary.sha256"
gate_rc=0
python3 "$repo/fixtures/linux-ime-atspi/linux_cycle_soak.py" \
    "$out/linux_gate_native" "$out" --cycles 100 --soak-seconds "$soak_seconds" --lane "$lane" | tee "$out/linux_gate_summary.txt" || gate_rc=$?
(cd "$repo" && sha256_check "$out/sources.sha256")
(cd "$out" && sha256_check "$out/binary.sha256")
exit "$gate_rc"
