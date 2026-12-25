# Host-injected environment and logical inline geometry

`Tree.set_environment(Environment)` accepts a typed snapshot supplied by the
consumer. It is not an OS discovery API. Default preserves the previous engine
contract: 1x, body font scale, LTR, dark/normal palette, Instant motion, visible.
Backing scale is finite 0.25–8; font scale is finite 0.5–4; invalid input is
rejected without touching the model, receipt or pending frame.

- **Geometry:** layout stays in points. `Tree.pixel_rect(id)` maps the
  confirmed current environment's logical endpoints to integer device edges.
  Adjacent tracks use the same edge rather than independently rounding widths.
  Extreme/unrepresentable edges return absence. Default `backing: .None`
  preserves the legacy nominal projection, not an authoritative backing extent.
  Existing `rect_of` remains the generated logical layout query.
- **Exact host geometry (#76 portable slice):** the host may include
  `Environment.backing = .Some(BackingGeometry)` with positive logical
  viewport and actual integer backing dimensions. This option is only valid
  for a renderer projecting the entire viewport to the entire zero-origin
  target; other transforms are not supported. Nominal `backing_scale` is the
  effective scale already applied by the adapter (do not multiply app zoom
  again). Each observed target axis must differ by less than one pixel from
  its nominal extent; actual axes determine forward/inverse mapping even
  for uneven rounding (101×103 points at 1.25 → 126×129 pixels). The portable
  ceiling is 16,384 per axis and 33,554,432 pixels (128 MiB for a single RGBA8
  target). Hosts must additionally enforce actual device/generation and
  whole-chain allocation limits. Zero/nonfinite/invalid/incoherent inputs
  are refused before changing the Tree.
- **Exact frame lifecycle:** use the complete host snapshot to atomically
  update logical viewport and backing extent. A raw Resize notification
  (including same-logical-size backing changes) cancels capture and creates
  an opaque per-Tree `backing_request()`. The host observes the actual target
  for that notification and calls `observe_backing(request, geometry, scale)`.
  Only the latest unused request for this owner with matching logical extent
  can release the gate; even then a fresh frame receipt is required.
  A subsequent Resize, even with identical dimensions, supersedes the previous
  request. Theme/direction/visibility/font updates while waiting preserve the
  request and cannot release the gate or replace its geometry. An adapter may
  instead directly supply the coherent environment when there is no outstanding
  Resize request. In either case do not forward Resize after applying the
  complete snapshot; it is already applied. Nongeometry updates carry forward
  the backing snapshot (e.g. `Tree.environment()`); switching an exact Tree
  back to nominal is refused. For device coordinates use
  `Tree.pixel_to_logical(confirmed_stamp, x, y)` against the current confirmed
  frame before forwarding the resulting logical input. It rejects nominal,
  stale, foreign, hidden, in-flight and nonfinite input; finite outside
  coordinates are preserved for current capture handling. It is not a
  replacement for native event ownership or a claim of physical display.
  Exact mapping is sourced by the host's actual preparation target, never
  by prior readback size, screen-at-pointer, or guessed physical DPI.
- **Direction:** RTL reflects the existing allocator's direct child positions
  for rows (including weighted/wrapped), columns, stack/scroll and grids,
  leaving declaration order, track widths, ownership and glyph shaping intact.
  `Node.logical_pad` names inline start/end and block top/bottom, and cannot
  coexist with explicitly supplied physical `Box.pad`. Start/end placement
  reflects under RTL; physical padding remains explicit. Overlay placement
  reflects left/right and top/bottom inline start/end; horizontal cross offsets
  reflect too. Range and choice keyboard intent is logical: visual Left moves
  forward in RTL, visual Right backward; Up/Down remain vertical and typed
  Increment/Decrement do not reverse. Text bidi shaping/host IME are still
  native qualification, not implemented by reversing glyphs.
- **Typography:** font scale goes into the existing Blood Font and host-neutral
  text metrics, not a second text engine. A scale or direction change causes a
  rebuild/relayout through the existing Scene; keyed lifetime is retained.
  A pure backing change instead requests Paint only. Native glyph atlas
  invalidation and proving hinted metrics equivalence remain native host
  work; this portable seam uses the same logical OutlineText as before.
- **Palette:** optional `NodePaint.fill_role`, `ink_role`, `hover_role` resolve
  the existing Blood Theme dark/light roles; high-contrast supplies explicit
  light/dark ink/surface pairs. Ambiguous explicit fill/ink plus a token role
  is invalid. Only bound colors change; explicit colors remain literal. This
  is not a blanket WCAG guarantee. On a quiescent retained declaration a theme,
  contrast or backing-scale change uses Paint (clones existing palette styles
  with changed color fields, interned instead of mutating shared slots). A
  staged or already-required rebuild is not downgraded. Existing hover paint
  uses Blood's state policy. No new renderer or stylesheet engine.
- **Enablement:** `set_plain_enabled(expected_rev, id, enabled)` changes one
  realized ordinary button without rebuilding layout or copying its resident
  message block. Existing authority rotates eligibility epochs and releases
  stale focus/capture; semantics/hits regenerate on the same paint. It rejects
  stale revisions, unmounted targets and composite controls whose neighbor
  navigation bindings require the normal typed commit. Successful state
  changes increment the model revision and invalidate old prepare permits.
- **Frame authority:** an environment transition gates input (except resize,
  tick and cancellation) and displayed routes until its own prepared stamp is
  confirmed. Prior in-flight receipts can settle without admitting the new
  environment; dropped latest frames request a new Paint and old picks cannot
  fire. Hidden visibility cancels capture, requests Instant motion, pauses
  the scene clock and suppresses host frame/deadline demand. Pending model
  work is retained until show, then paint/confirmation admits live owners.
  `Tree.next_deadline_ns` forwards the existing timer deadline only while
  visible. Native host visibility and timer servicing remain host concerns.
- **Evidence:** `frame_work()` reports actual last-frame build/layout/paint
  phases (including actual anchor-cap remeasure); probes count the last layout
  pass, and are zero when no layout ran rather than stale cached probes.
  Hidden or waiting-for-backing no-step reports zero. It is not a cumulative
  performance benchmark.

The staging patch adds a style inline mirror flag (legacy default false; pinned
Style size and wire ABI unchanged), calls the same allocator, and adds narrow
Scene palette/eligibility and measurement seams. The host never gets a second
Scene, owner registry, hit tree, or arbitrary style-ID mutation API through
Vein. Run `scripts/environment.sh /path/to/blood-pin` for the fresh portable
fixture gate. No claim of real Windows/macOS/Linux display, renderer scale,
native accessibility, font quality, or OS environment monitoring.
