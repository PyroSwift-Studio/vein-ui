# #40/#9 Mac offscreen text quality and editable coherence

## Supported raster profile & platform status

Pinned Blood 0.0.22 provides an explicit monochrome R8 coverage atlas
(CoreGraphics anti-aliasing on, font smoothing off, fractional positioning
on), plus a separate BGRA color-glyph path. Metal composites the coverage in
linear light with its existing ink-polarity transfer. This is compositable
grayscale antialiasing, **not RGB ClearType**. Fractional positions, grid
fitting/hinting and RGB antialiasing are separate choices. This grayscale profile
is the Mac backend's only supported mode; do not expose a cross-platform mode
toggle for a mode this backend cannot produce.

| Platform / Lane | Status | Raster / Shaping Stack & Qualification Notes |
|---|---|---|
| **macOS `arm64` Metal (Offscreen + `#9` Coherence)** | **QUALIFIED (Offscreen + CoreText)** | CoreText + CG grayscale R8 coverage + BGRA color emoji (`12/14/16pt`, `1x/1.25x/2x`, Latin/CJK/emoji/RTL, dark/light/translucent) + `#9` editable selection / IME preedit / CoreText advance / caret-stop coherence. Physical display scanout and interactive VoiceOver remain separate (`BLOCKED` here). |
| **Windows ClearType (`#3` / `#10`)** | **BLOCKED (External OS/GPU)** | No physical Windows x64 + D3D12 hardware host is present. ClearType remains unsupported here; a future Windows lane must independently qualify final opaque target, physical RGB/BGR order, untransformed pixel placement, and system preference while keeping alpha/offscreen/transformed/remote/unknown cases grayscale. |
| **Linux FreeType / HarfBuzz (`#4` / `#11`)** | **BLOCKED (External OS/GPU)** | No physical Linux Wayland/X11 + Vulkan hardware host is present. FreeType light hinting + HarfBuzz grayscale R8 raster cannot be qualified on macOS and must not be fabricated. |

Do not ship font files with this fixture. The exact macOS 26.5.2 (25F84)
OS-provided fonts used locally for rendering are pinned by file SHA-256;
the fixture verifies the actual CoreText cascade URLs match the same
manifest (`HelveticaNeue.ttc`, `Menlo.ttc`, `PingFang.ttc`,
`Apple Color Emoji.ttc`, `LucidaGrande.ttc`, `Courier New.ttf`). This is a
local installed-OS-font qualification, not a claim of universal redistribution
rights. A different OS/font build needs a new reviewed pin, not a silent
substituted font.

## Seams and invariants

1. **Raw Metal offscreen raster & metric seam (`fixtures/text-quality/mac-specimen.m`)**:
   Uses `ui_metal_register_face`, `ui_metal_measure_text`,
   `ui_metal_font_metrics`, `ui_metal_field_offsets`, `ui_metal_resize`,
   `ui_metal_render_frame`, and `ui_metal_read_pixels` with a genuine Metal
   headless target and the test-only glyph-upload counter. CoreText serves as
   an independent platform-metrics witness for the same font descriptor, not a
   second shaping engine.

   Frozen sample: `360x44pt` backing target with a `24pt` single-line text box,
   `12/14/16pt`, `2` font slots (`FACE_SANS`, `FACE_MONO`), `1x -> 1.25x -> 2x -> 1x`
   on the same headless renderer. At each step actual BGRA readback is compared
   against a fresh same-platform renderer (not a platform-independent golden
   bitmap). Fixed Latin/CJK/combined emoji/RTL text (`"AV 中文 👩‍💻 אבג"`),
   complete UTF-8 grapheme stops, standalone LTR and RTL caret bounds, native
   vertical metrics, and advance tolerance `0.05pt`. Neutral glyph coverage has
   no RGB fringe within one 8-bit channel code (`|R-G| <= 1, |G-B| <= 1`), has
   real nonzero ink and partial-alpha edges, and grows with point size. Tests
   transparent, opaque dark, translucent dark, and opaque light backdrops with an
   independent linear-to-sRGB composition oracle.

   Cache/geometry witness: changing scale regenerates the atlas while advance,
   caret, and font metrics remain logically stable; same-scale warm
   recolor/polarity does not upload more glyphs. Quarter-pixel raster phases and
   fractional `TextRun.shift` motion produce distinct readback matching a fresh
   renderer. Returning to previous scale and rebinding the same face slot
   produce fresh pixels and current face widths without stale prior state.

2. **`#9` Editable field selection, IME preedit & caret-stop coherence (`mac-specimen.m` + `coherence_tests.blood`)**:
   - **Metal pixel coherence (`mac-specimen.m`)**: Renders an editable mixed
     Latin/CJK/IME preedit string (`"Hi 中文 你好"`) at `14pt` across `1x`,
     `1.25x`, `2x` and opaque dark, translucent dark, and opaque light targets
     with `QuadInst` overlays for selection highlight (`"中文"`), IME preedit
     underline (`"你好"`), and caret bar (after `"你"`). Verifies CoreText
     `ui_metal_field_offsets` monotonicity, preedit-growth caret progression
     (`"Hi 中文 i"` vs `"Hi 中文 你好"`), pixel-readback alignment within `<= 2`
     physical pixels of scaled CoreText stops, and byte-exact equality with a
     fresh renderer.
   - **Retained `#9` engine & host coherence (`coherence_tests.blood`)**:
     Exercises `vein_ui_engine.Tree` + `vein_host_mac.MacSession` (`Standard { start_hidden: true }`)
     across `1x / 1.25x / 2x` and `Dark / Light` `Environment`:
     `select_field_range`, `selected_text`, `text_selection` (UTF-8 + UTF-16
     offsets), `apply_preedit` (verifying committed `value_of` and `revision` do
     not mutate prior to commit), `presented_ime_cursor_rect`,
     `check_text_coherence`, stale-stamp rejection (`StaleEpoch`), `apply_commit`,
     and `MacSession.measure_field_offsets` CoreText advance/caret-stop invariance
     across backing scale and theme changes.

## Run

```bash
scripts/text-quality.sh /path/to/pinned-blood
```

The script verifies the `25F84` OS build and `fonts-macos-25F84.sha256` manifest,
compiles `mac-specimen.m` with Apple `clang -Werror`, verifies actual resolved
CoreText fallback font hashes, checks `engine/*.blood` host-portability, stages
the pinned Blood workspace, and executes `fixtures/text-quality/coherence_tests.blood`.
A sandbox without Metal permissions exits as `BLOCKED`, never as a software fallback pass.
Fractional backing `1.25x` is an explicitly requested offscreen target, not a
physical Mac monitor or native presenter receipt.
