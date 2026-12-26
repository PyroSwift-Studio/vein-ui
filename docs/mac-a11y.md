# Semantic Tree and Mac Accessibility Actions (`#13`)

## Purpose

Accessibility state exposed to assistive technology must come strictly from the
same `#27`-confirmed `PresentedSnapshot` that drives hit-testing and Metal
presentation — never from unconfirmed logical `Tree.commit` state or dropped
frames.

Ticket `#13` splits cleanly across:

1. **`engine/semantics.blood` (`vein_ui_engine`, 100% WASM-portable)**:
   projects roles (basic + `ui.CompositeSem`), labels, values, spoken text,
   focus, disabled/selected/selectable/expanded/tri-state `CheckState`, ranges,
   bounding/visible/pixel geometry, modal occlusion, semantic relations
   (`label_ref`, `description_ref`, `error_ref`, `controls_ref`,
   `active_ref`), structural diffs (`semantic_diff`), and environment
   accessibility preferences (`EnvironmentA11y` for high-contrast, font scale,
   and reduced motion) strictly from `Tree.snapshots.confirmed`. Unconfirmed,
   dropped, hidden, disabled, modal-occluded, stale-stamp, retired-node,
   replaced-owner, unsupported-action, and foreign-window semantic actions
   (`invoke_semantic_action`, `invoke_semantic_pick`) are rejected cleanly
   without mutating live `Tree` state. `vein_ui_engine.native_composite_supported()`
   remains `false` in `engine/identity.blood`.
2. **`host_mac/a11y_bridge.blood` (`vein_host_mac`) + `patches/blood-v0.0.22-mac-a11y.patch`**:
   maps confirmed `SemanticSnapshot` updates onto macOS `NSAccessibilityElement`
   trees (`a11y_mac.m`) after `#27` Metal presentation confirmation and routes
   `EV_A11Y_ACTION` (`PRESS`, `FOCUS`, `VOICE`, `INCREMENT`, `DECREMENT`) back
   through `Tree.invoke_semantic_action` against `Tree.presented_stamp()`.

## Portability & ABI Boundary

- `engine/*.blood` has zero references to `ui.Window`, `ui.WindowHost`,
  `ui.MacReceiptHost`, `vein_host_mac`, or `blood_mac_*`.
- `patches/blood-v0.0.22-mac-a11y.patch` (applied after
  `blood-v0.0.22-mac-input.patch` via `scripts/stage-mac-a11y.sh`) does **not**
  alter `UiA11yNode`'s 64-byte wire layout (`pkg/ui/host/abi.blood` is untouched).
  Instead, composite role ordinals (`UI_MAC_A11Y_COMP_*`, bits `0..3`) and
  checkbox tri-state (`UI_MAC_A11Y_CHECK_*`, bits `4..5`) are packed into
  `UiA11yNode.reserved`, and `a11y_mac.m` exposes:
  - `NSAccessibilityTabGroupRole` (`TabList`), `NSAccessibilityRadioButtonRole` +
    `NSAccessibilityTabButtonSubrole` (`Tab`), `NSAccessibilityRadioButtonRole`
    (`Radio`), `NSAccessibilityCheckBoxRole` with `@0` / `@1` / `@2` tri-state
    values (`Checkbox`), `NSAccessibilitySliderRole` with `accessibilityMinValue`,
    `accessibilityMaxValue`, numeric `accessibilityValue`, and
    `accessibilityPerformIncrement` / `accessibilityPerformDecrement` emitting
    `UI_MAC_A11Y_ACT_INCREMENT` (`4u`) / `UI_MAC_A11Y_ACT_DECREMENT` (`5u`)
    via `EV_A11Y_ACTION`, and `@"alert"` role description (`Alert`).
  - Existing plain `UI_A11Y_ROLE_BUTTON` suppression in `accessibilityValue`
    (`if (self.roleRaw == UI_A11Y_ROLE_BUTTON) return nil;`) is preserved.
- `vein_host_mac.native_composite_supported()` returns `true` for the Mac host
  adapter while `vein_ui_engine.native_composite_supported()` remains `false`.

## Native Mac Presentation Sync (`MacSession` / `MacA11yBridge`)

- `MacSession.step_and_present_a11y()` and `MacSession.step_and_present_coretext_a11y()`
  step the logical frame while clearing `window.a11y_nodes`, `window.a11y_removed`,
  `window.a11y_bytes`, and `window.a11y_focus_changed` before `window.flush()`,
  deferring native `UiMacA11y` synchronization until `#27` Metal presentation
  confirms.
