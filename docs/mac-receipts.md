# Host-Owned Native Mac Presentation Receipts (`#27`)

## Purpose

A logical commit (`Tree.commit` / `Tree.commit_nodes`) and GPU command encoding (`Tree.step_frame` / `blood_ui_present_frame`) only prove that a frame was prepared or handed to Metal — **not** that macOS WindowServer actually displayed those pixels on screen.

Milestone A1 adds a **host-owned native Mac presentation receipt pipeline** so Vein UI can promote a `PresentedSnapshot` **strictly** when a single base `CAMetalLayer` `MTLDrawable` delivers a genuine `addPresentedHandler:` callback with `presentedTime > 0.0` matching the active `(host_handle, device_gen, layer_gen, window_id, stamp_rev, submit_serial)` generation tuple.

## Portability Invariant

`engine/*.blood` (`vein_ui_engine`) remains 100% portable (`ui.Scene`, `ui.authority`, `ui.doc`, `ui.render_plan`, `ui.VList`, `ui.GridPlan`, `wasm32-unknown-unknown`, `BLOOD_STD_STORE=0`) with **zero** references to `ui.Window`, `ui.WindowHost`, `ui.MacReceiptHost`, or macOS symbols:

- `engine/presented.blood`: defines host-independent `ReceiptStatus`, `FrameReceipt`, `PresentedNode`, `PresentedSnapshot`, `SnapshotLatch`, and `Tree` receipt/snapshot APIs (`window_id`, `presented_stamp`, `has_presented`, `confirmed_receipt`, `presented_node_count`, `presented_node`, `presented_rect_of`, `presented_laid_of`, `presented_clip_of`, `presented_label`, `presented_scroll_offset`, `confirm_with_receipt`).
- `engine/identity.blood`: captures prepared `slab.shown` geometry/clips/transforms/accessibility state on `step_frame` / `submit_present`, promotes `snapshots.confirmed` **only** on `confirm_present(..., .Displayed)` (or `confirm_with_receipt` with `status: .Confirmed { presented_ns }` where `presented_ns > 0`), and preserves the prior confirmed snapshot on `.Pending`, `.Dropped`, or `.Unknown`. `native_composite_supported()` continues to return `false`.

## Architecture & Generation Tuple

### 1. Additive Blood v0.0.22 Mac Receipt Patch (`patches/blood-v0.0.22-mac-receipts.patch`)

Applied on top of the 5 portable base patches via `scripts/stage-mac-receipts.sh` (without altering any existing patch):

- **`pkg/ui/mac/ui_abi.h` & `pkg/ui/host/abi.blood`**:
  - `UiMacReceipt` / `ui.MacReceiptRecord` (64 bytes, align 8): `(host_handle, device_gen, layer_gen, window_id, stamp_rev, submit_serial, presented_ns, status, flags)`.
  - `UiMacReceiptIdentity` / `ui.MacReceiptIdentity` (24 bytes, align 8): `(host_handle, device_gen, layer_gen)`.
  - `ui.MacReceiptHost`: `identity`, `arm`, `poll`, and FFI symbol `blood_mac_receipt_test_inject`.
- **`pkg/ui/mac/metal_mac.m`**:
  - `UiReceiptMailbox`: ARC-retained Objective-C object guarded by `os_unfair_lock`, holding a bounded FIFO ring buffer (`UI_RECEIPT_MAILBOX_CAP = 64`), bounded in-flight table (`UI_RECEIPT_INFLIGHT_CAP = 16`), `invalidated` tombstone, and monotonic `device_gen` / `layer_gen`.
  - Handler safety: `[drawable addPresentedHandler:]` is registered **before** `[drawable present]` / `[cb presentDrawable:drawable]` / `[cb commit]`, and **only** when `!use_offscreen && !m->overlay_layer && !ov_drawable && drawable != nil`. The block captures **only** the ARC-retained `UiReceiptMailbox *` and stack copies of the 6-tuple IDs — never raw `UiMetal *`.
  - Status normalization:
    - `d.presentedTime > 0.0` (and finite, fitting non-zero `uint64_t` nanoseconds) -> `UI_MAC_RECEIPT_DISPLAYED`.
    - `d.presentedTime == 0.0`, `nextDrawable == nil`, failed `MTLCommandBuffer` completion, or early drop -> `UI_MAC_RECEIPT_DROPPED` (never `DISPLAYED`).
    - Offscreen render or active `overlay_layer` / `ov_drawable` -> `UI_MAC_RECEIPT_UNKNOWN` (`UI_MAC_RECEIPT_FLAG_NON_ATOMIC`), because multi-layer overlay presentation spans two `CAMetalLayer` drawables without an atomic composite receipt.
  - Lifecycle invalidation:
    - `ui_metal_resize`, `ui_metal_set_overlay_layer`, `blood_ui_adopt` bump `layer_gen` (`ui_metal_receipt_bump_layer_gen`) and clear pending armed state.
    - `ui_metal_destroy` sets `mb->invalidated = true`, zeros generations, clears in-flight/queued entries under `os_unfair_lock`, and releases `m->receipt_mailbox` so any late Metal/CoreAnimation callbacks discard cleanly.

