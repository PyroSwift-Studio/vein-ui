#!/bin/bash
# Local qualification of the pinned upstream fixture, not Vein's browser host.
set -euo pipefail
die() { printf "BLOCKED: %s\n" "$*" >&2; exit 1; }
repo=$(cd "$(dirname "$0")/.." && pwd)
[[ $# == 1 ]] || { echo "usage: $0 <Blood-v0.0.22-directory>" >&2; exit 2; }
pin=$(cd "$1" && pwd)
source=0d07ddcf89721ce27cff19f8a346029fc0f28937
archive=blood-0.0.22-macos-arm64.tar.gz
release=c25990eff1787df0a1be04a66173f5f46c32d0c9c90766ec3b28a70d6f17d5c4
hash() { shasum -a 256 "$1" | cut -d ' ' -f1; }
[[ $(uname -s) == Darwin && $(uname -m) == arm64 ]] || { echo 'BLOCKED: pinned release requires arm64 Mac'; exit 2; }
[[ $(hash "$pin/$archive") == "$release" ]] || die "release archive SHA256 mismatch"
grep -Fxq "$release  $archive" "$pin/SHA256SUMS.txt" || die "release checksum listing mismatch"
[[ $(git -C "$pin/source" rev-parse HEAD) == "$source" ]] || die "Blood source pin mismatch"
mkdir -p "$repo/build"
out=$(mktemp -d "$repo/build/web-preview.XXXXXX")
echo "Evidence directory: $out"
mkdir "$out/toolchain" "$out/upstream" "$out/preview"
tar -xzf "$pin/$archive" -C "$out/toolchain"
blood="$out/toolchain/blood"
[[ $(hash "$blood") == ebe937efe9b4639d2767c8978a81a69ca41f9a3b7ffab14624a953df24d551c4 ]] || die "extracted compiler SHA256 mismatch"
[[ $(hash "$out/toolchain/std-store/sysroot.k2") == a3a0b3f0030d78f3f2c8b5f44d7ee8c0202586e443aa8e42e998e649ab2a5d48 ]] || die "extracted std-store SHA256 mismatch"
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
        cd .blood/ui-preview || die "preview stage missing"
        "$blood" --db db build preview --cdylib --target wasm32-unknown-unknown --emit-ir -o "$out/ir"
    ) 2>&1 | tee "$out/ir-build.txt" || die "Blood IR emission failed"
    mkdir "$out/bc"
    # Pinned emitter compiler/emit/types.blood:186–190 uses derive-key BLAKE3,
    # not raw SHA256. Build a tiny native helper using exact source std separately.
    mkdir -p "$out/seed-check/pkg/seed_digest"
    git -C "$pin/source" archive "$source" std | tar -xf - -C "$out/seed-check"
    printf '%s\n' 'Workspace { members: ["std", "pkg/seed_digest"] }' > "$out/seed-check/workspace.blood"
    printf '%s\n' 'Package { name: "seed_digest", entry: "seed_digest.main", caps: [.Stdio, .Fs, .Env] }' > "$out/seed-check/pkg/seed_digest/package.blood"
    { echo 'namespace seed_digest'; cat "$repo/fixtures/web-preview/seed-digest.blood"; } > "$out/seed-check/pkg/seed_digest/main.blood"
    (
        cd "$out/seed-check" || die "seed-check stage missing"
        "$blood" --db db load . &&
        "$blood" --db db build seed_digest.main -o "$out/seed-digest"
    ) >"$out/digest-build.txt" 2>&1 || { cat "$out/digest-build.txt"; die "seed digest helper build failed"; }
    node "$repo/fixtures/web-preview/seed.mjs" "$out/ir" "$clang" "$out/seed-digest" | tee "$out/seed-verification.txt" || die "IR seed verification failed"
    tail -n +2 "$out/seed-verification.txt" > "$out/ir-shards.sha256"
    [[ -s "$out/ir-shards.sha256" ]] || die "missing SHA256 receipts"
    (cd "$out/ir" && shasum -a 256 -c "$out/ir-shards.sha256") >"$out/ir-sha256-check.txt" || die "IR SHA256 receipt verification failed"
    node "$repo/fixtures/web-preview/seed-negative.mjs" "$out/ir" "$clang" "$out/seed-digest" "$out" | tee "$out/seed-negative.txt" || die "IR negative controls failed"
    # The pinned emitter's metadata-only module has a target triple but no layout.
    # Copy the exact layout from the generated runtime shard into a derived copy only.
    layout=$(grep '^target datalayout = ' "$out/ir/0021-rt.ll") || die "runtime data layout missing"
    [[ "$layout" == 'target datalayout = "e-m:e-p:32:32-p10:8:8-p20:8:8-i64:64-i128:128-n32:64-S128-ni:1:10:20"' ]] || die "unexpected runtime data layout"
    for ir in "$out/ir/"*.ll; do
        name=${ir##*/}
        grep -Fxq 'target triple = "wasm32-unknown-unknown"' "$ir" || die "unexpected IR triple"
        input="$ir"
        if [[ "$name" == 0020-library_metadata.ll ]]; then
            if grep -Eq '^(define |declare |target datalayout)' "$ir"; then die "metadata is not constants-only"; fi
            input="$out/metadata-normalized.ll"
            { printf '%s\n' "$layout"; cat "$ir"; } > "$input" || die "metadata copy failed"
            echo "$name original=$(hash "$ir") derived=$(hash "$input")" | tee "$out/metadata.txt"
        else
            grep -Fxq "$layout" "$ir" || die "IR data layout mismatch"
        fi
        "$clang" --target=wasm32-unknown-unknown -x ir -emit-llvm -c -O0 "$input" -o "$out/bc/${name%.ll}.bc" || die "Clang bitcode failed: $name"
    done 2>&1 | tee "$out/bitcode.txt" || die "IR bitcode compilation failed"
    "$ld" --gc-sections --stack-first -z stack-size=1048576 --no-entry --export-if-defined=__wasm_call_ctors --export-memory --lto-O3 -O3 --strip-all "$out/bc/"*.bc -o "$out/preview/surface.wasm" 2>&1 | tee "$out/link.txt" || die "WASM LLD link failed"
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
node tools/ui-preview/replay.js "$out/preview" | tee "$out/upstream-replay.txt" || die "upstream replay failed"
node "$repo/fixtures/web-preview/contract.mjs" "$out/preview" | tee "$out/contract.txt" || die "contract failed"
if [[ ${WEB_PREVIEW_BUILD_ONLY:-0} == 1 ]]; then
    echo 'NOT RUN: local browser proof; run the printed command with localhost access.'
    printf 'node %q %q %q %q\n' "$repo/fixtures/web-preview/browser.mjs" "$out/preview" "$chrome" "$out"
    exit 0
fi
node "$repo/fixtures/web-preview/browser.mjs" "$out/preview" "$chrome" "$out" | tee "$out/browser.txt" || die "browser proof failed"
