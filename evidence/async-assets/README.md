# Async asset handoff evidence (#35)

- Integration baseline 5be78f9a367bf2055ff27c8f9c76f36efe94477f
  (merged #34 content); native arm64 Mac, macOS 26.5.2, exact verified
  Blood 0.0.22 archive and source 0d07ddcf89721ce27cff19f8a346029fc0f28937.
- Red: first missing public handoff seam refused compilation, then
  failed arity for the missing live-stamp parameter. In an isolated copy,
  disabling only the latest-ticket gate made 2 of 6 native-compiled
  behavioral tests fail (saturation and rejected replacement); original
  code was not changed. See red.txt, red-live.txt, negative-stale.txt.
- Green: 6/6 handoff tests, 9/9 #34 static tests, 14/14 original identity
  tests. Actual native compiled worker harness: 40 original 256×256
  SVG preparations (16 solid rectangles) and 40 fixed-clock retained
  Space actions, each dispatched to a worker with thread ID verified
  unequal to the host; 20 stale running outputs dropped, 40 pending
  supersessions/cancellations, 2 active+pending reservations peak.
  Each odd result was used in the hostless retained image consumer
  (synthetic image ID), never as a native GPU texture. Each even
  iteration superseded while the original job was reserved; completion
  might already have been queued when input ran. This is a demonstration
  of off-host CPU work and independent input, not a physical concurrency
  or responsiveness qualification.
- Native fixture timing (nearest-rank, N=40): preparation p95 90,125 ns,
  p99 225,791 ns; logical host input/step p95 5,291 ns, p99 27,583 ns.
  The timer excludes dispatch, channel wait, upload and display; no
  claim of GPU or physical input-to-photon times. Observed encoded
  payload reservations peak 1,976 B, result bytes peak 262,144 B.
  Child process max RSS 16,056,320 bytes (wait4 macOS, includes runtime,
  fixture and attempted Headless host; no allocation leak proof inferred
  from this one high-water measurement). Per-consumer bounded ownership
  and cancellation/retirement are proved by exact public seam tests.
- Actual Headless native Window.open returned closed, exit 10.
  There were no GPU pixels, actual GPU completion or native displayed
  receipts. All successful RenderQueue/LeaseTracker and displayed
  receipt checks are synthetic on the real pinned implementation;
  no device/permission changes, visible window, or paid CI. Actual
  native event-loop wake integration, physical latency and native
  resource recovery stay with #16/#17/#27 and integrated qualification.
- Final gate: `scripts/async-assets.sh /path/to/verified/pin`; hash
  checks all staged asset and async fixture source files against the
  worktree. Expected result here is 10 (blocked Headless lane), not
  an all-lanes pass.
