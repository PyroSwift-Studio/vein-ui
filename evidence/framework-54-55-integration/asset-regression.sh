#!/bin/bash
set -euo pipefail
repo=/tmp/vein-framework-integration
pin=/tmp/nktm-astra104-blood
src=0d07ddcf89721ce27cff19f8a346029fc0f28937
base=/tmp/vein-framework-integration/build/keyed-collection.Dv6KMn
out=$(mktemp -d "$repo/build/assets-regression.XXXXXX")
echo "Evidence directory: $out"
mkdir "$out/ws"
git -C "$pin/source" archive "$src" pkg/ui pkg/abi pkg/verify pkg/image pkg/svg pkg/xml pkg/color | tar -xf - -C "$out/ws"
"$repo/scripts/stage-constraint-flow.sh" "$out/ws"
"$repo/scripts/stage-overlay-anchors.sh" "$out/ws"
"$repo/scripts/stage-planned-grid.sh" "$out/ws"
"$repo/scripts/stage-composite-semantics.sh" "$out/ws"
"$repo/scripts/stage-environment.sh" "$out/ws"

"$repo/scripts/stage-gif-accessors.sh" "$out/ws"
cp -R "$repo/fixtures" "$repo/assets" "$repo/engine" "$out/ws/"
cat > "$out/ws/workspace.blood" <<'WORKSPACE'
Workspace { members: ["pkg/ui", "pkg/ui/authority", "pkg/ui/doc", "pkg/ui/handoff", "pkg/ui/render_plan", "pkg/ui/tokens", "pkg/abi", "pkg/verify", "engine", "assets", "pkg/image", "pkg/svg", "pkg/xml", "pkg/color", "fixtures/static-assets", "fixtures/async-assets", "fixtures/identity", "fixtures/gif-assets", "fixtures/apng-assets", "fixtures/webp-assets", "fixtures/svg-motion"] }
WORKSPACE
cd "$out/ws"
export BLOOD_STD_STORE="$base/toolchain/std-store" BLOOD_OBJ_CACHE="$out/obj-cache" BLOOD_PKG_CACHE="$out/pkg-cache" BLOOD_NO_VERDICT_CACHE=1
for file in fixtures/static-assets/static_tests.blood fixtures/async-assets/async_tests.blood fixtures/gif-assets/gif_tests.blood fixtures/apng-assets/apng_tests.blood fixtures/webp-assets/webp_tests.blood fixtures/svg-motion/motion_tests.blood fixtures/svg-motion/cross_format_tests.blood; do
    echo "TEST $file"
    "$base/toolchain/blood" --db "$out/db" test "$file"
done
