# Web 02: one retained Vein Tree

Run the local tracer on the pinned Blood v0.0.22 Mac arm64 toolchain:

    scripts/web-preview.sh /path/to/pin --vein-tree

For an environment that cannot bind loopback, set
`WEB_PREVIEW_BUILD_ONLY=1`, then run the printed isolated browser command.
A build-only run is not browser qualification.

## Ownership and scope

The browser fixture declares raw Vein `Node` values (a keyed column, two
buttons and text) and commits through the existing `Tree.commit_nodes` /
`Permit` path. The linear `WebState` owns that exact `Tree`, a projector
scratch sink and a browser epoch. The original Scene remains private to
the Tree. It is not copied, replicated or auto-confirmed. No browser
code or dependency is added to the native engine package; the adapter
file and web dependency are included only in the disposable target
workspace. The fixture is not yet a general application shell.

The hash-pinned patch extracts `ui.web.Projector` from the upstream
Surface: all twelve copy planes and the existing projection implementation
are shared between Surface and the borrowed Vein Scene. Upstream Surface
keeps its original ownership behavior; Vein uses only the independent
projector and the Tree's existing native routing. The upstream tests'
field accesses follow the moved scratch fields, without changing their
assertions. Portals, rich controls, editing, overlays, keyboard and
responsive/DPR parity are not qualified by this fixture.

## Versioned browser wire

The original ABI-2, 32-word header and 12-plane formats remain unchanged.
The fixture uses previously zeroed words 26–31 for its own extension:

| Words | Use |
|---|---|
| 26 | Vein receipt extension version (1) |
| 27 | 0 = no new route stamp, 1 = newly submitted route stamp |
| 28–29 | Exact window identifier, low/high 32-bit words |
| 30–31 | Exact prepared route revision, low/high 32-bit words |

All Wasm calls carry the opaque 64-bit generation-tagged hot-box handle
and a nonzero 64-bit browser epoch (from `crypto.getRandomValues`). Route
events additionally carry the composed window/revision. Unknown lifetime,
wrong stamp, pending submission, dropped submission and replayed receipt
cannot admit those events. On semantic activation, the Tree resolves the
live owner via its existing exact-stamp pick; no browser-provided ID alone
is an authorization. No stale synthetic receipt is promoted. A dropped
submission invalidates browser composition, cancels pointer state and
requires a fresh prepared frame. Close retires the boxed Tree; the same
handle cannot be reused.

The existing JS loader retains raw exports and memory inside its closure.
It validates the extension, complete exact plane counts, allocation bounds,
UTF-8, range/clip/index, enums, flags, finite geometry and every packed binary16
quad lane, and refreshes its borrowed
views after allocation / memory.grow. The ordinary rect subset requires
nonnegative radii and border width, bounded premultiplied inks and valid
shadow parameters; a bit-packed banded text NO_CLIP is not interpreted
as a float. Unknown role/face/flags, malformed plane payloads and a QUIT
header claiming a new route all retire the loader before composition. The fixture bounds item planes to
4,096 entries and strings to 1 MiB; it refuses unsupported non-empty
planes instead of silently omitting them. The supported raw subset
(ordinary rectangles, clips and text, plain-button DOM semantics) is
intentional. Other planes remain part of the pinned ABI, not promised
rendering support.

The host uses the existing Canvas 2D renderer and keyed DOM semantics.
A single private synchronous compositor callback draws the planes,
synchronizes semantics and checks that the resulting DOM has the exact
button identifiers, names, enabled states and geometry. Only after all
succeed does the loader send the exact receipt; while composing, reentrant
input is suppressed. There is no public acknowledgment method on the
returned host API. Failed draw/DOM projection drops the frame and retires
the instance; a real Wasm trap retires the entire instance. The raw
exports are a trusted embedder interface, **not** an untrusted plugin API:
Blood's runtime can recover traps at the ABI entrance before the bridge
body executes, and direct raw invocation does not enforce the JS host's
irreversible retirement.

A browser-composed receipt means successful synchronous Canvas 2D drawing
and semantic DOM commit, not that the pixels reached physical scanout.
RAF, a GPU completion or a caller's synthetic claim do not authorize that
transition. This fixture deliberately selects Canvas 2D; WebGPU/device
parity and physical scanout are separate qualification work.

## Evidence

