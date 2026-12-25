# #40/#9 Mac offscreen text quality: first native lane

## Supported raster profile

Pinned Blood 0.0.22 already has an explicit monochrome R8 coverage atlas
(CoreGraphics anti-aliasing on, font smoothing off, fractional positioning
on), and a separate BGRA color-glyph path. Metal composites the coverage in
linear light with its existing ink-polarity transfer. This is compositable
grayscale antialiasing, **not RGB ClearType**. Fractional positions, grid
fitting/hinting and RGB antialiasing are separate choices. The profile is
the existing Mac backend's only supported mode; do not expose a new
cross-platform mode toggle for a mode this backend cannot produce. Windows
ClearType remains unsupported in this slice, including on opaque targets.
A future Windows lane must independently qualify final opaque target,
physical RGB/BGR order, untransformed pixel placement, system preference;
all alpha/offscreen/transformed/remote/unknown cases remain grayscale.

Do not ship font files with this fixture. The exact macOS 26.5.2 (25F84)
OS-provided fonts used locally for rendering are pinned by file SHA-256;
the fixture verifies the actual CoreText cascade URLs match the same
manifest. Helvetica Neue and Menlo registered face slots drive the tested
UI/terminal samples; PingFang SC, Apple Color Emoji, Lucida Grande and
Courier New are resolved fallbacks. This is a local installed-OS-font
qualification, not a claim of universal redistribution rights. A different
OS/font build needs a new reviewed pin, not a silent substituted font.

## Seams and invariant

Use the existing public native adapter `ui_metal_register_face`,
`ui_metal_measure_text`, `ui_metal_font_metrics`, `ui_metal_field_offsets`,
`ui_metal_resize`, `ui_metal_render_frame`, `ui_metal_read_pixels` with a
genuine Metal headless target, and the existing test-only glyph-upload
counter. CoreText serves as an independent platform-metrics witness for
the same font descriptor, not a second shaping engine. No production
engine or ABI change is needed: backing-scale changes already retire
raster atlas/cache entries, keeping logical measurements in points;
font-slot rebind clears stale widths and raster entries.

Frozen sample: 360x44pt backing target with a 24pt single-line text box (below the existing CTFrame multiline threshold), 12/14/16pt, 2 font slots, 1x→1.25x→2x→1x on the
same headless renderer. At each step compare actual BGRA readback to a
fresh same-platform renderer, not a platform-independent golden bitmap.
Use fixed Latin/CJK/combined emoji/RTL text, complete UTF-8 grapheme stops,
standalone LTR and RTL caret bounds, native vertical metrics and advance
tolerance 0.05pt. Compare actual mask bounds against CoreText glyph path bounds placed on the declared baseline (maximum three physical backing pixels for grid-fit, sampling and baseline snap). Require CJK/emoji nonzero cluster advances. Neutral
glyph coverage has no RGB fringe within one 8-bit channel code, has real
nonzero ink and partial-alpha edges, and grows with point size. Test
transparent, opaque dark, translucent dark and opaque light. White
foreground over black shares the white-ink transparent mask; black
foreground over white uses the **black-ink** transparent mask and an
independent linear-to-sRGB composition oracle, allowing ±0.5 alpha
quantization plus two sRGB codes. The pinned shader intentionally
compensates separate dark/light polarity; comparing different-color alpha
masks as identical coverage would be incorrect. Actual emoji chroma
is a separate deliberate color path, not RGB fringes.

Cache/geometry witness: changing scale regenerates the atlas while
advance, caret and font metrics remain logically stable; same-scale
warm recolor/polarity does not upload more glyphs. Four quarter-pixel
raster phases are not interchangeable keys: the tested quarter-phase
in a fresh glyph must allocate separately and match the fresh renderer
at that phase. CoreText grid-fitting may yield identical masks for two
phases; fractional **motion** using the existing TextRun.shift must still
produce distinct readback matching a fresh renderer. Returning to
previous scale and rebinding the same face slot produce the correct
fresh pixels and current face widths, not stale prior state.

## Run

`scripts/text-quality.sh /path/to/pinned-blood` compiles exact archived Mac
adapter source with the existing upstream C ABI and Apple clang (no network
or new dependencies). The binary opens **no** NSWindow or input method,
has no foreground/personal UI or display capture, writes only its own
offscreen specimen PNGs and logs. Compiler `-Werror`, exact source/pin and
actual fallback hashes, nonzero exit on failed assertions. A sandbox without
Metal permissions is BLOCKED, not a software fallback pass. Fractional
backing 1.25 is an explicitly requested **offscreen** target, not a
physical Mac monitor or native presenter receipt.

The original #9 end-to-end retained editable value, native Mac IME
composition/cancel/commit, real paste/candidate position and physical AT
remain separate from this raw native geometry/metric lane. Windows,
Linux and physical mixed monitor/real text readability qualification
remain open; #40 and #9 are not closed by this tracer.
