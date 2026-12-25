# #38 portable animated WebP sequence verification

Original image fixtures: flat red, green, blue and transparent pixels
authored locally using Pillow, encoded by cwebp 1.6.0 (-lossless except the
mixed fixture's green frame: -q 100 -alpha_q 100), muxed with webpmux
1.6.0. The 4x2 lossless/mixed sequences have frames red 4x2 at (0,0),
half-alpha green 2x2 at (2,0) with blend + background disposal, blue 2x2
at (0,0) with replacement, transparent 2x2 at (0,0) with replacement.
Encoded delays 0/30/40/50 ms, loop count 2, nontransparent background hint.
The second sequence uses lossy VP8+ALPH for green; other frames are VP8L.
The 2x4 partial-alpha sequence has 25%-alpha red and 50%-alpha green at
(0,2), blending over the prior sampled frame, 20/30 ms, infinite loop.
No externally sourced content. Binary source fixtures are embedded as
literal bytes in the Blood fixture; reference.py confirms byte equality.

Independent reference: Pillow 11.3.0, libwebp 1.5.0's animated decoder,
full RGBA canvases and actual raw durations in oracle.txt. The immutable
expected arrays in the tests originate from this output. Comparison:
RGB per-component <=3 LSB for blended/lossy pixels, exact alpha;
unblended lossless reference colors and cleared pixels exact. Explicit
product policy clamps 0ms to 20ms, so normalized sample boundaries are
not the raw libwebp timestamps. The independent decoder confirms the
transparent canvas/disposal despite opaque ANIM background hint.

Pinned Blood v0.0.22 source 0d07ddc with the same staged GIF accessors as
#36; no additional codec dependencies. TDD red is preserved in red.txt:
sample_webp absent. Fresh pinned test run exercises 9 static, 14 identity,
6 asynchronous, 7 GIF and 7 WebP = 43 tests. Portable tests verify actual
pixels from animation frames, finite/infinite loop+seek, malformed late
entropy + container, strict encoded/canvas/cycle/frame bounds, unsupported
input, same active slot cancellation/stale results, retained geometry and
hidden/reduced-motion/restart. No other code or scene authority added.

Replay: `scripts/webp-assets.sh <verified-Blood-dir>` (arm64 Mac, no
network). Optional independent oracle replay:
`python3 evidence/webp-assets/reference.py` on a machine with the observed
Pillow/libwebp versions. Evidence hash list binds gate source and original
binary fixture bytes. No physical display claim and no paid CI.

Fresh exact-source replay: 43/43 test cases passed, no skips/refusals.
Native executable built and ran six timed samples on an actual separate
CPU worker thread, including the loop and finite end. Native Headless
Window.open returned closed (exit 10): offscreen GPU and picture readback
remain BLOCKED, not passed. See native-run.txt for bounded-fixture process
high-water RSS (not a production or total allocation guarantee).
