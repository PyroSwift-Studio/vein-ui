# Focus eligibility and return (#8 prerequisite)

Base main: `e07e944299ad6557df6b9f042f57eb559935b219`.

Blood v0.0.22 verified archive/compiler/std-store/source through
`scripts/identity.sh`. Native-compiled logical replay on arm64 macOS using
FakeShell and synthetic authority acknowledgments, no native window.

- Red: existing 9 positives pass; two added tests refused for missing
  `Row.enabled` and `Tree.restore_focus`.
- Green and final: 11/11 positive tests pass plus 6/6 intended compiler
  refusals. Tab and Shift+Tab wrap across disabled rows, Enter activates
  the focused admitted row. Logical disabled semantics and geometry agree;
  existing pick and direct keyboard focus cannot act after disabling even
  before a new frame is acknowledged.
- Same-owner focus return works after re-enablement is acknowledged;
  disabled/not-yet-confirmed, removed/reinserted, and foreign owners are
  rejected. Rejecting an old same-key owner leaves current focus intact.

Synthetic receipt, no actual display, keyboard/VoiceOver, modal policy,
escape focus trap or native host qualification. #8 remains open.

Only isolated temporary stage paths redacted from execution logs.
