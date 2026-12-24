# Stable identity and logical commit at Blood v0.0.22

The existing Blood `Scene`, `View`, retained geometry, authority registry, and displayed
latch remain the engine. Ticket #5 adds only two validation boundaries and a convenience
for preflighting deterministic declarations. It does not add a second retained tree.

## Keys, owners, revisions

- For named children use `ui.Id.root().child(parent).child(key)` (or the actual
  `View.scope_id()` when virtual scopes are used). Keep the key stable within the parent;
  never use position as a key for reorderable records. The same local name under different
  parents is valid. Moving a named child to a different parent changes its path identity.
- `Id` is a derived 64-bit key, not a lifetime handle. The full desired declaration must
  contain unique nonzero, non-root IDs. Reject duplicate IDs, including hash collisions
  and conflicts between named/indexed/scoped declarations, before invalidating the Scene.
  A nonempty user-provided named string is checked explicitly with
  `vein_ui_engine.validate_name(name)`. Upstream accepts empty named strings; it is the
  caller's responsibility to check dynamic names before emission when using Vein's
  nonempty-name policy. After hashing a `View` cannot recover the original string.
- `Scene.control(id)` gives an admitted `ui.authority.Pick` for actionable controls,
  not every decorative/structural node. Its target includes owner key and generation,
  window, epoch and action; its stamp includes the route revision. Preserve the
  entire Pick for queued action dispatch using `Scene.dispatch_pick_with`, not only the
  numerical key. Reordering a still-mounted control preserves its owner generation
  and can preserve focus; a successful removal followed by reinsert issues a fresh
  generation. An old Pick cannot dispatch to the new incarnation. Do not assume that
  all noninteractive nodes expose a separate generation handle.

## Three distinct stages

| State | Evidence / API |
|---|---|
| Desired | Consumer-owned model and its declaration (draft, not committed). |
| Logically committed | A successful `Scene.step_with`; `Scene.prepared_stamp()`, `rect_of`, `a11y.speak` describe the prepared logical projection. `rect_of` is not a receipt-qualified displayed geometry query. |
| Presented route authority | In deferred mode set `scene.auto_confirm = false`, submit the exact `ui.authority.Submission` using `Scene.submit_present`, and confirm that receipt with `Scene.confirm_present(..., .Displayed)` only from the real host's authoritative completion. A dropped receipt leaves old displayed route authority, subject to live admission; `Scene.control` cannot admit removed owners. Old receipts cannot overwrite the current latch. |

`FakeShell` is a deterministic logical backend. The replay supplies synthetic receipts
to test the state machine. Auto-confirm mode publishes on backend return (encoding for
`Window` at this pin), **not proof of a compositor-presented native frame**. Full
receipt-qualified displayed semantic/geometry projection and host receipt wiring remain
later work.

## Transaction boundary (narrow and explicit)

For a pure model-only declaration, check supplied dynamic names and then call
`vein_ui_engine.preflight(model, scene.vp(), draw)`. This creates one transient,
unretained upstream `View`, executes the real draw, and checks all derived IDs with a
single set (linear traversal, O(n) temporary storage, ordinary hash collision handling).
Only on successful validation call `Scene.invalidate` and the normal Blood
`Scene.step_with(model, mut backend, text, draw)`. A fresh immutable model must be used
for both calls; the draw's declaration, message bindings and identities must depend only
on that model and viewport, not hover, native text measurements, time, memo state,
effects, external mutable state, or any other host-dependent data. The consumer retains
its own previous committed model until the step succeeds. Do not use this preflight on
every idle/hover/animation frame or on a host-dependent renderer. It incurs a second
declaration build on external model changes only; no performance claim is made.

The independent fixture's safe sequence is a reusable consumer helper:
```blood
fn change(mut scene: ui.Scene<u64>, rows: Rows, mut shell: ui.FakeShell)
    fails { vein_ui_engine.KeyError } {
    vein_ui_engine.preflight(rows, scene.vp(), rows_draw)?
    scene.invalidate()
    let _ = scene.step_with(rows, mut shell, ui.OutlineText {}, rows_draw)
}
```
The external model is a value and `rows_draw` has no hidden dependencies.
The `?` exits on validation failure before either live-scene operation. The
consumer's event reducer in this fixture does not modify declaration keys; a
consumer whose events change keys must route those changes through the same
preflight sequence rather than letting unchecked event-driven drafts stage.
The preflight can be bypassed by invoking upstream APIs directly, so it is
an opt-in checked contract, not global enforcement.

If the consumer's own build can fail, build/validate its scratch declaration (call
`vein_ui_engine.validate(scratch)` after successful construction) before touching
the live Scene; only then emit the same validated deterministic model. This is a
consumer sequencing contract, not a generally atomic wrapper around every upstream
entry point. It cannot recover arbitrary callback side effects, a trap, an invalid
layout/resource input, an OOM or a failure during native encoding. Do not claim
arbitrary draw failure rollback.

