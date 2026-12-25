#!/bin/bash
# Local, network-free native Mac Metal qualification gate for #56 against Blood v0.0.22.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
if [[ $# != 1 ]]; then echo "usage: $0 <Blood-v0.0.22-directory>" >&2; exit 2; fi
pin=$(cd "$1" && pwd)
[[ $(uname -s) == Darwin && $(uname -m) == arm64 ]] || { echo 'BLOCKED: framework-exam-native requires an arm64 Mac' >&2; exit 2; }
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
out=$(mktemp -d "$repo/build/framework-exam-native.XXXXXX")
mkdir "$out/toolchain" "$out/ws"
printf 'Evidence directory: %s\n' "$out"
tar -xzf "$pin/$archive" -C "$out/toolchain"
blood="$out/toolchain/blood"
export BLOOD_STD_STORE="$out/toolchain/std-store"
export BLOOD_OBJ_CACHE="$out/obj-cache" BLOOD_PKG_CACHE="$out/pkg-cache" BLOOD_NO_VERDICT_CACHE=1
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

mkdir -p "$out/ws/fixtures" "$out/ws/fixtures/framework-exam-native"
cp -R "$repo/engine" "$out/ws/engine"
cp -R "$repo/host_mac" "$out/ws/host_mac"
cp -R "$repo/fixtures/framework-exam" "$out/ws/fixtures/framework-exam"
mv "$out/ws/fixtures/framework-exam/dashboard.blood" "$out/ws/engine/exam_dashboard.blood"
cp "$repo/fixtures/framework-exam/native_main.blood.txt" "$out/ws/fixtures/framework-exam-native/native_main.blood"
cat > "$out/ws/fixtures/framework-exam-native/package.blood" <<'PKG'
Package {
    name: "vein_framework_exam_native"
    version: "0.1.0"
    deps: [
        Dep { name: "ui", allow_ffi: true },
        Dep { name: "ui.authority" },
        Dep { name: "ui.tokens" },
        Dep { name: "vein_ui_engine" },
        Dep { name: "vein_host_mac" },
    ]
}
PKG
cat > "$out/ws/workspace.blood" <<'WORKSPACE'
Workspace { members: ["pkg/ui", "pkg/ui/authority", "pkg/ui/doc", "pkg/ui/handoff", "pkg/ui/render_plan", "pkg/ui/tokens", "pkg/abi", "pkg/verify", "engine", "host_mac", "fixtures/framework-exam", "fixtures/framework-exam-native"] }
WORKSPACE

# Freeze exact source hashes before compiling and running the native gate.
(cd "$repo" && shasum -a 256 \
    engine/*.blood \
    host_mac/*.blood \
    fixtures/framework-exam/*.blood \
    fixtures/framework-exam/native_main.blood.txt \
    fixtures/framework-exam/native_probe.py \
    docs/framework-exam-budgets.md \
    patches/blood-v0.0.22-flow* \
    patches/blood-v0.0.22-anchors* \
    patches/blood-v0.0.22-composite* \
    patches/blood-v0.0.22-planned-grid* \
    patches/blood-v0.0.22-environment* \
    patches/blood-v0.0.22-mac-receipts* \
    patches/blood-v0.0.22-mac-input* \
    patches/blood-v0.0.22-mac-a11y* \
    scripts/stage-constraint-flow.sh \
    scripts/stage-overlay-anchors.sh \
    scripts/stage-planned-grid.sh \
    scripts/stage-composite-semantics.sh \
    scripts/stage-environment.sh \
    scripts/stage-mac-receipts.sh \
    scripts/stage-mac-input.sh \
    scripts/stage-mac-a11y.sh \
    scripts/framework-exam-native.sh) | tee "$out/sources.sha256"
git -C "$repo" rev-parse HEAD 'HEAD^{tree}' | tee "$out/git.txt"

cd "$out/ws"
xcrun clang -std=c23 -fobjc-arc -Wall -Wextra -Wshadow -Werror -Wstrict-prototypes -fsyntax-only \
    pkg/ui/mac/ui_abi.h pkg/ui/mac/a11y_mac.m pkg/ui/mac/metal_mac.m pkg/ui/mac/shell_mac.m

"$blood" --db "$out/db" test fixtures/framework-exam/exam_tests.blood | tee "$out/portable_tests.txt"
"$blood" --db "$out/db" build vein_framework_exam_native.main -o "$out/framework_exam_native" | tee "$out/native_build.txt"

# AppKit NSAccessibility verification for the #56 board hierarchy + VoiceOver/TCC status check.
cat > "$out/exam_a11y_client.m" <<'OBJC'
#import <Cocoa/Cocoa.h>
#import <ApplicationServices/ApplicationServices.h>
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
        uint64_t h = blood_ui_open(900, 640, (const uint8_t *)"exam-ax", 7, UI_WINDOW_HEADLESS_DAEMON | UI_WINDOW_SCALE_1X);
        if (!h) return 1;
        bool ax_trusted = AXIsProcessTrusted();
        printf("VOICEOVER_TCC ax_trusted=%d\n", ax_trusted ? 1 : 0);
        Class cls = NSClassFromString(@"UiMetalView");
        if (!cls) { blood_ui_close(h); return 2; }
        NSView *v = [[cls alloc] initWithFrame:NSMakeRect(0, 0, 900, 640)];
        v.shellHandle = h;

        const char *text =
            "BoardRecords readyQueryqueryThreshold8|0|10|3Set thresholdChoicesFirstUnavailableSecond";
        // Offsets:
        // "Board"         0, 5
        // "Records ready" 5, 13
        // "Query"         18, 5
        // "query"         23, 5
        // "Threshold"     28, 9
        // "8|0|10|3"      37, 8
        // "Set threshold" 45, 13
        // "Choices"       58, 7
        // "First"         65, 5
        // "Unavailable"   70, 11
        // "Second"        81, 6
        UiA11yNode nodes[9] = {
            { .id = 1uLL, .parent = 0uLL, .x = 0.0f, .y = 0.0f, .w = 900.0f, .h = 640.0f,
              .label_at = 0u, .label_len = 5u, .role = UI_A11Y_ROLE_GROUP, .reserved = 0u },
            { .id = 2uLL, .parent = 1uLL, .x = 80.0f, .y = 0.0f, .w = 180.0f, .h = 24.0f,
              .label_at = 5u, .label_len = 13u, .role = UI_A11Y_ROLE_LABEL,
              .reserved = pack_comp(UI_MAC_A11Y_COMP_ALERT, UI_MAC_A11Y_CHECK_UNSET) },
            { .id = 3uLL, .parent = 1uLL, .x = 120.0f, .y = 140.0f, .w = 140.0f, .h = 30.0f,
              .label_at = 18u, .label_len = 5u, .value_at = 23u, .value_len = 5u,
              .role = UI_A11Y_ROLE_TEXT_FIELD,
              .reserved = pack_comp(UI_MAC_A11Y_COMP_TEXT_ENTRY, UI_MAC_A11Y_CHECK_UNSET) },
            { .id = 4uLL, .parent = 1uLL, .x = 120.0f, .y = 175.0f, .w = 140.0f, .h = 25.0f,
              .label_at = 28u, .label_len = 9u, .value_at = 37u, .value_len = 8u,
              .role = UI_A11Y_ROLE_BUTTON,
              .reserved = pack_comp(UI_MAC_A11Y_COMP_RANGE, UI_MAC_A11Y_CHECK_UNSET) },
            { .id = 5uLL, .parent = 1uLL, .x = 120.0f, .y = 200.0f, .w = 140.0f, .h = 20.0f,
              .label_at = 45u, .label_len = 13u, .role = UI_A11Y_ROLE_LABEL,
              .reserved = pack_comp(UI_MAC_A11Y_COMP_ALERT, UI_MAC_A11Y_CHECK_UNSET) },
            { .id = 6uLL, .parent = 1uLL, .x = 290.0f, .y = 200.0f, .w = 120.0f, .h = 75.0f,
              .label_at = 58u, .label_len = 7u, .role = UI_A11Y_ROLE_GROUP,
              .reserved = pack_comp(UI_MAC_A11Y_COMP_LIST_BOX, UI_MAC_A11Y_CHECK_UNSET) },
            { .id = 7uLL, .parent = 6uLL, .x = 0.0f, .y = 0.0f, .w = 120.0f, .h = 25.0f,
              .label_at = 65u, .label_len = 5u, .role = UI_A11Y_ROLE_BUTTON,
              .flags = UI_A11Y_FLAG_SELECTABLE,
              .reserved = pack_comp(UI_MAC_A11Y_COMP_OPTION, UI_MAC_A11Y_CHECK_UNSET) },
            { .id = 8uLL, .parent = 6uLL, .x = 0.0f, .y = 25.0f, .w = 120.0f, .h = 25.0f,
              .label_at = 70u, .label_len = 11u, .role = UI_A11Y_ROLE_BUTTON,
              .flags = UI_A11Y_FLAG_DISABLED | UI_A11Y_FLAG_SELECTABLE,
              .reserved = pack_comp(UI_MAC_A11Y_COMP_OPTION, UI_MAC_A11Y_CHECK_UNSET) },
            { .id = 9uLL, .parent = 6uLL, .x = 0.0f, .y = 50.0f, .w = 120.0f, .h = 25.0f,
              .label_at = 81u, .label_len = 6u, .role = UI_A11Y_ROLE_BUTTON,
              .flags = UI_A11Y_FLAG_SELECTED | UI_A11Y_FLAG_SELECTABLE,
              .reserved = pack_comp(UI_MAC_A11Y_COMP_OPTION, UI_MAC_A11Y_CHECK_UNSET) },
        };

        if (blood_ui_a11y_update(h, nodes, 9u, NULL, 0u, (const uint8_t *)text, strlen(text), 3uLL, 1u) != 1u) {
            blood_ui_close(h); return 3;
        }
        NSArray *roots = [v accessibilityChildren];
        if (roots.count != 1u) { blood_ui_close(h); return 4; }
        NSArray *kids = [roots[0] accessibilityChildren];
        if (kids.count != 5u) { blood_ui_close(h); return 5; }

        id status_el = kids[0];
        id field_el = kids[1];
        id range_el = kids[2];
        id hint_el = kids[3];
        id listbox_el = kids[4];
        NSArray *opts = [listbox_el accessibilityChildren];
        if (opts.count != 3u) { blood_ui_close(h); return 6; }

        if (![[status_el accessibilityRoleDescription] isEqualToString:@"alert"]) { blood_ui_close(h); return 7; }
        if (![[field_el accessibilityRole] isEqualToString:NSAccessibilityTextFieldRole] ||
            ![[field_el accessibilityValue] isEqualToString:@"query"]) { blood_ui_close(h); return 8; }
        if (![[range_el accessibilityRole] isEqualToString:NSAccessibilitySliderRole] ||
            ![[range_el accessibilityValue] isEqualToNumber:@8] ||
            ![[range_el accessibilityMinValue] isEqualToNumber:@0] ||
            ![[range_el accessibilityMaxValue] isEqualToNumber:@10]) { blood_ui_close(h); return 9; }
        if (![[hint_el accessibilityRoleDescription] isEqualToString:@"alert"]) { blood_ui_close(h); return 10; }
        if (![[listbox_el accessibilityRole] isEqualToString:NSAccessibilityListRole]) { blood_ui_close(h); return 11; }
        if ([opts[1] isAccessibilityEnabled] || [opts[1] accessibilityPerformPress]) { blood_ui_close(h); return 12; }
        if (![opts[2] isAccessibilitySelected]) { blood_ui_close(h); return 13; }
        if ([v accessibilityFocusedUIElement] != field_el) { blood_ui_close(h); return 14; }
        if ([v accessibilityHitTest:NSMakePoint(160.0, 185.0)] != range_el) { blood_ui_close(h); return 15; }

        if (![range_el accessibilityPerformIncrement]) { blood_ui_close(h); return 16; }
        if (![opts[2] accessibilityPerformPress]) { blood_ui_close(h); return 17; }
        HostEvent ev[4] = { 0 };
        uint64_t n = blood_ui_poll(h, 0, ev, 4);
        if (n != 2u ||
            ev[0].kind != UI_EV_A11Y_ACTION || ev[0].mods != UI_MAC_A11Y_ACT_INCREMENT || unpack_id(ev[0]) != 4uLL ||
            ev[1].kind != UI_EV_A11Y_ACTION || ev[1].mods != UI_A11Y_ACT_PRESS || unpack_id(ev[1]) != 9uLL) {
            blood_ui_close(h); return 18;
        }

        // Dynamic removal invalidates retired overlay options.
        uint64_t removed_ids[2] = { 8uLL, 9uLL };
        if (blood_ui_a11y_update(h, nodes, 7u, removed_ids, 2u, (const uint8_t *)text, strlen(text), 4uLL, 1u) != 1u) {
            blood_ui_close(h); return 19;
        }
        if ([opts[2] accessibilityPerformPress]) { blood_ui_close(h); return 20; }

        blood_ui_close(h);
        printf("NSACCESSIBILITY_EXAM_OK\n");
        return 0;
    }
}
OBJC

xcrun clang -std=c23 -fobjc-arc -Wall -Wextra -Werror -Ipkg/ui/mac -Ipkg/ui \
    "$out/exam_a11y_client.m" pkg/ui/mac/shell_mac.m pkg/ui/mac/metal_mac.m pkg/ui/mac/a11y_mac.m \
    -framework Cocoa -framework Metal -framework QuartzCore -framework CoreText \
    -framework ImageIO -framework UniformTypeIdentifiers -framework Carbon \
    -framework CoreVideo -framework IOSurface -framework ApplicationServices \
    -o "$out/exam_a11y_client"

python3 "$repo/fixtures/framework-exam/native_probe.py" \
    "$out/framework_exam_native" \
    --a11y-client "$out/exam_a11y_client" \
    --json-out "$out/native_telemetry.json" | tee "$out/native_probe.txt"

(cd "$repo" && shasum -a 256 -c "$out/sources.sha256")
