# Ticket 68: native single-line editor qualification (partial)

Base main `065be0d034179d910860928897c2be870ab42ecd` includes the exact
combined host and full-gate script. Candidate runtime/test tree
`1d81ca5f086a007a9bd4380054d0b07bf03f44d1` at `da8a6a6`, followed
only by docs and evidence.

- Red: base Wasm does not expose the fixture TextField. More importantly,
  the previous editor event property does not establish composing state in
  actual Chromium: the real compositionstart/update and insertCompositionText
  events produced a premature successful Paste opcode (2,1). The negative
  witness substitutes only the prior editor.js into the otherwise identical
  candidate artifact and reproduces the failure.
- Full pinned build: `scripts/web-preview.sh /path/to/pinned-blood --vein-tree-full`
  exits 0. Rebuilt 118 verified IR shards, zero imports, 1,887,996-byte
  Wasm SHA256 `6a066ed6bb63e15630d8a076c7bf16a750f7600130d136caf13d771e4bcc7bc9`.
  55 source + 15 artifact checksums pass.
- Actual 14 private Chrome lanes: prior 12 combined lanes plus native
  editor Canvas2D and real non-fallback Metal WebGPU. Seven editor checks
  in each: Chrome accessibility tree textbox/value, synthetic clipboard
  event with fixture-owned string replacing whole Unicode cluster, CDP
  native IME preedit/one commit and cancel, changed-version stale refusal,
  modal/retired/fresh owner, actual hidden-tab cancellation and no hidden
  edit. No physical OS IME or real clipboard, AT interoperability or scanout
  claim. No duplicate Canvas editable text in the raw projection.
- Raw Wasm editor contract gates exact epoch, frame receipt, owner, text
  basis, bounds, UTF-8/UTF-16, whole grapheme, modal/retired and closed routes,
  undo and current admitted selection. Native identity regression 22/22
  plus seven expected compiler refusals; native ABI unchanged.
- Prior rendering parity unchanged (18/18, worst color delta 4.386%);
  routing 36/36 and assets 36/36 (plus real host timers/recovery).
- Private Chrome/test processes cleanly terminated through harness teardown;
  no external network, paid CI or user data.

Refs #68; **do not close**: composite choice/tab/range and relationships,
typed extended actions and actual AT interoperability remain unqualified.