The build shares the strict #64 seed validation/link path (no install, no
remote CI, zero Wasm imports). The native identity regression remains
independent of browser validation. The raw protocol tests include
short-header, wrong epoch/window/revision, pending and dropped frames,
receipt replay, closed handle, and memory.grow. Disposable mutated copies
of the actual Wasm module exercise a genuine trap and malformed plane:
the production loader retires and does not call the compositor. Actual
same-count malformed content mutations cover the full quad payload, text
enums and flags, control role/flags and contradictory QUIT receipt; a
valid packed NO_CLIP control reaches the callback but deliberately aborts
before an acknowledgment. The
unmodified module is tested in an isolated local Chrome instance with
CDP pointer click, DOM semantic action, stable reordered button nodes,
painted canvas and text, idle sleep and close.

See [recorded qualification](../evidence/ticket-65/README.md).

## Web 03 renderer qualification

The standard 160pt fixture above still forces Canvas 2D. The separate 300pt
`parity.html` fixture has nested rounded clips, intrinsic text, a width-dependent
branch and a decorative non-modal overlay. Both renderers consume the exact
same validated plane schema; the web-only pinned patch admits overlay bits for
ordinary quads and text, not overlay controls. Images, custom surfaces, strokes,
triangles, glyph/icon planes, editable controls and general/modal overlays are
not qualified. Text is browser Canvas2D font drawing from Blood OutlineText
geometry, not parity of native font shaping, hinting or rasterization.

Request `?backend=gpu` for WebGPU with explicit Canvas2D fallback (actual backend
shown in the status; startup fallback reason logged by the renderer). If no
Canvas2D context is available, startup fails. Device loss retires the host,
removes semantic targets and requires reopening. A GPU browser receipt marks
successful synchronous command submission and semantic DOM commit, **not**
GPU completion or physical display. Runtime asynchronous failures can arrive
later; no physical scanout permission is inferred. See the
[renderer parity evidence](../evidence/ticket-66/README.md).

## Web 04 input and scope qualification

`WEB_PREVIEW_ROUTING=1 scripts/web-preview.sh /path/to/pin --vein-tree`
opens the 360pt routing fixture through the same Wasm bridge, renderer and
semantic mirror. It retains the two prior fixture sizes unchanged. Logical
hit coordinates are normalized from the CSS bounding rectangle into the
current viewport (1/16pt signed wire values), independently of backing DPR.
The owned surface is border/padding/transform-free. Measurement uses actual
CSS bounding geometry quantized to the existing wire, rather than rounded
clientWidth. Pointer, DOM semantic focus/press, keyboard, page scroll and
wheel all require exact current composed geometry/backing basis. Thus even
a fractional same-task CSS resize before ResizeObserver runs cannot reuse
an old route. Cancellation and resize still service their lifecycle; a
denied DOM focus is reconciled from the next legitimate Tree projection.

The browser captures only a primary left pointer on the surface itself.
Uncapturable pointers, window blur, actual hidden-tab transition, cancel and
resize release/cancel the Tree's grip. It uses the existing Blood owner
generation and displayed pick, including across reorder; no window-global
pointer-capture fallback or keyboard hook. A touch tap uses the same button
path. A thresholded touch drag cancels that grip before sending vertical
scroll deltas through the same route; native page gestures are deliberately
disabled only within the owned surface, not the surrounding page. Horizontal
touch panning is not implemented.

Wheel pixel/line/page deltas are normalized to the existing content-motion
wire convention. The shared, post-environment Blood stage preserves partial
wheel residual: a 60pt inner scroll can consume only 60pt of an 88pt event,
leaving 28pt for the next admitted enclosing viewport. No new route or
second scroll state machine is introduced. The browser prevents its default
wheel/page action if the retained frame consumed movement or a modal owns
the event; otherwise the ordinary host page may scroll. Partial movement is
not replayed to the browser, which would double-scroll.

Plain-button DOM focus/press actions now pass through the confirmed Tree's
focus/dispatch paths. The compositor verifies projected IDs, roles, names,
enabled state, logical rectangles, container membership and order in both
base and overlay planes. It refuses modal frames exposing base controls.
DOM action callbacks also check the current keyed node against its last
validated projection; detached, foreign, tampered and disabled targets do
not mint a pick. Keyboard events use normal DOM Tab outside a modal, and
Blood's confirmed focus traversal within a modal. Space/Enter suppress
native duplicate activation; external interactive elements and browser
shortcut combinations keep their native behavior.

