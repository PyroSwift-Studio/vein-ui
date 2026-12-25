# Ticket 76, portable slice: exact backing geometry and frame ownership

This is a source and portable replay qualification of #76 following #75, not a
macOS/Windows per-monitor host qualification. The existing Tree Environment and
presentation authority now carry optional coherent exact full-viewport backing
geometry. No Blood native wire ABI/renderer/patch changed.

- Native compiler/portable FakeShell + OutlineText replay: 276/276 across the
  14 groups in `tests.txt`; focused final version 17/17
  (`final-environment.txt`). The final replay tightens the independent expected
  adjacent edge to 62 instead of nominal-scale 63 and checks finite negative
  device coordinates; the full gate used identical engine code. Exact 1x,
  1.25x, 1.5x, 1.75x, 2x, 2.5x, 3x frame sizes on odd 101×103 logical viewport;
  two windows, independently rounded axis extents, shared edge and inverse
  coordinates, click normalization, zero layout/build/probes on backing-only
  updates; 200% logical font size does cause remeasure/layout.
- Negative controls: raw same-size resize initially failed because old
  geometry stayed usable (`red.txt`); fixed by gating any exact-surface resize
  until a complete host snapshot arrives. Includes invalid dimensions/NaN,
  overflow/over-budget, incoherent aspect and downgrade refusal, in-flight
  old receipt and stale pick/frame, drop/retry, closed lifetime, hidden state,
  pointer cancellation, foreign stamps, and new logical viewport update.
- Legacy Web build from this engine emitted 72 pinned WASM IR shards; all
  seed negative controls and raw protocol/malformed plane controls passed
  (`web-contract.txt`). Private headless Chrome Canvas2D/WebGPU/forced
  Canvas2D fallback parity: six samples per lane (DPR 1/1.25/2 and two
  widths), 18/18 actual browser samples, exact frame planes/text/interior
  pixels and worst color area delta 4.386% below the frozen 6% AA tolerance.
  Actual non-fallback Apple Metal adapter in private browser. Legacy read/
  reorder/action also passes. The first browser attempt was blocked by
  sandbox localhost binding EPERM; exact built artifacts and same local
  test scripts ran successfully with approved private localhost access.
  No claim that this legacy Web path provides exact backing observation;
  its Environment field remains None (#69 owns Web environment).
- `sources.sha256`, `web-sources.sha256`, and `web-artifacts.sha256` pin
  source and generated Web artifacts. `pin.txt` and `web-pin.txt` report
  compiler and toolchain. Actual OS display is not tested: Mac/Windows
  host integration, actual drawable/swapchain and authoritative native
  receipt, real monitor migrations, underlying raster/font cache behavior,
  accessibility, and Windows physical test remain open. No user windows or
  display settings changed, no paid CI or external runtime networking.

Reproduce portable suite using `scripts/environment.sh PIN`; Web legacy with
`WEB_PREVIEW_PARITY=1 scripts/web-preview.sh PIN --vein-tree` or build-only
and approved private localhost command as directed by that script.
