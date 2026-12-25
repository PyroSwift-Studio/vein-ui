# #71 integrated browser dashboard qualification

Runtime/test candidate: `0a0ca6ebe992ce88de7b7cd769f2c08f7355bc2e`,
tree `fd5a70e684967115f568fcc3ff8b661e58a7267a`, exact #85 main base
`1ae46ebbeb01b0aa4337f123070335cb68195625`. The following evidence-only
commit does not modify the runtime or gate source. Pinned Blood 0.0.22,
Darwin ARM64, local Chrome 159.0.8154.113, Node 22.23.2. No hosted CI.

## Reproduce

- `scripts/web-preview.sh /path/to/pinned-blood --vein-tree-full`:
  exit 0, 117 verified IR shards, 72 source + 18 artifact hashes; all 20
  actual browser lanes, existing raw contracts and new dashboard negatives.
  The zero-import linked Wasm is 1,950,876 bytes,
  SHA-256 `260410226fe8a4becb4d45ce454646c52b170663d36b989eb8c810877f0ffefa`.
- `scripts/framework-exam.sh /path/to/pinned-blood`: 1/1 exact native
  shared fixture, exit 0, 31 source hashes. This is a portable FakeShell,
  not a native physical desktop or graphics measurement.
- Supplemental anchored scroll / focus restore: copy the `fixtures/web-tree`
  test harness to a disposable directory, apply
  `supplement-anchor-focus.patch` to its dashboard test, then invoke the
  same `browser.mjs` for `dashboard` and `dashboard-gpu` with the exact
  final preview directory. Neither the runtime nor the artifact changes.
  Actual CDP keyboard enters Inspect → Open detail → Options; Escape
  restores Options → Open detail → Inspect. The actual anchor and menu
  move identically 15 CSS px for the delivered wheel at emulated DPR2;
  this is not a claim that the nominal 30-event delta equals device pixels.

## Actual browser observation

Identical managed Tree with shared #56 declarations and seed, 100,000 logical
records, responsive board, modal Alert/TextEntry/range and nested choices.
Chrome AX exposes named realized options and the real modal textbox, slider
description and Alert. The base list is absent while modal. Removal of the
actual Alert target refuses the range keyboard action until restored.
CDP IME on the empty native textbox commits 日本 exactly once (actual Wasm
opcode 8), cancels a later composition, and a detached retired textbox
cannot send an edit. A forged native field revision and forged alert owner
fail before composition. The initial red artifact genuinely refused empty
revision zero (see preserved `empty-field-red.txt`); the correction checks
the exact retained FieldBinding rather than accepting arbitrary zero.

Wide → compact resize/DPR2 cancels a pending native virtual request without
losing its anchor; opening the modal cancels another; a fresh exact request
realizes/selects 55555 and measures 12 rows. Actual emulated mobile touch
scroll and 20 timed wheel events do not change selection. The timing
includes CDP transport and DOM observation/polling, not internal rendering
or physical scanout. The previous first-tranche managed keyboard
cross-realization, header skip, hidden/tab cancellation and clipped
edge tests remain green in the same artifact.

| Measurement | Canvas 2D | WebGPU (Apple, nonfallback) |
| --- | ---: | ---: |
| Cold ready (ms, <=30,000) | 84.528 | 115.423 |
| Wheel-to-observed DOM p95, 20 actions (ms, <=200) | 51.965 | 50.743 |
| Peak realized rows (<=32) | 12 | 12 |
| Max controls / quads / runs (<=128/512/128) | 15 / 22 / 37 | 15 / 22 / 37 |
| Peak Wasm memory (<=256 MiB; further growth <=16 MiB) | 20.625 MiB; 0 growth | 20.625 MiB; 0 growth |
| Additional steps during settled idle | 0 | 0 |

Native #56 separate FakeShell witness is unchanged at 13 realized,
15 hits, 55 quads, 37 runs, 27 presentations, 12 sampled rows; actual process
peak RSS 31,670,272 bytes. Native timings/RSS cannot be equated to browser
linear memory or physical GPU timing.

## Qualification matrix

- PASS: actual Chrome desktop Canvas2D + nonfallback WebGPU, real native AX
  tree and browser keyboard/IME protocol; real browser CDP emulated touch,
  responsive CSS and DPR. Actual screen reader or OS IME are **not** implied.
- BLOCKED / not run: Safari 26.5.2 installed but isolated remote automation
  not established (the preference was absent; no enabling, user session or
  personal browser modifications); Firefox not installed. Windows/Linux
  physical desktop browsers, physical iOS/Android devices, VoiceOver,
  NVDA/JAWS/Orca, physical keyboard IME, physical monitor movement, physical
  scanout and real user clipboard remain unqualified.
- Home/End/typeahead are not part of the named original #56 exam and are
  not certified by this tracer; no general widget library parity claim.
