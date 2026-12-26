# Resources and Recoverable Surface Lifetime (`#17`)

## Overview

Ticket `#17` builds on `#16` (`engine/pacing.blood`) and `#27` (`engine/presented.blood`, `host_mac/receipt.blood`) to provide explicit resource lifetime ownership, bounded in-flight frame tracking, generation-checked handles, retire-after-in-flight GPU release, and recoverable surface lifecycles without inventing a second RHI or exposing raw backend pointers in the portable engine contract.

## Portability & Platform Support Matrix

`engine/resources.blood` (`vein_ui_engine`) is 100% WASM-portable (`wasm32-unknown-unknown`, `BLOOD_STD_STORE=0`), wrapping `ui.render_plan.Leases` and `ui.authority.Stamp` with **zero** references to `ui.Window`, `ui.WindowHost`, `ui.MacReceiptHost`, `vein_host_mac`, or macOS symbols.

| Host / Lane | Status | Scope & Notes |
|---|---|---|
| **macOS `arm64` Metal** | **QUALIFIED (Mac + Portable)** | Real `NSWindow` + `CAMetalLayer` + `#27` `MTLDrawable.addPresentedHandler:` receipts across image upload/replace, resize (`BlockedOnResize` + `layer_gen` bump), hide/suspend, `Window.detach`/`Window.adopt`, full window recreation (`device_gen` bump), and simulated device loss with zero leaked leases. |
| **Portable Engine (`engine/resources.blood`)** | **QUALIFIED (WASM + Hostless)** | Bounded `ResourcePool` wrapping `ui.render_plan.Leases`, `ResourceLease`, `SurfaceLifecycle`, `RecoveryError`, `Tree.prepare_surface_recovery`, out-of-order `#27` receipt settlement, zero warm heap allocations. |
| **Windows D3D12 (`#3`)** | **BLOCKED (External OS/GPU)** | No physical Windows x64 + D3D12 hardware available in this environment; no fabricated or WARP parity claimed. |
| **Linux Vulkan (`#4` Wayland/X11)** | **BLOCKED (External OS/GPU)** | No physical Linux Wayland/X11 + Vulkan hardware available in this environment; no fabricated or lavapipe parity claimed. |

---

## 1. Portable Resource & Surface Contract (`engine/resources.blood`)

- **`RecoveryError` (Typed Failure Distinct from Success)**:
  - `.NoAdapter` — host has no graphics adapter (`device_gen == 0`).
  - `.DeviceLost` — active device lost or replaced (`lost_device_gen`).
  - `.SurfaceUnavailable` — window closed, hidden/suspended, or `layer_gen == 0`.
  - `.PresentFailed` — frame submission or `#27` presentation dropped/unknown/zero-time.
  - `.BlockedOnResize` — pending resize `BackingRequest` awaiting `Tree.observe_backing`.
  - `.CapacityExhausted` — bounded `Leases` table (`max_textures`, `max_flights`, `max_uses`) full.
  - `.StaleHandle` — handle `pool_id`, `device_gen`, `surface_epoch`, or `generation` mismatch.
  - `.InvalidHandle` — zero/default/malformed handle, `slot == 0`, or invalid dimensions (`> 16384`).
  - `.WrongWindow` — `#27` receipt belongs to a different window ID.
  - `.NotSubmitted` — settlement attempted for an unknown or still-`.Pending` submission.
- **`ResourceLease` & `ResourcePool`**:
  - `ResourceLease` binds `(pool_id, slot, kind, ui.render_plan.Texture { slot, epoch, gen, device_gen }, surface_epoch, width, height)` with zero raw GPU pointers.
  - `ResourcePool.new(max_textures, max_flights, max_uses, device_gen, layer_gen)` pre-reserves `ui.render_plan.Leases` and pass scratch storage so warm validation, submission, settlement, and reclamation perform **zero heap allocations**.
  - `ResourcePool.replace(old_lease, w, h)` retires `old_lease` into `retired_pending` and binds a fresh generation without releasing `old_lease` until every referencing `#27` `ResourceFlight` settles via `settle_receipt(receipt)`.
  - `ResourcePool.invalidate_for_recovery(new_device_gen, new_layer_gen, retire_active)` cancels old-device flights, retires old-device active leases on `device_gen` change or forced recreation, and returns every reclaimed lease for deterministic host cleanup.
- **`SurfaceLifecycle` & `Tree.prepare_surface_recovery()`**:
  - Models `.Uninitialized`, `.Ready`, `.Resizing`, `.Hidden`, `.Suspended`, `.Recreating`, `.DeviceLost { lost_device_gen }`, and `.Closed`.
  - `Tree.prepare_surface_recovery()` clears active pointer capture, pending `BackingRequest`, and unconfirmed submission snapshots while **preserving committed `Tree` nodes, revision (`Tree.revision()`), and editable field values (`Tree.value_of(id)`)**.

---

## 2. Mac Native Recovery Bridge (`host_mac/resource_bridge.blood`)

`MacResourceBridge` coordinates `MacSession` (`ui.Window` + `vein_ui_engine.Tree` + `MacReceiptHost`) with `ResourcePool` and `SurfaceLifecycle`:

1. **Image Allocation & Retire-After-In-Flight**: `upload_image` / `replace_image` upload RGBA8 pixels via `Window.upload_image` and bind a `ResourceLease`. `Window.release_image` is invoked **only** when `ResourcePool.reclaim_one()` pops a retired lease after all referencing `#27` `MTLDrawable` receipts settle.
2. **Real Mac Resize**: `begin_resize` calls `MacSession.set_logical_size` (bumping `layer_gen` and staging `BackingRequest`), placing `SurfaceLifecycle` in `.Resizing` (`.Err(.BlockedOnResize)`) until `finish_resize` observes `BackingGeometry` via `sync_backing()`.
3. **Real Hide / Suspend & Resume**: `suspend` sets `Window.set_visible(false)` + `Environment.visible = false`, disarms scheduling (`.Hidden`, zero encodes), and preserves logical state and live leases across `resume`.
4. **Live `Window.detach` + `Window.adopt` & Full Window Recreation**: `adopt_surface` and `recreate_window` transition `surface_epoch` / `device_gen`, invalidate stale frames/input stamps (`RouteRejectReason.StaleEpoch`) and old-device leases (`.Err(.StaleHandle)`), and re-present with preserved `Tree` state.
5. **Simulated Device Loss & Recovery**: `simulate_device_loss` emits explicit `.Err(.DeviceLost)` (and `.Err(.NoAdapter)` when adapter absent), clears old-device leases cleanly, and `recover_from_device_loss` opens a fresh Metal device generation while preserving `Tree` logical state and guaranteeing `allocated_total == reclaimed_total` and `metal_uploads == reclaimed_gpu_textures`.

---

## 3. Verification Gates

Run on an `arm64` macOS host against Blood `v0.0.22`:

```bash
bash scripts/resource-lifetime.sh <Blood-v0.0.22-directory>
bash scripts/pacing-motion.sh <Blood-v0.0.22-directory>
bash scripts/identity.sh <Blood-v0.0.22-directory>
WEB_PREVIEW_BUILD_ONLY=1 bash scripts/web-preview.sh <Blood-v0.0.22-directory> --vein-tree
```

An optional [resource gauge ledger](resource-gauges.md) observes these logical
leases without modifying lifetime or presentation authority.
