# Composite semantic primitives (portable)
The optional `Node.semantics: Option<ui.CompositeSem>` is an owned declaration
projected by a sparse Blood Mark into the existing SemTree. It does not create
another retained tree or change `UiA11yNode`'s 64-byte wire layout or role
ordinals. Native role mapping and screen-reader action bridges remain unqualified
(`native_composite_supported() == false`). Basic pre-existing flags still use
the existing wire record, not a new ABI.

- ListBox / Option, TabList / Tab / TabPanel, Range, Checkbox, Radio, Alert and
  TextEntry are typed roles. Option/Tab/Range/Checkbox/Radio require an existing
  button node, TextEntry an existing Field; container/alert roles are validated.
- Label, description, error, controls and active-descendant relations address
  declared canonical IDs (no self or dangling references). Tab controls must
  name a TabPanel; active must name a direct enabled Option or Tab. Both
  responsive branches are validated, but the projected relation is cleared if
  its target is not emitted, including a hidden/modal-clipped branch. The
  current and previous semantic records own the optional value; exact
  structural equality participates in the existing diff. Mark signature
  includes the full extension; ordinary frames without composite marks skip
  relation pruning. Retained native offscreen VoiceOver rows do not retain
  composite action metadata.
- Selection/expanded and tri-state checkbox are controlled desired values.
  An action reports the intended next value, never mutates those values behind
  the caller's Permit. Range values are bounded integer units (0..1e9), with
  explicit positive step and clamping; callers may scale units. No arbitrary
  floating set-value/drag, multi-thumb control, validation or picker policy.
- A ListBox/TabList's direct enabled keyed children bind focus-owned arrow,
  Home and End navigation on the existing Scene. Roving skips explicitly
  disabled, wraps, keeps active choice state external, and uses only a live
  admitted control destination. Non-realized or clipped targets do not receive
  focus; realize/scroll-to-visible belongs to collection work #55.
- A button activation emits a typed `SemanticAction` plus the existing legacy
  numeric action. Range arrow/Home/End emit clamped SetRange. Checkbox mixed
  activation emits On; Radio/Option/Tab emit Select. The two output slots are
  latest-event controlled messages; normal legacy action clears the semantic
  slot. No per-component callback storage in the desired declaration.
- `Tree.displayed_composite` is absent until the most recent generated
  semantics' exact route receipt is confirmed. `Tree.composite_changed`
  observes the latest logical diff, not native delivery. `semantic_request`
  accepts only a current live exact Pick and explicitly supported request:
  Activate for Option/Tab/Checkbox/Radio, Increment/Decrement/Minimum/Maximum
  for Range. It drives existing dispatch/focus-owned keyboard bindings; unknown
  roles, unsupported actions, retired/foreign/stale Picks, hidden or disabled
  controls are rejected with no arbitrary platform action injection.
- Modal isolation, IME Escape priority, and focus restoration remain the
  existing confirmed overlay mechanisms. This work uses FakeShell and the
  pinned native compiler for portable public replay, not OS accessibility or
  display proof. Native accessibility/IME/platform checks remain #9–15/#56.

## Reproduce
`scripts/composite-semantics.sh <Blood-v0.0.22-pin>` stages flow, anchors,
planned-grid, and composite patches in order with exact source checksums.
It runs public semantic, responsive, overlay, flow and identity fixtures,
upstream overlay/tab/slab/memo, accessibility and ABI tests without visible
windows. The prior tests and asset replay remain independent compatibility
checks. No packages, renderer, native dependency, or paid CI added.
