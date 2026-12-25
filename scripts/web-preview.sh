#!/bin/bash
# Local qualification of the pinned upstream fixture, not Vein's browser host.
set -euo pipefail
die() { printf "BLOCKED: %s\n" "$*" >&2; exit 1; }
repo=$(cd "$(dirname "$0")/.." && pwd)
[[ $# == 1 || ($# == 2 && ($2 == --vein-tree || $2 == --vein-tree-full)) ]] || { echo "usage: $0 <Blood-v0.0.22-directory> [--vein-tree|--vein-tree-full]" >&2; exit 2; }
mode=${2:-upstream}
if [[ "$mode" == --vein-tree-full ]]; then
    [[ ${WEB_PREVIEW_BUILD_ONLY:-0} != 1 ]] || die "full browser gate cannot skip browser proof"
    mode=--vein-tree
    export WEB_PREVIEW_PARITY=1 WEB_PREVIEW_ROUTING=1
    export WEB_PREVIEW_ENVIRONMENT=1 WEB_PREVIEW_ASSETS=1 WEB_PREVIEW_EDITOR=1 WEB_PREVIEW_SEMANTICS=1 WEB_PREVIEW_MANAGED=1 WEB_PREVIEW_SPATIAL=1
fi
entry=preview
if [[ "$mode" == --vein-tree ]]; then entry=vein_ui_engine; fi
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
echo "Evidence directory: $out (entry=$entry)"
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
    for tree in std pkg/verify pkg/abi pkg/ui pkg/image pkg/svg pkg/xml pkg/color tools/ui-preview; do
        echo "$tree $(git -C "$pin/source" rev-parse "$source:$tree")"
    done
    "$blood" --version; "$clang" --version; "$ld" --version; node --version; "$chrome" --version
    echo "clang_sha256=$(hash "$clang") linker_sha256=$(hash "$ld")"
} | tee "$out/pin.txt"
git -C "$pin/source" archive "$source" std pkg/verify pkg/abi pkg/ui pkg/image pkg/svg pkg/xml pkg/color tools/ui-preview | tar -xf - -C "$out/upstream"
cd "$out/upstream"
export BLOOD="$blood" BLOOD_CC="$clang" BLOOD_WASM_LD="$ld" BLOOD_STD_STORE=0 BLOOD_OBJ_CACHE="$out/obj-cache" BLOOD_PKG_CACHE="$out/pkg-cache" BLOOD_NO_VERDICT_CACHE=1
# Preserve the ordinary upstream recipe and its diagnostics. Only the known macOS backend
# failure is eligible for the split IR/bitcode route.
stock=0
if [[ "$mode" == --vein-tree ]]; then
    # The qualified split path is intentional for this staged engine; no fake
    # stock-build failure. The normal pinned upstream tracer remains separate.
    for patch in constraint-flow overlay-anchors planned-grid composite-semantics environment; do
        "$repo/scripts/stage-$patch.sh" "$out/upstream" | tee "$out/$patch-patch.txt"
    done
    shasum -a 256 -c "$repo/patches/blood-v0.0.22-web-projector.before.sha256"
    git apply --check "$repo/patches/blood-v0.0.22-web-projector.patch"
    git apply "$repo/patches/blood-v0.0.22-web-projector.patch"
    shasum -a 256 -c "$repo/patches/blood-v0.0.22-web-projector.after.sha256"
    shasum -a 256 -c "$repo/patches/blood-v0.0.22-web-render.before.sha256"
    git apply --check "$repo/patches/blood-v0.0.22-web-render.patch"
    git apply "$repo/patches/blood-v0.0.22-web-render.patch"
    shasum -a 256 -c "$repo/patches/blood-v0.0.22-web-render.after.sha256"
    shasum -a 256 -c "$repo/patches/blood-v0.0.22-web-routing.before.sha256"
    git apply --check "$repo/patches/blood-v0.0.22-web-routing.patch"
    git apply "$repo/patches/blood-v0.0.22-web-routing.patch"
    shasum -a 256 -c "$repo/patches/blood-v0.0.22-web-routing.after.sha256"
    for patch in environment assets editor semantics collection dashboard spatial; do
        shasum -a 256 -c "$repo/patches/blood-v0.0.22-web-$patch.before.sha256"
        git apply --check "$repo/patches/blood-v0.0.22-web-$patch.patch"
        git apply "$repo/patches/blood-v0.0.22-web-$patch.patch"
        shasum -a 256 -c "$repo/patches/blood-v0.0.22-web-$patch.after.sha256"
    done
    "$repo/scripts/stage-gif-accessors.sh" "$out/upstream" | tee "$out/gif-accessor-patch.txt"
    cp -R "$repo/assets" "$out/upstream/assets"
    cp -R "$repo/engine" "$out/upstream/engine"
    cp "$repo/fixtures/web-tree/bridge.blood" "$out/upstream/engine/web_bridge.blood"
    cp "$repo/fixtures/web-tree/assets.blood" "$out/upstream/engine/web_assets.blood"
    cp "$repo/fixtures/web-tree/managed.blood" "$out/upstream/engine/web_managed.blood"
    cp "$repo/fixtures/web-tree/spatial.blood" "$out/upstream/engine/web_spatial.blood"
    cp "$repo/fixtures/framework-exam/dashboard.blood" "$out/upstream/engine/exam_dashboard.blood"
    # Web dependency exists only in this disposable target; native package and API unchanged.
    sed -i '' 's/Dep { name: "ui", allow_ffi: true }/Dep { name: "ui", allow_ffi: true }, Dep { name: "ui.web" }, Dep { name: "vein_assets" }/; /version:/a\
    ffi: Ffi { symbols: ["open_surface", "close_surface", "step_surface", "edit_surface", "read_surface_*", "web_*"] }
' engine/package.blood
    printf '%s\n' 'Workspace { members: ["std", "pkg/verify", "pkg/abi", "pkg/ui", "pkg/ui/tokens", "pkg/ui/authority", "pkg/ui/doc", "pkg/ui/handoff", "pkg/ui/render_plan", "pkg/ui/web", "engine", "assets", "pkg/image", "pkg/svg", "pkg/xml", "pkg/color"] }' > workspace.blood
    "$blood" --db db load . > "$out/load.txt" 2>&1 || { cat "$out/load.txt"; die "Vein workspace rejected"; }
    "$blood" --db db build "$entry" --cdylib --target wasm32-unknown-unknown --emit-ir -o "$out/ir" 2>&1 | tee "$out/ir-build.txt" || die "Vein IR emission failed"
    (cd "$repo" && shasum -a 256 engine/*.blood assets/*.blood fixtures/web-tree/* fixtures/framework-exam/dashboard.blood fixtures/gif-assets/fixture.blood patches/blood-v0.0.22-web-projector.* patches/blood-v0.0.22-web-render.* patches/blood-v0.0.22-web-routing.* patches/blood-v0.0.22-web-environment.* patches/blood-v0.0.22-web-assets.* patches/blood-v0.0.22-web-editor.* patches/blood-v0.0.22-web-semantics.* patches/blood-v0.0.22-web-collection.* patches/blood-v0.0.22-web-dashboard.* patches/blood-v0.0.22-web-spatial.* patches/blood-v0.0.22-wheel-residual.* patches/blood-v0.0.22-gif-accessors.blood scripts/stage-gif-accessors.sh scripts/stage-environment.sh scripts/web-preview.sh > "$out/vein-source.sha256")
    stock=1
else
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
    fi
fi
if [[ $stock != 0 ]]; then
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
    node "$repo/fixtures/web-preview/seed.mjs" "$out/ir" "$clang" "$out/seed-digest" "$entry" | tee "$out/seed-verification.txt" || die "IR seed verification failed"
    tail -n +2 "$out/seed-verification.txt" > "$out/ir-shards.sha256"
    [[ -s "$out/ir-shards.sha256" ]] || die "missing SHA256 receipts"
    (cd "$out/ir" && shasum -a 256 -c "$out/ir-shards.sha256") >"$out/ir-sha256-check.txt" || die "IR SHA256 receipt verification failed"
    node "$repo/fixtures/web-preview/seed-negative.mjs" "$out/ir" "$clang" "$out/seed-digest" "$out" "$entry" | tee "$out/seed-negative.txt" || die "IR negative controls failed"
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
    if [[ "$mode" == --vein-tree ]]; then
        sed -e 's/Blood UI · Live preview/Vein UI browser tracer/' -e 's/Switches that keep their identity/One retained Vein tree/' -e '/<p data-example>/d' -e 's/data-height="134"/data-height="160"/' -e 's/Blood preview/Vein raw buttons/' -e '/<section>/,/<\/section>/d' tools/ui-preview/index.html > "$out/preview/index.html"
        sed 's/data-height="160"/data-height="300"/' "$out/preview/index.html" > "$out/preview/parity.html"
        sed 's/data-height="160"/data-height="360"/' "$out/preview/index.html" > "$out/preview/routing.html"
        sed 's/data-height="160"/data-height="500"/' "$out/preview/index.html" > "$out/preview/editor.html"
        sed 's/data-height="160"/data-height="600"/' "$out/preview/index.html" > "$out/preview/semantics.html"
        sed 's/data-height="160"/data-height="800"/' "$out/preview/index.html" > "$out/preview/managed.html"
        sed -e 's/data-height="160"/data-height="900"/' -e 's/488px/900px/' "$out/preview/index.html" > "$out/preview/dashboard.html"
        cp "$repo/fixtures/web-tree/bridge.blood" "$out/preview/view.txt"
        cp "$repo/fixtures/web-tree/asset-host.html" "$out/preview/"
        cp "$repo/fixtures/web-tree/spatial.html" "$out/preview/"
        node "$repo/fixtures/web-tree/asset-host-fixture.mjs" "$repo/fixtures/gif-assets/fixture.blood" "$out/preview/fixture.gif"

    else
        cp tools/ui-preview/switches.blood "$out/preview/view.txt"
    fi
    echo 'build_lane=split Blood IR / Clang bitcode / LLD' | tee "$out/lane.txt"
else
    echo 'build_lane=stock' | tee "$out/lane.txt"
fi
(cd "$out/preview"; shasum -a 256 * > "$out/artifacts.sha256")
chmod a-w "$out/preview/"*
fixture=web-preview
if [[ "$mode" == --vein-tree ]]; then
    fixture=web-tree
else
    node tools/ui-preview/replay.js "$out/preview" | tee "$out/upstream-replay.txt" || die "upstream replay failed"
fi
node "$repo/fixtures/$fixture/contract.mjs" "$out/preview" | tee "$out/contract.txt" || die "contract failed"
if [[ "$mode" == --vein-tree ]]; then
    node "$repo/fixtures/web-tree/environment-contract.mjs" "$out/preview" | tee "$out/environment-contract.txt" || die "environment contract failed"
    node "$repo/fixtures/web-tree/managed-contract.mjs" "$out/preview" | tee "$out/managed-contract.txt" || die "managed collection contract failed"
    node "$repo/fixtures/web-tree/dashboard-contract.mjs" "$out/preview" | tee "$out/dashboard-contract.txt" || die "dashboard contract failed"
    node "$repo/fixtures/web-tree/editor-contract.mjs" "$out/preview" | tee "$out/editor-contract.txt" || die "editor contract failed"
    node "$repo/fixtures/web-tree/semantics-contract.mjs" "$out/preview" | tee "$out/semantics-contract.txt" || die "composite semantics contract failed"
    node "$repo/fixtures/web-tree/assets-contract.mjs" "$out/preview" | tee "$out/assets-contract.txt" || die "asset contract failed"
    node "$repo/fixtures/web-tree/spatial-contract.mjs" "$out/preview" | tee "$out/spatial-contract.txt" || die "spatial contract failed"
fi
if [[ ${WEB_PREVIEW_BUILD_ONLY:-0} == 1 ]]; then
    echo 'NOT RUN: local browser proof; run the printed command with localhost access.'
    printf 'node %q %q %q %q\n' "$repo/fixtures/$fixture/browser.mjs" "$out/preview" "$chrome" "$out"
    exit 0
fi
node "$repo/fixtures/$fixture/browser.mjs" "$out/preview" "$chrome" "$out" | tee "$out/browser.txt" || die "browser proof failed"
if [[ "$mode" == --vein-tree && ${WEB_PREVIEW_PARITY:-0} == 1 ]]; then
    for lane in canvas gpu fallback; do
        mkdir "$out/$lane"
        node "$repo/fixtures/web-tree/browser.mjs" "$out/preview" "$chrome" "$out/$lane" "$lane" > "$out/$lane.json" || die "$lane parity proof unavailable or failed"
    done
    node "$repo/fixtures/web-tree/parity.mjs" "$out/canvas.json" "$out/gpu.json" "$out/fallback.json" | tee "$out/parity.txt"
fi

if [[ "$mode" == --vein-tree && ${WEB_PREVIEW_ROUTING:-0} == 1 ]]; then
    for lane in routing routing-gpu; do
        mkdir "$out/$lane"
        node "$repo/fixtures/web-tree/browser.mjs" "$out/preview" "$chrome" "$out/$lane" "$lane" | tee "$out/$lane.json" || die "$lane proof failed"
    done
fi

if [[ "$mode" == --vein-tree && ${WEB_PREVIEW_ENVIRONMENT:-0} == 1 ]]; then
    for lane in environment environment-gpu; do
        mkdir "$out/$lane"
        node "$repo/fixtures/web-tree/browser.mjs" "$out/preview" "$chrome" "$out/$lane" "$lane" > "$out/$lane.json" || die "$lane proof failed"
    done
fi
if [[ "$mode" == --vein-tree && ${WEB_PREVIEW_ASSETS:-0} == 1 ]]; then
    for lane in canvas gpu; do
        mkdir "$out/assets-$lane"
        node "$repo/fixtures/web-tree/assets-browser.mjs" "$out/preview" "$chrome" "$out/assets-$lane" "$lane" > "$out/assets-$lane.json" || die "$lane asset proof failed"
    done
    for lane in asset-host asset-host-gpu; do
        mkdir "$out/$lane"
        node "$repo/fixtures/web-tree/browser.mjs" "$out/preview" "$chrome" "$out/$lane" "$lane" > "$out/$lane.json" || die "$lane host deadline proof failed"
    done
fi

if [[ "$mode" == --vein-tree && ${WEB_PREVIEW_EDITOR:-0} == 1 ]]; then
    for lane in editor editor-gpu; do
        mkdir "$out/$lane"
        node "$repo/fixtures/web-tree/browser.mjs" "$out/preview" "$chrome" "$out/$lane" "$lane" > "$out/$lane.json" || die "$lane proof failed"
    done
fi

if [[ "$mode" == --vein-tree && ${WEB_PREVIEW_SEMANTICS:-0} == 1 ]]; then
    for lane in semantics semantics-gpu; do
        mkdir "$out/$lane"
        node "$repo/fixtures/web-tree/browser.mjs" "$out/preview" "$chrome" "$out/$lane" "$lane" > "$out/$lane.json" || die "$lane proof failed"
    done
fi

if [[ "$mode" == --vein-tree && ${WEB_PREVIEW_MANAGED:-0} == 1 ]]; then
    for lane in managed managed-gpu dashboard dashboard-gpu; do
        mkdir -p "$out/$lane"
        node "$repo/fixtures/web-tree/browser.mjs" "$out/preview" "$chrome" "$out/$lane" "$lane" > "$out/$lane.json" || die "$lane proof failed"
        cat "$out/$lane.json"
    done
fi

if [[ "$mode" == --vein-tree && ${WEB_PREVIEW_SPATIAL:-0} == 1 ]]; then
    (
        export BLOOD_STD_STORE="$out/toolchain/std-store"
        mkdir -p "$out/oracle-ws/fixtures"
        git -C "$pin/source" archive "$source" pkg/ui pkg/abi pkg/verify | tar -xf - -C "$out/oracle-ws"
        for patch in constraint-flow overlay-anchors planned-grid composite-semantics environment; do
            "$repo/scripts/stage-$patch.sh" "$out/oracle-ws" >/dev/null
        done
        cp -R "$repo/engine" "$out/oracle-ws/engine"
        cp -R "$repo/fixtures/spatial-viewport" "$out/oracle-ws/fixtures/"
        cp "$repo/fixtures/web-tree/spatial-oracle.blood.txt" "$out/oracle-ws/engine/spatial_web_oracle.blood"
        cp "$repo/fixtures/web-tree/spatial-oracle-main.blood.txt" "$out/oracle-ws/fixtures/spatial-viewport/main.blood"
        printf '%s\n' 'Workspace { members: ["pkg/ui", "pkg/ui/authority", "pkg/ui/doc", "pkg/ui/handoff", "pkg/ui/render_plan", "pkg/ui/tokens", "pkg/abi", "pkg/verify", "engine", "fixtures/spatial-viewport"] }' > "$out/oracle-ws/workspace.blood"
        cd "$out/oracle-ws"
        "$blood" --db "$out/oracle-db" build vein_spatial_viewport.main -o "$out/spatial-oracle" > "$out/oracle-build.txt" 2>&1 || { cat "$out/oracle-build.txt"; die "native Metal spatial oracle build failed"; }
        BLOOD_UI_METAL_TRACE=2 "$out/spatial-oracle" 2> "$out/oracle-raw.txt" || die "native Metal spatial oracle run failed"
        sed -n 's/^ORACLE_JSON://p' "$out/oracle-raw.txt" > "$out/metal-oracle.json"
        [[ -s "$out/metal-oracle.json" ]] || die "native Metal spatial oracle produced no JSON"
    )
    for lane in spatial spatial-gpu; do
        mkdir -p "$out/$lane"
        node "$repo/fixtures/web-tree/browser.mjs" "$out/preview" "$chrome" "$out/$lane" "$lane" "$out/metal-oracle.json" > "$out/$lane.json" || die "$lane proof failed"
        cat "$out/$lane.json"
    done
    node "$repo/fixtures/web-tree/spatial-parity.mjs" "$out/spatial.json" "$out/spatial-gpu.json" "$out/metal-oracle.json" | tee "$out/spatial-parity.txt"
fi
