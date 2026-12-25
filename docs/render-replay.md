# Mixed retained render replay (#19, #41; partial)

`active_renderer(host, preference, observation)` classifies a **trusted host's
observed backend**, not the requested command-line flag. It is a small report
policy, not a driver selector, resource manager or alternate renderer.

- A Mac Metal backend can be reported by default; actual adapter identity is
  unverified by the pinned public Window API. Hardware-only certification
  fails closed; software-driver-only is unsupported. No CPU scene backend.
- Explicitly observed D3D12 hardware/WARP or Vulkan hardware/lavapipe paths
  must match their OS and selection policy. Unknown identity, missing backend,
  device loss or mismatched selection return typed errors. The tests inject
  these facts; they **do not** discover real Windows/Linux adapters.
- CPU SVG asset preparation, logical replay, native offscreen readback and
  actual displayed output are separate evidence lanes. The policy never grants
  an input route or fabricates a presentation receipt.

## Independent fixture

Run `scripts/render-replay.sh /path/to/blood-pin` on an arm64 Mac. `--build-only`
checks and builds the exact fixture without native execution; separately run
`scripts/render-replay-offscreen.py /path/to/built/render-replay` for the
native lane (a restricted sandbox may deny Metal). The script pins the same
Blood archive/source and staged upstream patches as the other fixture gates.
The executable opens **only** a 160×120 `Headless` Window, never a visible
window. Exit 10 means the native path is unavailable, not a successful frame.
No special trust in a launch flag, private framebuffer or native host pointer.

One independent retained Tree declaration contains static text, a bounded SVG
raster slot, button and text field. Clock is fixed at one second, seed is
constant (no randomness), logical text system is `OutlineText`, viewport is
160×120 and backing scale is 1. Logical snapshot schema 1 serializes named
logical rectangles, labels and field value; process-unique window, texture and
fence identities are checked in-place and intentionally omitted from cross-run
snapshots. Separate logical runs and the same native declaration must match
exactly. This is not pixel-exact font/shaping parity or #40 native text proof.

The existing Tree receipt, field-edit route, cache and LeaseTracker gates are
used directly. A wrong fence and missing present grant no route, an unfocused
field exposes no edit route, and stale revision/focus/owner edits fail. A
simulated loss returns typed `DeviceLost`; an exact dropped confirmation cannot
later be relabelled displayed. The old generation's prepared pixels and retired
lease cannot enter new submissions. Only the exact outstanding completion
reclaims the lease; a distinct Tree and generation reject foreign picks and
receipts even with matching stable keys. This is a deterministic logical
negative-control/recovery witness, not actual GPU loss injection.

Offscreen forwarding is deliberately **not a public Tree method**. The pinned
upstream Window API takes a Scene separately from an already encoded Window;
merely checking a Tree stamp cannot bind those objects. The independent fixture
model and bounded native runner templates are staged into the disposable gate
only. The closed runner owns one Tree and one Headless Window from creation to
unmount/release, performs the commit and upstream present/readback itself, and
never exposes either owner or accepts a caller's already encoded Tree or Window.
Three compiler-negative consumers exercise cross-window forwarding, a
FakeShell-prepared Tree forwarded to a Window, and direct private Scene access;
all must refuse before execution. No production host-binding API or display
receipt is introduced. Native lease/fence retirement still belongs to #17.

Predeclared fixture bounds: <=32 logical quads, <=16 runs, <=16 hit regions,
1 16×16 raster (1,024 RGBA bytes), 160×120×4 BGRA readback (76,800 bytes), native
runtime <=20 s and peak **process RSS** <=256 MiB (not total driver/GPU memory).
The offscreen pixel oracle requires a red opaque asset interior within 2 LSB
and at least one bright title-ink pixel inside its retained rectangle. The
latter is intentionally a presence witness, not independent font raster
parity. Offscreen without presented receipt must not authorize a button.

## Remaining gates

This is the local contract/replay slice of #19/#41 only. Actual selected WARP
and lavapipe identities/driver/ICD/capability reports, same mixed corpus pixel
parity, real GPU-loss recovery, physical Windows/Linux/Mac scanout, native
text quality, frame pacing, and performance qualification remain open. This
fixture does not claim broader native rendering or desktop RC readiness.
