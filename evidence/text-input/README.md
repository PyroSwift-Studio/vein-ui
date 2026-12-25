# Single-line editable value and selection (#9 prerequisite)

Base main: `dc3ff7cad252e637cd68f3719b19a1fc6a887305`.

Pinned Blood v0.0.22 verified archive/compiler/std-store/source via
`scripts/identity.sh`. Native-compiled logical replay on arm64 macOS using
FakeShell, normalized synthetic events and synthetic route acknowledgments.
No native window, IME, actual clipboard or physical input.

- Red: compiler rejects the new public typed field because it does not exist.
- Green: 12/12 positive tests and 6/6 intended compiler refusals.
- Final: 13/13 positives and 6/6 intended compiler refusals. Structured Select,
  pasted joined emoji, undo/redo, grapheme-safe Backspace, revision progression
  only on value changes and rejection of an edit-stale Permit. Requires focused
  admitted exact Pick and text basis; rejects stale text/route and same-key
  replacement owner. Cross-kind duplicate keys and non-normalized initial
  values fail before changing live state.

Uses existing Blood `View.field`, not a new editor or shaping engine.
#9 remains open; this is not verified real native text composition,
candidate positioning, display-bound selection geometry or text measurement.

Only isolated temporary-stage paths redacted from raw logs.
