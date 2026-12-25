# Framework 53 exact local validation
Fresh pinned Blood 0.0.22 compiler and archive source, disposable staged flow,
anchors, planned-grid, then composite overlays. No host window launched.
Reproduce the core with `scripts/composite-semantics.sh /path/to/pin`.
The asset-equivalence run is test-only against the same exact staged package
and compiler; no device/GPU/physical display claims.

- Core: 211/211 tests (6 composite, 14 responsive grid, 10 overlay, 20 flow,
  22 identity, 7 original overlays, 6 original tabs, 37 slab layout, 18 memo
  layout, 29 upstream accessibility, 42 GPU ABI compile/serialization tests).
- Assets: 43/43 (9 static, 6 async, 7 GIF, 7 APNG, 7 WebP, 6 SVG motion,
  1 cross-format). Total 254/254 distinct portable positive tests.
- Separate identity gate re-executed 22/22 and each of 7 compiler negatives
  refused individually with expected diagnostic and exit 2.
- Real dangling-reference regression: red 3/4 executed before validation,
  green 4/4 after. Role/choice/range API witnesses initially compiler-refused
  (unbound symbols), not falsely counted as executed behavioral reds.
- Combined responsive branch test checks stale picked owner, cleared hidden
  active relation, active choice navigation and branch remount without model
  revision change. Modal test uses nested semantic choice/field and IME Escape
  handling, suppressed background and relation to occluded target, focus restore.
- Native wire remains 64-byte ABI and legacy role ordinal mapping: upstream
  a11y/ABI tests ran against exact staged source, not OS accessibility roundtrip.
  Portable semantics and requests are capability-limited and fail closed.
- `sources.sha256` and `identity-negative-sources.sha256` refer to repository
  root; `evidence.sha256` refers to this directory.
