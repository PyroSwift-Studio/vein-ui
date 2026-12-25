#!/bin/bash
# Local qualification of the pinned upstream fixture, not Vein's browser host.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
[[ $# == 1 ]] || { echo "usage: $0 <Blood-v0.0.22-directory>" >&2; exit 2; }
pin=$(cd "$1" && pwd)
source=0d07ddcf89721ce27cff19f8a346029fc0f28937
archive=blood-0.0.22-macos-arm64.tar.gz
release=c25990eff1787df0a1be04a66173f5f46c32d0c9c90766ec3b28a70d6f17d5c4
hash() { shasum -a 256 "$1" | cut -d ' ' -f1; }
[[ $(uname -s) == Darwin && $(uname -m) == arm64 ]] || { echo 'BLOCKED: pinned release requires arm64 Mac'; exit 2; }
[[ $(hash "$pin/$archive") == "$release" ]]
grep -Fxq "$release  $archive" "$pin/SHA256SUMS.txt"
[[ $(git -C "$pin/source" rev-parse HEAD) == "$source" ]]
mkdir -p "$repo/build"
out=$(mktemp -d "$repo/build/web-preview.XXXXXX")
echo "Evidence directory: $out"
mkdir "$out/toolchain" "$out/upstream" "$out/preview"
tar -xzf "$pin/$archive" -C "$out/toolchain"
blood="$out/toolchain/blood"
[[ $(hash "$blood") == ebe937efe9b4639d2767c8978a81a69ca41f9a3b7ffab14624a953df24d551c4 ]]
[[ $(hash "$out/toolchain/std-store/sysroot.k2") == a3a0b3f0030d78f3f2c8b5f44d7ee8c0202586e443aa8e42e998e649ab2a5d48 ]]
clang=${WASM_CLANG:-$(command -v clang)}
ld=${WASM_LD:-$(command -v wasm-ld || true)}
if [[ -z "$ld" ]] && command -v rustc >/dev/null; then
    ld="$(rustc --print sysroot)/lib/rustlib/aarch64-apple-darwin/bin/gcc-ld/wasm-ld"
fi
chrome=${CHROME:-/Applications/Google Chrome.app/Contents/MacOS/Google Chrome}
[[ -x "$clang" && -x "$ld" && -x "$chrome" ]] || { echo 'BLOCKED: installed Clang, wasm-ld, or Chrome unavailable'; exit 2; }
command -v node >/dev/null || { echo 'BLOCKED: Node unavailable'; exit 2; }
{
    echo "release=$release source=$source compiler=$(hash "$blood") store=$(hash "$out/toolchain/std-store/sysroot.k2")"
    echo 'BLOOD_STD_STORE=0 (upstream preview uses pinned source std)'
    for tree in std pkg/verify pkg/abi pkg/ui tools/ui-preview; do
        echo "$tree $(git -C "$pin/source" rev-parse "$source:$tree")"
    done
    "$blood" --version; "$clang" --version; "$ld" --version; node --version; "$chrome" --version
    echo "clang_sha256=$(hash "$clang") linker_sha256=$(hash "$ld")"
} | tee "$out/pin.txt"
git -C "$pin/source" archive "$source" std pkg/verify pkg/abi pkg/ui tools/ui-preview | tar -xf - -C "$out/upstream"
cd "$out/upstream"
export BLOOD="$blood" BLOOD_CC="$clang" BLOOD_WASM_LD="$ld" BLOOD_STD_STORE=0 BLOOD_OBJ_CACHE="$out/obj-cache" BLOOD_PKG_CACHE="$out/pkg-cache" BLOOD_NO_VERDICT_CACHE=1
# Preserve the ordinary upstream recipe and its diagnostics. Only the known macOS backend
# failure is eligible for the split IR/bitcode route.
set +e
BLOOD_CC="$clang" BLOOD_WASM_LD="$ld" PATH="$(dirname "$ld"):$PATH" bash tools/ui-preview/build.sh "$PWD/tools/ui-preview/switches.blood" "$out/preview" >"$out/stock-build.txt" 2>&1
stock=$?
set -e
if [[ $stock != 0 ]]; then
    cat "$out/stock-build.txt"
    grep -q 'cannot target .*wasm32-unknown-unknown' "$out/stock-build.txt" || { echo 'BLOCKED: unexpected upstream build failure'; exit 1; }
    (
        cd .blood/ui-preview
        "$blood" --db db build preview --cdylib --target wasm32-unknown-unknown --emit-ir -o "$out/ir"
    ) 2>&1 | tee "$out/ir-build.txt"
    mkdir "$out/bc"
    # Verify every original shard against the compiler's seed manifest before transformation.
    n=0
    while read -r file size sha; do
        [[ "$file" == *.ll ]] || continue
        [[ "$file" != */* && $(wc -c < "$out/ir/$file" | tr -d ' ') == "$size" && $(hash "$out/ir/$file") == "$sha" ]]
        n=$((n + 1))
    done < "$out/ir/MANIFEST.txt"
    [[ $n == $(find "$out/ir" -name '*.ll' | wc -l | tr -d ' ') ]]
    echo "Verified $n original IR shards" | tee "$out/seed-verification.txt"
    # The pinned emitter's metadata-only module has a target triple but no layout.
    # Copy the exact layout from the generated runtime shard into a derived copy only.
    layout=$(grep '^target datalayout = ' "$out/ir/"*-rt.ll)
    [[ "$layout" == 'target datalayout = "e-m:e-p:32:32-p10:8:8-p20:8:8-i64:64-i128:128-n32:64-S128-ni:1:10:20"' ]]
    for ir in "$out/ir/"*.ll; do
        name=${ir##*/}
        grep -Fxq 'target triple = "wasm32-unknown-unknown"' "$ir"
        input="$ir"
        if [[ "$name" == *-library_metadata.ll ]] && ! grep -q '^target datalayout' "$ir"; then
            ! grep -Eq '^(define |declare )' "$ir"
            input="$out/metadata-normalized.ll"
            { printf '%s\n' "$layout"; cat "$ir"; } > "$input"
            echo "$name original=$(hash "$ir") derived=$(hash "$input")" | tee "$out/metadata.txt"
        else
            grep -Fxq "$layout" "$ir"
        fi
        "$clang" --target=wasm32-unknown-unknown -x ir -emit-llvm -c -O0 "$input" -o "$out/bc/${name%.ll}.bc"
    done 2>&1 | tee "$out/bitcode.txt"
    "$ld" --gc-sections --stack-first -z stack-size=1048576 --no-entry --export-if-defined=__wasm_call_ctors --export-memory --lto-O3 -O3 --strip-all "$out/bc/"*.bc -o "$out/preview/surface.wasm" 2>&1 | tee "$out/link.txt"
    cp pkg/ui/web/js/{abi,trap,host,window,render,editor}.js "$out/preview/"
    cp tools/ui-preview/index.html "$out/preview/"
    cp pkg/ui/linux/shaders.wgsl.inc "$out/preview/ui.wgsl"
    cp tools/ui-preview/switches.blood "$out/preview/view.txt"
    echo 'build_lane=split Blood IR / Clang bitcode / LLD' | tee "$out/lane.txt"
else
    echo 'build_lane=stock' | tee "$out/lane.txt"
fi
(cd "$out/preview"; shasum -a 256 * > "$out/artifacts.sha256")
chmod a-w "$out/preview/"*
node tools/ui-preview/replay.js "$out/preview" | tee "$out/upstream-replay.txt"
node "$repo/fixtures/web-preview/contract.mjs" "$out/preview" | tee "$out/contract.txt"
if [[ ${WEB_PREVIEW_BUILD_ONLY:-0} == 1 ]]; then
    echo 'NOT RUN: local browser proof; run the printed command with localhost access.'
    printf 'node %q %q %q %q\n' "$repo/fixtures/web-preview/browser.mjs" "$out/preview" "$chrome" "$out"
    exit 0
fi
node "$repo/fixtures/web-preview/browser.mjs" "$out/preview" "$chrome" "$out" | tee "$out/browser.txt"
