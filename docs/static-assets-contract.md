# Static asset tracer (#34)

Optional pure-Blood `vein_assets` package at the exact Blood v0.0.22 (source
`0d07ddcf89721ce27cff19f8a346029fc0f28937`, release archive digest checked by
`scripts/static-assets.sh`). This is a conservative portable consumer slice,
not a new renderer, codec, or independently managed native resource table.

## Accepted input and output

All encoded input is capped at 65,536 bytes before digesting/scanning/decoding.
Both source and destination dimensions are positive and at most 256 per side.
The cache and preparations produce tightly packed, top-to-bottom straight RGBA8
in an **assumed SDR sRGB** lane. No ICC, gamma or EXIF conversion is claimed.
PNG preserves hidden RGB and partial alpha; the SVG icon subset uses opaque fills
on a transparent canvas (analytic edge coverage is upstream). The native
upload API takes this same straight-alpha sRGB RGBA8 contract.

* PNG: RGB8/RGBA8, noninterlaced; one IHDR, consecutive IDAT(s), terminal
  IEND; at most 32 chunks. Every chunk CRC is checked, unknown ancillary
  chunks including color profiles and APNG are unsupported. Dimensions are
  checked before Blood's decoder. The decoder checks filter, inflated row
  count and checksum; PNG 3's permitted unused bytes after the IDAT zlib
  checksum are not classified as malformed. Resize is explicitly nearest
  (preserves pixel-art source and alpha); it is not vector resolution.
* SVG: deliberately tiny authoring subset, not generic browser SVG. One
  unprefixed `svg` root with integer width and height (1–256), optional
  exact SVG namespace, 1–16 empty `rect` children with explicit nonnegative
  integer x/y, positive integer width/height, wholly inside the declared
  canvas, and explicit opaque six-digit hex fill. Whitespace text only.
  The existing Blood XML scanner validates syntax and duplicate attributes;
  this allowlist checks qualified names, literal attributes, exact root
  and closure. Any path, transform, style, script, event handler, entity,
  reference, gradient, layer, animation, comment, declaration or additional
  tag is unsupported. Strict status for a broader upstream SVG subset is
  still missing, so unsupported input is rejected before any raster exists.

The deliberately small subset has a constructive work bound: <=16 simple
axis-aligned rectangles, no curves, strokes, reuse, layers or recursive
rendering, and <=65,536 bytes / <=65,536 output pixels; the pinned renderer's
1M element, 8M path-command and 64M derived-segment cutoffs are unreachable.
The upstream permissive parser is not trusted to reject unsupported elements.
PNG has bounded encoded and inflated dimensions and the decoder's block
bound (expected row bytes + capped chunk count). These are algorithmic
admission limits, not wall-clock or total process memory guarantees; decode
still executes synchronously in this slice. Async policy belongs to #35.

## Cache, publication, and retained geometry

`Cache` stores just two LRU exact-extent immutable rasters. The format and
Blood content digest plus exact target width/height distinguish raster keys.
Resident RGBA cost is at most 524,288 bytes (2 * 256 * 256 * 4), with a
third result temporarily admitted during preparation and bounded upstream
scratch. This is a per-cache raster cap, not total RSS or global process
quota. On a failed decode the old cache is not evicted. Caller-owned source
generations advance when content changes; owner/device generations advance
on respective lifetime changes. `Cache.prepare` issues an immutable
preparation receipt, and `Cache.current` compares the complete expected
owner/source/device/extent stamp before giving a borrowed raster for upload.
An evicted raster or stale stamp cannot be returned by that publication seam.
Do not use raw cache inspection to bypass that gate. A preparation may be
reused only when the caller's current generation and exact extent match.

The standalone consumer fixture uses one existing Blood `Scene` and
`View.image` per retained key, not a separate layout or rendering pipeline.
Its typed rejected/missing-texture placeholder uses the same key and extent
with a visible magenta fill and contributes no image instance. The logical
test's hostless Window captures emitted frame buffers (not actual pixels);
the genuine Headless Window executable independently exercises
`Window.upload_image`, the same retained consumer, `flush_offscreen`,
BGRA8 readback, unmount and release. It rejects zero/external image IDs
at the local fixture boundary. Real native lifetime/recovery and arbitrary
nonzero native image validity remain the responsibility of upstream
Window and original #17; no replacement lease authority has been introduced.
The portable gate exercises the exact upstream `LeaseTracker` generation,
stale submission and exact-completion reclamation tests separately. It does
not claim this is native Window texture retirement proof.

## Evidence

Run `scripts/static-assets.sh /path/to/pin` on an arm64 Mac. The script stages
the release and source afresh, executes the deterministic tests, and then
builds and runs only the native Headless fixture. A native return code 10
indicates Window.open returned closed; this is a blocked offscreen lane,
never a pass or a reason to open a visible window. CPU pixels are compared
to hand-derived RGBA values for both formats at 1x/2x. The genuine offscreen
oracle predeclares a tolerance of <=2 LSB on opaque interior BGRA color and
exact 255 alpha, and validates target dimensions. Fixture pixels are original.
No screenshot of any user window or physical display receipt is taken.

See [evidence/static-assets](../evidence/static-assets/README.md). No
resvg/Wuffs or extra codec/renderer dependencies. Wider path/gradient support
would require strict upstream completion reporting or a separately justified
safe subset. #17 and #27 plus integrated native qualification remain open.