A portal can escape an ancestor scroll clip only through Blood's existing
anchored panel and route. Nested modal dismissal, outside press and its
matching release, and restoration to the live owner are Tree behavior.
The host does not restore a saved DOM ID independently. A successful
`web_receipt` returns 1, or 2 if confirmation generated further frame work
(e.g. modal focus restoration); 0 is a refusal. The loader requests the
next frame only after accepting the receipt. The 32-word ABI header and
64-byte native accessibility-node stride remain unchanged. Overlay-control
flags are now admitted for plain buttons; editor/IME and richer semantic
roles are separately scoped to #68 (single-line editor and composite slices below).

Both actual Chrome Canvas2D and nonfallback Apple Metal-3 WebGPU lanes
exercise captured pointer reorder/resize, key activation, touch tap/cancel
and drag, actual hidden-tab cancel, clipped portal and nested modal focus.
The same pinned wheel patch is used by the portable native replay; native
GPU/window, physical screen, physical touch hardware, assistive technology,
DPR-only lifecycle and recovery are not qualified by this slice. See
[evidence](../evidence/ticket-67/README.md).

## Web 06: environment, scheduling and reopening

The browser owner sends one bounded environment request to the retained
Tree before a resize/route frame. `web_set_environment(handle, epoch, scale,
font_scale, flags, now_ns)` uses existing Vein Environment: bit 0 visible, bit 1
reduced motion, bit 2 light, bit 3 high contrast. Unknown flags, nonfinite or
out-of-range scales, foreign or closed handles and pending receipts refuse
without changing the environment. A valid change clears the composed route
and cancels capture. The hidden Tree refuses all frame steps. A visible
transition requires a fresh composed receipt before normal input. The
32-word frame and desktop ABI are unchanged.

CSS geometry remains in logical points (wire precision 1/16pt); canvas
buffers use the exact ResizeObserver device-pixel content box when it
matches the current logical extent and browser DPR to within one device
pixel. A browser without a current device box falls back to rounding the
CSS extent multiplied by DPR. CSS and device-box observers are independent
so a fractional CSS change can invalidate layout even without a physical
extent change. The browser resolution query is rearmed on each DPR change.
A stale observer snapshot is not trusted after a window/monitor change.
The current content rect is sampled against the same 1/16pt wire both at
resize and before input. A same-task 488→487.75px CSS change is visible even
though clientWidth rounds both to 488: the old action is refused, the new
extent composes, and only a new input may target the new route. The
Canvas2D renderer may replace the initial HTML canvas, so equality and
resize work are checked against all live owned canvas planes.
Renderers redraw their existing logical geometry and text at target scale,
rather than scaling last frame's bitmap. Both renderers use the same
nominal scale: exact independent pixel-axis transform and native platform
pixel snapping are separate density qualification work. The fixture has
horizontal writing mode, no borders or padding; arbitrary transformed
host elements are not claimed. Backing bounds are 4096 logical pt, 16384 px
per edge and 16 Mi physical pixels per plane; out-of-policy input fails
closed. The supported Tree backing and font ranges are 0.25–8 and 0.5–4.

Browser media preferences update the same typed palette and motion
policy. The demo Actions label binds the existing Surface/Text palette
roles; literal artwork and outer HTML styling are not recolored.
`?fontScale=2` takes the explicit logical text-scale path, independent of
device pixel ratio. This is not a claim of complete WCAG or physical
font-raster parity. Real browser zoom uses its changed CSS viewport and
DPR, not resampling pre-rendered pixels.

When the initial surface has zero extent, a bounded placeholder opens
the retained owner, but no frame/input is exposed: the first environment
admission is hidden and the first visible nonzero extent must compose.
The initial visible canvas and Wasm instance are retained on reveal.
When zero-sized, hidden, frozen or in BFCache, the owner clears its one RAF
or bounded timer, releases pointer state, parks semantic containers with
their previous inert state saved and leaves the retained Tree quiescent.
Resuming keeps the same keyed owner and admits only a fresh composition.
A browser owner of a managed collection must call the existing
`KeyedList.cancel_request` on an admitted environment transition; the
portable default deliberately permits delayed requests after a fresh
receipt. A portable regression proves explicit cancellation, but this
raw-button browser tracer does not own a KeyedList. The integrated browser
exam #71 must wire and exercise that policy at its collection owner; this
slice does not qualify the browser integrated pending-list request.
The host uses existing wakeup/deadline scheduling; idle makes no periodic
poll. No hidden frame or second animation clock is introduced.

Device loss or real Wasm trap retires the exact host, clears the old
canvases/semantic targets, disconnects the observers/listeners and clears
scheduling. A user-facing Reopen action creates fresh graphics contexts,
a fresh Wasm instance and epoch. It deliberately starts a fresh demo state
rather than pretending the retired owner's application state can be
restored. It neither revives stale targets nor automatically retries a
failing device. A Canvas context failure can take the same retirement/reopen
path; no actual native Canvas 2D context exhaustion is claimed.

