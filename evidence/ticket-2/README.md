# Ticket #2 — native tracer evidence

## Result (bounded native tracer, not desktop production certification)

The final exact candidate's headless replay and real Mac entrypoint passed on Apple M5 Max, macOS 26.5.2 arm64. See [`final/native.log`](final/native.log), [`final/metrics.json`](final/metrics.json), [`final/tests.txt`](final/tests.txt), source hashes and the [contract](../../docs/native-tracer-contract.md).

| Observation | Final candidate |
|---|---|
| Deterministic FakeShell replay | 2 tests executed, 2 passed; independent mount + pointer/keyboard state/semantic replay |
| Native window | WindowServer confirms exact owned window onscreen; AppKit key/active; `CAMetalLayer`, Apple M5 Max; 640×400 px at 2× backing scale |
| Native input | `UiMetalView` hit-test and first responder; all 3 native MouseMoved/Down/Up NSEvents have own window, logical (48,48), window (48,152); Blood focused and hovered target; OFF→ON, then native Space→OFF |
| Native submissions | 4 onscreen Metal submissions (`offscreen=0`), 0 drops; 3 state commits and a later hover repaint before idle sample |
| Close | AppKit `performClose`, `Window.close`, `!is_open()`, process exit 0 |
| Startup evidence | 800.47 ms from spawning executable to owned-on-screen witness after first renderer readback; includes process launch, screenshot/readback and readiness, **not measured first photon or latency p95** |
| Idle | 2503.43 ms, CPU 22.667 ms (0.905% one core), 69 idle iterations, unchanged 4 submit calls, key=1 at both samples |
| Memory | End RSS 89.88 MiB, physical footprint 37.74 MiB; startup RSS 90.63 MiB / footprint 286.64 MiB, idle-begin footprint 288.06 MiB (transient; retained raw, not removed); peak RSS 92.08 MiB. No GPU-private allocation measurement or soak. |
| Renderer readback | 3 actual 640×400 PNGs; visually checked inset text OFF→ON→OFF, initial/final hashes identical, ON differs. Not a compositor screenshot. |

The automated Python gate exits 0 only for the complete ordered proof and records process/metrics/images. The committed [source hashes](final/fixture.sha256) match the staged fixture byte-for-byte; [script hashes](final/scripts.sha256), [tested executable hash](final/executable.sha256), [pin](final/pin.txt) and [linkage](final/libs.txt) accompany the raw logs. No upstream or product source was modified. No paid CI or remote writes.

## Protocol and evidence distinctions

Reproduce end-to-end: `scripts/tracer.sh <verified-release-directory>`. This stages the exact archive, public upstream Git package members and fixture, runs `blood --db <isolated-db> test fixtures/tracer/tracer_tests.blood`, then `blood --db <isolated-db> build vein_ui.tracer.main -o <binary>`, then `python3 scripts/probe-tracer.py <binary> <new-output-dir>`. The final proof used the same fresh verified archive/staged source from the earlier full script, updating only the fixture to its final candidate and re-running headless tests/build with the same compiler/store. The final native gate ran against that exact rebuilt executable (`tracer-ready`); source hashes confirm the staged fixture equals the committed candidate. The final test session returned `ok listed=0 picked=2 executed=2 passed=2 failed=0 skipped=0 refused=0`; native entrypoint build returned `ok: built vein_ui.tracer.main`. The native gate used the actual executable produced by this build.

The native test launches the same interactive binary with opt-in `VEIN_TRACER_PROBE=1`. It uses the actual AppKit event queue (`NSEvent`), not Blood's `Window.post_event`, no headless event replacement, no global input, and no screen capture of another application. The WindowServer check requests metadata for the one owned window ID. The `CAMetalLayer` device and upstream `offscreen=0` trace are real native submission evidence; renderer readback is not display scanout or compositor capture. `Scene.a11y.speak` checks semantic projection, not VoiceOver.

The candidate protocol was defined before the final native trial: mount and submit, verify own window and actual Apple hardware; require naturally active and key ownership, wait 250ms while pumping the normal event loop, verify native view hit test and event-window identity. Queue Move→Down→Up on the content-sized inset label (mirrors FakeShell replay), require ON commit, queue Space, require OFF commit, settle 500ms, measure 2.5s idle with sample focus and submission counts, perform close, verify `!is_open()`. Gate requires ordered trace, zero Metal drops, matching submit counts, unchanged idle submissions, changed then restored renderer readback, and process exit 0. Loss of input readiness is a failure/blocker, not a reason to reclaim focus or inject through another API.

## Preserved development trials (not final candidate)

- `early-pass/`: initial raw fixed-box, center-click variant, 2.5s idle before click. Actual Mac AppKit/Metal, exit 0, 3 onscreen submissions, no Metal drops, semantic OFF→ON→OFF and matching readbacks, native performClose. The click's fixed hit geometry was too large and the label was at the upper left, so this is architecture feasibility evidence, **not** final geometry/native gate approval. Idle 2510ms with 21.1ms CPU (~0.84% of one core); RSS 89.1MiB, footprint 33.8MiB at end. No exact process-to-start timestamp in this original trial.
- `trial-hug-timeout*`: root-only hugging label logically expanded to the viewport; center click was not a reliable ink target, timed out. Raw trace preserved.
- `trial-fixed-rejected*` and `trial-key-lost*`: 2.5s-idle-before-input protocol confirmed the owned window but could not sustain key focus. Rejected without taking focus back; the latter explicitly logged `key=0`.
- `trial-top-edge-timeout*`: reordered input before idle (so user focus need not be held through the sample); click at (8,8) timed out. The location was close to native chrome; exact cause not proven.
- `trial-inset-immediate-timeout*`: upstream padded content-sized label; native rect and actual WindowServer ownership verified, click at (48,48), immediate dispatch failed to activate. Final protocol checks AppKit active/key, settles the run loop, independently hit-tests the Metal view, confirms event window ownership, then uses the same Move/Down/Up sequence as deterministic replay. These were defined before the final trial, not retrospectively by its outcome. This isolates a test-driver readiness/dispatch difference; the precise cause of the earlier failed activation is not independently proven.

TDD history (red → green; public behavior only): initial mount test failed while the model/draw were absent; minimal mount passed. Replay with intentionally no-op reducer failed on state activation after click, then passed after the toggle reducer. Inset contract failed at original coordinate `0 < 40`, passed after declaring an upstream padded container; content-size contract rejected oversized fixed `160 >= 40`, passed after using raw hugging text in the container. Final replay verifies mount/label and click+keyboard commit sequence; no native host use by tests. Application builds separately with actual pinned compiler.

## Limits

One successful exact full native lane is a tracer result, not repeatability/statistical threshold certification. The prior unsuccessful trials are preserved and not counted as final-source measurements. Human physical input, independently captured window/compositor pixels, native accessibility assistive technology, CJK IME, GPU resident memory, long soak, performance p95/p99, and Windows/Linux native evidence remain open. See contract for actual upstream gaps.
