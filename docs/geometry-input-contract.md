# Presented Geometry (`#6`), Displayed-Epoch Input Routing (`#7`), & Mac Pointer/Scroll Parity (`#12`)

## Overview

Milestone A2 builds on Milestone A1's receipt-promoted `PresentedSnapshot` (`#27`) to provide:

1. **Read-Only Presented Geometry Queries (`#6`)** in `engine/geometry.blood`: typed `GeometryError` and `PresentedGeometry` sourced exclusively from the `.Displayed`-confirmed `PresentedSnapshot`.
2. **Displayed-Epoch Normalized Input Routing (`#7`)** in `engine/input.blood`: hit-ordered, clipped, captured, and keyboard-normalized input delivery gated strictly on the confirmed displayed `Stamp`.
3. **Mac Host Pointer & Scroll Parity (`#12` Mac scope)** in `host_mac/input_bridge.blood` + `patches/blood-v0.0.22-mac-input.patch`: native right/middle pointer button events, horizontal + vertical `EV_SCROLL` delivery, blur-to-cancel normalization, and explicit `InputCapabilities`.

## Portability Invariant

`engine/*.blood` (`vein_ui_engine`) stays 100% host-agnostic and WASM-portable (`wasm32-unknown-unknown`, `BLOOD_STD_STORE=0`), with zero references to `ui.Window`, `ui.WindowHost`, `ui.MacReceiptHost`, `vein_host_mac`, or `blood_mac_*`, and `native_composite_supported()` continues to return `false`. All `WindowHost` / `HostEvent` adapters live in `host_mac/`.

---

## 1. Presented Geometry Contract (`#6`) — `engine/geometry.blood`

- **Source of truth**: `Tree.presented_geometry(id)`, `Tree.presented_geometry_at(stamp, id)`, `Tree.presented_pixel_rect(id)`, and `Tree.presented_clip(id)` read **only** from `snapshots.confirmed` (promoted strictly on `.Displayed` / valid `FrameReceipt`). They never read prepared `slab.shown`, pending `SnapshotLatch` entries, or `RouteTable.rows`.
- **Every node kind covered**: `capture_snapshot` snapshots every node in `slab.shown` (including containers like `Row`, `Column`, `Stack`, `Scroll`, `Grid`, display nodes like `Text`, `Rect`, `Raster`, `Portal`, and controls like `Button`, `Field`).
- **Typed `GeometryError`**:
  - `.NotPresented`: before the first `.Displayed` receipt, or when `visible == false` / `env_pending` / `pending_backing` leaves the window unconfirmed.
  - `.Stale`: when `presented_geometry_at(stamp, id)` does not match `snapshots.confirmed.stamp`, or when `id` belonged to an earlier presented frame (`snapshots.was_retired(id)`) and is no longer in the active confirmed snapshot.
  - `.NotMounted`: when `id` is `none` or has never been part of the confirmed/retired presented lineage.
  - `.Hidden`: when the presented node has non-finite or zero alpha (`alpha <= 0.0`) or zero laid size while hidden from presentation.
- **Fields & DPI Rounding Contract**:
  - `PresentedGeometry` carries `id`, `stamp`, `laid`, `rect`, `pixel_rect: PixelRect`, `clip: PresentedClip`, `visible_rect`, `scroll_offset`, `ancestor_scroll_y`, `translate_dx`, `translate_dy`, `backing_scale`, `scale_x`, `scale_y`, `rounding: DpiRounding.EdgeRoundedF64`, `alpha`, and `overlay`.
  - `pixel_rect` is computed via `BackingGeometry.snap_rect_scaled` (when non-uniform or integer-backing `BackingGeometry` is confirmed) or `snap_rect(rect, backing_scale)` using `DpiRounding.EdgeRoundedF64` (`f64` edge multiplication + half-away-from-zero rounding on left/top/right/bottom edges).
  - `clip: PresentedClip` records accumulated ancestor/rounded clip `rect`, per-corner `radii: [f32; 4]`, `has_clip`, and `clipped_out`, with `PresentedClip.contains(x, y)` implementing exact half-open edge and circular corner arc checks.
- **Backward compatibility**: `Tree.rect_of(id)` and `Tree.pixel_rect(id)` remain unchanged as the prepared logical projection for existing portable fixtures.

---

## 2. Displayed-Epoch Input Routing Contract (`#7`) — `engine/input.blood`

- **Explicit Capabilities (`InputCapabilities`)**:
  - `InputCapabilities.portable()` and `InputCapabilities.mac_native()` explicitly declare `left_button`, `right_button`, `middle_button`, `vertical_scroll`, `horizontal_scroll`, `horizontal_scroll_container: false`, `pointer_capture`, `cancel`, `keyboard_normalization`, `mac_host_supported`, `windows_host_supported: false`, and `linux_host_supported: false`.
  - Unsupported buttons/scroll/cancel paths fail explicitly with `.Rejected { reason: .UnsupportedButton | .UnsupportedScroll }` rather than silently succeeding.
- **Strict Displayed-Epoch Gate**:
  - `Tree.route_input(expected_stamp, ev)` returns `.Rejected { reason: .Unconfirmed }` whenever no `.Displayed` snapshot is confirmed, the window is invisible, or environment/backing confirmation is pending, and whenever `expected_stamp` is still pending/unconfirmed.
  - If `expected_stamp != snapshots.confirmed.stamp`, it returns `.Rejected { reason: .StaleEpoch }`.
