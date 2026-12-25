# Focus Scope & Modal Event Semantics (`#8`)

## Overview

Ticket `#8` defines the portable focus scope policy, keyboard traversal order, action dispatch, modal input/focus barrier, invalid-target prevention, and generation-safe focus return on modal close or target removal, plus a native Mac Metal proof built solely from raw primitives (`NodeKind.Portal { modal: true }`, `Button`, `Text`, `Column`).

## Portability Invariant

`engine/focus_modal.blood` lives inside `vein_ui_engine` and uses strictly portable `ui` / `ui.authority` / `PresentedSnapshot` / `Tree` seams with zero `ui.Window`, `ui.WindowHost`, `ui.MacReceiptHost`, or `vein_host_mac` references, compiling identically for native targets and `wasm32-unknown-unknown` (`BLOOD_STD_STORE=0`).

---

## 1. Focus Scope & Modal Barrier Policy — `engine/focus_modal.blood`

- **Single source of truth**:
  - `Tree.modal_barrier()` reports `ModalBarrierState { active, trapped, scope_depth, top_scope_id, active_focus, saved_restore_count, stamp }` strictly from confirmed presentation state (`has_presented()`, `environment.visible`, `!env_pending`, `pending_backing is .None`, `FocusScopeStack.is_trapped()`, and `saved_scopes`).
  - `Tree.focus_order()` computes the exact `Tab` traversal sequence strictly from the `.Displayed`-confirmed `PresentedSnapshot` and live `ControlRegistry` (`Tree.control`), ordered base layer then overlay layer, excluding non-focusable nodes (`Text`, `Rect`, `Column`, `Row`, `Stack`, `Scroll`, `Portal`), disabled nodes, zero-alpha/zero-size hidden nodes, clipped-out nodes, and modal-occluded controls.
- **Traversal Order (`Tab` / `Shift-Tab`) & Activation (`Enter`)**:
  - `Tree.focus_step(expected_stamp, reverse)` routes normalized `.Key { key: .Tab, mods: { shift: reverse } }` strictly against the confirmed `expected_stamp`:
    - Forward `Tab` (`reverse == false`) advances through `focus_order()` and wraps from the last eligible control to the first.
    - `Shift-Tab` (`reverse == true`) moves backward and wraps from the first eligible control to the last (or lands on the last eligible control if focus was `.None`).
    - When a modal scope (`OverlaySpec { modal: true }`) is active, base controls (and any unrelated background overlays) are occluded by the modal backdrop, so `Tab` and `Shift-Tab` stay trapped inside the active modal (and any non-occluded sub-overlay anchored inside it). If the modal contains zero enabled focusable controls, focus remains `.None` (`.Cleared`) without leaking behind the modal.
  - `Tree.activate_focused(expected_stamp)` routes `.Key { key: .Enter }` against `expected_stamp` to fire the focused `Button`'s `action` (without activating disabled, unmounted, or occluded controls).
- **Modal Dismissal (`Escape` & Outside Barrier)**:
  - `Tree.dismiss_modal_escape(expected_stamp)` routes `.Key { key: .Escape }` against `expected_stamp`:
    - If an IME preedit composition is active in a modal `Field`, the first `Escape` cancels preedit without firing `dismiss_action` or closing the modal.
    - Otherwise, if the topmost modal has `dismiss_on_escape: true`, `Escape` dispatches `OverlaySpec.dismiss_action`.
    - If `dismiss_on_escape: false`, `Escape` does not dismiss and cannot fall through to any underlying overlay or base scope.
  - **Outside input & focus barrier**:
    - `Tree.route_input(expected_stamp, .PointerDown { ... })` rejects outside clicks with `.Rejected { reason: .Occluded }` when `dismiss_on_outside: false`, and rejects outside Right/Middle clicks even when `dismiss_on_outside: true` (allowing only Left outside clicks to fire `dismiss_action` with `dismissed_overlay: true`).
    - `Tree.request_focus(expected_stamp, id)` and `Tree.input(.Focus { id })` prevent focusing outside/occluded controls while a modal is active.
- **Invalid-Target Prevention (`FocusTargetReject`)**:
  - `Tree.validate_focus_target(id)` and `Tree.request_focus(expected_stamp, id)` fail closed with typed `FocusTargetReject`:
    - `.Unconfirmed`: before first `.Displayed` receipt or while environment/backing confirmation is pending.
    - `.StaleEpoch`: `expected_stamp != presented_stamp()`.
    - `.NotMounted`: node not in confirmed snapshot or pending model.
    - `.NotFocusable`: non-interactive node kind (`Text`, `Rect`, `Column`, etc.).
    - `.Disabled`: node or ancestor marked disabled (`enabled: false`).
    - `.Hidden` / `.Clipped`: zero/non-finite alpha or size, or clipped empty by ancestor/scroll bounds.
    - `.Occluded`: blocked by an active modal barrier.
- **Generation-Safe Focus Return & Recovery**:
  - On modal open (`confirm_present` / `confirm_with_receipt`), `Tree` records the previously focused control's `ui.authority.Pick` (binding `window`, `Owner { key, gen }`, `epoch`), clears occluded base focus, pushes a trapped `FocusScope`, and moves focus into the modal's first eligible control.
  - On modal close, `Tree` pops the `FocusScope` and invokes `Tree.restore_focus(saved)` only if the saved `Owner` still matches the live owner in the current confirmed route (rejecting removed, disabled, foreign-window, or replaced-generation `.ReplacedOwner` targets).
  - `Tree.restore_focus_checked(expected_stamp, saved)` exposes the same epoch- and generation-checked semantics with typed `FocusTargetReject` (`.ForeignWindow`, `.ReplacedOwner`, `.NotMounted`, `.Disabled`, `.Occluded`, `.StaleEpoch`, `.Unconfirmed`).
  - `Tree.recover_focus(expected_stamp)` recovers cleanly to the first valid control in `focus_order()` (or `.Cleared` if none exist) when a previously focused control is removed or disabled.

---

## 2. Raw-Primitive Fixture & Native Mac Proof

- `fixtures/focus-modal/focus_modal_tests.blood`: portable replay test suite verifying:
  - `focus_order` & `validate_focus_target` across unconfirmed/confirmed/modal states.
  - Keyboard-only `Tab`/`Shift-Tab`/`Enter`/`Escape`, invalid-target rejection, and modal input/focus barrier (`dismiss_on_outside: false`, `dismiss_on_escape: false`, Right-click outside block).
  - Focus restoration on modal close, removed/disabled target recovery, ABA replaced-generation rejection (`.ReplacedOwner`), and cross-window rejection (`.ForeignWindow`).
  - Nested modal -> outer modal -> base focus return, empty modal barrier, and IME preedit `Escape`-before-dismiss ordering.
- `fixtures/focus-modal/native_main.blood` (`vein_focus_modal.main`): owned native Mac Metal window proof composed solely from raw primitives (`NodeKind.Portal { modal: true }`, `Button`, `Text`, `Column`) driving `#27` `MTLDrawable` presentation receipts and host `EV_KEY` (`Tab`, `Shift-Tab`, `Enter`, `Escape`) + outside `EV_DOWN` rejection across open, trapped traversal, dismiss, focus return, and removed-opener recovery.

## Verification

```bash
bash scripts/focus-modal.sh <Blood-v0.0.22-directory>
bash scripts/geometry-input.sh <Blood-v0.0.22-directory>
bash scripts/identity.sh <Blood-v0.0.22-directory>
WEB_PREVIEW_BUILD_ONLY=1 bash scripts/web-preview.sh <Blood-v0.0.22-directory> --vein-tree
```
