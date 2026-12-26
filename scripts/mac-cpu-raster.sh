#!/bin/bash
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
[[ $# == 1 || ( $# == 2 && $2 == --confirm-owned-window ) ]] || { echo "usage: $0 <Blood-v0.0.22-directory> [--confirm-owned-window]" >&2; exit 2; }
pin=$(cd "$1" && pwd)
[[ $(uname -s) == Darwin && $(uname -m) == arm64 ]] || exit 2
archive=blood-0.0.22-macos-arm64.tar.gz
release=c25990eff1787df0a1be04a66173f5f46c32d0c9c90766ec3b28a70d6f17d5c4
source=0d07ddcf89721ce27cff19f8a346029fc0f28937
[[ $(shasum -a 256 "$pin/$archive" | cut -d ' ' -f1) == "$release" ]]
[[ $(git -C "$pin/source" rev-parse "$source:pkg/ui") == 7111e3714d6d4dee768ee731dde412490493e1c9 ]]
out=$(mktemp -d "/tmp/vein-cpu-raster.XXXXXX")
mkdir "$out/toolchain" "$out/ws"
printf 'Evidence directory: %s\n' "$out"
tar -xzf "$pin/$archive" -C "$out/toolchain"
blood="$out/toolchain/blood"
export BLOOD_STD_STORE="$out/toolchain/std-store" BLOOD_OBJ_CACHE="$out/obj-cache" BLOOD_PKG_CACHE="$out/pkg-cache" BLOOD_NO_VERDICT_CACHE=1
[[ $(shasum -a 256 "$blood" | cut -d ' ' -f1) == ebe937efe9b4639d2767c8978a81a69ca41f9a3b7ffab14624a953df24d551c4 ]]
[[ $(shasum -a 256 "$BLOOD_STD_STORE/sysroot.k2" | cut -d ' ' -f1) == a3a0b3f0030d78f3f2c8b5f44d7ee8c0202586e443aa8e42e998e649ab2a5d48 ]]
git -C "$pin/source" archive "$source" pkg/ui pkg/abi pkg/verify | tar -xf - -C "$out/ws"
for patch in constraint-flow overlay-anchors planned-grid composite-semantics environment; do "$repo/scripts/stage-$patch.sh" "$out/ws"; done
mkdir "$out/ws/fixtures"
cp -R "$repo/engine" "$out/ws/engine"
cp -R "$repo/fixtures/cpu-raster-mac" "$out/ws/fixtures/cpu-raster-mac"
cat > "$out/ws/workspace.blood" <<'WORKSPACE'
Workspace { members: ["pkg/ui", "pkg/ui/authority", "pkg/ui/doc", "pkg/ui/handoff", "pkg/ui/render_plan", "pkg/ui/tokens", "pkg/abi", "pkg/verify", "engine", "fixtures/cpu-raster-mac"] }
WORKSPACE
cd "$out/ws"
"$blood" --db "$out/db" build vein_cpu_raster_mac.main -o "$out/cpu-raster" 2>&1 | tee "$out/build.txt"
shasum -a 256 "$out/cpu-raster" "$repo/fixtures/cpu-raster-mac/main.blood" "$repo/fixtures/cpu-raster-mac/native.m"
if [[ ${2:-} == --confirm-owned-window ]]; then
    "$out/cpu-raster" 2>&1 | tee "$out/native.txt"
    [[ $(grep -c '^CPU_RASTER_DRAW .*visible=1 screen=1 backing_w=1920 backing_h=1360$' "$out/native.txt") == 13 ]]
    [[ $(grep -c '^CPU_RASTER_MARK .*valid=1 draws=' "$out/native.txt") == 6 ]]
    grep -q '^CPU_RASTER_PIXELS transparent=1 chart1=1 chart2=1 ' "$out/native.txt"
    grep -q '^CPU_RASTER_OK refusal_preserved_bitmap_and_authority=1 overflow_refused=1 live_draws=12$' "$out/native.txt"
fi