- **Hit Order, Clipping, Occlusion, & Disabled**:
  - `hit_test_snapshot` walks presented nodes in reverse paint order (`nodes.len() - 1` down to `0`), matching Blood's front-to-back occlusion order and `blocks_input` modal/overlay barriers (returning `.Occluded` for targets behind an active modal/overlay or dismissed overlay barrier).
  - Points outside a node's accumulated `PresentedClip` (including rounded corners and scroll viewport clips) are rejected with `.Clipped` rather than matching clipped-out geometry.
  - Disabled nodes reject with `.Disabled`.
- **Pointer Capture & Revocation**:
  - `PointerDown` on a presented owner binds `CaptureOwner { id, owner, button, stamp }`, exposed via `Tree.capture_owner()`.
  - While capture is active, `PointerMove` and matching `PointerUp` route directly to the captured target even outside its bounds (clearing capture on matching `PointerUp`).
  - `Cancel` (or host `EV_BLUR`) clears active capture (`capture_cancelled: had_capture`) and notifies the underlying state machine.
  - If the captured owner is removed, disabled, replaced, made invisible, or occluded by a modal/overlay (`accept`, `apply_environment`, `set_plain_enabled`, `confirm_present`, or `route_input`), capture is revoked immediately and the next `PointerMove`/`PointerUp` reports `.Rejected { reason: .CaptureRevoked }`.
  - A native backing/resize epoch, changed nominal viewport, font scale or direction also revokes the old gesture even when the keyed owner survives. An unchanged nominal size, identical environment and palette-only repaint do not revoke it. Input is still held while exact backing is pending.
- **Keyboard Normalization**:
  - `normalize_key(key, mods)` clears platform-spurious modifier combinations where appropriate (`Ctrl`/`Cmd` vs text input, directional navigation keys, `Tab`/`Enter`/`Space`/`Escape` activation) before feeding the confirmed epoch and reporting `key_handled` / target / action in `RoutedOutcome`.

---

## 3. Mac Pointer & Scroll Parity (`#12` Mac Scope)

- **Mac Input Patch (`patches/blood-v0.0.22-mac-input.patch`)**:
  - Audit of Blood `v0.0.22` `pkg/ui/mac/shell_mac.m` confirmed `NSEventTypeScrollWheel` already encodes both `dx` and `dy` into `EV_SCROLL` (`a`/`b`, 1/16 pt) and `HostEvent.input` decodes `dx`/`dy`, whereas `shell_mac.m` ignored `RightMouse*` and `OtherMouse*` (`buttonNumber == 2`) for `EV_DOWN`/`EV_UP`/`EV_MOVE`.
  - The minimal additive patch defines `UI_BUTTON_SHIFT`, `UI_BUTTON_MASK`, `UI_BUTTON_LEFT`, `UI_BUTTON_RIGHT`, and `UI_BUTTON_MIDDLE` in `pkg/ui/ui_host_abi.h` and dispatches `NSEventTypeRightMouse{Down,Up,Dragged}` and `NSEventTypeOtherMouse{Down,Up,Dragged}` (`buttonNumber == 2`) in `pkg/ui/mac/shell_mac.m` using the exact `ui.engine.BUTTON_SHIFT` bits read by `ui.engine.button_from_mods`.
- **Mac Host Adapter (`host_mac/input_bridge.blood`, `host_mac/receipt.blood`)**:
  - `MacSession.open` initializes `InputCapabilities.mac_native()`.
  - `host_event_to_normalized` converts `EV_MOVE`, `EV_DOWN`, `EV_UP` (preserving `PointerButton.{Left,Right,Middle}`), `EV_SCROLL` (`dx`, `dy`, phase, momentum phase, precise flag), `EV_KEY`/`EV_TEXT`/`EV_HOTKEY`, and `EV_BLUR` -> `.Cancel`.
  - `MacSession.sync_backing()` synchronizes live `Window.window_display()` scale and `Window.pixel_size()` into `Environment` / `BackingGeometry`.
  - `MacSession.route_host_event_displayed(ev)` routes native events strictly against `tree.presented_stamp()` (returning `.Some(.Rejected { reason: .Unconfirmed })` before the first live `.Displayed` receipt).

## Explicit Limitations

- **Horizontal scroll container state (`horizontal_scroll_container == false`)**: Blood's built-in `ui.Scene` `NodeKind.Scroll` only stores a vertical scroll offset (`own_scroll_y`). Horizontal trackpad/wheel deltas (`EV_SCROLL` `dx`) are faithfully decoded, capability-advertised (`horizontal_scroll == true`), and delivered in `RoutedOutcome.scroll_dx`, while `horizontal_scroll_container` stays explicitly `false` rather than fabricating unbacked container offsets.
- **Platform parity scope**: Only macOS (`arm64` Darwin) host bindings are implemented (`mac_host_supported == true`); `windows_host_supported` and `linux_host_supported` remain explicitly `false` (`BLOCKED` until their host backends exist).

## Verification

Run on an arm64 Mac with logged-in WindowServer against the verified Blood `v0.0.22` pin:

```bash
bash scripts/geometry-input.sh <Blood-v0.0.22-directory>
bash scripts/mac-receipts.sh <Blood-v0.0.22-directory>
bash scripts/identity.sh <Blood-v0.0.22-directory>
bash scripts/composite-semantics.sh <Blood-v0.0.22-directory>
WEB_PREVIEW_BUILD_ONLY=1 bash scripts/web-preview.sh <Blood-v0.0.22-directory> --vein-tree
```
