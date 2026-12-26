# #124 shared CoreText line/frame layout

**Scoped GO**: share existing native line construction, truncation, wrapping and baseline placement. This is not GPU glyph-atlas pixel equivalence, native input/display authority, or a production CPU-renderer mode.

The optional pinned layout patch follows the existing text context and caret-offset patches. It moves `single_line_origin` and the precise cap-optical-center correction, wrap eligibility (height >2.2× point size unless cap-trimmed), ellipsis eligibility (not self-clipped, width >20pt and measured overflow >1pt), CoreText line/ellipsis construction, paragraph line-height/backing frame construction and wrapped-line origins into `native_text_layout.h`. The GPU renderer uses these same helpers. Its existing label/truncation and frame caches, texture atlas, codepoint/mono fast path, clip/motion/feather coverage, font identity and test/trace counts are not replaced. No standard staging path changes.

Run:

```sh
scripts/mac-native-text-layout.sh /path/to/pinned-blood-0.0.22
```

The script stages the exact previous patches, generates a test-only stock oracle directly from the hash-checked original inline wrap/origin statements (only instrumentation and return/cleanup adapted), applies the new hash-verified patch, and compiles both production and UI_METAL_TEST syntax using strict flags. It builds and runs three programs: pre-layout-extraction renderer, patched renderer and standalone CoreText+CoreGraphics. The first two call actual old/new cached label and ellipsis functions; the old wrap/origin test uses the extracted stock statements because the original inlined frame emission itself requires GPU glyph textures. All use actual CoreText shaped lines, report line ranges, glyph IDs and scaled positions, and draw those same lines into premultiplied CoreGraphics bitmaps. No Metal device, queue, GPU texture samples or window are created; independent binary has no direct Metal framework linkage.

**Actual macOS 26.5.2 arm64:** 125 lines byte-for-byte identical in all three programs, 24 CPU bitmap draws (12 cases at 1x and 2x, 320×180/640×360). Cases cover normal text, cap optical centering, English/CJK/RTL ellipsis, scroll clipping and 20pt no-ellipsis boundaries, wrapped English/CJK/RTL/emoji/combining text, and regular/medium/mono. Actual line-range, glyph-ID/position and pixel hash/ink results match; all 24 bitmaps have visible nonzero ink and all selected overflow/boundary cases take expected truncation path. The bitmaps prove **common shaped-line CPU raster output**; they do not compare against GPU atlas subpixel, backdrop polarity, motion/fade or native compositing.

Comparable output SHA-256 for all three programs: `6474fc778bf2332ec1a17f167d10c0920115230f75697ea914cc91eb818ee311`. Raw `comparable.txt` is saved once rather than duplicating three identical outputs; `run.txt` records the exact staging, direct linkage and successful comparison. End marker `NATIVE_LAYOUT_PARITY_OK`, exit 0.

## Next host slice

Use this shared context and layout helper from the actual Mac shell's alternative retained bitmap target. The original tracer still deliberately refuses rounded/bordered quads and unsupported effects; the host integration must accept only a declared native primitive subset or reject an entire frame before mutating the visible backing. In particular, don't silently replace the GPU fast path or glyph-atlas rendering with unqualified equivalents. Reuse AppKit shell/window geometry and Blood Runner input/semantic state with an explicitly noninteractive/read-only initial CPU mode, no Metal device allocation on that path; retain receipt Unknown until a true presentation witness is established. Compare actual NKTM fixture pane packet capability and full-process memory/CPU before broadening scope. See [integration plan](../cpu-raster-124/integration-plan.md).
