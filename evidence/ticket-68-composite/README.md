# Ticket 68: choice/tab/range semantic browser qualification

Base main `4ed094adb1a24b2e316cd01c073954420523f73b` includes the approved
single-line editor and portable DPI/Linux plan changes. The exact
runtime/test/docs candidate was `d46e92f7f1e5e5e2ea5b4f60b4e88b91b8933b0a`
tree `1c65f7558b398312345076ff7355e6b1a043b810`. The follow-up changes
only the documentation sentence and evidence.

- Red controls: the previous loader rejected the actual composite
  choice native selectable/selected flags. The final raw adversarial
  contract uses two actual modified Wasm exports and verifies the
  pre-compositor fail-closed boundary: out-of-range semantic state and
  inconsistent selected flag, not a fake JS frame.
- Full pinned `scripts/web-preview.sh /path/to/pin --vein-tree-full`
  exit 0 on the reconciled base: 118 IR shards, 60 source and 16
  artifact checksums verified; zero imports, 1,905,973-byte Wasm SHA256
  `a1c8da874017388ce6ddce88d71bb1d2198411f9d72cd09dec95da248572b42f`.
- All 16 isolated local Chrome lanes pass. Five composite checks each
  on Canvas2D and actual nonfallback Apple Metal WebGPU:
  full accessible-tree listbox ownership, names, selected/disabled
  states, slider description/value; real keyboard arrow roving,
  active-option DOM relation, single Tab stop, actual AX tab/panel
  controls and selected label; range keyboard increment/min/max and
  clamped endpoint; retired callback and modal containment/focus restore;
  same-task fractional old geometry, malformed DOM relationship and real
  hidden tab denied.
- Actual Wasm semantic ingress witness observes these full unsigned IDs
  (including bit 63): `c32b24abc889d3b1`, `d6a61b942852cf2a`,
  `bad8a8da31cd0d83`; role-specific requests 4/5/6/7 reach the existing
  retained range action route, with projected AX value and visible shared
  Tree label updated. Separate raw tests deny pending, foreign, old and
  closed receipts. No native ABI width or role change.
- Prior lanes still green: 18 renderer parity checks, 36 routing, 36
  asset checks plus actual host deadlines, lifecycle/environment, and
  two 8-check native editor lanes including real Chromium IME and
  screenshot-based 200% typography regression.
- Pinned native logical `scripts/environment.sh` exit 0, 279/279
  assertions across 14 test files, 37 source checksums verified
  (environment 19, composite semantics 6, identity 22, remaining
  layout/overlay/native ABI suites green). These remain logical fixture
  checks, not native GUI/screen reader claims.

**Explicitly BLOCKED / not exercised:** physical VoiceOver with Chrome/Safari
on macOS, NVDA/JAWS with Chrome/Edge on Windows, Orca with Chromium on Linux,
real user clipboard and OS-specific IME. Actual headless Chrome accessible
tree and input tests do not qualify any screen reader, physical scanout,
or physical mobile device. Checkbox, radio, alert, additional composite
TextEntry, error relations and native absolute range set-value are not
part of this qualified choice/tab/range tracer. No paid CI or external
network. All test processes terminated by their private harness.

Refs #68.
