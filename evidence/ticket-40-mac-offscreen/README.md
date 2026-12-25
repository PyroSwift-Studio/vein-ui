# #40/#9 first Mac offscreen qualification

Exact fixture/runtime head `bc2bc8ce69dce4b92c4ceefd33ac54cbcba00310`,
tree `4a47202a305126f7bce0a583d9248895ba889d1a`, base main
`3b44e555c52baef947ab6560c2b6ff78b85cb263`. This is an evidence-only follow-up;
no production engine, native ABI or renderer change. Scope is **Refs #40
and #9**, not closure of either issue.

Actual local Mac M5 Max, macOS 26.5.2 (25F84), Apple clang 21.0.0, pinned
Blood UI source and precompiled Metal library. The native executable
uses existing CoreText/Metal adapter entry points and a private headless
drawable; no visible NSWindow, physical display change, IME/AT, external
network, personal app state, or hosted CI. Native exit **0**, 24 exact
face/size/scale observations (2 faces × 3 sizes × 4 scale steps 1,1.25,2,1).
Font hashes verified before and actual cascade after, all six pinned
OS-supplied files exist and match; no font file is copied or redistributed.

- Actual 12/14/16pt neutral glyphs: nonzero partial alpha, no channel-fringe
  violations beyond one 8-bit code. Transparent/opaque dark/translucent
  dark/opaque light tests passed. Native shader's polarity-aware coverage
  is checked per ink color using independent alpha/sRGB blend relations;
  actual mixed emoji is deliberately colored and tested separately.
- Native advance/vertical metrics agree with CoreText reference within
  0.05pt, mixed UTF-8 grapheme/emoji/CJK advances and RTL caret bounds
  verified; all logical measured metrics/caret stops stable across the
  same renderer's scale changes. Actual mask extents agree with the
  independent CoreText glyph path bounds at the expected single-line
  baseline within the frozen three-backing-pixel tolerance.
- Fresh exact renderer pairs produce identical pixels at each case on
  this OS/profile. Scale change regenerates atlas entries; quarter-pixel
  phase obtains distinct upload each time even when CoreText grid-fits
  identical pixels. Repeats use zero new glyph uploads; fractional motion
  alters rendered pixels, matches fresh renderer; rebinding a slot
  changes width and matches the newly bound face's actual pixels.
  Observed upload deltas by scale step: 143, 146, 142, 143.
- Existing #9 portable identity gate: **22/22 passed + 7 expected
  compile-time refusals**. Its hashes rechecked after the final fixture
  edit; no engine changes. This is not physical IME or complete editable
  accessibility qualification.

The three PNGs are the renderer's actual 16pt mixed specimen on its own
transparent backing targets (360×44, 450×55, 720×88). The repeated 1x
is the final returned scale. They are synthetic test strings, no third
party recording or captured desktop. Visual inspection confirms distinct
Latin/CJK, native color emoji and RTL glyphs; no claim of a human study.

Initial sandbox execution returned **BLOCKED: no Metal device**, not a
software result. Explicit isolated headless GPU capability was needed.
During test development the first visual oracle mistakenly treated
white/black ink masks as the same polarity and a 36pt box as a single
line. The pinned shader intentionally uses different coverage transfers
and the pinned text backend switches to CTFrame at height > 2.2 × font
size; those exploratory failures were corrected by using separate
transparent black/white masks and a true 24pt single-line height, not by
changing native rendering or relaxing the frozen geometry tolerance.
A distinct cache phase also need not create different pixels when
CoreText grid-fits; the upload counter and independent fresh pixels
test cache separation, while the existing TextRun.shift proves motion.

**BLOCKED/unqualified:** Mac physical monitor/display receipt, real OS
Chinese IME/cancel/commit/paste/candidate position and screen-reader/
human usability; Windows DirectWrite/ClearType and Linux FreeType/HB/
physical GPU. Fractional 1.25 is a genuine offscreen backing target,
not a physical Mac display. No RGB ClearType claim or universal mode
toggle. Keep both issues open.

Reproduce: `scripts/text-quality.sh /path/to/Blood-v0.0.22` on the pinned
OS with a Metal-capable offscreen device. If the font or OS manifests
differ, return BLOCKED, not a substitute pass. See
[contract and explanation](../../docs/mac-text-quality.md).
