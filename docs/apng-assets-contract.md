# Portable animated PNG (#37)

This is the same optional `vein_assets` package, `FrameSample`,
`AnimationClock`, `Handoff` and retained consumer as #34–36. APNG is
not passed off as a still PNG. The pinned Blood v0.0.22 image package
has no APNG frame iterator, so the narrow adapter validates APNG
container metadata and repackages each frame's compressed bytes as
a temporary ordinary PNG. It delegates all DEFLATE, PNG filtering
and RGB/RGBA expansion to the exact pinned Blood `image.decode`.
No added codec, native dependency, upstream source change, second
scheduler, renderer or resource lifetime authority. The pre-existing
staged GIF accessor patch is still required for the shared dispatcher.

## Accepted format and failure

Based on [PNG third edition](https://www.w3.org/TR/2025/REC-png-3-20250624/),
the accepted subset is the same non-interlaced 8-bit RGB/RGBA,
assumed SDR/sRGB, no other ancillary chunks as the strict static PNG
adapter. This is deliberately not general APNG conformance or a
color-managed compositor. Straight RGBA8 source-over uses encoded
sample values, rounded to nearest integer, with exact alpha endpoints.

Validate signature, all chunk lengths and CRCs, exact IEND, single
first IHDR, single acTL before IDAT, positive declared frame count,
continuous zero-based fcTL/fdAT sequence numbers, exactly declared
frame count, nonempty frame-data spans, contiguous IDAT, disposal and
blend codes and bounded rectangles. Each frame is reconstructed from
its original compressed stream (including split IDAT/fdAT); no
alternate decoder. PNG 3 permits unused IDAT bytes after the zlib
checksum; the pinned decoder's stream behavior is unchanged.

When fcTL occurs before IDAT, the first frame covers the full canvas
at origin and uses the ordinary image data. Otherwise, validate/decode
the separate ordinary default image, drop it, and start the animation
from transparent black; the ordinary PNG's pixels never seed it.
Malformed structure anywhere fails immediately; compressed-image
failure within the requested sequential history returns typed failure
without delivering partial pixels. Later compressed-image corruption
may not be detected until the requested time reaches it. Static PNG
does not become an animated sample, nor does the static adapter accept
APNG. On failure host clears the same-key image in favor of the
stable placeholder and stops scheduling per #36 contract.

SOURCE replaces all RGBA samples, including transparency. OVER uses
straight alpha and restores opacity correctly over transparent or
opaque destination. NONE retains the composite; BACKGROUND clears
the frame rectangle to transparent black; PREVIOUS restores the
pre-frame canvas. For a non-output PREVIOUS frame its net state
change is mathematically identity; still decode the frame to detect
failure, but avoid allocating/restoring a saved canvas. For the first
frame PREVIOUS is equivalent to BACKGROUND (initial canvas clear).
The selected frame is captured before disposal.

## Clock

`request_apng(stamp, bytes, elapsed_ns)` uses the exact existing
bounded ticket/worker/sample publication seam. Device, generation,
source, owner and extent are revalidated by `finish_sample`. No new
slot, frame cache, timer or presentation receipt.

Delays are rational seconds; when denominator is zero use 100;
when numerator is zero choose a 20 ms product policy (not a format
requirement). Positive delays never round individually. The product
of all denominators is used as a common denominator, calculated via
existing `std.bigint.BigInt`, then exact cycle and frame offsets are
computed in scaled nanoseconds. Only exposed integer host boundaries
are rounded **up**. This prevents rounding drift across many cycles.
Half-open rational intervals select the next frame exactly at its
first eligible integer timestamp. APNG num_plays 0 = infinite;
positive n = n total plays (unlike GIF's repeat count). At finite end
retain the last composite and clear its deadline.

Use the common host tick/AnimationClock, as in #36: hidden means no
request/deadline; explicit pause/reduced motion freezes logical time;
reduced motion selects animation time zero, not the unrelated default
PNG. Restart and loop begin from clear canvas. Reissue only when
needed, cancel and drain exactly once on change, hide and removal.
Output skipping is allowed, but decode and apply all preceding
persistent operations. No accumulating rounded cycle times.

## Limits

* Encoded <=65,536 bytes, canvas/target sides <=256, <=256 input
  chunks, <=64 frames, <=600 seconds one cycle, upstream exact row
  byte and pixel caps. Full metadata is checked once, with at most
  64 frame decodes plus the optional default-image validation decode
  per sample (never loops proportional to elapsed). Inflation block
  limit is upstream's bounded expected-row-bytes plus chunk cap.
* The denominator product is at most 1024 bits (64 16-bit factors),
  and scaled elapsed/offset arithmetic at most roughly 1088 bits.
  The parser retains only bounded frame descriptors, not decoded
  rasters. Work and memory are algorithmically capped, not a measured
  allocator quota or guaranteed UI latency.
* Encoded active/pending <=131,072 bytes, temporary compressed
  payload and temporary PNG each <=65,581 bytes, one canvas,
  one decoded raster and one resampled output each <=262,144 bytes.
  Conservatively <1.1 MiB of those named payloads; additional bounded
  metadata/timing, upstream decode scratch, Vec capacity/allocator,
  original caller bytes and native staging are not included.
  The consumer must immediately upload/drop the returned sample.
  No other retained frame/cache or application-wide memory claim.

## Evidence lanes

The fixture writer creates deterministic compressed input and valid
CRCs using Python standard-library zlib. Tests assert hand-derived
literal RGBA, fractional timing at boundary neighbors, loop/seek,
PREVIOUS/BACKGROUND/SOURCE/OVER, alpha, missing/extra and malformed
frame metadata, data corruption and budgets. The existing single
retained view and exact synthetic RenderQueue/lease/presentation
controls establish logical behavior only. The executable runs an
actual scoped CPU worker and attempts the same native Headless
Window.replace_image/flush_offscreen/read_pixels route used by #36.
The offscreen opaque interior BGRA oracle is <=2 LSB per channel and
exact alpha. No foreground or physical display receipt. See the
[evidence replay](../evidence/apng-assets/README.md).
