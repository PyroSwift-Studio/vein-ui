#!/bin/bash
# A local, network-free semantic tree & Mac accessibility actions gate against Blood v0.0.22.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
if [[ $# != 1 ]]; then echo "usage: $0 <Blood-v0.0.22-directory>" >&2; exit 2; fi
pin=$(cd "$1" && pwd)
[[ $(uname -s) == Darwin && $(uname -m) == arm64 ]] || { echo 'BLOCKED: mac-a11y requires an arm64 Mac' >&2; exit 2; }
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
out=$(mktemp -d "$repo/build/mac-a11y.XXXXXX")
mkdir "$out/toolchain" "$out/ws"
printf 'Evidence directory: %s\n' "$out"
tar -xzf "$pin/$archive" -C "$out/toolchain"
blood="$out/toolchain/blood"
export BLOOD_STD_STORE="$out/toolchain/std-store"
export BLOOD_OBJ_CACHE="$out/obj-cache" BLOOD_PKG_CACHE="$out/pkg-cache" BLOOD_NO_VERDICT_CACHE=1
export BLOOD_TEST_COHORT="${BLOOD_TEST_COHORT:-0}"
export BLOOD_TEST_TIMEOUT_MS="${BLOOD_TEST_TIMEOUT_MS:-240000}"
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
"$repo/scripts/stage-mac-a11y.sh" "$out/ws" | tee "$out/mac-a11y-patch.txt"

mkdir -p "$out/ws/fixtures"
cp -R "$repo/engine" "$out/ws/engine"
cp -R "$repo/host_mac" "$out/ws/host_mac"
cp -R "$repo/fixtures/mac-a11y" "$out/ws/fixtures/mac-a11y"
cat > "$out/ws/workspace.blood" <<'WORKSPACE'
Workspace { members: ["pkg/ui", "pkg/ui/authority", "pkg/ui/doc", "pkg/ui/handoff", "pkg/ui/render_plan", "pkg/ui/tokens", "pkg/abi", "pkg/verify", "engine", "host_mac", "fixtures/mac-a11y"] }
WORKSPACE

cd "$out/ws"
xcrun clang -std=c23 -fobjc-arc -Wall -Wextra -Wshadow -Werror -Wstrict-prototypes -fsyntax-only \
    pkg/ui/mac/ui_abi.h pkg/ui/mac/a11y_mac.m pkg/ui/mac/metal_mac.m pkg/ui/mac/shell_mac.m

"$blood" --db "$out/db" test fixtures/mac-a11y/a11y_tests.blood | tee "$out/a11y_tests.txt"
"$blood" --db "$out/db" build vein_mac_a11y.main -o "$out/mac_a11y_native" | tee "$out/native_build.txt"

cat > "$out/mac_a11y_client.m" <<'OBJC'
#import <Cocoa/Cocoa.h>
#include <stdio.h>
#include <string.h>
#include "ui_abi.h"
#include "../ui_host_abi.h"

@interface NSView (VeinShellHandle)
@property (nonatomic, assign) uint64_t shellHandle;
@end

static uint16_t pack_comp(uint8_t comp_role, uint8_t check_state) {
    return (uint16_t)((comp_role & 0x0Fu) | ((check_state & 0x03u) << 4u));
}

static uint64_t unpack_id(HostEvent e) {
    return ((uint64_t)(uint32_t)e.a) | (((uint64_t)(uint32_t)e.b) << 32u);
}

int main(void) {
    @autoreleasepool {
        uint64_t h = blood_ui_open(400, 320, (const uint8_t *)"ax", 2, UI_WINDOW_HEADLESS_DAEMON | UI_WINDOW_SCALE_1X);
        if (!h) return 1;
        Class cls = NSClassFromString(@"UiMetalView");
        if (!cls) { blood_ui_close(h); return 2; }
        NSView *v = [[cls alloc] initWithFrame:NSMakeRect(0, 0, 400, 320)];
        v.shellHandle = h;

        const char *text = "RootGeneralDisplayProfileAdaHigh ContrastZoom4|0|10|2LockedAlertMsg";
        // Offsets into text:
        // "Root"          at 0,  len 4
        // "General"       at 4,  len 7
        // "Display"       at 11, len 7
        // "Profile"       at 18, len 7
        // "Ada"           at 25, len 3
        // "High Contrast" at 28, len 13
        // "Zoom"          at 41, len 4
        // "4|0|10|2"      at 45, len 8
        // "Locked"        at 53, len 6
        // "AlertMsg"      at 59, len 8
        UiA11yNode nodes[8] = {
            { .id = 1uLL, .parent = 0uLL, .x = 0.0f, .y = 0.0f, .w = 400.0f, .h = 320.0f,
              .label_at = 0u, .label_len = 4u, .role = UI_A11Y_ROLE_GROUP, .reserved = 0u },
            { .id = 2uLL, .parent = 1uLL, .x = 10.0f, .y = 10.0f, .w = 200.0f, .h = 30.0f,
              .label_at = 0u, .label_len = 0u, .role = UI_A11Y_ROLE_GROUP,
              .reserved = pack_comp(UI_MAC_A11Y_COMP_TAB_LIST, UI_MAC_A11Y_CHECK_UNSET) },
            { .id = 3uLL, .parent = 2uLL, .x = 0.0f, .y = 0.0f, .w = 90.0f, .h = 28.0f,
              .label_at = 4u, .label_len = 7u, .role = UI_A11Y_ROLE_BUTTON,
              .flags = UI_A11Y_FLAG_SELECTED | UI_A11Y_FLAG_SELECTABLE,
              .reserved = pack_comp(UI_MAC_A11Y_COMP_TAB, UI_MAC_A11Y_CHECK_UNSET) },
            { .id = 4uLL, .parent = 1uLL, .x = 10.0f, .y = 50.0f, .w = 220.0f, .h = 34.0f,
              .label_at = 18u, .label_len = 7u, .value_at = 25u, .value_len = 3u,
              .role = UI_A11Y_ROLE_TEXT_FIELD,
              .reserved = pack_comp(UI_MAC_A11Y_COMP_TEXT_ENTRY, UI_MAC_A11Y_CHECK_UNSET) },
            { .id = 5uLL, .parent = 1uLL, .x = 10.0f, .y = 92.0f, .w = 160.0f, .h = 28.0f,
              .label_at = 28u, .label_len = 13u, .role = UI_A11Y_ROLE_BUTTON,
              .flags = UI_A11Y_FLAG_EXPANDED,
              .reserved = pack_comp(UI_MAC_A11Y_COMP_CHECKBOX, UI_MAC_A11Y_CHECK_MIXED) },
            { .id = 6uLL, .parent = 1uLL, .x = 10.0f, .y = 128.0f, .w = 180.0f, .h = 28.0f,
              .label_at = 41u, .label_len = 4u, .value_at = 45u, .value_len = 8u,
              .role = UI_A11Y_ROLE_BUTTON,
              .reserved = pack_comp(UI_MAC_A11Y_COMP_RANGE, UI_MAC_A11Y_CHECK_UNSET) },
            { .id = 7uLL, .parent = 1uLL, .x = 10.0f, .y = 164.0f, .w = 120.0f, .h = 28.0f,
              .label_at = 53u, .label_len = 6u, .role = UI_A11Y_ROLE_BUTTON,
              .flags = UI_A11Y_FLAG_DISABLED, .reserved = 0u },
            { .id = 8uLL, .parent = 1uLL, .x = 10.0f, .y = 200.0f, .w = 240.0f, .h = 24.0f,
              .label_at = 59u, .label_len = 8u, .role = UI_A11Y_ROLE_LABEL,
              .reserved = pack_comp(UI_MAC_A11Y_COMP_ALERT, UI_MAC_A11Y_CHECK_UNSET) },
        };

        if (blood_ui_a11y_update(h, nodes, 8u, NULL, 0u, (const uint8_t *)text, strlen(text), 4uLL, 1u) != 1u) {
            blood_ui_close(h);
            return 3;
        }

        NSArray *roots = [v accessibilityChildren];
        if (roots.count != 1u) { blood_ui_close(h); return 4; }
        id root = roots[0];
        NSArray *kids = [root accessibilityChildren];
        if (kids.count != 6u) { blood_ui_close(h); return 5; }

        id tablist = kids[0];
        id tab0 = [[tablist accessibilityChildren] firstObject];
        id field = kids[1];
        id chk = kids[2];
        id rng = kids[3];
        id dis = kids[4];
        id alert = kids[5];

        if (![[tablist accessibilityRole] isEqualToString:NSAccessibilityTabGroupRole]) { blood_ui_close(h); return 6; }
        if (![[tab0 accessibilityRole] isEqualToString:NSAccessibilityRadioButtonRole] ||
            ![[tab0 accessibilitySubrole] isEqualToString:NSAccessibilityTabButtonSubrole] ||
            ![tab0 isAccessibilitySelected]) {
            blood_ui_close(h); return 7;
        }
        if (![[field accessibilityRole] isEqualToString:NSAccessibilityTextFieldRole] ||
            ![[field accessibilityValue] isEqualToString:@"Ada"] ||
            ![[field accessibilityLabel] isEqualToString:@"Profile"]) {
            blood_ui_close(h); return 8;
        }
        if (![[chk accessibilityRole] isEqualToString:NSAccessibilityCheckBoxRole] ||
            ![[chk accessibilityTitle] isEqualToString:@"High Contrast"] ||
            ![[chk accessibilityValue] isEqualToNumber:@2] ||
            ![chk isAccessibilityExpanded]) {
            blood_ui_close(h); return 9;
        }
        if (![[rng accessibilityRole] isEqualToString:NSAccessibilitySliderRole] ||
            ![[rng accessibilityTitle] isEqualToString:@"Zoom"] ||
            ![[rng accessibilityValue] isEqualToNumber:@4] ||
            ![[rng accessibilityMinValue] isEqualToNumber:@0] ||
            ![[rng accessibilityMaxValue] isEqualToNumber:@10]) {
            blood_ui_close(h); return 10;
        }
        if ([dis isAccessibilityEnabled] || [dis accessibilityPerformPress]) { blood_ui_close(h); return 11; }
        if (![[alert accessibilityRoleDescription] isEqualToString:@"alert"]) { blood_ui_close(h); return 12; }

        // Focused element and hit test on UiMetalView.
        if ([v accessibilityFocusedUIElement] != field) { blood_ui_close(h); return 13; }
        if ([v accessibilityHitTest:NSMakePoint(40.0, 140.0)] != rng) { blood_ui_close(h); return 14; }

        // Perform NSAccessibility actions and verify EV_A11Y_ACTION inbox delivery.
        if (![chk accessibilityPerformPress]) { blood_ui_close(h); return 15; }
        if (![rng accessibilityPerformIncrement]) { blood_ui_close(h); return 16; }
        if (![rng accessibilityPerformDecrement]) { blood_ui_close(h); return 17; }
        [tab0 setAccessibilityFocused:YES];

        HostEvent ev[8];
        memset(ev, 0, sizeof(ev));
        uint64_t n = blood_ui_poll(h, 0, ev, 8);
        if (n != 4u) { blood_ui_close(h); return 18; }
        if (ev[0].kind != UI_EV_A11Y_ACTION || ev[0].mods != UI_A11Y_ACT_PRESS || unpack_id(ev[0]) != 5uLL) { blood_ui_close(h); return 19; }
        if (ev[1].kind != UI_EV_A11Y_ACTION || ev[1].mods != UI_MAC_A11Y_ACT_INCREMENT || unpack_id(ev[1]) != 6uLL) { blood_ui_close(h); return 20; }
        if (ev[2].kind != UI_EV_A11Y_ACTION || ev[2].mods != UI_MAC_A11Y_ACT_DECREMENT || unpack_id(ev[2]) != 6uLL) { blood_ui_close(h); return 21; }
        if (ev[3].kind != UI_EV_A11Y_ACTION || ev[3].mods != UI_A11Y_ACT_FOCUS || unpack_id(ev[3]) != 3uLL) { blood_ui_close(h); return 22; }

        // Dynamic update + node removal invalidates removed NSAccessibilityElement.
        const char *text2 = "Zoom8|0|10|2";
        UiA11yNode upd[2] = {
            { .id = 5uLL, .parent = 1uLL, .x = 10.0f, .y = 92.0f, .w = 160.0f, .h = 28.0f,
              .label_at = 0u, .label_len = 0u, .role = UI_A11Y_ROLE_BUTTON,
              .flags = UI_A11Y_FLAG_CHECKED,
              .reserved = pack_comp(UI_MAC_A11Y_COMP_CHECKBOX, UI_MAC_A11Y_CHECK_ON) },
            { .id = 6uLL, .parent = 1uLL, .x = 10.0f, .y = 128.0f, .w = 180.0f, .h = 28.0f,
              .label_at = 0u, .label_len = 4u, .value_at = 4u, .value_len = 8u,
              .role = UI_A11Y_ROLE_BUTTON,
              .reserved = pack_comp(UI_MAC_A11Y_COMP_RANGE, UI_MAC_A11Y_CHECK_UNSET) },
        };
        uint64_t removed_ids[1] = { 7uLL };
        if (blood_ui_a11y_update(h, upd, 2u, removed_ids, 1u, (const uint8_t *)text2, strlen(text2), 3uLL, 1u) != 1u) {
            blood_ui_close(h); return 23;
        }
        if ([dis isAccessibilityEnabled] || [dis accessibilityPerformPress]) { blood_ui_close(h); return 24; }
        if (![[chk accessibilityValue] isEqualToNumber:@1] || ![[rng accessibilityValue] isEqualToNumber:@8]) {
            blood_ui_close(h); return 25;
        }
        if ([v accessibilityFocusedUIElement] != tab0) { blood_ui_close(h); return 26; }

        blood_ui_close(h);
        printf("NSACCESSIBILITY_TREE_ACTIONS_OK\n");
        return 0;
    }
}
OBJC

xcrun clang -std=c23 -fobjc-arc -Wall -Wextra -Werror -Ipkg/ui/mac -Ipkg/ui \
    "$out/mac_a11y_client.m" pkg/ui/mac/shell_mac.m pkg/ui/mac/metal_mac.m pkg/ui/mac/a11y_mac.m \
    -framework Cocoa -framework Metal -framework QuartzCore -framework CoreText \
    -framework ImageIO -framework UniformTypeIdentifiers -framework Carbon \
    -framework CoreVideo -framework IOSurface -o "$out/mac_a11y_client"
"$out/mac_a11y_client" | tee "$out/mac_a11y_client.txt"
grep -Fxq "NSACCESSIBILITY_TREE_ACTIONS_OK" "$out/mac_a11y_client.txt"

"$out/mac_a11y_native" | tee "$out/native_run.txt"
python3 - "$out/native_run.txt" <<'PY'
from pathlib import Path
import re
import sys

log = Path(sys.argv[1]).read_text()
markers = [
    "PRESENTED_1 ",
    "ACTIONS_2 ",
    "MODAL_3 ",
    "DYNAMIC_REMOVAL_4 ",
    "MAC_A11Y_NATIVE_OK",
]
pos = 0
for m in markers:
    pos = log.find(m, pos)
    if pos < 0:
        raise SystemExit(f"missing or out-of-order marker: {m}")
    pos += len(m)
times = [int(x) for x in re.findall(r"presented_ns=(\d+)", log)]
if len(times) != 4 or any(t <= 0 for t in times) or not all(times[i] < times[i + 1] for i in range(len(times) - 1)):
    raise SystemExit(f"unexpected presented_ns sequence: {times}")
print(f"VERIFIED native Mac accessibility: presented_ns={times}")
PY

(cd "$repo" && shasum -a 256 \
    engine/package.blood engine/identity.blood engine/presented.blood engine/geometry.blood engine/input.blood engine/semantics.blood engine/environment.blood \
    host_mac/package.blood host_mac/receipt.blood host_mac/input_bridge.blood host_mac/ime_clipboard.blood host_mac/a11y_bridge.blood \
    fixtures/mac-a11y/package.blood fixtures/mac-a11y/a11y_tests.blood fixtures/mac-a11y/native_main.blood \
    patches/blood-v0.0.22-mac-a11y.patch patches/blood-v0.0.22-mac-a11y.before.sha256 patches/blood-v0.0.22-mac-a11y.after.sha256 \
    scripts/stage-mac-a11y.sh scripts/mac-a11y.sh \
    | tee "$out/sources.sha256" && shasum -a 256 -c "$out/sources.sha256")
