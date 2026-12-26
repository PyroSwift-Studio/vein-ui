# Mac #20 sequential recheck — December 26, 2026

**Disposition: NO-GO for the formal #20 Mac latency/resource gate; do not start a two-hour soak until the short gate is repeatable.** This is a local actual Mac Metal fixture run, not physical-human input or VoiceOver/TCC qualification. `#20` and `#21` stay open. No engine or native host implementation is changed by the runner audit.

## Frozen baseline and method

- Exact remote main `ff174dbbb31ec7efff048f1656d2e83216effca5`, tree `5a23748bbe648c4c848aad1dd86b738aaddd8832`.
- Apple Silicon, macOS 26.5.2 (`25F84`), ARM64, Apple Clang 21.0.0. Blood v0.0.22 archive `c25990eff1787df0a1be04a66173f5f46c32d0c9c90766ec3b28a70d6f17d5c4`, compiler `ebe937efe9b4639d2767c8978a81a69ca41f9a3b7ffab14624a953df24d551c4`, source `0d07ddcf89721ce27cff19f8a346029fc0f28937`, pkg/ui tree `7111e3714d6d4dee768ee731dde412490493e1c9`. Fresh cloned checkout; upstream pin unchanged; staged source from Git archive; no verdict-cache reuse.
- `scripts/desktop-gate.sh <pin>`, `scripts/tracer.sh <pin>`, `scripts/pacing-motion.sh <pin>`, `scripts/framework-exam-native.sh <pin>` serially, not concurrently, starting at 09:26:48 UTC+8. Only project-owned fixture windows; no changes to system settings, no install, no hosted CI, no use of user process data. Independent bounded repeat of the exact built gate executable with `VEIN_GATE_MODE=soak VEIN_GATE_SOAK_SECONDS=15` and `VEIN_GATE_MODE=cycles`.
- Baseline desktop gate executable SHA-256 `e7d48047a146fb1a8690fb451eff3204630332ddabbef14d862695848e7c1bb9` (1,871,984 bytes). Diagnostic fixture-only build SHA-256 `12897e85bb517636025caa82c0e8d07755ee45ea79edd92f6fd7e9f938c46786`; staged stress source SHA-256 `7a07bfddc7aa96ddd7bb65d116d7b0767f10c3d6a93f3b1bf7c467ab88a6682f` on the same baseline. Diagnostic changes only recorded terminal failures and checked actual soak result, before adding exact pipeline correlation and coverage. Later source candidate is identified separately below.

## Four rerun outcomes (exact baseline)

| Gate | Return | Evidence |
| --- | --- | --- |
| Desktop #20 | 1 | [Full log](desktop-gate.log), [telemetry](baseline.telemetry.json) |
| Native tracer | 0 | [Full log](tracer.log): owned AppKit window, Metal onscreen submission, native AppKit input, renderer readback and close |
| Pacing and motion | 0 | [Full log](pacing-motion.log): full/idle/hidden/reduced-motion markers; no idle submits, no hidden deadlines |
| 100k native framework exam | 0 | [Full log](framework-exam-native.log): `NSACCESSIBILITY_EXAM_OK`, `FRAMEWORK_EXAM_NATIVE_OK`, 60 idle ticks with no submits/encodes |

The three successful gates are current baseline rechecks and supersede their queued rerun status. They do not substitute for #20's separate 10k resource/latency gate.

## All observed #20 attempts before final runner source candidate

| Metric / frozen budget | Baseline (40.02s, exit 1) | Diagnostic (51.46s, exit 1) |
| --- | --- | --- |
| Cold p95 ≤1000ms | 352.26ms PASS | 245.99ms PASS |
| Input p95 ≤100ms | 26.71ms PASS | 26.31ms PASS |
| Idle CPU ≤1% single-core | 0.942%, 0 submits/encodes, disarmed | **1.376% FAIL**, 0 submits/encodes, disarmed |
| Live CPU ≤5% single-core | 4.930%, incomplete 95/181 timestamps incl warmup | 4.678%, incomplete 107/181 timestamps incl warmup |
| Sync p95 ≤16.7ms | 25.00ms | 25.00ms |
| Pipelined p95 ≤16.7ms | **41.67ms**, incomplete 18/61 timestamps | 16.67ms with 61/61 timestamps |
| 100 window cycles | **97/100 FAIL** | **99/100 FAIL** |
| Peak process RSS ≤512MiB | 106.72MiB | 103.31MiB |
| 15s short soak | **1.590s/59 frames, exit 1** | 15.105s/480 frames, exit 0 |
| Lease/GPU accounting at teardown | 0/0 reported counters | 0/0 reported counters |

