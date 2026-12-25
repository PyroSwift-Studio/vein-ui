# Browser Stroke and Triangle Planes with Real Renderer Parity (#95)

`patches/blood-v0.0.22-web-spatial.{patch,before.sha256,after.sha256}` extends Vein's staged Web preview (`pkg/ui/web/js/{abi.js,window.js,render.js}`) strictly after `blood-v0.0.22-web-dashboard.patch` to admit Blood's 64-byte `strokes` and `tris` planes over the 10k-record `SpatialViewport` (`#93`).

## Web ABI & Strict Validation (`abi.js`, `window.js`)

- `abi.js` exports:
  - `STROKE` (`ctrl: 0, endW: 16, arc: 32, ink: 40, meta: 48`, 64-byte stride), `TRI` (`a: 0, b: 8, c: 16, inkA: 24, inkB: 32, inkC: 40, meta: 48`, 64-byte stride), `STROKE_KIND = { line: 0, bezier: 1, arc: 2 }`
  - Stroke bitmasks/shifts: `STROKE_CAP_ROUND` (`1`), `STROKE_OVERLAY` (`4`), `STROKE_CAP_DASH` (`16`), `STROKE_BAND_SHIFT` (`8`), `STROKE_BAND_MASK` (`0xff00`)
  - Triangle bitmasks/shifts: `TRI_OVERLAY` (`4`), `TRI_SHARP_AB` (`8`), `TRI_SHARP_BC` (`16`), `TRI_SHARP_CA` (`32`), `TRI_BAND_SHIFT` (`8`), `TRI_BAND_MASK` (`0xff00`)
- `window.js` lifts the unconditional `wantTris || wantStrokes` refusal while still refusing `wantIcons || wantGlyphs || wantImages > 1 || wantSurf || (wantImages && !assetGen)` unconditionally, refusing any asset mixed with `nctrl || nr || nt || ns` (`Unsupported mixed asset layer`), requiring matching plane readback exports when `wantTris > 0` or `wantStrokes > 0`, and validating every plane entry before the compositor runs:
  - `tris`: finite 2D vertices (`a`, `b`, `c`), unit-range finite premultiplied `f16` colors (`inkA`, `inkB`, `inkC`), valid clip index (`cix === NO_CLIP || cix < nc`), flags masked to `TRI_OVERLAY | TRI_SHARP_AB | TRI_SHARP_BC | TRI_SHARP_CA | TRI_BAND_MASK`, and zero reserved `meta` words (`m2 === 0 && m3 === 0`).
  - `strokes`: finite 4 `f32` values at `STROKE.ctrl`, finite `e0`/`e1` with non-negative finite `hw >= 0` and `len >= 0` at `STROKE.endW`, 4 `f16` values `(s0, s1, feather, period)` at `STROKE.arc` with `s0, s1` in `[0, 1]` (allowing negative arc sweeps when `s1 < s0` or via arc sweep angle in `STROKE.ctrl`) and `feather >= 0`, `period >= 0`, unit-range finite premultiplied `f16` `ink`, `cix === NO_CLIP || cix < nc`, `dutyQ8 <= 255`, flags masked to `STROKE_CAP_ROUND | STROKE_OVERLAY | STROKE_CAP_DASH | STROKE_BAND_MASK`, and `kind` equal to `STROKE_KIND.line` (`0`), `STROKE_KIND.bezier` (`1`), or `STROKE_KIND.arc` (`2`) with `e0 >= 0 && e1 === 0`. Malformed or unsupported entries throw before paint or control routing rather than faking output.

## Real Renderer Parity (`render.js`)

- **WebGPU**: Compiles `linux/shaders.wgsl.inc`'s `tri_vs`/`tri_fs` and `stroke_vs`/`stroke_fs` against the exact 64-byte storage bindings (`BINDING.triangles = 8`, `BINDING.strokes = 4`) and interleaves passes in ascending `(overlay, band)` order (`quad`, `tri`, `image`, `stroke`, `icon`, `glyph`) for each base and overlay layer.
- **Canvas 2D**: Renders triangles and strokes in linear-sRGB premultiplied backing space using matching half-float decode and per-pixel coverage formulas (`tri_fs` edge-AA distance with `TRI_SHARP_*`, `stroke_fs` line/bezier/arc SDF with round/square caps, feather, and `period`/`dutyQ8` dashing), clipped with rounded-rect/scissor clips and composited over `bg` using `ensureTriBuckets()`/`ensureStrokeBuckets()` in ascending `(overlay, band)` order regardless of `direct` ordering.

## Qualification Gate & Observed Measurements

- Run standalone with `WEB_PREVIEW_SPATIAL=1 ./scripts/web-preview.sh /path/to/Blood-v0.0.22-pin --vein-tree`, or as part of the full regression suite via `./scripts/web-preview.sh /path/to/Blood-v0.0.22-pin --vein-tree-full`.
- `fixtures/web-tree/spatial-contract.mjs` verifies ABI offsets, Wasm `SpatialViewport` state transitions, bounded frame stats, stale/foreign/uncomposed stamp rejections, and 18 malformed raw binary tri/stroke plane negative rejections.
- `fixtures/web-tree/browser-spatial.mjs` and `spatial-parity.mjs` qualify real Chromium Canvas 2D and non-fallback WebGPU (`isFallbackAdapter=false`) at `1x`, `1.25x`, and `2x` DPR against native headless Metal offscreen readback (`fixtures/web-tree/spatial-oracle.blood.txt`), a sorted (`direct === true`) multi-band (`band 0` and `band 1`) tri/stroke `renderer()` parity check across both Canvas 2D and WebGPU, AX `listbox`/`option` ownership, marker selection, inspector focus/ArrowDown stepping, keyboard zoom, 20 pan/zoom gestures (`p95 <= 200 ms`), Wasm linear memory (`<= 256 MiB`, growth `<= 16 MiB`), zero idle redraws, and WebGPU `device.destroy()` / Canvas `pagehide` retirement.
- Does not claim physical monitor scanout (`physicalScanout: false`), Safari/Firefox coverage, OS-level AT speech output, or `#94` concave route hit-testing (`engine/spatial_pick.blood` is separate).
