#!/bin/bash
# A local, network-free text measurement, IME, and clipboard gate against Blood v0.0.22.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
if [[ $# != 1 ]]; then echo "usage: $0 <Blood-v0.0.22-directory>" >&2; exit 2; fi
pin=$(cd "$1" && pwd)
[[ $(uname -s) == Darwin && $(uname -m) == arm64 ]] || { echo 'BLOCKED: text-ime requires an arm64 Mac' >&2; exit 2; }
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
out=$(mktemp -d "$repo/build/text-ime.XXXXXX")
mkdir "$out/toolchain" "$out/ws"
printf 'Evidence directory: %s\n' "$out"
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
"$repo/scripts/stage-mac-receipts.sh" "$out/ws" | tee "$out/mac-receipts-patch.txt"
"$repo/scripts/stage-mac-input.sh" "$out/ws" | tee "$out/mac-input-patch.txt"

mkdir -p "$out/ws/fixtures"
cp -R "$repo/engine" "$out/ws/engine"
cp -R "$repo/host_mac" "$out/ws/host_mac"
cp -R "$repo/fixtures/text-ime" "$out/ws/fixtures/text-ime"
cat > "$out/ws/workspace.blood" <<'WORKSPACE'
Workspace { members: ["pkg/ui", "pkg/ui/authority", "pkg/ui/doc", "pkg/ui/handoff", "pkg/ui/render_plan", "pkg/ui/tokens", "pkg/abi", "pkg/verify", "engine", "host_mac", "fixtures/text-ime"] }
WORKSPACE

cd "$out/ws"
xcrun clang -std=c23 -fobjc-arc -Wall -Wextra -Wshadow -Werror -Wstrict-prototypes -fsyntax-only \
    pkg/ui/mac/ui_abi.h pkg/ui/mac/metal_mac.m pkg/ui/mac/shell_mac.m

"$blood" --db "$out/db" test pkg/ui/doc/doc_tests.blood | tee "$out/doc_tests.txt"
"$blood" --db "$out/db" test pkg/ui/round21_field_tests.blood | tee "$out/round21_field_tests.txt"
"$blood" --db "$out/db" test fixtures/text-ime/text_ime_tests.blood | tee "$out/text_ime_tests.txt"
"$blood" --db "$out/db" build vein_text_ime.main -o "$out/text_ime_native" | tee "$out/native_build.txt"

cat > "$out/mac_ime_client.m" <<'OBJC'
#import <Cocoa/Cocoa.h>
#include <stdio.h>
#include <string.h>
#include "ui_abi.h"
#include "../ui_host_abi.h"

@interface NSView (VeinShellHandle)
@property (nonatomic, assign) uint64_t shellHandle;
@end

int main(void) {
    @autoreleasepool {
        uint64_t h = blood_ui_open(320, 180, (const uint8_t *)"ime", 3, UI_WINDOW_HEADLESS_DAEMON | UI_WINDOW_SCALE_1X);
        if (!h) return 1;
        Class cls = NSClassFromString(@"UiMetalView");
        if (!cls) { blood_ui_close(h); return 2; }
        NSView<NSTextInputClient> *v = [[cls alloc] initWithFrame:NSMakeRect(0, 0, 320, 180)];
        v.shellHandle = h;
        UiImeCursor cur = { .x = 64.0f, .y = 28.0f, .w = 1.5f, .h = 18.0f, .sel_start = 2u, .sel_end = 2u, .active = 1u, .pad = 0u };
        if (blood_ui_set_ime_cursor(h, &cur, 1) != 1u) { blood_ui_close(h); return 3; }
        NSRect r1 = [v firstRectForCharacterRange:NSMakeRange(2, 0) actualRange:NULL];
        if (r1.origin.x != 64.0 || r1.origin.y != 28.0 || r1.size.height != 18.0) { blood_ui_close(h); return 4; }
        [v setMarkedText:@"\u4E2D\u6587" selectedRange:NSMakeRange(1, 1) replacementRange:NSMakeRange(NSNotFound, 0)];
        if (![v hasMarkedText] || [v markedRange].location != 2u || [v markedRange].length != 2u) { blood_ui_close(h); return 5; }
        HostEvent ev[4] = { 0 };
        uint64_t n1 = blood_ui_poll(h, 0, ev, 4);
        uint8_t pre[64] = { 0 };
        uint64_t plen = blood_ui_ime_preedit(h, pre, sizeof(pre));
        if (n1 != 1u || ev[0].kind != UI_EV_PREEDIT || ev[0].mods != 6u || ev[0].a != 3 || ev[0].b != 6 || plen != 6u) { blood_ui_close(h); return 6; }
        [v unmarkText];
        if ([v hasMarkedText]) { blood_ui_close(h); return 7; }
        uint64_t n_can = blood_ui_poll(h, 0, ev, 4);
        if (n_can != 1u || ev[0].kind != UI_EV_PREEDIT || ev[0].mods != 0u) { blood_ui_close(h); return 8; }
        [v setMarkedText:@"\u306B\u307B\u3093" selectedRange:NSMakeRange(3, 0) replacementRange:NSMakeRange(NSNotFound, 0)];
        (void)blood_ui_poll(h, 0, ev, 4);
        [v insertText:@"\u65E5\u672C" replacementRange:NSMakeRange(NSNotFound, 0)];
        uint64_t n2 = blood_ui_poll(h, 0, ev, 4);
        uint8_t com[64] = { 0 };
        uint64_t clen = blood_ui_ime_commit(h, com, sizeof(com));
        bool ok = (n2 == 2u && ev[0].kind == UI_EV_PREEDIT && ev[0].mods == 0u &&
                   ev[1].kind == UI_EV_COMMIT && (ev[1].mods & UI_COMMIT_COMPOSED) != 0u &&
                   clen == 6u && memcmp(com, "\xE6\x97\xA5\xE6\x9C\xAC", 6) == 0);
        blood_ui_close(h);
        printf("NSTEXTINPUTCLIENT_OK\n");
        return ok ? 0 : 9;
    }
}
OBJC
xcrun clang -std=c23 -fobjc-arc -Wall -Wextra -Werror -Ipkg/ui/mac -Ipkg/ui \
    "$out/mac_ime_client.m" pkg/ui/mac/shell_mac.m pkg/ui/mac/metal_mac.m pkg/ui/mac/a11y_mac.m \
    -framework Cocoa -framework Metal -framework QuartzCore -framework CoreText \
    -framework ImageIO -framework UniformTypeIdentifiers -framework Carbon \
    -framework CoreVideo -framework IOSurface -o "$out/mac_ime_client"
"$out/mac_ime_client" | tee "$out/mac_ime_client.txt"
grep -Fxq "NSTEXTINPUTCLIENT_OK" "$out/mac_ime_client.txt"

"$out/text_ime_native" | tee "$out/native_run.txt"
python3 - "$out/native_run.txt" <<'PY'
from pathlib import Path
import re
import sys

log = Path(sys.argv[1]).read_text()
markers = [
    "PRESENTED_1 ",
    "CANDIDATE_1 ",
    "PASTED_2 ",
    "PREEDIT_3 ",
    "CANCEL_4 ",
    "COMMIT_5 ",
    "UNDO_REDO_6 ",
    "TEXT_IME_NATIVE_OK",
]
pos = 0
for m in markers:
    pos = log.find(m, pos)
    if pos < 0:
        raise SystemExit(f"missing or out-of-order marker: {m}")
    pos += len(m)
times = [int(x) for x in re.findall(r"presented_ns=(\d+)", log)]
if len(times) != 7 or any(t <= 0 for t in times) or not all(times[i] < times[i + 1] for i in range(len(times) - 1)):
    raise SystemExit(f"unexpected presented_ns sequence: {times}")
cx1 = float(re.search(r"CANDIDATE_1 .*cand_x=([0-9.]+)", log)[1])
cx2 = float(re.search(r"PASTED_2 .*cand_x=([0-9.]+)", log)[1])
cx3 = float(re.search(r"PREEDIT_3 .*cand_x=([0-9.]+)", log)[1])
if not (cx1 < cx2 < cx3):
    raise SystemExit(f"expected candidate x progression: {cx1} -> {cx2} -> {cx3}")
rev_pre = int(re.search(r"PREEDIT_3 .*rev=(\d+)", log)[1])
rev_can = int(re.search(r"CANCEL_4 .*rev=(\d+)", log)[1])
rev_com = int(re.search(r"COMMIT_5 .*rev=(\d+)", log)[1])
if rev_pre != rev_can or rev_com <= rev_can:
    raise SystemExit(f"unexpected revision sequence: pre={rev_pre}, can={rev_can}, com={rev_com}")
print(f"VERIFIED native text & IME: presented_ns={times}, cand_x={cx1}->{cx2}->{cx3}, rev={rev_pre}->{rev_can}->{rev_com}")
PY

shasum -a 256 \
    engine/package.blood engine/identity.blood engine/presented.blood engine/geometry.blood engine/input.blood engine/text_ime.blood \
    host_mac/package.blood host_mac/receipt.blood host_mac/input_bridge.blood host_mac/ime_clipboard.blood \
    fixtures/text-ime/package.blood fixtures/text-ime/text_ime_tests.blood fixtures/text-ime/native_main.blood \
    | tee "$out/sources.sha256"
(cd "$repo" && shasum -a 256 -c "$out/sources.sha256")
