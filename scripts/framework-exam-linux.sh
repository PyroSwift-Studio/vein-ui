#!/bin/bash
# Bounded Linux #56 Native Responsive Framework Exam Gate against Blood v0.0.22 on Ubuntu 24.04.
# Uses disposable build/ staging (never modifies ~/vein-pin/source in place), keeps engine/*.blood
# 100% portable, avoids WSLg wayland-0/:0 hangs via isolated headless Weston + Xvfb + dbus-run-session,
# and labels Mesa llvmpipe strictly as VulkanLavapipe (bare-metal VulkanHardware remains BLOCKED).
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
if [[ $# != 1 ]]; then echo "usage: $0 <Blood-v0.0.22-directory>" >&2; exit 2; fi
pin=$(cd "$1" && pwd)
[[ $(uname -s) == Linux && $(uname -m) == x86_64 ]] || { echo 'BLOCKED: framework-exam-linux requires x86_64 Linux' >&2; exit 2; }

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
out=$(mktemp -d "$repo/build/framework-exam-linux.XXXXXX")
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

{
    echo "archive_sha256=$release source=$source ui_tree=$ui_tree"
    sha256_list "$blood" "$BLOOD_STD_STORE/sysroot.k2"
    "$blood" --version
    uname -a
    "$BLOOD_CC" --version | head -n 2
    weston --version
    fcitx5 --version | head -n 1
    ibus version
    orca --version
    timeout 5 env -u WAYLAND_DISPLAY -u DISPLAY XDG_RUNTIME_DIR="$out/rt" vulkaninfo --summary 2>&1 | grep -E 'driverVersion|deviceType|deviceName|driverName|vendorID' || true
} | tee "$out/pin.txt"

git -C "$pin/source" archive "$source" pkg/ui pkg/abi pkg/verify | tar -xf - -C "$out/ws"
"$repo/scripts/stage-constraint-flow.sh" "$out/ws" | tee "$out/constraint-flow-patch.txt"
"$repo/scripts/stage-overlay-anchors.sh" "$out/ws" | tee "$out/overlay-anchors-patch.txt"
"$repo/scripts/stage-planned-grid.sh" "$out/ws" | tee "$out/planned-grid-patch.txt"
"$repo/scripts/stage-composite-semantics.sh" "$out/ws" | tee "$out/composite-semantics-patch.txt"
"$repo/scripts/stage-environment.sh" "$out/ws" | tee "$out/environment-patch.txt"
"$repo/scripts/stage-linux-host.sh" "$out/ws" | tee "$out/linux-host-patch.txt"
"$repo/scripts/stage-linux-ime-atspi.sh" "$out/ws" | tee "$out/linux-ime-atspi-patch.txt"

mkdir -p "$out/ws/fixtures" "$out/ws/fixtures/framework-exam-linux"
cp -R "$repo/engine" "$out/ws/engine"
cp -R "$repo/host_linux" "$out/ws/host_linux"
cp -R "$repo/fixtures/framework-exam" "$out/ws/fixtures/framework-exam"
mv "$out/ws/fixtures/framework-exam/dashboard.blood" "$out/ws/engine/exam_dashboard.blood"
cp "$repo/fixtures/framework-exam/linux_main.blood.txt" "$out/ws/fixtures/framework-exam-linux/linux_main.blood"
cat > "$out/ws/fixtures/framework-exam-linux/package.blood" <<'PKG'
Package {
    name: "vein_framework_exam_linux"
    version: "0.1.0"
    deps: [
        Dep { name: "ui", allow_ffi: true },
        Dep { name: "ui.authority" },
        Dep { name: "ui.tokens" },
        Dep { name: "vein_ui_engine" },
        Dep { name: "vein_host_linux" },
    ]
}
PKG
cat > "$out/ws/workspace.blood" <<'WORKSPACE'
Workspace { members: ["pkg/ui", "pkg/ui/authority", "pkg/ui/doc", "pkg/ui/handoff", "pkg/ui/render_plan", "pkg/ui/tokens", "pkg/abi", "pkg/verify", "engine", "host_linux", "fixtures/framework-exam", "fixtures/framework-exam-linux"] }
WORKSPACE

(
    cd "$repo"
    sha256_list \
        engine/*.blood \
        host_linux/*.blood \
        fixtures/framework-exam/*.blood \
        fixtures/framework-exam/linux_main.blood.txt \
        fixtures/framework-exam/linux_probe.py \
        docs/framework-exam-budgets.md \
        patches/blood-v0.0.22-flow* \
        patches/blood-v0.0.22-anchors* \
        patches/blood-v0.0.22-composite* \
        patches/blood-v0.0.22-planned-grid* \
        patches/blood-v0.0.22-environment* \
        patches/blood-v0.0.22-linux-host* \
        patches/blood-v0.0.22-linux-ime-atspi* \
        scripts/stage-constraint-flow.sh \
        scripts/stage-overlay-anchors.sh \
        scripts/stage-planned-grid.sh \
        scripts/stage-composite-semantics.sh \
        scripts/stage-environment.sh \
        scripts/stage-linux-host.sh \
        scripts/stage-linux-ime-atspi.sh \
        scripts/framework-exam-linux.sh
) | tee "$out/sources.sha256"

cd "$out/ws"
cflags=$(pkg-config --cflags freetype2 harfbuzz fontconfig wayland-client xkbcommon xcb xcb-randr dbus-1)
for cfile in shell_linux.c wgpu_linux.c text_linux.c a11y_linux.c smoke_linux.c protocols_linux.c; do
    "$BLOOD_CC" -std=c23 -Wall -Wextra -Wshadow -Werror -fsyntax-only -Ipkg/ui -Ipkg/ui/linux -Ipkg/ui/linux/third_party -I/usr/local/include/webgpu $cflags "pkg/ui/linux/$cfile"
done

env -u WAYLAND_DISPLAY -u DISPLAY -u DBUS_SESSION_BUS_ADDRESS XDG_RUNTIME_DIR="$out/rt" \
    "$blood" --db "$out/db" test fixtures/framework-exam/exam_tests.blood | tee "$out/portable_tests.txt"
"$blood" --db "$out/db" build vein_framework_exam_linux.main -o "$out/framework_exam_linux" | tee "$out/native_build.txt"

python3 "$repo/fixtures/framework-exam/linux_probe.py" \
    "$out/framework_exam_linux" "$out" --json-out "$out/linux_telemetry.json" | tee "$out/linux_probe.txt"

(cd "$repo" && sha256_check "$out/sources.sha256")
