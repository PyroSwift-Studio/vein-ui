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
out=$(mktemp -d "$repo/build/svg-motion.XXXXXX")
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
cp -R "$repo/fixtures/static-assets" "$repo/fixtures/async-assets" "$repo/fixtures/identity" "$repo/fixtures/gif-assets" "$repo/fixtures/svg-motion" "$out/ws/fixtures/"
cp -R "$repo/engine" "$out/ws/engine"
cp -R "$repo/assets" "$out/ws/assets"
cat > "$out/ws/workspace.blood" <<'WORKSPACE'
Workspace { members: ["pkg/ui", "pkg/ui/authority", "pkg/ui/doc", "pkg/ui/handoff", "pkg/ui/render_plan", "pkg/ui/tokens", "pkg/abi", "pkg/verify", "engine", "assets", "pkg/image", "pkg/svg", "pkg/xml", "pkg/color", "fixtures/static-assets", "fixtures/async-assets", "fixtures/identity", "fixtures/gif-assets", "fixtures/svg-motion"] }
WORKSPACE
cd "$out/ws"
for f in fixtures/static-assets/static_tests.blood fixtures/identity/identity_tests.blood fixtures/async-assets/async_tests.blood fixtures/gif-assets/gif_tests.blood fixtures/svg-motion/motion_tests.blood fixtures/svg-motion/cross_format_tests.blood; do
    echo "TEST $f" | tee -a "$out/tests.txt"
    "$blood" --db "$out/db" test "$f" | tee -a "$out/tests.txt"
done
"$blood" --db "$out/db" build vein_svg_motion.main -o "$out/svg-motion" | tee "$out/native-build.txt"
otool -L "$out/svg-motion" > "$out/native-libs.txt"
# Real CPU worker and a Headless-only native device probe. wait4 reports the
# child high-water RSS in bytes on macOS without privileged sysctl.
status=0
python3 - "$out" <<'PYTHON' || status=$?
import os, pathlib, subprocess, sys
out = pathlib.Path(sys.argv[1])
with (out / "native-run.txt").open("w") as log:
    child = subprocess.Popen([str(out / "svg-motion")], stdout=log, stderr=subprocess.STDOUT)
    _, wait_status, usage = os.wait4(child.pid, 0)
    child.returncode = os.waitstatus_to_exitcode(wait_status)
    log.write(f"native_exit={child.returncode} maxrss_bytes={usage.ru_maxrss}\n")
print((out / "native-run.txt").read_text(), end="")
sys.exit(child.returncode)
PYTHON
(cd "$repo" && shasum -a 256 assets/*.blood fixtures/svg-motion/*.blood patches/blood-v0.0.22-gif-accessors.blood scripts/svg-motion.sh scripts/stage-gif-accessors.sh) | tee "$out/sources.sha256"
(cd "$repo" && shasum -a 256 -c "$out/sources.sha256")
if [[ "$status" == 10 ]]; then
    echo 'BLOCKED: actual Headless open unavailable; CPU worker and logical tests passed, no GPU/display evidence.'
fi
exit "$status"
