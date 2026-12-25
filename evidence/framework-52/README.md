# Framework #52 portable evidence

Exact staged Blood v0.0.22 release and source pin with constraint-flow then
anchor patches. Run `scripts/anchored-overlays.sh` locally on the pinned Mac.
The final positive run is 117 distinct cases: 7 overlay, 20 flow, 22 identity,
7 original Blood kit overlay, 6 original tabs, 37 original slab layout,
18 original memo layout. 43 more distinct original asset tests passed.
Identity rerun 22/22; all 7 negative files independently refused compilation
as expected. The source manifest verifies the exact tested source and staged
patches. The asset run is test-only (fresh verified pin/patches, no native
worker, host or Headless GPU invocation).

Captured red tests are retained: missing declaration/projection seam, an
invisible scoped Escape that would have escaped into a base binding, real
child-width remeasurement failure before the bounded fix, fully rounded
corner hidden-anchor failure prior to the rounded visibility guard, and
missing typed semantic parent query.

The portable receipt tests use FakeShell and synthetic receipts, not native
presentation, hardware acceleration, physical pointer/keyboard, IME
qualification or screen-reader evidence. Instant stationary placement does
at most one additional layout pass; active motion uses safe clipping instead.
