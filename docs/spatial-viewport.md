# 10k-record spatial viewport, camera and bounded realization (#93)

`SpatialViewport` (`engine/spatial_viewport.blood`) composes a pure `Camera2D`, a fixed uniform `SpatialIndex`, a bounded retained `Tree` map viewport (`640x400` logical points, `32` pt overscan), and an equivalent keyboard-accessible `KeyedList` inspector over `10,000` logical records (`100x100` grid, `160` world-unit spacing, `seed = 0`).

## Camera & Coordinate Contract

- `Camera2D { pan_x, pan_y, zoom }` validates finite bounds (`|pan| <= 1e6`, `0.25 <= zoom <= 8.0`) and `dpr` (`0.25 <= dpr <= 8.0`).
- `world_to_logical`, `logical_to_world`, `world_to_backing`, and `backing_to_world` compute transforms in `f64`, achieving round-trip inverse accuracy `<= 0.25` backing px across tested coordinates, zoom (`0.5 / 1.0 / 2.0`), and DPR (`1.0 / 1.25 / 2.0`).
- `cubic_backing_error` bounds Blood's De Casteljau cubic-to-quadratic lowering error in backing pixels (`<= 0.5` backing px and within Blood's `6912` third-difference norm), failing atomically with `ViewportError.CurveToleranceExceeded` before any scene mutation when exceeded.

## Spatial Index & Bounded Realization

- `SpatialIndex` partitions records into fixed uniform tiles using conservative world AABBs. Crossing records are inserted into every touched tile and deduplicated per query via generation stamps (`visited_gen`).
- Pan and zoom queries visit only tiles intersecting the camera's overscanned world rectangle, never scanning all 10,000 records per gesture.
- Pre-commit realization checks enforce `<= 128` realized controls, `<= 512` candidate visits and lowered stroke slots, `<= 256` triangles, `<= 512` quads, `<= 128` text runs, and finite clips.
- Dense tiles (`> max_per_tile`) or over-budget viewports never omit records silently: `DensePolicy.Reject` fails atomically with `ViewportError.DenseTileRejected` / `BudgetExceeded`, and `DensePolicy.Aggregate` realizes an explicit accessible cluster `Button` (`"Cluster <N> items"`).

## Retained Interaction, Motion & Verification

- Visible markers realize as keyed `Button`s inside a clipped `Stack` alongside the `KeyedList` inspector. Selection, focus, clip, and semantic bounds survive pan, zoom, DPR changes, and record reordering. Stale, foreign, and unconfirmed picks are rejected by `Tree` authority.
- Reduced motion (`.Reduced` / `.Instant`) snaps camera transitions immediately; `.Full` advances step-by-step. Visibility loss and resize cancel pending work (`cancel_pending` / `set_visible(false)`), and 60 settled idle ticks emit zero draws.
- Run `scripts/spatial-viewport.sh /path/to/Blood-v0.0.22-pin [--build-only]` on an arm64 Mac. The gate verifies `viewport_tests` (unit/budget/interaction), `oracle_tests` (independent 10,000-record full-scan oracle across zoom `0.5/1/2` and DPR `1/1.25/2`), existing `spatial-paint`, `framework-exam`, `keyed-collection`, and `identity` regressions, and headless Metal `880x400` BGRA readback (`<= 256 MiB` RSS, no displayed authority from offscreen readback). Physical display presentation, Windows/Linux GPUs, exact-shape route picking (`#94`), and browser WebGPU/Canvas2D parity (`#95`) remain separate gates.
