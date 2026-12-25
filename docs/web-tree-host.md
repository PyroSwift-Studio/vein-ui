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
