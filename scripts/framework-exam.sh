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
out=$(mktemp -d "$repo/build/framework-exam.XXXXXX")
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
cp -R "$repo/fixtures/framework-exam" "$out/ws/fixtures/"
cp -R "$repo/engine" "$out/ws/engine"
mv "$out/ws/fixtures/framework-exam/dashboard.blood" "$out/ws/engine/exam_dashboard.blood"
cat > "$out/ws/workspace.blood" <<'WORKSPACE'
Workspace { members: ["pkg/ui", "pkg/ui/authority", "pkg/ui/doc", "pkg/ui/handoff", "pkg/ui/render_plan", "pkg/ui/tokens", "pkg/abi", "pkg/verify", "engine", "fixtures/framework-exam"] }
WORKSPACE
# Freeze these exact sources before compiling the gate; recertify afterwards.
(cd "$repo" && shasum -a 256 engine/*.blood fixtures/framework-exam/*.blood docs/framework-exam-budgets.md patches/blood-v0.0.22-flow* patches/blood-v0.0.22-anchors* patches/blood-v0.0.22-composite* patches/blood-v0.0.22-planned-grid* patches/blood-v0.0.22-environment* scripts/stage-constraint-flow.sh scripts/stage-overlay-anchors.sh scripts/stage-planned-grid.sh scripts/stage-composite-semantics.sh scripts/stage-environment.sh scripts/framework-exam.sh) | tee "$out/sources.sha256"
git -C "$repo" rev-parse HEAD 'HEAD^{tree}' | tee "$out/git.txt"
cd "$out/ws"
"$blood" --db "$out/db" test fixtures/framework-exam/exam_tests.blood | tee "$out/tests.txt"
"$blood" --db "$out/db" build vein_framework_exam.main -o "$out/framework-exam" | tee "$out/bench-build.txt"
python3 - "$out/framework-exam" <<'BENCH' | tee "$out/bench.txt"
import resource
import subprocess
import sys
p = subprocess.run([sys.argv[1]], capture_output=True, text=True)
print(p.stdout, end="")
print(p.stderr, end="")
print(f"process_peak_rss_bytes={resource.getrusage(resource.RUSAGE_CHILDREN).ru_maxrss} exit={p.returncode}")
sys.exit(p.returncode)
BENCH
(cd "$repo" && shasum -a 256 -c "$out/sources.sha256")
