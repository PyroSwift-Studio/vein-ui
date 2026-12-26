# #76 Mac target identity admission

Base `41beb31`, candidate `b263c5b391ed8cb15c99435fcb9840d40eb8fcbd`
(tree `69bc9a4ecbc5ca95b22292f63f55f4c40a123dd5`). Pinned Blood v0.0.22
compiler/standard-store source staging, macOS arm64.

A native Mac identity observation formerly retired only a pending receipt.
The old confirmed snapshot could still admit an action across a device/layer
change. Mirror the existing Windows consumer-side revocation: when either
native identity changes (including loss), retire the pending receipt, retain
the last snapshot for inspection, and close input authority until a fresh
confirmed frame. Repeated observations of the same absent/unchanged tuple
do not rearm repaint. The explicit normalized input and semantic action
methods and native displayed pointer/IME/AX routes check identity first;
AX publication refuses a noncurrent display. Polling with no mailbox record
also observes the current identity. This does not implement a native
producer-generation envelope for queued Mac `HostEvent` records.

A separate prerequisite removes an unused, impossible `Show` derive for
`ReceiptOutcome`: the exact original host refuses to expand because
`FrameReceipt` has no `Show` implementation. There is no documented format
or call site. The corrected host and receipt fixture check pass; lint
reports existing large-copy struct advice only. Portable environment
26/26 and portable receipt 1/1 pass (FakeShell, no native display).

The native regression adds old-stamp rejected cancellation and semantic
press after adoption, then restores authority through a fresh injected
receipt and directly changes native size before polling. It requires an
actual native layer generation change and rejects direct old-stamp routes.
**Native result: BLOCKED.** The one bounded existing owned overlay fixture
failed at its original `MacSession.open` assertion, before any injected
receipt or new regression (LaunchServices notification failure and
IOSurface shared event listener failure). No physical window, 200% app
zoom, native presented image, input, or scanout claims. No retries or OS
configuration changes were made.

## Remaining exact target/backing work

- Mac `sync_backing` still reads monitor-only scale and `Window.pixel_size`.
  The pinned `ui_metal_read_pixels` zero-capacity query may return an existing
  offscreen texture extent, rather than the currently prepared drawable;
  it is not sufficient evidence of current exact target geometry. Native
  UI zoom multiplies renderer scale independently. Supply a coherent
  renderer-target geometry observation bound to owner/generation before
  permitting resize completion.
- Windows has per-monitor awareness and the current per-window native
  input generation fence; actual mixed-monitor/zoom/geometry, native text
  raster and physical display evidence remain pending. Neither Mac consumer
  revocation nor portable font scaling proves those gates.
- Linux onscreen readback is unavailable at the pinned wgpu path; the
  legacy bridge may fall back to retained pixel dimensions. #77's optional
  planner/intercepted configure and pre-wait generation are not real
  compositor evidence. Exact current drawable extent, fractional viewport
  commit including non-unit app zoom, real monitor changes, layer/HUD,
  same-generation presentation/input and X11 validated global DPI policy
  remain open. No EDID-derived or guessed per-monitor X11 DPI claim.
