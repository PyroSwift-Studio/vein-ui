# Ticket 70: actual browser asset qualification

Pinned Blood v0.0.22, staged pure Blood codec packages and the already
qualified GIF accessor patch. Zero-import linked Wasm, 116 IR shards with
seed verification and ten negatives. Frozen source/artifact SHA256 receipts
are included. No new external dependency, user browser, paid CI, remote
network, OS capture, or physical scanout claim.

Actual private Chrome **Canvas2D and WebGPU** each passed 18 literal pixel
samples (36 total): PNG straight alpha, strict rectangle SVG, GIF poster /
restore / loop, APNG OVER / SOURCE / PREVIOUS, animated WebP lossless alpha,
typed SVG TranslateX poster/midpoint/final, hidden resume, reduced poster,
normal resume, latest source generation. Every sampled alpha and every
nontransparent RGB channel matched the literal oracle within 2 LSB. Exact
CPU RGBA also matched. Readback is synchronous browser composition via the
actual renderer and a disposable canvas, not physical presentation. GPU
adapter reported `metal-3` and `isFallbackAdapter=false`; no GPU validation
errors. The shader is the pinned native image shader, not a CPU emulation.

Both lanes passed malformed/unsupported and oversized source/extent, stale
pending replacement, removal, closed handle, finite and static idle controls.
32 repeated same-extent source replacements produced no further Wasm linear
memory growth after warm-up (2,949,120 bytes in both lanes; 117 calls in each
fixture). This is process-independent linear-memory evidence, not total RSS
or a proof of real-time worst-case decode cost. The node contract exercises
positive 256x256 ceiling (all 65,536 RGBA texels), real memory.grow, foreign epoch, old generation, wrong output extent, pending
presentation mutation refusal, dropped receipt, recovery and post-close
refusal. Four actual same-count image-plane mutations (slot, overlay flag,
NaN rect, NaN tint) retired the loader before composition. Original #65 raw
ABI negative suite, real pointer and semantic reorder/idle/close passed.
Original #66 actual three-lane matrix passed all 18 samples; worst solid
color coverage delta remains 4.386%, less than frozen 6% AA tolerance.
Native identity gate: 22/22 and seven expected compiler refusals.

Preserved first compiler refusal repaired explicit Vec type and private
cross-file method invocation. The first GPU readback test incorrectly waited
until a later RAF and observed an expired/uninitialized swapchain image;
that failing receipt is retained. The final test reads the submitted image
synchronously within the compositor callback, as the existing renderer's
banded composition does. Actual GPU and Canvas2D samples then passed; device
metadata and all raw results are preserved. All private Chrome child
processes and loopback servers terminated under the fixture's `finally`.

Scope: one base-layer raster slot, full UV/unit tint, no general mixed
text/control/overlay/banded frame; unsupported planes fail closed. Synchronous
bounded CPU preparation on Wasm, no worker-thread latency evidence. Typed
SVG motion is a single fixed track qualification, not generic animation XML,
video, WebAudio, network media, GPU fence or physical monitor proof. See the
[host contract](../../docs/web-asset-host.md) for the exact lifecycle and limits.

## Independent review recheck

Two actual-Wasm monotonic policy regressions were reproduced before repair:
older-than-asset-clock policy reported true despite refusal, and replacing the
source after a future policy event allowed an older policy through. The exact
red receipts and original source/artifact hashes are in `policy-recheck/`.
The repaired fixture propagates the shared clock's bool, and source reset
preserves its latest accepted host time while resetting elapsed time. No
separate asset clock stamp is introduced. The actual contract now proves
refusal without changing hidden state/deadline, valid resume, replacement
poster and midpoint timing, and no early deadline if the Scene lags. Both
actual Canvas2D and WebGPU 18-sample asset lanes reran on the final 1,851,859-byte
Wasm and matched their original observations (zero GPU errors, stable linear
memory); the root manifests are for the repaired candidate. The pre-review
commit retains the original full evidence unchanged.

Original #65 real pointer/semantic and #66 18-sample three-lane parity also
reran on the repaired Wasm: maximum area delta 4.386%, exact prior planes
and text ink.
