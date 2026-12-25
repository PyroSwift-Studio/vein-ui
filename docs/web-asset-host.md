# Browser raster slot (#70)

An optional single local raster slot in the existing retained Vein Tree and
Blood `ui.web` adapter. The `Raster` declaration lowers to the existing
64-byte `ImageInst` plane. The caller supplies a logical slot; a host must own
its resource. Slot zero and external texture IDs are refused. No texture
handle, renderer callback, or new Scene is retained in the declaration.

The qualification fixture replaces its normal two-button view with a single
base-layer raster and uses a 16-point-per-texel display extent to make literal
pixel sampling independent of edge antialiasing. Requesting the parity demo
at its separate 300-point height is not the asset fixture. General mixed
controls/text, overlay or nonzero band, arbitrary tint/UV, external textures,
extra image planes, surfaces, icons, glyphs, strokes and triangles still fail
closed; no silent omission. This is a deliberately bounded supported subset,
not a complete general image renderer or production asset catalogue.

## Shared source, admission and time

The optional web workspace stages `vein_assets`, pinned pure Blood
image/svg/xml/color packages and the existing GIF accessor patch. PNG,
rect-only SVG, GIF, APNG and WebP use the **same** strict decoders, nearest
sampling, disposal/loop rules, RGBA8 straight-alpha SDR/sRGB contract and
`Handoff` as #34–39. The typed SVG motion tracer supports a single fixed
TranslateX track on rect id 1, using the shared normalizer and pose sampler;
no embedded script, SMIL, URL resolution, browser codec or SVG DOM. General
motion track interchange and external media remain outside this subset.

`assetRequest(gen, format, w, h, bytes)` accepts a strictly increasing u32
generation within the exact surface epoch. Format 0 removes/drop, 1 PNG,
2 static SVG, 3 GIF, 4 APNG, 5 WebP, 6 typed SVG motion fixture. The accepted
request invalidates the prior generation immediately; pending presentation
and foreign/stale generations refuse new mutation. Return/status codes are
0 no current raster/refused, 1 accepted/prepared, 2 Unsupported, 3 Malformed,
4 Budget. Format 0 has no image; rejected content retains a bounded magenta
placeholder, not stale pixels. UI receives a fresh exact Tree frame when
preparation is eligible. The consumer must wake the existing host on an
accepted source/policy change.

The browser host uses two boundaries: take and bounded CPU preparation,
then on the next step exact `Handoff.finish_sample` against current
owner/source/device/extent. A replacement, cancellation or hidden transition
between them denies output. This is the synchronous Wasm execution subset of
the shared asynchronous lifecycle; a worker thread and its latency are not
claimed. No new scheduling clock, timer or poll is introduced. `AnimationClock`
uses the existing host monotonic tick; its deadline combines with the already
projected wakeup using the earlier deadline. A ready completion needs one
next host boundary, not ongoing idle work. Duplicate motion poses update
only the next boundary, not a duplicate raster. Hidden cancels publication
and freezes elapsed time; reduced motion presents the time-zero poster and
resumes the prior position when disabled. A finite end and static image have
no next deadline. `assetPolicy(now,visible,reduced)` is the explicit current
fixture edge; older timestamps than the last accepted shared-clock event
refuse without mutation, even when the Scene step has not caught up. A source
replacement resets elapsed time but retains the newest monotonic stamp, so a
lagging Scene cannot re-admit a stale visibility event or schedule an early
wakeup. A future integrated host drives the edge from the existing environment
notification. The host must not continue ticking while hidden.

## Actual image rendering and transfer limits

The same `window.js` loader checks exact image count (zero or one), the
admitted generation, dimensions, transfer count, finite rect/clip, supported
flags, valid clip index, full UV and unit tint **before** compositor callback.
It refuses all mixed asset layer cases above. Pixels are a borrowed view until
the next step, edit, source change, growth or close; after allocation the loader
refreshes memory.buffer. No independent renderer authority or receipt: the
existing compositor callback and exact `web_receipt` remain authoritative.
A preparation or GPU submission alone never certifies physical display.

The existing WebGPU renderer uses the pinned `image_vs`/`image_fs` in the same
WGSL module and base render pass, an exact 64-byte image instance, one nearest
sampler and one `rgba8unorm-srgb` texture. It binds the live shared clip buffer.
It replaces the texture on extent change, destroys it on absent image or
renderer close and never accumulates source generations. The existing Canvas2D
renderer draws the same validated RGBA and clip into its base target using
nearest sampling; one bounded transient OffscreenCanvas is zeroed afterwards.
There is no GPU renderer emulation, parallel app model or second JS animator.

Source and target bounds are 65,536 encoded bytes and 256×256 RGBA pixels.
A too-large JS source is rejected as Budget without copying it to Wasm; it
still retires the old generation. There is one original encoded source and
one Handoff active reservation plus at most one pending request; a single
retained accepted raster plus one prepared output. Each raster is at most
262,144 bytes. Browser transfer is one ≤262,144-byte plane and one 16-byte
metadata plane, each reused until close (one source-input allocation up to
65,536 bytes). The GPU texture is ≤262,144 logical texel bytes; the Canvas2D
path instead has at most one transient raster plus its upload copy. Previous
portable decoder scratch bounds still apply. These are payload/extent limits,
not per-process RSS, GPU allocator or browser-wide memory guarantees. Fixture
repeated 32 source replacements with no linear-memory growth after warm-up.

## Replay

`WEB_PREVIEW_PARITY=1 WEB_PREVIEW_ASSETS=1 scripts/web-preview.sh PIN --vein-tree`
uses the same pinned compiler, seed checks, #65 raw protocol and #66 display
parity. The asset gate adds actual raw Wasm memory growth/drop/stale/foreign
controls and four mutated same-count image-plane negatives. The private actual
Canvas2D and non-fallback WebGPU browser lanes each compare 18 samples to
independent literal RGBA, including alpha, disposal, loops, hidden/reduced
motion and source replacement. See [evidence/ticket-70](../evidence/ticket-70/README.md).