Run with `WEB_PREVIEW_ENVIRONMENT=1` for the actual private-browser lanes.
The proofs include real CDP tab hiding/foregrounding and frozen/active,
logical width+DPR changes, fractional CSS size, 100–300% emulated DPR,
theme/motion/contrast, 200% logical text enlargement, actual GPUDevice
loss/reopen and actual mutated Wasm trap/reopen. Chrome CDP DPR-only
overrides do not emit physical-monitor notifications at constant viewport;
the test records an injected resize notification when needed, not
automatic monitor discovery proof. Physical mixed-DPI monitors, OS zoom,
native text/AA parity, full integrated list, real video and OS scanout
remain outside this qualification.

## Web 07 bounded assets

The separately qualified one-slot raster subset uses the existing retained
image plane, shared asset clock and strict decoders. See [Browser raster
slot](web-asset-host.md) for supported planes, typed refusals, memory limits,
and actual Canvas2D/WebGPU pixel evidence. The ordinary #66 parity scene
continues to exercise its original non-image planes.

## Combined Web 04/06/07 host

The full environment request includes the monotonic event timestamp shared
with the retained asset clock. Stale time refuses before changing Tree or
asset policy, while out-of-order low-level ticks clamp to both the Scene and
asset's latest admitted timestamp. The optional initial asset declaration
is admitted after the first environment, so an initially hidden or reduced
motion owner begins under the correct policy. The explicit local
asset-host fixture runs the ordinary host's bounded timer/RAF, actual
hidden/visible events and reduced-motion poster; it does not manually step
frames or introduce a separate scheduler.


## Web 05 single-line editor (first #68 slice)

The `editor.html` fixture opts into a keyed raw TextField from the same Tree.
The existing pinned Projector filters its editable runs and paints its shape;
the DOM `<input>` paints text, selection, and preedit. No second committed text
model exists. The Web-only adapter uses the native 64-byte control plane, with
a checked role witness to reject a corrupted button-to-field projection.
Neither the native role ordinals nor the native ABI are widened. The Web-only
field metrics are copied from the exact declared font and presented field
insets, using the same OutlineText line metrics as layout. The DOM uses those
metrics rather than a hard-coded CSS size; the example field uses intrinsic
height so 200% text does not clip. A backing scale change does not imply a
change to logical text size.

Every structured edit carries the exact composed frame stamp, surface epoch,
full 64-bit field ID and focused admitted text revision. The adapter requires
the current Tree field route and Pick, checks bounds, valid UTF-8 and whole
grapheme boundaries, caps bytes at 1 MiB and refuses line breaks/NUL in this
single-line scope. DOM selections translate from UTF-16 at grapheme
boundaries. A composition remains browser-owned until a committed edit.
Real Chromium composition events require explicit event listeners; relying
on the previous `oncompositionstart` property reproduced premature Paste
admission on actual preedit. Hidden/resize/retired owners cancel composition,
and rejected changes reconcile the browser value against the retained value.

Run `WEB_PREVIEW_EDITOR=1` for actual Chromium Canvas2D and WebGPU lanes. The
actual Chromium CDP IME pathway exercises preedit, one committed replacement,
cancellation, changed-version rejection, hidden-tab cancellation, modal and
retired fields, plus a DOM clipboard event with fixture-owned data. An exact
Wasm opcode/result witness observes actual accepted edits without replacing
the application model. Chrome's accessibility tree exposes the textbox and
value. The two editor lanes also capture actual field ink at 100% and 200%
text scale and verify a native edit after enlarging. Physical OS IME, real user clipboard, screen-reader interoperability,
multiline text and physical AT remain **unqualified**. The composite
choice/tab/range slice is described separately below.

## Web 05 composite semantics (second #68 slice)

The 600pt `semantics.html` fixture exercises the same retained Tree and its
portable composite semantics from #53. A Web-only sidecar reads the current
semantic role, state, parent, label/description/active/control relations and
bounded integer range values. Its identities remain unsigned 64-bit values.
The original 64-byte native control plane is unchanged. Only realized native
control owners can introduce a semantic group or label; roles and relation
targets outside this qualified slice fail closed. Group ownership is expressed
with keyed, noninteractive DOM relation nodes and `aria-owns`. Actual controls
keep their shared rendered geometry and original routes; no second app model.

