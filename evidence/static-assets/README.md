# Static asset tracer evidence (#34)

- Baseline: integration commit 2b9a2bd44fa4cbf73a085767aea1bec1e215b592.
- Source/toolchain pin: exact verified release archive and Git source
  0d07ddcf89721ce27cff19f8a346029fc0f28937; arm64 macOS 26.5.2.
- **Red:** red-test.blood.txt ran against upstream svg.render without the
  strict wrapper. The broken XML suffix after a painted rectangle returned a
  successful surface; native test executed and failed its assertion (red.log).
- **Green:** strict bounded rect subset and existing Blood image/SVG raster
  pipelines. Final native-compiled portable tests include all-pixel 1x/2x CPU
  PNG & SVG oracles, malformed/rejected assets and bounded cache; hostless
  Window emitted-image/geometry placeholder/replacement/unmount; source,
  owner, device and extent stamp rejection; exact pinned LeaseTracker retire
  and completion. Hostless Window output is not GPU pixels.
- **Real offscreen:** after a failed headless open in the native test runner
  (offscreen-test-attempt.log), a standalone native executable linked the
  platform host frameworks, but Headless Window.open returned closed. This
  is the observed API result, not an established reason (GPU, permissions,
  device policy or other host failure). Final gate returns 10 to preserve
  this blocker; no foreground, permission changes, display capture or
  fabricated pixel results. Native pixel/readback behavior remains unrun.
- The package adds no native dependency or renderer. PNG has the constrained
  SDR contract and SVG only the simple rectangle authoring subset. Wider
  SVG completion reporting and real native ownership/display proof are not
  claimed. See docs/static-assets-contract.md.

Run the gate against the pinned archive + source with scripts/static-assets.sh.
