# Browser Stroke and Triangle Planes with Real Renderer Parity (#95)

`patches/blood-v0.0.22-web-spatial.{patch,before.sha256,after.sha256}` extends Vein's staged Web preview (`pkg/ui/web/js/{abi.js,window.js,render.js}`) strictly after `blood-v0.0.22-web-dashboard.patch` to admit Blood's 64-byte `strokes` and `tris` planes over the 10k-record `SpatialViewport` (`#93`).

## Web ABI & Strict Validation (`abi.js`, `window.js`)

- `abi.js` defines `STROKE` (`ctrl: 0, endW: 16, arc: 32, ink: 40, meta: 48`, 64-byte stride), `TRI` (`a: 0, b: 8, c: 16, inkA: 24, inkB: 32, inkC: 40, meta: 48`, 64-byte stride), `STROKE_KIND`, cap/dash/sharp-edge masks (`STROKE_CAP_ROUND`, `STROKE_CAP_DASH`, `STROKE_JOIN_ROUND`, `STROKE_KIND_SHIFT`, `TRI_SHARP_*`), `STROKE_OVERLAY`, and `BAND_MASK` / `OVERLAY_FLAG`.
- `window.js` lifts the unconditional `wantTris || wantStrokes` refusal and strictly validates both planes before passing frames to the compositor:
  - Mixed raster/vector (`wantImages || wantIcons || wantGlyphs` with `wantTris || wantStrokes`) or non-zero `nt`/`ns` without matching backing `read_surface_tris`/`read_surface_strokes` exports fail explicitly.
  - `tris`: requires finite 2D coordinates, finite non-NaN/non-Inf premultiplied half-float `f16` colors, valid `clip` index (`NO_CLIP` or `< nclip`), and valid flag bits (rejecting unmasked reserved bits).
  - `strokes`: requires finite coordinates, `w >= 0` (width >= 0), valid `STROKE_KIND` (`line`, `quad`, `arc`), finite unit tangent directions `(s0x, s0y)` and `(s1x, s1y)` for `line`/`quad`, `feather >= 0`, `arc.end >= arc.start` & `length >= 0` for `arc`, finite premultiplied `f16` color, `dashPeriod >= 0`, `dashDuty <= 255`, and valid `clip`/flag bits. Malformed or unsupported entries throw before paint or control routing rather than faking output.

## Real Renderer Parity (`render.js`)

- **WebGPU**: Compiles `linux/shaders.wgsl.inc`'s `tri_vs`/`tri_fs` and `stroke_vs`/`stroke_fs` against the exact 64-byte storage bindings (`BINDING.triangles = 8`, `BINDING.strokes = 4`) and interleaves passes in ascending `(overlay, band)` order (`quad`, `tri`, `image`, `stroke`, `icon`, `glyph`) for each base and overlay layer.
- **Canvas 2D**: Renders triangles and strokes in linear-sRGB premultiplied backing space using matching half-float decode (`f16ToF32`) and per-pixel coverage formulas (`tri_fs` edge-AA distance with `TRI_SHARP_*`, `stroke_fs` line/quadratic-bezier/arc SDF with round/square caps, join/feather, and `dashPeriod`/`dashDuty`), clipped with exact rounded-rect/scissor clips and composited over `bg` in ascending `(overlay, band)` order.

## Qualification Gate & Observed Measurements

- Run standalone with `WEB_PREVIEW_SPATIAL=1 ./scripts/web-preview.sh /path/to/Blood-v0.0.22-pin --vein-tree`, or as part of the full regression suite via `./scripts/web-preview.sh /path/to/Blood-v0.0.22-pin --vein-tree-full`.
- `fixtures/web-tree/spatial-contract.mjs` verifies ABI offsets, Wasm `SpatialViewport` state transitions, bounded frame stats, stale/foreign/uncomposed stamp rejections, and 18 malformed raw binary tri/stroke plane negative rejections.
- `fixtures/web-tree/browser-spatial.mjs` and `spatial-parity.mjs` qualify real Chromium Canvas 2D and non-fallback WebGPU (`isFallbackAdapter=false`) at `1x`, `1.25x`, and `2x` DPR against native headless Metal offscreen readback (`fixtures/web-tree/spatial-oracle.blood.txt`), plus AX `listbox`/`option` ownership, marker selection, inspector focus/ArrowDown stepping, keyboard zoom, 20 pan/zoom gestures (`p95 <= 200 ms`), Wasm linear memory (`<= 256 MiB`, growth `<= 16 MiB`), zero idle redraws, and WebGPU `device.destroy()` / Canvas `pagehide` retirement.
- Does not claim physical monitor scanout (`physicalScanout: false`), Safari/Firefox coverage, OS-level AT speech output, or `#94` concave route hit-testing (`engine/spatial_pick.blood` is separate).
