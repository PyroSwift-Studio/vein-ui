# Exact Displayed-Shape Picking for Routes & Concave Regions (#94)

`engine/spatial_pick.blood` implements narrow-phase exact displayed-shape picking bound strictly to `Tree`'s confirmed displayed frame (`DisplayedLatch`, `ControlRegistry`, `RouteTable`, modal occlusion, and live owner `ui.authority.Pick` receipts) without creating a separate picking authority or broad invisible rectangles.

## Consumer Need (#93 Tactical Map)

- `#93`'s `100x100` tactical map (`spatial_grid_records`) renders curved quadratic/cubic routes and triangular/polygonal regions alongside `22x22` marker `Button`s.
- Axis-aligned bounding boxes activate outside non-axis-aligned strokes and inside concave polygon notches. `ShapePicker` evaluates exact narrow-phase geometry over the same visible-frame `Transform2D`, clip rect, z-order, modal blocker, and live owner authority as rendering.

## Geometry & Coordinate Contract

- **`Transform2D`**: invertible 2x3 affine matrix (`from_camera`, `apply`, `inverse`, `to_backing`, `from_backing`) with `PickTolerance { logical_slop, backing_slop_px }` bounded at `<= 64` logical pt / `<= 128` backing px.
- **Simple Concave Polygons (`PolygonShape`)**: `validate_polygon` enforces `<= 64` vertices per ring, `<= 8` explicit holes (`<= 128` total vertices), finite bounded coordinates (`<= 1e6`), non-zero area, and `f64` non-self-intersection / hole-nesting checks; invalid inputs fail atomically with `PickError.InvalidGeometry`, `SelfIntersecting`, `InvalidHole`, or `BudgetExceeded`. `point_in_polygon` evaluates exact `f64` ray-casting / winding for `FillRule.EvenOdd` and `FillRule.NonZero`, excluding validated hole interiors.
- **Stroke-Distance Predicates (`SpatialStroke`)**: exact `f64` point-to-segment (`.Line`), analytical depressed-cubic closest point (`.Quadratic`), Blood De Casteljau lowered quadratics (`.Cubic`, enforcing `cubic_backing_error <= 0.5` backing px and `<= 6912` norm), and swept-angle distance (`.Arc`) with `CapStyle.Round` and `CapStyle.Butt` in logical and backing coordinates (`dpr`).

## Confirmed Frame Authority & Bounded Work

- `ShapePicker.stage_frame` / `stage_viewport` snapshots the prepared `Transform2D`, accumulated clip rect + rounded-corner radii, and declaration-order z-cutoff bound to `t.prepared_stamp()`.
- `sync_confirmed` promotes staged bindings **only** when `t.scene.latch.routes().stamp` matches. Unconfirmed, dropped, stale, foreign, modal-blocked, clip-excluded, higher-z-occluded, and disabled/removed-owner targets are rejected (`UnconfirmedFrame`, `StaleFrame`, `ModalBlocked`, `OwnerRevoked`).
- Broad-phase lookup queries a uniform `320`-unit spatial tile grid capped at `MAX_CANDIDATE_VISITS = 512` and `MAX_PICK_SHAPES = 10000`.
- `activate_shape_hit` dispatches solely through `Tree`'s live confirmed `Pick`, preserving full keyboard (`Focus` + `Enter`), `Tree.semantic_request`, and `KeyedList` inspector equivalence on the exact same route/region items.

## Verification

- Run `scripts/spatial-pick.sh /path/to/Blood-v0.0.22-pin [--build-only|--tests-only]` on an arm64 Mac.
- Executes `fixtures/spatial-pick/pick_tests.blood`, existing regressions (`spatial-viewport`, `spatial-paint`, `framework-exam`, `keyed-collection`, `identity`), and headless Metal `400x300` BGRA pixel correlation verifying painted concave U-arm/diagonal-route hits vs concave-notch/AABB-off-stroke misses (and confirming offscreen readback grants no displayed authority).
