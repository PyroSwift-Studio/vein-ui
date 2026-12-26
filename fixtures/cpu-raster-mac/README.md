# Native retained-packet CPU raster tracer (macOS)

This is the first opt-in feasibility slice for [#124](https://github.com/pyro-swift/vein-ui/issues/124), not a production renderer. No engine, NKTM, or default backend changes.

```sh
scripts/mac-cpu-raster.sh /path/to/pinned-blood-0.0.22
scripts/mac-cpu-raster.sh /path/to/pinned-blood-0.0.22 --confirm-owned-window
```

The directory contains the exact macOS arm64 Blood release archive and its pinned source checkout. The second command deliberately opens and closes one isolated native fixture window on a 2x display. Do not use it as a background GPU or product benchmark.

## Boundary and scope

The ordinary Vein Tree, node identity, layout, retained state and frame invalidation use the existing Blood `ui.engine.Backend` interface. Its fixture backend calls `FrameBuffers.ensure_for` and `encode_gpu`, preserves the actual encoded text-byte source, and hands the existing typed ABI slices to the CPU adapter. It does not translate widgets, consume lossy Projected paint, or create a second layout/semantic tree. Geometry uses the ordinary Tree and the environment backing scale. Native C/Objective-C code validates the entire supported packet before allocating and swapping a bitmap.

The supported subset is deliberately narrow: plain rectangular solid quads, rectangular clips, full undashed straight strokes, and fixed regular system-font single-line text. A fresh transparent-clear linear-sRGB premultiplied RGBA bitmap is drawn with Core Graphics; text uses native Core Text, with approximate fixed label origin/metrics (not a claim of GPU glyph-identical output). Base/overlay and draw bands are honored for these lanes. Rounded corners, borders, shadows, unfamiliar quad kinds, rounded clips, curved/dashed/partial strokes, wrapped/trimmed/shifted/nonregular or overflowing text, images/icons/glyph/triangle packets are refused rather than partly drawn. This is not a general packet safety parser for untrusted bytes; its input is the pinned trusted encoder. Unsupported or allocation-failed frames retain the prior accepted bitmap. Feature and affine-transform expansion require their own oracle cases.

Two backing resolutions are tested: 960x680 logical at 1x in a private bitmap and 1920x1360 actual native backing at 2x. The NSView draw callback must report visible, screen-context drawing and exact dimensions. The fixture checks independent alpha-blend and transparent premultiplied pixels, a cyan chart segment, and rendered white text ink at each scale. It checks no repeated commits/paints while idle, and exact 12 retained commits/draws during the timed 1 Hz lane. An overflowing line and a rounded-quad plus button frame are negative tests: admitted by Tree, refused by native adapter, prior bitmap hash and draw count unchanged; no display-current authority or Tree control becomes valid.

An AppKit draw callback is evidence that the native screen draw path executed, **not** presentation-completion proof. The fixture never issues a presented/displayed receipt, cannot confer control eligibility and has no native input adapter. It ignores mouse events and is never a product UI. Compositing through WindowServer may still use the GPU; CPU refers to offscreen app-process rasterization, not the entire display stack. Native production shipping requires measurement/shape parity with the actual text backend, authoritative presentation receipts, accessibility, input/IME, resize/DPI/display changes and supported-feature fallback policy. Do not auto-switch an application’s renderer on the strength of this fixture.

## Follow-up sequence

1. Extract a stable retained packet acceptance/renderer interface, backed by independent bitmap oracle and differential fixtures for clips, blending, layer ordering and text metrics; reject unsupported before any visible commit.
2. Use a bounded, reusable backing-store lifetime, measure retained memory and transient allocation/COW separately, and add actual OS presentation evidence without weakening Tree receipt authority.
3. Add platform-native CPU surfaces (Win32 DIB/GDI and XCB CPU bitmap or Wayland shm where appropriate), independent cross-platform text/geometry parity and native input/AX/IME, not duplicate widget layout.
4. Compare exact local app workloads, no user-data sampling: idle/live/minimized/close, full-process CPU, resident and physical/private memory, p95 frame age and latency, 1x/2x/mixed DPI. Hardware and renderer scope remain explicit.
