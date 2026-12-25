# 10k-Node Virtualized Mac Inspector (`#18`)

`fixtures/mac-inspector/` implements a deliberately thin, unopinionated 10,240-record consumer over `vein_ui_engine.KeyedList` + `ui.VList` + `vein_ui_engine.Tree` + `vein_host_mac.MacCoreTextSystem` and real `#27` `MTLDrawable` presentation receipts (`ui.MacReceiptHost`).

It adds **zero** shipped controls, data models, or host-specific code to `engine/*.blood` or `host_mac/*.blood`.

## Architecture & Seams

1. **Deterministic Seed & Bounded Virtualization (`seeded_records`, `KeyedList`)**:
   - Generates `RECORD_COUNT = 10240` (`>= 10000`) records from `INSPECTOR_SEED = 0x5EED0018u64` via multiply-free 64-bit mixing (`splitmix64`), assigning stable non-zero keys `1..=10240`, deterministic metrics `0..999`, severities (`Ok`, `Warn`, `Crit`), 16 histogram buckets, and variable height estimates (`20`, `26`, `32` pt).
   - `KeyedList.open(..., width=340, view=220, overscan=48)` mounts only the visible range plus overscan (`realized_count <= 24` on 340x220, `<= 28` after resize to 440x260) via `ui.VList` Fenwick trees; unmounted offscreen records return `GeometryError.NotMounted` from `Tree.presented_geometry`.
   - `KeyedList.measure(tree)` reconciles actual presented row heights only after `#27` display confirmation while preserving the `(key, within)` anchor.

2. **Small Chart Built Exclusively from Pinned `pkg/ui` / `Tree` Primitives (Zero PR `#96` / `SpatialPaint` Dependency)**:
   - **Retained Inspector Histogram (`chart_node`)**: Built purely from `NodeKind.Column`, `NodeKind.Row`, `NodeKind.Text`, and `16` `NodeKind.Rect` bars (`chart_bar_id(0..15)`) inside a clipped container (`clip_children: true`). Every bar's exact height and `PixelRect` is verified via `Tree.presented_geometry(chart_bar_id(k))`, guaranteeing zero silent primitive drops.
   - **Reusable `ui.canvas` Sparkline/Bar Helper (`paint_chart_canvas`)**: Draws the 16-bucket summary within pinned `ui.canvas.CTX_STROKES = 256` and `ui.canvas.CTX_TRIS = 128` using `ui.canvas.Ctx.begin(mut ctx)` for `0`-heap-allocation reuse across 120 frames, and verifies `ui.canvas.Rec.dropped == 0` in budget and exact non-silent `Rec.dropped` accounting when overflowing `CTX_STROKES` or `CTX_TRIS`.

3. **Async Filter/Sort Epochs (`QueryCoordinator` + `async_query_worker`)**:
   - Background worker runs on a separate OS thread (`std.tasks.PoolTasks` + `std.sync.Channel<QueryRequest>` / `Channel<QueryReply>`).
   - `QueryCoordinator.issue(...)` advances a monotonic `latest_epoch`.
   - `QueryCoordinator.try_apply(...)` enforces **latest-wins** and **stale reply rejection**: any reply with `reply.epoch != latest_epoch` increments `stale_rejected` and is discarded without mutating `KeyedList` or `Tree`.
   - Accepted replies call `KeyedList.replace(...)`, preserving record identity (`key`), anchor, and selection (`KeyedList.selection()`) across sort/filter reorders, clearing selection only when the selected record is filtered out.

4. **Confirmed Displayed-Epoch Geometry, Input & Semantics**:
   - `Tree.route_input(stamp, ...)` routes pointer clicks (`PointerDown`/`PointerUp`), keyboard navigation, and `Field` filter edits (`Tree.edit_field`) strictly against the `#27`-confirmed `presented_stamp()`, rejecting unconfirmed (`Unconfirmed`) and superseded (`StaleEpoch`) stamps as well as stale `Pick` handles after filter/reorder/scroll.
   - Composite semantics (`ListBox` with semantic label relation, `Option` `selected: true/false`, `TextEntry` on the filter `Field`) and `Tree.semantic_request` are verified against the single confirmed `PresentedSnapshot`.

## Verification Gates

Run from the repository root with a pinned Blood `v0.0.22` directory:

```bash
scripts/mac-inspector.sh <Blood-v0.0.22-directory>
scripts/keyed-collection.sh <Blood-v0.0.22-directory>
scripts/identity.sh <Blood-v0.0.22-directory>
```

### Portable Test Coverage (`fixtures/mac-inspector/inspector_10k_tests.blood`)
1. `10k inspector mounts only bounded visible rows and verifies every chart Rect bar without silent drops`
2. `displayed-epoch input routing, selection, semantics, and stale Pick rejection across filter/reorder`
3. `async filter/sort worker enforces latest-wins, rejects stale epochs, and preserves surviving selection`
4. `high-frequency 64-frame updates keep realized nodes bounded and settle to Idle`
5. `ui.canvas chart reuses Ctx with 0 heap allocations and tracks CTX_STROKES/CTX_TRIS caps without silent drops`

### Native Mac Metal Measurements (`vein_mac_inspector.main`, `macOS 26.5.2 arm64`)
Observed on `arm64` macOS (`MTLDrawable` `presentedTime` receipts + `MacCoreTextSystem`, 10,240 logical records, 48-frame live scroll/update/resize burst after cold start and async filter/sort):
- **Realized rows**: `10` initial, `17` peak across resize (`400x440` -> `500x480`) and 48 live updates
- **Cold open to first `#27` presented receipt**: `385.51 ms` (`6.32 MiB` heap allocations)
- **Async worker epoch check**: `epoch=2`, `stale_rejected=1`, `filtered_count=1456`, preserved `selected=1003`
- **CPU step/layout/encode time per frame (`step_ns`)**: `p50 = 0.38 ms`, `p95 = 0.42 ms`, `p99 = 1.03 ms`
- **Display `#27` `MTLDrawable` interval (`dt_ns`)**: `p50 = 25.00 ms`, `p95 = 25.00 ms`, `p99 = 91.67 ms`, `jank (>33.3ms) = 1` (sequential receipt-wait ping-pong across 120Hz/8.33ms vblanks; `1` resize vblank transition)
- **Burst heap delta (48 frames)**: `17.16 MiB` (`18,077` allocs), idle settle `submits_delta=0`, `encodes_delta=0`
- **Process Peak RSS (`ru_maxrss`)**: `95.77 MiB` (`100,417,536` bytes)

## Scope & Limitations
- Native Mac Metal (`arm64 macOS`) and portable `FakeShell`/`ui.Scene` are verified; Windows D3D12 (`#3`) and Linux Vulkan (`#4`) remain explicitly `BLOCKED` on this host.
- Full 100-cycle window open/close and 2-hour soak ceilings belong to `#20`.
- Live VoiceOver / host `a11y_mac` inspection belongs to `#13`, and recoverable external resource/surface lease stress belongs to `#17`.
