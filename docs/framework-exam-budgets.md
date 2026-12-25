# Framework exam (#56): frozen workload & Mac Metal vs blocked lanes

This is an anonymous diagnostics board used as a consumer test, not a new
component kit or a production application. Its single Tree consists of a
viewport-constrained navigation branch (below/at 500pt), fixed + fractional
cards, stable ordinary controls, a 150x80 clipped scroller with an anchored
menu, a root-level modal anchored to that menu and a nested action popup,
a controlled integer range, an editable field, an Alert, and a variable
keyed collection. Test all through public declaration, input, receipt, semantic
and collection APIs. No private layout, semantic, or route access.

Frozen workload version 1; no tuning to reach a target:

- 100,000 records with deterministic identity 1..100,000, estimated heights
  16/24/32pt in a repeating cycle, one section at every 100 records, no external
  state or random source (seed = 0).
- List viewport 280x160pt, 40pt overscan, requested item 55,555.
- Dashboard logical viewport 900x640pt; alternate 320, 499, 500, 501, 1280,
  then 900pt widths in the portable replay, and real `NSWindow` resize across
  the 500pt breakpoint (`420x640` <-> `900x640`) in the native Mac lane.
- Resource envelope per projection: <=32 realized collection entries (including
  sticky copy), <=128 hit/presented nodes, <=512 quads and <=128 text runs.
  No data-dependent realization of the whole list; off-screen target is absent
  until realized. One-shot request dispatch exactly once.
- No stale/foreign/dropped receipt may authorize a new action or semantic
  state. Cyclic named constraint must reject without changing revision or
  prior displayed routes. Retiring compact navigation or popup ownership
  revokes old picks. Modal must isolate background controls and respect
  IME-Escape priority.
- Confirmed environment tests use a 1.25x backing scale, RTL/LTR, changed
  palette/contrast and font scale; shared edges agree, stale pixel projection
  unavailable before a confirmed receipt, palette-only updates must not
  rebuild/re-layout/re-probe supposedly unaffected text. Hidden = no frame.
- 60 settled idle ticks with no demand or new submissions/presents.

Portable `FakeShell` counters (`scripts/framework-exam.sh`) are deterministic
portable correctness/resource-count checks, not claims of GPU allocation,
frame latency, physical responsiveness, or native input.

## Native Mac Metal Qualification Lane (`scripts/framework-exam-native.sh`)

Executed on physical **Apple Silicon (`arm64`, `macOS 26.5.2 25F84`)** against
pinned **Blood `v0.0.22`** (`0d07ddcf`) with all 8 staged patches (`flow`,
`anchors`, `planned-grid`, `composite`, `environment`, `mac-receipts`,
`mac-input`, `mac-a11y`), real `NSWindow` + Metal `#27` `MTLDrawable`
presentation receipts (`presentedTime > 0`), `MacCoreTextSystem`, `NSPasteboard`,
`a11y_mac.m` `NSAccessibilityElement`s (`EV_A11Y_ACTION` + `a11y_announce`),
`ResourcePool`, and `Window.detach` / `Window.adopt` recovery.

### Native Mac Metal Measurements vs `#20` Predeclared Ceilings

| Metric / Budget | Predeclared `#20` / `#56` Ceiling | Native Mac Metal Measurement | Status |
|---|---|---|---|
| Cold Start (`COLD_1`) | `<= 1000.0 ms` (`1 s`) | **`245.45 ms`** (`245,450,875 ns`) | **PASS** |
| Input-to-Visible (`p95`, 6 live trials) | `<= 100.0 ms` | `p50 = 24.73 ms`, **`p95 = 58.29 ms`**, `max = 58.29 ms` | **PASS** |
| Realized Collection Rows (`100,000` records) | `<= 32` | **`12`** (`COLD_1 = 10`, `LIST_4 = 12`) | **PASS** |
| Presented Nodes / GPU Quads / Text Runs | `<= 128` / `<= 512` / `<= 128` | **`70`** nodes / **`19`** quads / **`33`** runs | **PASS** |
| Peak Process RSS (`ru_maxrss`) | `<= 512.0 MiB` | **`110.53 MiB`** (`115,900,416 B`) | **PASS** |
| Physical Footprint (`footprint`) | Separate CPU vs GPU reporting | `216.00 MiB` (`226,492,416 B`) | **PASS** |
| Metal / GPU UMA (`footprint`) | Separate GPU reporting, `0` leaks | **`22.09 MiB`** dirty (`IOSurface` `18.00 MiB`, `IOAccelerator` `3.69 MiB`, `CoreAnimation` `0.41 MiB`), `0` leaked leases | **PASS** |
| `#27` `MTLDrawable` Receipts | Strictly monotonic `presented_ns > 0` | `7/7` strictly monotonic `presented_ns` (`1586100365495042` .. `1586100882160792`) | **PASS** |
| Negative Controls | All fail atomically without state corruption | Unconfirmed, foreign, dropped, cyclic, stale receipt, retired branch, stale edit, stale semantic action all rejected (`= 1`) | **PASS** |
| Idle Settle (`60` ticks) | `0` submits / `0` encodes | `idle_ticks = 60`, `idle_submits_delta = 0`, `idle_encodes_delta = 0` | **PASS** |

Note: `100`-window open/close cycles and the `2h` (`7200s`) wall-clock soak are
evaluated by `scripts/desktop-gate.sh` (`#20`), where the `2h` soak remains
`PARTIAL_PENDING_2H_SOAK` unless invoked with `--soak-seconds 7200`.

## Native Lane Status Matrix

| Native lane | Evidence status |
|---|---|
| macOS Metal, `#27` `MTLDrawable` receipts, CoreText, IME/clipboard, resize/adopt recovery (`arm64`) | **QUALIFIED (Mac lane)** via `scripts/framework-exam-native.sh` (native display scale `2.0x`, `1800x1280` px + `1.25x` RTL edge check) |
| macOS AppKit `NSAccessibility` element tree & `EV_A11Y_ACTION` (`a11y_mac.m`) | **QUALIFIED (AX tree & actions)** via `exam_a11y_client` (`NSACCESSIBILITY_EXAM_OK`) + `native_main` (`a11y_syncs=2`, `a11y_announce=1`) |
| macOS VoiceOver GUI daemon & TCC `AXUIElement` live speech | **BLOCKED**: `ax_trusted=0`, `voiceover_running=0` (no unauthorized TCC/VoiceOver daemon toggle) |
| Windows D3D12, keyboard/IME, UIA/NVDA (`#14`) | **BLOCKED**: `#14` and physical Windows x64 + D3D12 host unavailable |
| Linux Vulkan Wayland/X11, keyboard/IME, AT-SPI/Orca (`#15`) | **BLOCKED**: `#15` and physical Linux Wayland/X11 + Vulkan host unavailable |

Issue `#56` remains open cross-OS until external Windows (`#14`) and Linux (`#15`)
lanes are executed on physical hosts. `#1`, `#33`, and `#40`–`#43` remain
independent gates.