- `MacSession.sync_confirmed_a11y(mut bridge)` projects the `#27`-confirmed
  `SemanticSnapshot` into `UiA11yNode` records (`UiA11yNode.reserved` + `"val|min|max|step"`
  encoding for `Range` sliders), diffs against `bridge.last_snapshot` (pruning
  removed IDs via `a11y_removed`), marks `window.a11y_dirty = true`, and flushes
  to `a11y_mac.m`.
- `MacSession.route_a11y_host_event(ev)` maps `EV_A11Y_ACTION` (`MAC_A11Y_ACT_PRESS`,
  `MAC_A11Y_ACT_FOCUS`, `MAC_A11Y_ACT_VOICE`, `MAC_A11Y_ACT_INCREMENT`,
  `MAC_A11Y_ACT_DECREMENT`) onto `Tree.invoke_semantic_action(s.tree.presented_stamp(), ...)`.

## Verification Summary (`scripts/mac-a11y.sh`)

Verified on `arm64` macOS `26.5.2` against pinned Blood `v0.0.22`
(`0d07ddcf89721ce27cff19f8a346029fc0f28937`):

1. **Clang & Patch Integrity**: `blood-v0.0.22-mac-a11y.patch` before/after SHA-256
   verified; `xcrun clang -std=c23 -fobjc-arc -Wall -Wextra -Wshadow -Werror -Wstrict-prototypes -fsyntax-only`
   passed cleanly on `pkg/ui/mac/{ui_abi.h,a11y_mac.m,metal_mac.m,shell_mac.m}`.
2. **Portable Semantic Tree & Action Gate (`fixtures/mac-a11y/a11y_tests.blood`)**:
   - `ok listed=0 picked=3 executed=3 passed=3 failed=0 skipped=0 refused=0`.
   - Verifies single `#27`-confirmed `PresentedSnapshot` projection, unconfirmed/dropped
     frame isolation, composite roles/relations, `semantic_diff`, modal occlusion,
     dynamic updates/removal, stale/retired/replaced-owner/disabled/unsupported/foreign
     action rejection, and `EnvironmentA11y` (`high_contrast`, `font_scale`, `reduced_motion`).
3. **Direct AppKit `NSAccessibility` Element Tree & Action Probe (`mac_a11y_client.m`)**:
   - Outputs `NSACCESSIBILITY_TREE_ACTIONS_OK`.
   - Queries `accessibilityChildren`, `accessibilityRole`, `accessibilitySubrole`,
     `accessibilityRoleDescription`, `accessibilityTitle`, `accessibilityLabel`,
     `accessibilityValue`, `accessibilityMinValue`, `accessibilityMaxValue`,
     `isAccessibilitySelected`, `isAccessibilityExpanded`, `isAccessibilityEnabled`,
     `accessibilityFocusedUIElement`, and `accessibilityHitTest:` directly on owned
     `UiMetalView`, triggers `accessibilityPerformPress`,
     `accessibilityPerformIncrement`, `accessibilityPerformDecrement`, and
     `setAccessibilityFocused:YES`, verifies `EV_A11Y_ACTION` inbox delivery via
     `blood_ui_poll`, and verifies dynamic node updates & removal invalidation.
4. **Live Owned Window Metal `#27` + AX + CoreText Loop (`fixtures/mac-a11y/native_main.blood`)**:
   - Outputs `PRESENTED_1`, `ACTIONS_2`, `MODAL_3`, `DYNAMIC_REMOVAL_4`, and
     `MAC_A11Y_NATIVE_OK` with strictly increasing `#27` Metal `presented_ns`
     timestamps across 4 live presented frames.
   - Exercises live `EV_A11Y_ACTION` (`FOCUS`, `PRESS` on checkbox/tab, `INCREMENT` on
     range, `.Disabled` / `.UnsupportedAction` rejection), CoreText text commit
     (`"Ada"` -> `"Ada 中文"`), modal portal occlusion (`.Occluded` on background
     controls, `.Ok` inside modal), node removal, and stale stamp rejection.

## External VoiceOver / TCC Automation Status (`BLOCKED`)

Out-of-process macOS VoiceOver daemon automation and cross-process TCC `AXUIElement`
GUI scripting are **BLOCKED** in this headless verification environment:

- `pgrep -x VoiceOver`: VoiceOver daemon is not running (`not running`).
- `AXIsProcessTrusted()`: `false` (TCC Accessibility permission is not granted to
  the automated runner process).

Accordingly, live external VoiceOver speech output and TCC cross-process GUI
automation are **not** claimed; accessibility tree correctness and
`EV_A11Y_ACTION` dispatch are proved directly on the owned AppKit `UiMetalView`
and `NSWindow` under `#27` Metal presentation receipts.
