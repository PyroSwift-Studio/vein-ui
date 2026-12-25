# Animated WebP (#38)

The optional existing `vein_assets` package now accepts `sample_webp` and
`Handoff.request_webp`, returning the same immutable FrameSample contract as
GIF. It extends the pinned pure-Blood static WebP decoder, not a second
codec or scene compositor: ANMF compressed children are passed unchanged to
`image.decode` with a synthesized still RIFF envelope (and only for ALPH+VP8,
a matching VP8X header). The original Blood source and runtime dependency
count are unchanged. The existing staged GIF accessor patch is still
required by the shared package. No production libwebp dependency, unsafe
FFI, or runtime native helper is introduced.

The WebP container reader validates exact RIFF extent, padding, VP8X and
ANIM order and sizes, reserved flags, even-coordinate units, rectangle
containment, VP8/VP8L frame-header dimensions, alpha use, frame counts and
durations before making any raster. The narrow accepted subset is VP8X
animation (optional alpha), a single ANIM and one or more ANMFs with exactly
one VP8L or VP8 child, optionally preceded by ALPH for VP8. Metadata-bearing
ICCP/EXIF/XMP, unknown chunks or other sequences return typed unsupported
rather than flattening to a poster. Invalid recognized structures fail
typed malformed or budget. Actual compressed entropy validation is delegated
to the pinned decoder: envelope validation is eager, requested-frame decode
is sequential; an entropy error in a later frame rejects that sample, not a
partial raster. This is not a universal WebP conformance certificate.

Canvas is transparent black initially, on loop reset and for disposed
rectangles, following libwebp AnimDecoder's handling of the optional ANIM
background hint. Preserve non-disposed rectangles. No-blend replaces RGBA
including transparent pixels; blend uses straight-alpha source-over with
nearest rounding. This is assumed SDR/sRGB encoded-channel compositing,
matching the pinned static lane and AnimDecoder oracle (not ICC/gamma or
linear-light compositing). Nearest resample only after compositing. An
independent full-canvas oracle permits <=3 LSB RGB difference (libwebp
integer blending and codec implementation details); exact alpha is tested
on the fixtures. No display pixel equivalence beyond that tested subset.

The normalized delay is max(20 ms, ANMF milliseconds), matching the common
GIF product policy, not an assertion about raw file timing. Frame boundaries
are half-open. ANIM loop count 0 is infinite; positive n is total plays,
not GIF's n additional repetitions. At finite end retain the last composited
frame and publish no deadline. Arbitrary elapsed-time seek maps to one cycle
and replays at most 64 frames from a fresh canvas, with mandatory history
even when the coalescing worker dropped an intermediate output. Restart,
visibility, pause and reduced motion use the shared AnimationClock contract;
cancellation and generation gates remain the single Handoff authority.

Source and target sides <=256; encoded bytes <=65,536; <=64 frames; <=600 s
normalized cycle. Full envelope scan is bounded by source size and <=64
frames; at most 64 frame decode calls per sample and 4,194,304 frame pixels
per sample. Active+pending encoded copies <=131,072 bytes; one canvas,
one decoded frame and one target raster each <=262,144 bytes; synthesized
still envelope <=65,564 bytes; <=64 fixed-size frame descriptors.
These bounds cover adapter-owned payload, not total process RSS. The pinned
lossless decoder has its own PLAN_BYTES 67,108,864 prefix-table bound and
additional transform/scratch allocations; no new decoder scratch
guarantee or latency promise. The pinned decoder tolerances and internal
limits are not changed. No full-frame sequence cache is created.

The retained fixture uses the same Scene and View.image key, window
replace_image and flush_offscreen path as #36. Hostless image IDs prove
logical instances/geometry only. The real executable uses bounded worker
channels and attempts only a Headless device; full native asset lifetime
and physical presentation remain separate #17/#27/integrated qualification.
See [evidence](../evidence/webp-assets/README.md), replay
`scripts/webp-assets.sh /path/to/verified-Blood-directory`.
