# Anchored overlays (portable engine seam)

Vein's owned node vocabulary now includes `Scroll` and root-only
`Portal { spec: OverlaySpec }`. A consumer chooses controls and appearance;
the engine owns collision, clipping, displayed hit routing and dismissal
requests. It still lowers to the one pinned Blood Scene.

A portal is a root-layer sibling of the base content, not an absolute child
of a clipped scroller. Its canonical ID is `overlay_id(key)`; child IDs are
derived from that panel ID as ordinary descendants. Its `OverlaySpec.anchor`
is the earlier logical node ID. Put base content first, then portals in
bottom-to-top owner order. A submenu may anchor to a control in a preceding
portal. A missing or not-yet-declared anchor hides the portal, not an old
geometry fallback. No forward-reference or iterative layout dependency is
introduced; declaration validation reserves the generated panel ID and limits
the tree to sixteen portal roots. A nested Portal is invalid (express nested
portal ownership with the anchor relation).

The panel's `Node.layout` is the starting desired Box; its children can use
existing layout and flow options. The root Portal itself does not accept FlowOptions
or opt-in animation. Set `modal`, `dismiss_on_escape`, `dismiss_on_outside`
and `dismiss_action` on the spec. The emitted action is a dismissal **request**;
the caller closes/replaces the panel through its normal next commit. A modal
uses the existing full-viewport input barrier while its anchor and panel are
visible. A later portal must anchor within the highest visible modal or a portal transitively owned by it; an unrelated background anchor cannot open an input path through that modal. A nonmodal panel blocks hits on its own area, not all base input;
a dismissing outside press cancels capture and consumes its matching release.

## One projected pose

The staged Blood patch adds sparse anchor metadata to Decl and consumes it
during its existing preorder projection. Each anchor is looked up in the
already-projected part of **the same** Shown. Its transformed, viewport-clipped
bounds (including fully rounded-corner clipping) are the input to Blood's
existing Pt64 anchor resolver. The panel escapes ancestors' inherited clipping
but retains its own clipping and child layout. Available-space clamp is resolved
once more on the selected side. For a stationary Instant Scene a capped panel
gets at most one additional pass of the existing layout kernel before final
projection, restoring the original desired declaration constraints afterwards.
The fixture proves a text child's width changes from 100 to 12 points, then
returns to 100 when sufficient space becomes available. During active motion,
residual clamp uses clipped projection rather than claiming additional animated
remeasure. There is no second solver or Scene. The same final Shown drives
raster/semantic/hit projection.

The DismissStack and scope records are derived in actual paint order and sealed
in Routing's existing staged/submitted/displayed buffers. Nested ownership
links point to prior portal panels, modal barriers stop traversal, IME
composition consumes Escape before dismissal, and outside dismissal uses the
same admitted shortcut target (not an arbitrary callback). A rejected/dropped
receipt cannot publish the new dismissal stack. The engine's bounded
FocusScopeStack saves the previous focus Pick as a restoration candidate.
Only the currently confirmed and live owner generation can regain focus.
Modal focus/Tab follows Blood's confirmed route traversal.

The logical semantic tree attaches a panel to the nearest emitted semantic
ancestor of its anchor; an occluded modal trigger is not fabricated as a
semantic parent. As with `rect_of` and `label`, `logical_semantic_parent`
observes the generated logical frame. `displayed_semantic_parent` returns
typed absence if the newest generated route revision has not been confirmed.
Native screen-reader delivery and native host presentation remain distinct
qualification gates.

## Run the portable gate

```sh
scripts/anchored-overlays.sh /path/to/pinned-blood
```

This applies the verified constraint-flow patch first, then verifies/applies the
anchor patch against its exact post-flow hashes. It stages only the trusted pin
into its own temporary build directory. No native window, GPU/display witness,
real external keyboard/IME or assistive-technology qualification is claimed.
The original desktop #6/#7/#8/#13/#27 and integrated framework #56 remain the
actual native acceptance path. The portable tests use FakeShell, OutlineText,
and synthetic submission/display receipts only.
