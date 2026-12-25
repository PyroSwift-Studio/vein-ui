# Typed keyed declaration and logical commit (Blood v0.0.22)

This contract implements the supported keyed-child insert/reorder/modify/remove
slice of ticket #5. It uses the pinned Blood Scene directly; it does not fork
Blood, introduce another retained tree, or promise arbitrary View callback
rollback. The prior double-draw preflight is removed. Its negative evidence and
source investigation are preserved in [historical evidence](../evidence/ticket-5/retired-preflight-contract.md).

## Public seam

Consumers may assemble recursive owned `Vec<Node>` values (ticket #49). The
closed vocabulary supports Column, Row, Stack, Text, Rect, Button and Field.
Containers carry children; leaves cannot. The original `Vec<Group>`/Row/TextInput
surface remains a compatibility adapter into the **same** validated Node value,
same Permit and same Scene. See [nested declaration contract](nested-declarations.md)
for sizing restrictions, styles, ownership, validation limits and fixture scope.

The legacy seam is still usable:

```blood
let tree = vein_ui_engine.Tree.open(16, 320.0, 200.0)
defer vein_ui_engine.Tree.close(move tree)
let backend = ui.FakeShell {}
let desired = [vein_ui_engine.Group { key: "content", rows: [
    vein_ui_engine.Row { key: "a", label: "Original", action: 11u64 }
] }]
let permit = tree.prepare(tree.revision(), move desired)?
tree.accept(move permit, mut backend, ui.OutlineText {})?
```

`Tree.commit(expected_revision, move groups, mut backend, text)` is the same
prepare+accept transaction in one call. Preparation consumes the owned value,
checks expected revision, nonempty keys, all derived IDs including parent IDs,
and scene-wide nonzero/non-root uniqueness. `Permit` seals the data, originating
Tree/window identity and revision; it can be consumed exactly once by accept
and cannot be fabricated, modified, duplicated, or accepted across scene
lifetimes. Both `Tree` and `Permit` are public **linear** types: ordinary affine
owners allowed `.clone()` (including duplicating the old Tree's private window
identity), so private fields alone were insufficient. Blood's pinned
[ownership guide](https://github.com/anomalyco/blood/blob/0d07ddcf89721ce27cff19f8a346029fc0f28937/docs/guide/ownership.md#linear-types)
and [language guide](https://github.com/anomalyco/blood/blob/0d07ddcf89721ce27cff19f8a346029fc0f28937/docs/guide/language.md)
define one-time consumption and the structured-exit behavior of `defer`.
`Tree.close(move tree)` consumes the whole owner and closes the contained Scene
(the pinned Scene.close is an idempotent no-op; owned buffers are released by
normal Blood ownership). `Tree.accept(move permit, ...)` consumes the entire
Permit even on stale rejection; `Permit.cancel(move permit)` consumes an
unsubmitted Permit. Callers must arrange cleanup on failure paths before
holding an unapplied Permit across another fallible call. Closing a Tree does
not authorize its outstanding Permit to another Tree, even at equal revision.
Use read/mut borrows or move the unique owner; do not clone it. Tree uses Blood's
process-unique ID generator for each new lifetime. Input and dispatch
are internal fixed-function calls: delivered actions do not mutate the source
structure, and consumers submit later desired changes through the same gate.
The internal, admitted text-edit callback is allowed to update only its field
value, advancing the same model revision so older permits cannot overwrite it.
The live Scene is private. The compile-negative fixture checks that callback,
live Scene, forged permit and mutable permit bypasses in historical tests are
rejected. The current gate additionally requires compiler refusal of Tree and
Permit cloning, Copy wrappers, and omitted explicit consumption.

The validator makes a single linear pass over the owned source records and
set of derived IDs before touching live state. The accept guard rejects stale
permits before mutation. It moves the exact validated source into the scene's
consumer model, invalidates the existing Scene and uses one internal deterministic
Blood draw for the logical rebuild. The fixed renderer does not query hover,
memo, clock, or external state for declaration identity or bindings. Consumers can
legitimately observe hover via `Tree.hovered()`, use it to build their proposed
owned data, and submit that exact data, not a second callback invocation.
No alternate geometry or accessibility tree is stored; the validated source
model is retained so Blood's input-driven refresh can emit the same structure
with current field values. The action output is a single last-delivered message slot
for the supported fixture, not a general event queue.

A consumer failure while constructing its desired value has no transaction to
accept. Every **supported typed failure** (invalid key or node, duplicate, stale revision,
foreign permit, failed consumer data build) occurs before live mutation; old
logical geometry, semantics, prepared stamp, live-admitted displayed routes and
backend counters remain intact. A rejected request must not discard a pending
receipt. The logical native-compiled tests demonstrate these invariants; they do
not reproduce pixel buffers or native compositor behavior.

## Servicing a frame independently of a model commit

A consumer can now service the Scene's pending work without rebuilding the
application's desired declaration or advancing its revision:

```blood
tree.input(.Resize { width: 480.0, height: 320.0 })
if tree.wants_frame_now() {
    let kind = tree.step_frame(mut backend, ui.OutlineText {})
}
```

`wants_frame_now()` delegates to the pinned Scene's immediate-refresh query;
`step_frame` delegates to its existing frame pipeline, returning
`ui.engine.FrameKind` (`.Idle`, `.Paint`, `.Relayout`, or `.Rebuild`).
The host provides monotonic timestamps via the existing `.Tick` input.
Neither an idle step nor a redraw changes the consumer model revision. A
redraw may prepare a new authority stamp, but it cannot acknowledge a frame
on behalf of a native host. The existing one-in-flight latch still owns
backpressure; an outstanding submission is not replaced by subsequent input
or a redraw. Only the exact completion can release that submission.

The logical replay checks idle, hover paint, resize, and outstanding receipt
backpressure, including 120 fixed-clock idle ticks.

## Opt-in retained motion

Set `Row.animate = true` in the desired declaration for a row to use Blood's
existing retained position transition. A host calls
`Tree.prefer_motion(ui.MotionPref.Full)` to allow motion; the default is still
`.Instant`, and rows that omit the opt-in snap even under `.Full`. A host may
switch to `.Reduced` while moving; the position transition settles on the
next frame without a new logical commit. The host supplies the platform
preference, not the application model.

Example:

```blood
tree.prefer_motion(.Full)
tree.input(.Tick { now_ns: 1000000000u64 })
let desired = [vein_ui_engine.Group { key: "content", rows: [
    vein_ui_engine.Row { key: "a", label: "Alpha", action: 11u64, animate: true },
    vein_ui_engine.Row { key: "b", label: "Beta", action: 22u64, animate: true }
] }]
tree.commit(tree.revision(), move desired, mut backend, ui.OutlineText {})?
```

A later keyed reorder keeps the owner generation and samples the existing
retained transition as the host drives monotonic `.Tick` events and
`step_frame`. Current logical pose from `rect_of` may be between the old and
target positions. That is not receipt-qualified displayed geometry. A redraw
does not change the declaration revision, confirm presentation, or grant new
routing authority. No consumer timers or custom transition engine are added.

This implements the deterministic frame-service and row-reorder motion slices
of #16. Native scheduling/visibility policy, platform reduced-motion setting
integration, other animation channels, actual compositor receipts and visible
geometry remain unqualified. FakeShell and synthetic receipts prove logical
behavior only, not Metal display timing or physical refresh rate.

## Keyboard focus and disabled controls

Existing rows are enabled by default. Setting `Row.enabled = false` in an
accepted declaration retains its geometry and reflects disabled semantics
through Blood's existing `ui.DISABLED` descriptor. The current live admission
gate rejects actions on that owner, including previously saved picks, before
the new logical frame is acknowledged. Tab and Shift+Tab traverse confirmed,
still-admitted controls; Enter activates the focused admitted row.

Consumers may retain a pick from `Tree.control(id)` as a focus return target.
After the desired target is again present in a confirmed route, call
`Tree.restore_focus(saved)`. This is a focus request, not a saved action or a
new presentation acknowledgment. It re-queries the current route and matches
the originating window and exact owner generation, ignoring an outdated route
revision only for focus restoration. If the owner was removed/replaced,
disabled, not yet confirmed or belongs to another Tree, it returns false
without changing focus. A successful request goes through the existing
Blood focus input path. No alternate focus list or state store is introduced.

This is the focus eligibility/return prerequisite of #8; modal scope barriers,
Escape policy, native key and accessibility behavior, and display-qualified
input still require the remaining tickets. The deterministic replay uses
synthetic frame acknowledgments, not native display or actual keyboard input.

## Single-line text values and structured edits

A group can include keyed editable fields after its rows:

```blood
let desired = [vein_ui_engine.Group { key: "content", rows: [], fields: [
    vein_ui_engine.TextInput { key: "name", label: "Name", value: "cat" }
] }]
tree.commit(tree.revision(), move desired, mut backend, ui.OutlineText {})?
```

Field and row keys share the same global derived-ID validator. A field's initial
or externally replaced value must already be normalized by Blood's
`ui.field_single_line` (the typed transaction rejects a non-normalized value).
Blood's native `View.field` retains directional UTF-8 selection, grapheme-safe
edits and bounded undo/redo state; no second editor or text history is created.
Only its fixed internal value callback writes the admitted field's logical
value. `Tree.value_of(id)` returns an owned copy of that current logical value.
A value change increments the model revision and invalidates pre-edit permits;
selection-only changes and later redraws do not. Revision exhaustion is
terminal for new input/model mutations rather than allowing counter wrap.

The host may use normalized `Tree.input` keyboard events. For structured field
edits (Select, Paste, Undo, Redo, etc.), retrieve a current admitted
`Tree.control(id)` Pick and focused `Tree.field_route(id)`. Pass that Pick and
a `ui.FieldChange` with `basis: .Some(route.text_rev)` to `Tree.edit_field`.
The wrapper rejects an unfocused, foreign, superseded or removed/reinserted
route, and Blood rejects offsets stamped against an older actual text revision.
Offsets are UTF-8 byte offsets, not Unicode scalar or UTF-16 indices.
A false result does not grant edit authority. No native clipboard, accessibility,
font shaping or IME session is inferred from a synthetic structured edit.

This is the deterministic single-line text-value/selection prerequisite of #9.
The replay covers select/paste of a joined emoji, undo/redo, grapheme deletion,
revision/permit and old-owner rejection. Native IME, clipboard integration,
bidi shaping/measurement, selection queries against displayed geometry, and
candidate positioning remain unqualified.

## Keys, generations, revisions

The 0.2.0 pre-release engine places the groups inside **one** native Blood
layout root (a stack with a content column). Previously each group was emitted
as a separate top-level root, and Blood assigned viewport dimensions only to
the first root. Later groups could have nonempty rectangles at the same
origin as earlier rows, defeating the intended layout and pointer selection.

Use the engine's canonical constructors instead of assembling upstream IDs
from the public keys:

~~~blood
let group = vein_ui_engine.group_id("content")
let row = vein_ui_engine.node_id("content", "a")
~~~

This intentionally changes the numeric IDs from the 0.1.0 pre-release
`ui.key("content").child("a")` formula. Source declaration keys do not change.
Rebuild consumers and discard stored picks/permits from older engine versions;
there is no old-ID alias. New group IDs do not depend on ordering or count,
and row/field IDs derive from their owning group. Moving a node between groups
changes identity. Internal root/container IDs are reserved in the same
collision validator as group, row and field IDs. Consecutive admitted
declarations also reject a shared numeric ID if its exact local key or parent
differs; validating every ancestor guards the complete logical path. Removal
then remount retires the old owner even without a settled display receipt. See
[owned nested declarations](nested-declarations.md). The native host and Blood
package pin are unchanged.

The logical replay proves separate group rectangles, a synthetic pointer
action on the second group, and preserved owner generation after reordering
groups. It does not prove actual displayed geometry or native pointer input.

- Tree revision increments after an accepted logical declaration or an admitted
  field value change. It is a
  consumer revision, not an authority frame stamp. The permit additionally binds
  it to the exact Tree lifetime.
- `Tree.control(id)` exposes an upstream admitted Pick with window, route stamp,
  and owner generation. Reorder/edit preserves owner generation and can
  preserve focus. Remove/reinsert issues a fresh generation; old Pick is rejected
  by upstream authority. Retain the entire Pick for dispatch, not only the key.

## Three states

| State | Meaning |
|---|---|
| Desired | The consumer's owned proposal, optionally a sealed Permit; live scene untouched. |
| Logically committed | Accepted Tree revision; prepared stamp, geometry via `rect_of`, label via `label`. These queries describe logical prepared projection, not receipt-qualified displayed geometry. |
| Presented route authority | Tree always disables upstream auto-confirm. Submit an exact `ui.authority.Submission`, then confirm only from authoritative completion. Drops/stale receipts cannot replace prior displayed route authority, subject to live owner admission. |

FakeShell is a deterministic logical backend; synthetic submit/confirm receipts
exercise authority but do not prove compositor visibility. No native host receipt
wiring, physical input, GPU/surface error recovery, real-device performance or
arbitrary fallible upstream draw rollback is included. The underlying pinned
Blood callback rollback defect remains real and documented; callers using raw
`ui.Scene` themselves do not gain these guarantees. Custom backend/text-system
implementations, runtime traps, resource exhaustion, host drawing/encoding and
presentation failures are separate later-stage contracts; no false rollback
guarantee is made for them.

## Reproduce

`scripts/identity.sh /path/to/Blood-v0.0.22-pin` is an arm64 Mac native-compiled
logical replay, not a new native window test. See [evidence](../evidence/ticket-5/README.md).
Ticket #2's native tracer is unchanged.
