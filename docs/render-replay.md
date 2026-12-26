# Agent-verifiable engine contract and replay package (#19, #41)

This package exercises the public `vein_ui_engine` contract end-to-end with
pinned parameters, emits deterministic replay traces and snapshots, verifies
negative controls and compiler-enforced boundary refusals, and compares
headless Metal offscreen readback against an independent CPU pixel reference
oracle.

## Pinned execution parameters

- **Seed:** `0x5645494e00000019` (`6216455460011114521`)
- **Clock:** `clock_ns = 1000000000`, `clock_step_ns = 16666667` (~60 Hz)
- **Logical text system:** `ui.OutlineText` (`font_scale = 1.0`)
- **Viewport & DPR:** `160x120` logical points at `dpr = 1` (with dedicated DPR `2.0` `BackingGeometry` edge-rounding verification in unit tests)
- **Asset input:** 2x2 `#ff0000` SVG prepared via `vein_assets.Cache` into a 16x16 RGBA raster slot (`1,024` bytes)

## Public `vein_ui_engine` contract coverage

The `vein_render_replay` consumer (`fixtures/render-replay/consumer.blood`)
drives only public `vein_ui_engine`, `vein_assets`, `ui`, and
`ui.render_plan` interfaces without accessing private `Tree.scene` state,
private framebuffers, or raw host pointers:

1. **Node & transactional commit:** `Tree.open`, `prepare_nodes`, `Permit.cancel`, `accept`, `commit_nodes`, `revision`, and atomic rejection of empty keys (`KeyError.Invalid`), duplicate keys (`KeyError.Duplicate`), and stale revisions (`KeyError.Stale`).
2. **Presentation receipts & presented geometry:** `prepared_stamp`, `submit_present`, `confirm_with_receipt`, `presented_geometry`, `presented_geometry_at`, `presented_pixel_rect`, `presented_clip` (`DpiRounding.EdgeRoundedF64`), plus DPR 2x scaling checks.
3. **Displayed-epoch input & focus/modal:** `route_input` (left/right/middle pointer, capture, cancel, keyboard normalization), `capture_owner`, `modal_barrier`, `validate_focus_target`, `focus_order`, `request_focus`, `focus_step`, `dismiss_modal_escape`, `restore_focus_checked`, and `recover_focus`.
4. **Text editing & IME:** `field_route`, `select_field_range`, `selected_text`, `paste_text`, `cut_selection`, `undo_field`, `redo_field`, `grapheme_count`, `utf16_offset`, `contains_rtl`, `apply_preedit`, `route_text_key` (`Escape` cancels preedit before modal dismiss), `apply_commit`, `presented_ime_cursor_rect`, and `check_text_coherence`.
5. **Semantics & epoch-checked semantic actions:** `semantic_snapshot`, `semantic_node`, `semantic_diff`, `invoke_semantic_action`, `invoke_semantic_pick`, `environment_a11y`, and single-snapshot `hit_test`.
6. **Frame pacing & motion:** `frame_schedule`, `step_at_clock`, `motion_policy`, settled `PacingDecision.Idle` zero-redraw verification, and `PacingDecision.Hidden` disarming.
7. **Resources, surface recovery & backend classification:** `ResourcePool` (`acquire`, `submit_frame`, `#27`-gated `settle_receipt`, `replace`, `reclaim_one`, `invalidate_for_recovery`), `SurfaceLifecycle` (resize, device loss, recovery), `Tree.prepare_surface_recovery`, and `active_renderer(host, preference, observation)`.

## Separate evidence lanes

Each lane reports an explicit, non-interchangeable label:

| Lane | Scope | Label / Guarantee |
|---|---|---|
| `pure_replay` | Public `vein_ui_engine` + `vein_assets` deterministic replay | `PASS` — byte-identical JSON across runs; checks 12 negative controls |
| `cpu_oracle` | Independent CPU pixel reference vs Metal offscreen BGRA | `PASS` — `<= 2` LSB on `asset` (16x16 `#ff0000`), `swatch` (24x12 `#0080ff`), and clear margin; bright ink presence in `title`; opaque surface presence in `run` & `field` |
| `offscreen_gpu` | `160x120` `SurfaceMode.Headless` Metal readback (`76,800` BGRA bytes) | `PASS (backend=Metal adapter_identity=unverified physical_display=false)` |
| `physical_hardware` | Real physical display scanout, Windows D3D12, Linux Vulkan | `BLOCKED_OR_NOT_CLAIMED` — offscreen readback is never physical display proof |

