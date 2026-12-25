# Paint Submission, Frame Pacing, and Retained Animation (`#16`)

## Overview

Ticket `#16` builds on `#6` (`engine/geometry.blood`) and `#27` (`engine/presented.blood`, `host_mac/receipt.blood`) to formalize Vein UI's frame-pacing contract, retained animation clock stepping, idle/hidden disarming, and reduced-motion policy without inventing a second RHI or retained tree.

## Portability Invariant

`engine/pacing.blood` (`vein_ui_engine`) is 100% WASM-portable (`wasm32-unknown-unknown`, `BLOOD_STD_STORE=0`), referencing only `ui.Scene`, `ui.MotionPref`, `ui.FrameWork`, `ui.authority`, and `PresentedSnapshot`, with zero `ui.Window`, `ui.WindowHost`, `ui.MacReceiptHost`, or macOS symbols.

---

## 1. Frame Pacing & Scheduling Contract (`engine/pacing.blood`)

- **`MotionPolicy`**:
  - `.Full` (`MotionPref.Full`): position/geometry, fade/color, and scroll transitions animate smoothly on Blood's closed-form spring tracks.
  - `.ReducedSnapGeometry` (`MotionPref.Reduced`): geometry transitions (`X`/`Y`/size/`Radius`/`Border`) snap in one step while fade (`Alpha`/`Red`/`Green`/`Blue`/`FillAlpha`) and scroll remain smoothly animated.
  - `.InstantSnapAll` (`MotionPref.Instant`): all transitions snap in a single step.
- **`PacingDecision` & `Tree.frame_schedule()`**:
  - `.Idle`: no pending frame work, no active animation tracks, and no pending timer (`should_disarm() == true`). Host must disarm its display link and submit zero redraws.
  - `.Hidden`: `Environment.visible == false` (`should_disarm() == true`). Motion is paused/snapped, `wants_frame_now()` is `false`, `next_deadline_ns()` is `.None`, and zero redraws or `MTLCommandBuffer` submissions are permitted.
  - `.BlockedOnBacking`: a resize `BackingRequest` is awaiting `Tree.observe_backing(...)` (`should_disarm() == true`). Zero presents are submitted until the backing geometry is observed.
  - `.RenderNow { kind: FrameScheduleKind, active_motion, reduced_motion }`: immediate render needed (`Rebuild`, `Relayout`, or `Paint`).
  - `.WaitDeadline { due_ns }`: no immediate render work; only a future `Cmds.after` deadline is pending.
- **Animation Ticks vs. Layout/Commit Revisions**:
  - `FrameSchedule.commit_rev` (`Tree.revision()`) increments **only** on logical commits (`commit_nodes`, `accept`, `set_plain_enabled`, or `.Text` edits).
  - Pure animation ticks via `Tree.step_at_clock(now_ns, mut shell, text)` keep `commit_rev_before == commit_rev_after`, advance `prepared_stamp` / `presented_stamp` via normal presentation receipts, and execute `Paint`-only frames (`work.builds == 0 && work.layouts == 0 && work.paints > 0`, `is_animation_tick() == true`).
  - Backing/viewport resizes execute `Relayout` (`work.builds == 0 && work.layouts > 0`, `is_layout_relayout() == true`) without changing `commit_rev`.
  - Non-monotonic backward timestamps (`now_ns < scene.now_ns`) are ignored rather than rewinding animation state.
- **Coherent Presented Snapshot**:
  - Every confirmed animation frame promotes a `PresentedSnapshot` via `confirm_with_receipt(...)` / `confirm_present(..., .Displayed)` so `presented_geometry(id)`, `control(id)` owner identity, `presented_label(id)`, `displayed_composite(id)`, and `route_input(stamp, ...)` remain coherent on the exact displayed stamp.

---

## 2. Native Mac Verification (`fixtures/pacing-motion/native_main.blood`)

`vein_pacing_motion.main` drives an owned `SurfaceMode.Standard` `ui.Window` with `ui.MacReceiptHost` (`MTLDrawable.addPresentedHandler:`) and macOS `CADisplayLink`:

1. **Full-Motion Pacing**: Animates a keyed `Button` (`NodePaint { animate: true }`) across real `CADisplayLink` `EV_TICK`s, verifying strictly increasing `MTLDrawable` `presentedTime` deltas, mid-flight `presented_geometry` progression, constant `Tree.revision()`, and coherent `control` owner + `presented_label`.
2. **Settled Idle Disarm**: Once `frame_schedule().decision == .Idle` and `!wants_frame_now()`, verifies `CADisplayLink` disarms and 160 ms of polls + explicit ticks produce **zero** `EV_TICK`s and **zero** new `MTLCommandBuffer` / present submissions.
3. **Hidden Disarm**: Hides an active mid-flight animation (`window.set_visible(false)` + `Environment.visible = false`), verifying `decision == .Hidden` and **zero** `EV_TICK`s or `MTLCommandBuffer` / present submissions while hidden, followed by clean restoration on show.
4. **Reduced-Motion Policy**: Switches to `MotionPref.Reduced` and commits a position + radius + color change, verifying geometry snaps to target on the very first promoted `MTLDrawable` frame while color fade settles smoothly and disarms back to idle with zero subsequent redraws.

---

## 3. Verification Gates

Run on an `arm64` macOS host against Blood `v0.0.22`:

```bash
bash scripts/pacing-motion.sh <Blood-v0.0.22-directory>
bash scripts/geometry-input.sh <Blood-v0.0.22-directory>
bash scripts/identity.sh <Blood-v0.0.22-directory>
WEB_PREVIEW_BUILD_ONLY=1 bash scripts/web-preview.sh <Blood-v0.0.22-directory> --vein-tree
```
