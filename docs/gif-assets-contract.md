# Portable GIF animation and common asset time (#36)

An optional extension of the existing `vein_assets` package and #35
single-owner handoff. No new scene, decoder, renderer, worker pool,
resource authority, or presentation receipt.

## Dependency honesty

The exact Blood v0.0.22 release/source pin documents `GifReader.frame`
and `GifReader.loop_count`, but their sealed fields cannot actually be read
from another package. The initial compile failed with `sealed_field_read`.
The versioned `patches/blood-v0.0.22-gif-accessors.blood` adds two read-only
functions in the **staged** image package: a nearest-resampled owned raster
of the current composited frame, and copied loop metadata. No decoder or
compositor logic changes. `scripts/stage-gif-accessors.sh` refuses an
unexpected original file digest, appends only to the isolated stage, and
records original, patch and patched-file hashes. The verified compiler,
release archive and Git tree remain unchanged. All asset gate scripts apply
this patch because the optional image package now reaches the GIF worker.
This is a pinned source plus explicit accessor patch, **not** proof of a
stock-release external GIF consumer. Upstream must publish the equivalent
accessors before the patch can be removed.

## Clock, loop policy, and worker publication

`AnimationClock` is an asset-time mapping of the **existing host monotonic
tick**, not a new OS timer or scheduler. It accumulates elapsed time only
while visible, playing and not reduced-motion; policy transitions advance
the old policy first. A hidden asset produces no request and no deadline.
Explicit pause freezes the current elapsed position. Reduced motion selects
a time-zero stable poster and freezes elapsed position; leaving reduced
motion resumes the pre-change position. Restart resets elapsed position,
including when paused. Backward timestamps are rejected without mutating
the clock. `FrameSample` is the common immutable RGBA8 frame plus its
elapsed-time start and optional next elapsed boundary; timed format adapters
can use the same clock and sample receipt.

On each host boundary, convert the asset's accepted `next_ns` through
`clock.deadline(now, next_ns)`, then wait for the earlier of it and
`Scene.next_deadline_ns()` (or immediate `Scene.wants_frame_now()`).
Do not request a new sample on every UI tick. Initial mount, explicit
restart, resume, changed source/device/extent, and reduced-poster transition
request one sample at `clock.sample_at(now)` if visible. Cancel the existing
handoff on hide, pause, motion-policy change, restart or remove; the host
issues a fresh ticket if it needs a new sample. Do not poll an occupied
slot: worker completion is the wake edge and the latest pending ticket
coalesces backlog. Every taken job must be drained exactly once as in #35.
On fatal decode failure, show the same-key typed placeholder, stop
scheduling until a new request/restart. On accepted finite completion
(`next_ns == None`) retain the final frame; no more animation deadline.
Render/submit only an eligible accepted frame, and no frame work on an
unchanged idle pose. All submission/completion/display distinctions from
#35 remain; preparation cannot mint a GPU or display receipt.

`Handoff.request_gif(stamp, bytes, elapsed_ns)` enters the **same** one
active and one coalescing pending slot. The CPU worker still calls
`prepare_job`; the host uses `finish_sample(live_stamp, completion)` to
receive immutable pixels and timing (legacy `finish` is the static-only
convenience projection). A cancelled/superseded/foreign/stale ticket cannot
publish pixels or free a foreign active slot. No GIF-specific upload queue,
frame cache or native resource table.

## GIF subset and bounded work

Blood's `gif_open/gif_next` performs the actual LZW decode, transparency,
disposal/background/previous and clipping of later frame rectangles. First
frame geometry is limited by the upstream probe. The adapter accepts the
same assumed SDR/sRGB lane as static assets. This is not a general GIF
conformance certificate; upstream parser tolerances (including ignored
extensions, disposal-0 inheritance and permissive trailing/LZW handling)
are unchanged. Recognized malformed later frames fail typed and do not
publish a partial composite.

* Delay = max(20 ms, encoded centiseconds converted to milliseconds).
  This is a deliberate zero/short-delay product policy, not a spec claim.
  Boundaries are half-open; equality selects the following frame.
* No NETSCAPE extension means one play; count 0 means infinite; positive n
  means n repetitions **after** the initial play. At finite end retain the
  final composited frame. On loop restart, open a clean reader/canvas.
* For each requested elapsed time, replay only the required sequential
  history, using a single iterator/canvas and saved affected region. If
  elapsed crosses the trailer, reduce by cycle duration and replay once
  from clean state (finite end uses the retained last frame). This
  intentionally favors a small bounded random-access implementation over
  a long-lived worker cursor; it can re-decode earlier frames. It never
  predecodes or caches all frames, nor skips disposal when the host drops
  output. Optimize incremental decoding only from actual workload evidence.
* Encoded <=65,536 bytes, canvas/target sides <=256, upstream per-frame
  pixel cap <=65,536, block cap 256, maximum 64 accepted frames per cycle,
  cycle duration <=600 seconds. The frame-count check may decode one
  additional frame before rejecting. At most two traversal passes (<=128
  accepted decoded frames per sample), even when elapsed spans billions
  of loops. These are operation/cycle bounds, not guaranteed wall latency.
* During one preparation, encoded active+pending payload <=131,072 bytes,
  one canvas <=262,144, saved region <=262,144, indices <=65,536,
  compressed payload <=65,536, single output <=262,144: conservatively
  <=1,048,576 payload bytes across the active/pending handoff and decoder,
  before allocator overhead/capacity, decoder stack/scratch, caller-owned
  original bytes, and native resource staging. A new pass drops its
  previous reader before allocating another. No additional retained frame
  cache is populated. As before the consumer uploads/drops output
  immediately; app-wide memory and native lifetime are separate #17 work.

## Retained integration and evidence

The hostless fixture drives the exact same existing Scene/key/rectangle and
View.image node for consecutive prepared frames; synthetic IDs only prove
logical image instances, not rendered pixels. Check scene demand when
loading, after updates and cancellation/removal. Upstream exact fence and
synthetic presentation controls remain covered by the #34/#35 tests.
The real executable uses one actual scoped CPU worker with capacity-one
channels and checks the different thread, then attempts only the native
Headless device. The offscreen oracle uses the same existing retained node
and Window.replace_image/flush_offscreen/read_pixels. Red, green, blue,
red-after-loop agree within <=2 LSB for opaque interior BGRA, exact alpha.
Unmounting and flush precede release. No foreground window or actual
display receipt. The current Mac returned closed on Headless open
(status 10); the native pixel/lease lane remains blocked, not passed.

See [evidence](../evidence/gif-assets/README.md) and replay
`scripts/gif-assets.sh /path/to/verified-Blood-directory`.