## Emitted replay artifacts

Running `scripts/render-replay.sh <blood-v0.0.22-pin>` executes `blood test`,
the three compile-negative checks, builds `vein_render_replay.main`, runs
`scripts/render-replay-offscreen.py` twice, and verifies byte-for-byte
determinism across runs:

- `replay_bundle.json` (schema 2): pinned config, evidence lane labels, trace, geometry/resource snapshot, semantic snapshot, and negative controls.
- `replay_trace.json`: ordered replay trace steps (`commit_rev`, `stamp_rev`, `clock_ns`, `outcome`).
- `semantic_snapshot.json`: confirmed `SemanticSnapshot` projected from `PresentedSnapshot`.
- `geometry_resource_snapshot.json`: confirmed `PresentedGeometry` entries (`laid`, `rect`, `visible_rect`, `pixel_rect`, `scale_x/y`) and `ResourcePool` / `SurfaceLifecycle` counters.
- `offscreen.bgra` & `offscreen.png`: raw 160x120x4 BGRA readback and RGBA PNG encoding.
- `cpu_oracle.png` & `oracle_diff.json`: CPU reference PNG and structured pixel comparison report.

Process-unique window, texture, and fence handles are verified in-place and
intentionally omitted/normalized from cross-run snapshots.

## Negative controls & compile-negative refusals

Runtime negative controls verified in `consumer.blood` / `replay_tests.blood`:

- **Stale ID (`stale_id`):** `presented_geometry` and `semantic_node` return `.Err(.Stale)` after node removal.
- **Wrong focus (`wrong_focus_non_focusable`, replaced owner):** `validate_focus_target` on `Text` returns `.Err(.NotFocusable)`; `restore_focus_checked` rejects rotated `Owner.gen` with `.Rejected { reason: .ReplacedOwner }`; `field_route` returns `.None` when unfocused.
- **Modal occlusion (`modal_occlusion`):** base controls behind an open modal reject `validate_focus_target`, `route_input`, and `invoke_semantic_action` with `Occluded`.
- **Wrong frame / wrong edit basis (`wrong_frame_stamp`, `wrong_edit_basis`, `foreign_window`):** stale frame stamps fail `presented_geometry_at` (`.Stale`), `route_input` (`.StaleEpoch`), `apply_preedit` (`.StaleEpoch`), and `invoke_semantic_action` (`.Stale`); stale `text_rev` fails `edit_field` (`false`); foreign window picks return `.ForeignWindow`.
- **Missing / dropped / zero-time present (`missing_present`, `zero_time_and_pending_present`, `dropped_present`):** unconfirmed frames return `.NotPresented` / `.Unconfirmed`; `.Pending`, `.Dropped`, and `presented_ns == 0` receipts preserve the prior snapshot and never publish new geometry.
- **Stale resource handle (`stale_resource_handle`):** retired `ResourceLease` fails `validate_lease`, `submit_frame`, and `retire` with `RecoveryError.StaleHandle`; `.Pending` receipts fail `settle_receipt` with `RecoveryError.NotSubmitted`.

Compile-negative refusals (`fixtures/render-replay/negative/*.blood.txt`):

- `cross-window.blood.txt`: `rejected dot_call: present_offscreen`
- `fakeshell-window.blood.txt`: `rejected dot_call: present_offscreen`
- `private-scene.blood.txt`: `rejected sealed_field_write: scene`

## Commands

```bash
# Full gate (portable contract tests + 3 compile-negatives + Metal offscreen + CPU oracle + determinism)
scripts/render-replay.sh /path/to/blood-v0.0.22

# Compile & logical tests only (no Metal execution)
scripts/render-replay.sh /path/to/blood-v0.0.22 --build-only

# Standalone offscreen runner + artifact writer
python3 scripts/render-replay-offscreen.py /path/to/built/render-replay --out-dir /path/to/artifacts
```
