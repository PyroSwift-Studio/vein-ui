# #124 independent review corrections

Original packet tracer evidence is preserved at `6e33066`. The correction changes only the isolated fixture: clear the premultiplied backing to transparent, not opaque black; independently validate clear pixels and translucent red over transparent plus existing blue/red composite; refuse a single-line text packet that exceeds the measured line width (GPU's ellipsis is not implemented), before bitmap allocation or mutation. The overflowing line (native CoreText measure 293.744pt, available 20pt) and rounded/button packet both preserve the previous bitmap and draw/authority state.

Final exact native output: 28 quads, 78 text, 59 strokes; clear/alpha/chart pixels at 1x/2x and text ink 179/716 pass; all 13 callbacks have screen context, are visible and backing 1920×1360. 12 live draws, idle phases zero draws. Binary SHA-256 `3f13c00c8341890b5d197b74c13f5a966a2ae08e2e8ba9d3d6793d2cdce2be8b`. Build and native exit 0.

| Phase | Wall seconds | Self CPU % one core | RSS MiB endpoints | Physical footprint MiB endpoints |
|---|---:|---:|---:|---:|
| idle | 6.001236 | 0.01448 | 112.438→112.312 | 57.282→57.157 |
| live | 12.117070 | 1.40731 | 112.312→102.797 | 57.157→212.641 |
| idle after hash | 6.000368 | 0.00700 | 112.734→112.734 | 222.579→56.173 |

These are snapshots, not peaks/p95. No production renderer, authoritative receipt, glyph parity, whole-system CPU, or actual NKTM gate claimed. Actual screen callback is not display receipt. This remains the isolated fixture only. See original evidence for measurement method and the [integration plan](../cpu-raster-124/integration-plan.md) for future work.
