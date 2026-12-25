# Host-injected environment and logical inline geometry

`Tree.set_environment(Environment)` accepts a typed snapshot supplied by the
consumer. It is not an OS discovery API. Default preserves the previous engine
contract: 1x, body font scale, LTR, dark/normal palette, Instant motion, visible.
Backing scale is finite 0.25–8; font scale is finite 0.5–4; invalid input is
rejected without touching the model, receipt or pending frame.

- **Geometry:** layout stays in points. `Tree.pixel_rect(id)` maps the
  confirmed current environment's logical endpoints to integer device edges.
  Adjacent tracks use the same edge rather than independently rounding widths.
  Extreme/unrepresentable edges return absence. Existing `rect_of` remains
  the generated logical layout query, not a native display receipt. Native
  renderer changes, compositor output and DPI discovery are separate gates.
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
  Hidden no-step reports zero. It is not a cumulative performance benchmark.

The staging patch adds a style inline mirror flag (legacy default false; pinned
Style size and wire ABI unchanged), calls the same allocator, and adds narrow
Scene palette/eligibility and measurement seams. The host never gets a second
Scene, owner registry, hit tree, or arbitrary style-ID mutation API through
Vein. Run `scripts/environment.sh /path/to/blood-pin` for the fresh portable
fixture gate. No claim of real Windows/macOS/Linux display, renderer scale,
native accessibility, font quality, or OS environment monitoring.