Listbox and tablist use a single tab stop with focus-owned arrow navigation,
skipping disabled controls. Tab selection changes the shared panel's label
relation; the same contained range remains live. Active option, selected
state, label, description and numeric value are projected directly from the
Tree. The Web-only semantic requests reuse `Tree.semantic_request` for
increment, decrement, minimum and maximum (codes 4–7 on the Web adapter's
existing exact semantic ingress). The retained action changes the value and
clamps at the range endpoint. The browser never assigns its own range value.
Unsupported roles (checkbox/radio/alert/text-entry composite extensions),
absolute assistive set-value requests, non-keyboard range dragging, error
relations and values beyond exact browser integer representation are outside
this slice.

Run `WEB_PREVIEW_SEMANTICS=1` for actual Chromium Canvas2D and WebGPU lanes.
The accessible tree witnesses group ownership, selected/disabled choice,
tab and tabpanel linkage, slider label/description and numeric value; the
DOM separately witnesses the exact active option relation. The AX tree also witnesses
modal containment. Real CDP keyboard events traverse the choice/tab
group, activate a tab and issue typed range requests; an actual Wasm ingress
witness records the full target IDs and opcodes. Modal and retired owners
lose their routes, actual hidden-tab actions are refused, and stale same-task
fractional geometry or an incomplete DOM relationship graph cannot dispatch.
Every reachable semantic group member and relation target must remain
connected under the exact host; detaching a declared disabled sibling or
the slider's tabpanel invalidates the route until a new projection.
Raw stale/pending/foreign/closed receipt checks and malformed Wasm sidecar
records must fail without admitting an action or new composed frame.

**Physical interoperability qualification:** Chrome on macOS with VoiceOver,
Safari with VoiceOver, Chrome/Edge on Windows with NVDA or JAWS, and Linux
Chromium with Orca are **BLOCKED / not exercised**. Chrome's actual accessible
tree is a real browser witness, not an AT screen reader or physical device.
The underlying OS IME and real clipboard remain independently unqualified.

## Full local browser gate

Run `scripts/web-preview.sh /path/to/pinned-blood --vein-tree-full` before
merging changes that touch the shared browser host or its pinned patch stack.
This uses the same one-build path, raw contracts, legacy browser proof, parity,
routing, environment, bounded assets/host deadline, native editor, and
composite semantic and managed-collection lanes. It refuses build-only
mode rather than silently omitting browser checks. For an isolated red/green
iteration, use the existing `--vein-tree` and focused lane options. Evaluate
only the exact integrated artifact and source manifests; independent isolated
lanes do not qualify a combined patch stack. A blocked hardware or browser lane
is a blocked result, not a pass.

## Web 08: first managed-collection tranche

`managed.html` uses the deterministic #56 100,000-record seed in the existing
KeyedList and the same retained browser Tree. A named VirtualList semantic
group projects only actually admitted Option controls from native ListItem
ancestry, with unsigned 64-bit identity and exact connected relationship
verification. Native row ordinals include section headers, so the browser
does not misstate them as option ordinals. Keyboard Up/Down requests an
existing next record through KeyedList, waits for its exact successful
realization receipt, and restores focus on a later tick; drop, resize,
visibility/environment change and intervening input cancel the pending
request. This is a scoped tracer, not the complete #56 dashboard port.

See [frozen workload and budgets](web-managed-budget.md) and
[actual integrated evidence](../evidence/ticket-71-managed/README.md).
`WEB_PREVIEW_MANAGED=1` runs both real Chromium managed browser lanes;
the full gate includes them. The actual managed DPR/resize/hidden
cancellation qualifies the pending-virtual-request portion of #69.

## Web 09: integrated anonymous dashboard

`dashboard.html` composes the same #56 dashboard declarations and deterministic
collection seed in the retained browser Tree. The ordinary responsive board,
cards, scroller, anchor/menu/modal, native TextEntry, range, two alerts and
nested choices share that Tree and its current composed receipt. The browser
does not expose background alerts during a modal. Retained alert owners
are discovered in the bounded declaration plane, validated against exact
semantic role and overlay scope; alert text lives in the AX mirror, not a
second model. Initial empty fields legitimately have text revision 0, so the
loader compares the header revision to that exact retained FieldBinding.
Zero therefore neither bypasses stale-owner/receipt checks nor poisons a
fresh editor. The full gate now includes two actual Chromium dashboard lanes
and a forged-empty-revision/alert-owner raw negative. See [integrated exact evidence and qualification matrix](../evidence/ticket-71-dashboard/README.md).
