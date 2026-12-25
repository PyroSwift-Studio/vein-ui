# Framework exam (#56): frozen portable workload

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
  then 900pt widths. Logical layout, not assumed native pixels.
- Resource envelope per last FakeShell projection: <=32 realized collection
  entries (including sticky copy), <=128 hit records, <=512 quads and <=128
  text runs. No data-dependent realization of the whole list; off-screen
  target is absent until realized. One-shot request dispatch exactly once.
- No stale/foreign/dropped receipt may authorize a new action or semantic
  state. Cyclic named constraint must reject without changing revision or
  prior displayed routes. Retiring compact navigation or popup ownership
  revokes old picks. Modal must isolate background controls and respect
  IME-Escape priority.
- Confirmed environment tests use a 1.25x backing scale, RTL/LTR, changed
  palette/contrast and font scale; shared edges agree, stale pixel projection
  unavailable before a confirmed receipt, palette-only updates must not
  rebuild/re-layout/re-probe supposedly unaffected text. Hidden = no frame.
- 60 settled idle ticks with no demand or new FakeShell presents.

These are deterministic portable correctness/resource-count budgets, not
claims of GPU allocation, frame latency, physical responsiveness or native
input. Never treat synthetic receipt, FakeShell counters or CPU elapsed
time as actual display. Record exact source/fixture/patch hashes and
the pinned Blood v0.0.22 compiler/store, CPU/OS and raw result.

## Separate native acceptance from #20

Actual hardware runs must independently evaluate first-interactive cold
p95 <=1s, input-to-visible p95 <=100ms, paused CPU <=1% of a single core,
live <=5% of a single core (proposed), and 60Hz p95 frame interval <=16.7ms
(design target), separate CPU/GPU physical memory, 100 window cycles and a
2h soak. Freeze actual-host measurement details and workload before running.
The portable fixture never compares its elapsed time to those budgets.

| Native lane | Evidence on this portable run |
|---|---|
| macOS Metal, actual present and user input/keyboard | BLOCKED: #27; no actual foreground tests authorized |
| macOS IME and accessibility action + spoken/native tree | BLOCKED: #13 and native input qualification |
| Windows D3D12, keyboard/IME, UIA/NVDA | BLOCKED: #14 and native host unavailable |
| Linux Vulkan Wayland/X11, keyboard/IME, AT-SPI/Orca | BLOCKED: #15 and native host unavailable |
| Real DPI/monitor/theme changes, device loss/recovery, actual host pacing/resource budgets | BLOCKED: #20 and relevant native host lanes |

This issue remains open. #1, #33 and #40–43 are independent gates.
