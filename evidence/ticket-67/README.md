# Web 04 routing (pinned local qualification)

Baseline main `51d06a7bacf7453f87f63897140c31f7f337626d`. The pinned
Blood release/compiler, source, linker and browser identities are in
`pin.txt`. Build uses the existing verified split IR/link pipeline; no
hosted CI. `vein-source.sha256` and `artifacts.sha256` bind the source and
built files. One exact retained Tree and the existing pinned web renderer
are shared in all browser cases.

## Actual browser execution

- `routing.json` (Canvas 2D) and `routing-gpu.json` (real Apple Metal-3,
  adapter reports `isFallbackAdapter:false`) record each scoped assertion.
  Both use CDP input to the private local page at DPR 1.25 and a live width
  transition. The same browser task changes CSS width from 488 to 487.75
  (integer clientWidth is still 488), then 330; stale focus, semantic click,
  Enter, PageDown and wheel cannot advance the composed counter. A new
  admitted frame reconciles the live focused owner and fresh Enter
  activates exactly once. The baseline red counter advanced 4 to 11 before
  ResizeObserver; `geometry-red.txt` preserves the failing assertion. Actual second-tab activation changes document visibility to
  hidden, then visible; the held pointer cannot deliver a late action.
  Synthetic visibility/blur injection and actual CDP touch cancel are
  separate controls. This is not physical touch or an external AT witness.
- Portal action is clicked outside its inner scroll clip; physical
  modal-outside dismissal does not activate the background; nested
  confirmed modal Tab rotation, Shift+Tab, Escape and restoration to a
  live opener pass; retiring the opener prevents restoration.
- The known 60pt inner capacity consumes 60 of the actual browser wheel
  delta (88pt from CDP's 110 input at DPR 1.25); measured parent delta is
  28pt. Actual touch drag gives 110pt logical displacement and 50pt outer
  movement, with no button action.
- Prior legacy browser replay and all 18 renderer-parity samples (3 DPR ×
  2 live widths × 3 lanes) remain green. `parity.json` is the exact-plane,
  text-ink and interior-pixel oracle over the individual lane receipts.
- `contract.txt` records the previous real malformed-Wasm and plane
  controls; the updated assertions also deny old keyboard stamps, foreign
  semantic epochs, unknown targets, unsupported events and verify no
  control/text mutation on an unknown target. No physical scanout is
  inferred from browser composition.

## Shared native residual regression

`fixtures/anchored-overlays/overlay_tests.blood` is the same nested-scroll
shape with a literal 60pt inner and 56pt outer capacity. On the unpatched
pinned baseline it failed (outer 0, expected 28). With the shared
wheel-residual stage it passes both +88pt (60/28) and -88pt (0/0).
`native-red.txt` and `native-tests.txt` preserve this difference. The
full portable anchored-overlay gate is replayed on the pinned native
compiler; FakeShell presentation is not a physical display assertion.
The native identity compiler-negative gate is also kept separate.

No new dependencies or native ABI widening. Native window/GPU/AT,
actual physical touch device, IME, rich semantic roles and full
environment/recovery acceptance remain separate.