**Upstream blocker:** direct fallible `Scene.step_with` cannot be used as the sole
transaction boundary at this pin. The checked-in negative replay caught the typed
duplicate error during draw (the previous fake present counter and prepared stamp were
unchanged), then failed the assertion that `Scene.rect_of(id)` still equaled its old
value. `step.blood` `prepare_build_view` begins the live slab's view before the
draw-target swap; `step_abort_draw` resets the failed build without restoring the prior
declaration used by `rect_of`. This observation does not imply the old pixels were
replaced. The generic transactional rollback requirement is **NO-GO** until upstream
offers a verified abort-safe declaration/commit seam. The scoped pure-model preflight
is usable now and is not a substitute for that fix.

## Reproduce

```sh
scripts/identity.sh /path/to/Blood-v0.0.22-pin
```

This fresh, pinned Mac arm64 replay uses `OutlineText`, `FakeShell`, and the
actual authority and dispatch APIs; no native window or system input. See
[evidence](../evidence/ticket-5/README.md). Ticket #2's native tracer is unchanged.

### Why a one-file rollback patch is insufficient

An additional test in `evidence/ticket-5/red-hover-2-test.blood.txt` establishes
a real hover-seeded logical route using a displayed synthetic receipt and
`Scene.input_with(.Move)`. The model-only scratch callback passes validation;
the same callback in the actual hovered declaration emits a duplicate. When
in-draw validation throws, the prior fake presentation count, text run count,
and post-input prepared stamp survive, but `rect_of` loses its old geometry.
See the exact native-compiled negative log for the failing assertion. This
disproves extending the preflight contract into an engine-wide commit permit.

Inspection of Blood source at `0d07ddcf89721ce27cff19f8a346029fc0f28937`
(MIT license, Copyright (c) 2026 Anomaly) finds these related boundaries:

- `step.blood:616-644`: fresh rebuild opens the current slab's declaration;
  `step_with` at 1086-1104 swaps it into the inactive slot to call the
  consumer and swaps it back; the failure defer at 1069-1082 restores the
  slot but clears the previous declaration rather than preserving it.
- `step.blood:1000-1051`: step prologue clears pending phases and accessibility
  update buffers and can call fullscreen before a fallible consumer draw.
- `step.blood:682-699`: draft creation transfers live memo, simple-field,
  spring, and measurement books, advances measurement state and seeds
  hover from the actual committed declaration. A mere geometry-preserving
  swap is therefore insufficient: the associated books must be returned
  or rolled back too. Existing simple-field rollback, spring undo,
  memo-record abort, and measurement cache helpers provide beginnings,
  but do not prove all failed-state restoration.
- `step.blood:963-985`: event-driven refresh finalizes draft and immediately
  synchronizes live membership/authority, releases unmounted owners, and
  reconciles field selection, before layout or paint. This can retire an old
  owner's admission before a future validated step. The same refresh is
  reached by several input-driver continuations (3339, 3385, 3400, 3425).
  Checking only direct `step_with` cannot guard these stages.
- `step.blood:1144-1160`: host text measurement can retry the actual
  declaration callback; `text/measure_cache.blood:441-475` also synchronizes
  active headless/host cache state before step. Checking only a model-only
  declaration (or the first measurement pass) cannot validate the final one.

**Proposed minimal upstream seam (not implemented):** use the already-existing
inactive `View` for the actual candidate declaration, seeded from committed
hover/context and the existing state books. Have the direct step and event
refresh paths share a typed validation/finalization boundary that consumes
that **exact** finished candidate. The boundary must defer irreversible
membership/owner/focus/message-binding changes, semantic diff clearing,
fullscreen and backend publication until build and validation succeed.
Validate the final host-measured draft, not an unmeasured prediction; existing
measurement retries may require a separate bounded measuring phase with an
explicit callback contract. Rejection must return state-book ownership,
undo staged field/spring mutations, discard only invalid memo recording
(and establish whether cache changes require journaling/invalidation), and
preserve the previous declaration, geometry, semantics, projected render,
authority/route, latch, and counters. Event dispatch must either preserve
a reversible prior route/owner state until validation or validate before
membership sync while also handling effects and multiple dispatches;
owner generations cannot be silently reused or resurrected. A successful
candidate is then swapped once into the normal layout/project/present
pipeline, not re-declared for validation. No second retained renderer/tree.

This seam must be proved independently against the direct, event-driven,
hover/memo/field/spring and host-measured paths. The present investigation
does not establish that broader source change as safe; no upstream patch
or new API is shipped, and the generic AC2 remains blocked. No native
GPU, host presentation, or physical input claim follows from this replay.