Baseline exact-binary repeat: [short soak](exact-retry-soak.log) 0.855s/30 frames (exit 1); [cycles](exact-retry-cycles.log) 97/100 (exit 1). Diagnostic attempt [log](diagnostic-gate.log) and [telemetry](diagnostic.telemetry.json) record cycle 67's warmup exhausted after twelve native `DROPPED` receipts (`status=2 flags=0 presented_ns=0`, no promoted receipt), consistent with the prior zero-presented failure mode. That is an observed truthful native failure, not proof of renderer, driver, or WindowServer root cause; do not relabel dropped as displayed or silently retry until green. Earlier host documentation explains initial mapping drops; a fully mapped window's delayed/absent native receipt needs further isolated investigation.

Blood `std.perf.heap_bytes()` is explicitly cumulative allocated bytes, not live heap, so its monotonic increase in these logs is not by itself a memory leak. Resident/physical/UMA numbers and the resource-pool ledger are measured separately. Independent bounded self-process CPU conversion check: raw rusage conversion 50.071ms versus OS `process_time_ns` 50.084ms, ruling out a simple timebase-unit mismatch on this Mac. No physical scanout, actual user keyboard, VoiceOver, mixed-DPI, or two-hour completion claimed.

## Runner integrity fixes

The old Python checker announced `COMPLETE_2H_SOAK` based on the requested value, and could report a short-soak request as elapsed despite early exit. It also could report p95 from a subset of observed presented frames. Native pipelined accounting originally retired an arbitrary in-flight slot for any same-device terminal receipt, including unmatched or stale ones. These are evidence-quality defects distinct from the actual native drop. The fix verifies ordered successful soak markers, independent monotonic elapsed and process wall duration, positive frames and explicit zero retirement counters, plus full planned frame coverage before pacing/live CPU acceptance. Exact host/device/layer/window/serial/revision matching and bounded in-flight slots reject duplicate/stale records. Native diagnostics report failed warmup, cycle, submit, and receipt paths. No numeric ceiling changes, retry inflation, production renderer changes or unverified claim of fixed performance.

## Final compiled source candidate and actual failure

Source SHA `8eac707b020ea22982297cc494e330a92ebd54e2`, tree `4bc012f871ef9a24e8381bc49ac19a19bc1cd352`: four Blood fixture tests passed (including synthetic exact-receipt/stale/duplicate regression), six Python verifier tests passed, and actual native binary built (**1,888,528 bytes**, SHA-256 `f4eb816dd5f062df0de80ebb0ac96a06948b315d0f1d56f7a2fde9889e619dc5`). Entire short gate ran serially in 51.08s, exit 1, [raw-path-redacted log](final-gate.log), [unaltered telemetry](final.telemetry.json).

| Metric | Final observed |
| --- | --- |
| Cold / input p95 | 339.74ms / 32.86ms PASS |
| Idle CPU | **1.053%** FAIL, zero submit/encode, disarmed |
| Live CPU and coverage | **5.151%, 61/181** timestamps incl warmup, FAIL |
| Sync p95 / coverage | 91.67ms, 1/60 intervals, 59 failed |
| Pipeline | 0/61 timestamps: explicit `GATE_PIPE_WARMUP_FAILED`, FAIL |
| Window cycles | 97/100, cycles 10–12 failed warmup, FAIL |
| Peak RSS | 101.09 MiB PASS |
| Short soak | 13.260s/420 frames, `DROPPED` at exact serial/revision 423, exit 1 |
| Lease / GPU leak counters | 0 / 0 at teardown |

The final soak fails after hundreds of successful promoted frames, so the defect is not solely initial window mapping. No `ui metal: command buffer failed` line appeared in this captured run. The native drop code does not distinguish all causes (`presentedTime==0`, early drop, etc.); additional native reason-level instrumentation and controlled visibility/driver conditions are required before choosing a renderer fix. The gate's raw telemetry initially reported the observed elapsed field as 0 when the native completion marker was missing, despite the summary reporting the measured 13.260s. A subsequent Python/shell-only follow-up `cc82b154736b94203667f69784c9de4e276b0cc7` (tree `0568cd41bd704806ce635f0de32325ef8589112d`) retains measured elapsed on failure and emits source hashes even with nonzero gate verdict. Seven Python regression tests passed; replay of the actual captured final receipt yielded `(False, 13259963583)` and both incomplete frame samples were rejected. The Blood source and built binary are unchanged by this follow-up; no extra GUI rerun is claimed.

The 2h gate was deliberately not initiated after repeat short failures. Keep the evidence-quality changes separate from any future native renderer fix, with this red baseline as the reproducible comparison. Proposed next step: controlled idle/foreground visibility, native dropped-receipt reason counters and isolated driver/display timing (never promote an unverified frame). Then require the short gate to pass reproducibly before scheduling a quiet bounded 7200s session.

Raw evidence logs were retained; absolute disposable staging path prefixes alone are replaced by `<isolated-root>` in the committed text logs. Raw original hashes are in `raw.sha256.txt`; JSON is unmodified. The `manifest.sha256` covers committed redacted artifacts and this README.
