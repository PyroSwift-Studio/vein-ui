# #124 native text extraction — first shared text slice

**Scoped GO**: a renderer-independent CoreText face cache, font metrics and exact uncached advance measurement can be extracted without changing the existing Metal text algorithm. **NO-GO** for production CPU mode or glyph/raster/layout parity from these tests alone.

The optional pinned patch (after existing portable + Mac receipt staging) extracts the face table, retained font LRU, system/custom font resolver, optical size and OpenType feature handling, size quantization, metric query and uncached width measurement into `pkg/ui/mac/native_text.h`. It does not introduce another text layout or duplicate a font resolver. The existing Metal renderer delegates to this context. Its renderer-owned width and shaped-frame caches, width-generation guard, glyph atlas, invalidation and timing trace remain unchanged; field caret/cluster logic still uses its existing path through the shared font resolver. The standalone context is 10,256 bytes before retained CoreText allocations, not a measurement of total process memory.

The patch is not applied by default by any existing build script. The reproducible test uses:

```sh
scripts/mac-native-text.sh /path/to/pinned-blood-0.0.22
```

It verifies the pinned Blood source tree, stages the existing Mac receipt patch, snapshots its exact source and applies the new hash-checked patch. Clang strict syntax check passes. It builds three small test executables: actual old renderer source, patched renderer source (both only call text functions, no created Metal device/queue), and the same native text context without importing/linking Metal. No display window, input, or GPU workloads are created. The standalone executable links AppKit, CoreText, CoreGraphics and their ordinary Foundation/system libraries; no direct Metal framework linkage. This does not make claims about the OS compositor or transitive OS library activity.

### Actual local result

macOS 26.5.2 / build 25F84 / arm64. Old and new renderer outputs are byte-for-byte identical: 354 advance+four-metric rows, 354 actual field-offset rows and one success marker (709 lines). Standalone native context matches all 354 advance/metric rows exactly. Measurements cover system faces 0–6 (regular/medium/semibold/bold/mono/light/tabular), 5 sizes with 1/16pt quantization, ASCII, numeric, CJK, combining, emoji and bidirectional strings, registered Helvetica→Menlo rebind, explicit custom family and system font file, OpenType feature set/clear, empty/invalid size, and 300 distinct font cache keys. These are synthetic text/metric cases, not actual native rendering or cluster interaction acceptance; standalone extraction of field offsets, shaped-frame wrapping/ellipsis and glyph baselines is next.

- Old/new identical complete output SHA-256: `3bcfc71156e5406e381c88dcdcaf24ec1bc46d4a5e5aee5480a4d411bc592819`.
- Standalone output SHA-256: `9acc584e599db665b6aceb3e6cf39c1c422a21be450865c9a95b56e62a015ddf`.
- Staging after existing Mac receipt code avoids changing that patch's exact hash guards. Standard GPU path is not switched. No default mode or product source modified.

Raw stock and native outputs, exact comparison attestations and linkage are recorded here; identical patched output is not duplicated. End marker `NATIVE_TEXT_PARITY_OK`, command exit 0.

Next: move CPU-usable field offsets and shared line-shape/baseline/truncation behavior in another small slice; measure actual rasterized glyph and native geometry parity, then integrate into the existing window host with typed failure and exact frame authority. See [integration plan](../cpu-raster-124/integration-plan.md).