### 2. Mac Host Session Adapter (`host_mac/receipt.blood`)

- `vein_host_mac.MacSession` owns both `ui.Window` and `vein_ui_engine.Tree` as a `linear struct` so callers cannot forge `.Displayed` settlements directly on `Tree`.
- `step_and_present()` syncs host identity, runs `Tree.step_frame`, arms `MacReceiptHost.arm(host_handle, window_id, stamp_rev)` before flushing, submits `ui.authority.Submission`, and flushes onscreen.
- `poll_receipts()` drains `MacReceiptHost.poll` and enforces strict validation:
  1. Closed/missing host -> `.RejectedClosed`.
  2. Mismatched `host_handle` or `window_id` -> `.RejectedForeign`.
  3. Re-synced `device_gen` / `layer_gen` mismatch -> retires stale pending receipt as dropped and returns `.RejectedStale`.
  4. `submit_serial == 0` or `<= last_finalized_serial` -> `.RejectedDuplicate`.
  5. Must match the currently armed `PendingReceipt` `(device_gen, layer_gen, window_id, stamp_rev, submit_serial)` -> otherwise `.RejectedStale`.
  6. Only `MAC_RECEIPT_DISPLAYED` with `presented_ns > 0` calls `Tree.confirm_with_receipt(...)` and returns `.Promoted { receipt }`; zero `presented_ns` / `DROPPED` / `UNKNOWN` preserve the prior confirmed `PresentedSnapshot`.

## Explicit Limitations

- **Multi-layer / offscreen frames emit `.Unknown`**: When an overlay `CAMetalLayer` (`overlay_layer` / `ov_drawable`) or offscreen render target is active, `metal_mac.m` reports `UI_MAC_RECEIPT_UNKNOWN` (`NON_ATOMIC`) and does **not** claim `.Displayed`.
- **Initial unmapped window frame on macOS**: On macOS WindowServer, the very first frame submitted while `NSWindow.occlusionState` has not yet reached `NSWindowOcclusionStateVisible` completes `addPresentedHandler:` with `presentedTime == 0.0`, which correctly reports `.Dropped` and does not promote `PresentedSnapshot` until WindowServer marks the window visible.
- **Bounded FIFO queue**: `UiReceiptMailbox` caps buffered receipts at 64 entries and in-flight slots at 16, evicting oldest entries under overload rather than allocating unboundedly in callback context.

## Verification

Run on an arm64 Mac with logged-in WindowServer against a verified Blood v0.0.22 pin:

```bash
bash scripts/mac-receipts.sh <Blood-v0.0.22-directory>
bash scripts/identity.sh <Blood-v0.0.22-directory>
bash scripts/composite-semantics.sh <Blood-v0.0.22-directory>
bash scripts/tracer.sh <Blood-v0.0.22-directory>
bash scripts/web-preview.sh <Blood-v0.0.22-directory> --vein-tree
```

`fixtures/mac-receipts/receipt_tests.blood` exercises the private `ReceiptTestSeam` (`blood_mac_receipt_test_inject`) for foreign handle/window, wrong `device_gen`/`layer_gen`, stale `stamp_rev`/`submit_serial`, duplicate serial, `presented_ns == 0`, `.Dropped`, `.Unknown`, offscreen submit, `adopt()`, mailbox overflow (>64 entries), headless session, and post-close injection rejection. `fixtures/mac-receipts/native_main.blood` drives an owned `SurfaceMode.Standard` window through initial `MTLDrawable` presentation, `set_logical_size` resize (`layer_gen` bump), `Wheel` scroll, and keyed node reorder with strictly increasing real `presented_ns` timestamps.
