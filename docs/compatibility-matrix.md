# Vein UI Desktop Compatibility Matrix & Mac Performance Gate (`#20`, `#21`)

**Status:** **Partial Mac arm64 Release Candidate (`#21`)** — qualified on physical **Apple M5 Max (`arm64` macOS 26.5.2 `25F84`, Metal)**; Windows D3D12 (`#3`, `#10`, `#14`) and Linux Vulkan (`#4`, `#11`, `#15`) remain **`BLOCKED`** (no physical host hardware); `#20` 2-hour wall-clock soak remains **partial / pending `--soak-seconds 7200`**.

---

## 1. Frozen Toolchain, Patch & ABI Provenance (`Blood v0.0.22`)

### 1.1 Compiler, Archive & Source Pins

| Component | Identifier / Version | SHA-256 / Git OID |
|---|---|---|
| Compiler Version | `blood 0.0.22 (#609f4152, store vintage #97d9c993)` | — |
| Release Archive (`macos-arm64`) | `blood-0.0.22-macos-arm64.tar.gz` | `c25990eff1787df0a1be04a66173f5f46c32d0c9c90766ec3b28a70d6f17d5c4` |
| Compiler Binary | `toolchain/blood` | `ebe937efe9b4639d2767c8978a81a69ca41f9a3b7ffab14624a953df24d551c4` |
| Standard Store | `std-store/sysroot.k2` | `a3a0b3f0030d78f3f2c8b5f44d7ee8c0202586e443aa8e42e998e649ab2a5d48` |
| Blood Source Commit | `HEAD` | `0d07ddcf89721ce27cff19f8a346029fc0f28937` (`0d07ddc`) |
| `pkg/ui` Tree Object | `0d07ddc:pkg/ui` | `7111e3714d6d4dee768ee731dde412490493e1c9` |

### 1.2 Staged Upstream Patch SHA-256 Manifest

All upstream `pkg/ui` extensions are staged into isolated disposable `build/` workspaces with `.before.sha256` and `.after.sha256` enforcement (`patches/` is never applied in-place to pinned Blood source):

| Stage Script | Patch File | Patch SHA-256 |
|---|---|---|
| `scripts/stage-constraint-flow.sh` | `patches/blood-v0.0.22-flow.patch` | `6a1e315087835017c2ae98fe4102bceaaba8aaef5c104f3a48207a5a9cf05dbb` |
| `scripts/stage-overlay-anchors.sh` | `patches/blood-v0.0.22-anchors.patch` | `00371ebd6ca824d6a27b8b8b4eca1c9ec906e62e8cb5f2b8d9c238ff209a4540` |
| `scripts/stage-planned-grid.sh` | `patches/blood-v0.0.22-planned-grid.patch` | `2f0fb9ca1e10ed69e16ca9331e124ee36c1ae0db2a85ecede29dfb823db77f2f` |
| `scripts/stage-composite-semantics.sh` | `patches/blood-v0.0.22-composite.patch` | `f16ce8e1b98c774a44645d247e548a8104a9bab02417fb47c84375cf31a41a51` |
| `scripts/stage-environment.sh` (env) | `patches/blood-v0.0.22-environment.patch` | `3bcf4c61f057da6f49cf126942d715d3c7ef1b41c0a67574fc243f90d232befd` |
| `scripts/stage-environment.sh` (wheel) | `patches/blood-v0.0.22-wheel-residual.patch` | `afd4b4d1708adb573ae8a94715676ad6f85560a0b4730b94a89555ee0f802566` |
| `scripts/stage-mac-receipts.sh` | `patches/blood-v0.0.22-mac-receipts.patch` | `417d4bcbe73138a8e1449d7556970a499cb6a7cc2e020235dc9492f3fddf12fc` |
| `scripts/stage-mac-input.sh` | `patches/blood-v0.0.22-mac-input.patch` | `42367c10d3125921bea28b092baacd18b1f91b5c1482ae5a923e75f58eba5e4d` |
| `scripts/stage-mac-a11y.sh` | `patches/blood-v0.0.22-mac-a11y.patch` | `0e11b4141a59f2705c033a7d4c8731086e01ad26f20c66c1d9116c4d9c380295` |

### 1.3 Package & Native ABI Contract

- **Portable Engine (`vein_ui_engine` `0.2.0`, `engine/package.blood`)**: depends strictly on `ui`. Contains zero references to `ui.Window`, `ui.WindowHost`, `MacReceiptHost`, or `vein_host_mac`; `vein_ui_engine.native_composite_supported()` returns `false`. Product/component kits remain strictly excluded from `engine/` dependencies.
- **Native Mac Host Adapter (`vein_host_mac` `0.1.0`, `host_mac/package.blood`)**: depends on `ui`, `ui.authority`, `ui.tokens`, `vein_ui_engine`. Bridges `MacSession`, `MacCoreTextSystem`, `MacResourceBridge`, `MacA11yBridge`, and `InputCapabilities.mac_native()`; `vein_host_mac.native_composite_supported()` returns `true`.
- **C ABI Layouts (Verified via `_Static_assert` & `xcrun clang -std=c23 -Werror`)**:
  - `UiMacReceipt` (`ui.MacReceiptRecord`): `64` bytes, `8`-byte aligned.
  - `UiMacReceiptIdentity` (`ui.MacReceiptIdentity`): `24` bytes, `8`-byte aligned.
  - `UiA11yNode`: unchanged `64`-byte layout; `reserved` bits `0..3` encode composite role (`UI_MAC_A11Y_COMP_*`) and bits `4..5` encode tri-state check (`UI_MAC_A11Y_CHECK_*`).
  - `HostEvent.mods`: bits `16..17` encode `UI_BUTTON_LEFT` (`0`), `UI_BUTTON_RIGHT` (`1`), `UI_BUTTON_MIDDLE` (`2`); `EV_SCROLL` carries signed fixed-point `(dx, dy)` horizontal/vertical wheel deltas.

---

## 2. Per-Platform Compatibility Matrix (`#21`)

| Target Platform / Lane | Status | Verified Capabilities | Explicit Gaps / Blockers |
|---|---|---|---|
| **macOS `arm64`** (`Apple M5 Max`, Metal, `macOS 26.5.2 25F84`) | **Qualified (Partial Mac RC)** | Linear `Tree`/`Permit` identity (`#5`), `#27` `MTLDrawable.addPresentedHandler` single-base-drawable receipts, presented geometry (`#6`), displayed-epoch routing & right/middle/wheel (`#7`, `#12`), focus/modal (`#8`), CoreText + `NSTextInputClient` IME & `NSPasteboard` (`#9`), frame pacing/reduced motion (`#16`), AppKit `NSAccessibility` element tree & `EV_A11Y_ACTION` (`#13`), recoverable `ResourcePool` + Metal texture leases (`#17`), 10k virtualized inspector (`#18`), contract replay & offscreen readback (`#19`), 100 `NSWindow` open/present/close cycles & 15s soak (`#20` Mac lane). | 1. **VoiceOver GUI daemon & TCC `AXUIElement`**: `BLOCKED` in headless runner (`VoiceOver` not running, `AXIsProcessTrusted() == false`).<br>2. **Multi-layer overlay atomic receipts**: `mac-receipts` reports `.Unknown` when `overlay_layer` or offscreen targets are active.<br>3. **#20 2-hour wall-clock soak**: `PARTIAL / PENDING` (`15s` verified in gate; full 2h requires `soak_runner.py --soak-seconds 7200`).<br>4. **Sequential 1-in-flight `MacSession` frame interval**: `25.00 ms` p95 (exceeds `16.7 ms` target due to synchronous `addPresentedHandler:` round-trip; pipelined 60Hz `RING_COUNT=3` achieves `16.67 ms` p95 on both `PIPE_BURST` and 3s `LIVE_DONE`). |
| **Windows `x64` D3D12** (`#3`, `#10`, `#14`, `#12`, `#17`, `#20`) | **`BLOCKED`** | None executed on this host. | No physical Windows `x64` + D3D12 hardware available. WARP and compile-only checks are not substituted for physical qualification. |
| **Linux `x64`/`arm64` Wayland & X11 Vulkan** (`#4`, `#11`, `#15`, `#12`, `#17`, `#20`) | **`BLOCKED`** | None executed on this host (`linux-dpi` planning only). | No physical Linux Wayland/X11 + Vulkan hardware available. `lavapipe`/headless is not substituted for physical qualification. |
| **Web / iOS / Android** (`#22`–`#24`) | **Deferred Post-RC Optional** | Out of scope for Desktop RC (`#21`). | Explicitly deferred pending post-RC authorization (`#22`–`#24`). |

---

## 3. Frozen `#20` Workload & Mac Ceilings (Pre-Declared Before Tuning)

### 3.1 Frozen Workload (`vein_desktop_gate` Workload v1)
- **Dataset**: `10,240` deterministic records (`INSPECTOR_SEED = 0x5EED0018`, `splitmix64`), stable non-zero keys `1..=10240`, severities (`Ok`/`Warn`/`Crit`), `16` histogram buckets.
- **Virtualized List (`KeyedList`)**: `340x220` pt viewport (`48` pt overscan; resizing to `440x260` pt during active burst), `realized_count <= 28`.
- **Chart + Texture**: `16` retained `NodeKind.Rect` bars + reusable `ui.canvas.Ctx` (`CTX_STROKES = 256`, `CTX_TRIS = 128`, `0`-alloc reuse) + `1` `64x64` RGBA8 Metal texture (`16,384` bytes) managed via `ResourcePool` / `SurfaceLifecycle`.
- **Host / Text / Receipts**: Real `NSWindow` (`SurfaceMode.Standard {}`), `MacCoreTextSystem`, and `#27` `MacReceiptHost` (`MTLDrawable` `presentedTime > 0`).

### 3.2 Pre-Declared Mac Ceilings & Raw Measured Results

Executed via `bash scripts/desktop-gate.sh <PIN>` (`fixtures/desktop-gate/soak_runner.py`, default `--soak-seconds 15`):

| Metric | Pre-Declared Ceiling / Target | Raw Measured Result (Apple M5 Max, macOS 26.5.2) | Trials / Details | Status |
|---|---|---|---|---|
| **Cold Start (`p95`)** | `<= 1000.0 ms` (`1 s`) | `p50 = 72.19 ms`, **`p95 = 259.96 ms`**, `max = 259.96 ms` | `10/10` passed (`0` failed); trial 0 = `259.96 ms` (cold Metal pipeline), trials 1–9 = `54.49–98.08 ms` | **PASS** |
| **Input-to-Visible (`p95`)** | `<= 100.0 ms` | `p50 = 25.00 ms`, **`p95 = 32.40 ms`**, `p99 = 34.73 ms`, `max = 34.73 ms` | `20/20` passed (`0` failed); pointer/select/scroll + `Field` edit -> `#27` `MTLDrawable` receipt | **PASS** |
| **Idle Single-Core CPU%** | `<= 1.0%` | **`0.462%`** (`91.49 ms` user + `43.81 ms` sys; steady-state `proc_pid_rusage` delta over `4.00 s`) | `submits_delta = 0`, `encodes_delta = 0`, `disarmed = 1` (`FrameSchedule.should_disarm()`) | **PASS** |
| **Live 60Hz Single-Core CPU%** | `<= 5.0%` | **`3.540%`** (steady-state `proc_pid_rusage` delta after warmup over `3.01 s`, `180` frames) | Measured via live `proc_pid_rusage` + `mach_timebase_info` on active 60Hz 10k window | **PASS** |
| **60Hz Frame Interval — Sequential `#27` Ping-Pong** | `<= 16.7 ms` design target | `p50 = 25.00 ms`, **`p95 = 25.00 ms`**, `p99 = 91.67 ms`, `max = 91.67 ms` (`jank >16.7ms = 60/60`, `>33.3ms = 1/60`) | `MacSession` / `DisplayedLatch` 1-in-flight synchronous `addPresentedHandler:` round-trip across 120Hz (`8.33 ms`) ProMotion vblanks; CPU `step_p50 = 0.35 ms`, `step_p95 = 0.55 ms` | **EXCEEDS TARGET (Sync Ping-Pong)** |
| **60Hz Frame Interval — Pipelined (`RING_COUNT=3`)** | `<= 16.7 ms` design target | `PIPE_BURST` (60f): `p50 = 16.67 ms`, **`p95 = 16.67 ms`**, `p99 = 33.33 ms`, `jank >16.7ms = 1/60`, `>33.3ms = 0/60` (`step_p95 = 0.09 ms`)<br>`LIVE_DONE` (180f): `p50 = 16.67 ms`, **`p95 = 16.67 ms`**, `p99 = 25.00 ms`, `jank >16.7ms = 5/180` (`step_p95 = 0.22 ms`) | `ui.Window` + `MacReceiptHost` overlapping `<= 2` in-flight drawables at `16.667 ms` cadence (`2.8%` 1-vblank slip on 3s `LIVE_DONE`) | **PASS** |
| **100 Real `NSWindow` Cycles** | `100/100` clean, `0` leaks | **`100/100` completed**, `0` failed, `leaked_leases = 0`, `leaked_gpu = 0` | `total = 10.61 s`, `cold_p50 = 74.51 ms`, `cold_p95 = 103.11 ms`; RSS settled `97.64 -> 99.80 MiB` (cycles 10→100) | **PASS** |
| **Wall-Clock Soak** | `7200 s` (2h) full; `15 s` gate default | `15.14 s`, `478` frames, `5` Metal texture replacements, `leaked_leases = 0`, `leaked_gpu = 0` | RSS `92.06 -> 87.95 MiB` (max `92.73 MiB`), `step_p95 = 1.08 ms` | **PARTIAL (`15s / 7200s`; pending `--soak-seconds 7200`)** |

### 3.3 Separated Memory Breakdown (CPU Physical/RSS vs Blood Heap vs GPU/Metal UMA)

Pinned Blood `v0.0.22` does not export `MTLDevice.currentAllocatedSize` in `ui_host_abi.h`; therefore GPU/Metal UMA memory is measured directly via macOS `/usr/bin/footprint` (`IOAccelerator` + `IOSurface` + `CoreAnimation` dirty/reclaimable regions) alongside `MacResourceStats` (`live_bytes_estimate`) and `proc_pid_rusage` / `ru_maxrss`:

| Phase | Process Peak RSS (`ru_maxrss`) | OS Physical Footprint (`footprint`) | GPU / Metal UMA (`footprint` `IOAccelerator` + `IOSurface` + `CoreAnimation`) | Vein `ResourcePool` Lease Bytes | Blood Allocator Churn (`std.perf.heap_bytes()`, cumulative) |
|---|---|---|---|---|---|
| `bench` (live 10k + sync & pipelined) | `100.42 MiB` (`105,299,968 B`) | `216.00 MiB` (peak `224.13 MiB`) | `28.25 MiB` dirty (`IOSurface` `24.00 MiB`, `IOAccelerator` `3.56 MiB`, `CoreAnimation` `0.69 MiB`) | `16,384 B` (`64x64` RGBA8, `0` leaked) | `77.73 MiB` (`37,281` allocs) |
| `idle` (4s disarmed, `0` draws) | `92.39 MiB` (`96,878,592 B`) | `44.00 MiB` | `7.25 MiB` dirty + `2.23 MiB` reclaimable (`IOSurface` `5.44 MiB`, `IOAccelerator` `1.41 MiB`, `CoreAnimation` `0.41 MiB`) | `16,384 B` (`0` leaked) | — |
| `live` (3s 60Hz, 180 frames) | `89.09 MiB` (`93,421,568 B`) | `189.00 MiB` | `10.97 MiB` dirty (`IOSurface` `6.88 MiB`, `IOAccelerator` `3.69 MiB`, `CoreAnimation` `0.41 MiB`) | — | — |
| `cycles` (100 `NSWindow` open/close) | `100.02 MiB` (`104,873,984 B`) | `210.00 MiB` | `23.22 MiB` dirty (`IOSurface` `19.00 MiB`, `IOAccelerator` `3.56 MiB`, `CoreAnimation` `0.66 MiB`) | `16,384 B`/cycle (`0` leaked across 100/100) | `529.66 MiB` cumulative across 100 cycles |
| `soak` (15s, 478 frames, 5 uploads) | `92.73 MiB` (`97,239,040 B`) | `192.00 MiB` | `10.44 MiB` dirty (`IOSurface` `6.31 MiB`, `IOAccelerator` `3.72 MiB`, `CoreAnimation` `0.41 MiB`) | `16,384 B` active (`0` leaked) | `108.93 MiB` (`164,259` allocs) |

---

## 4. Verification Status Summary

- `bash scripts/desktop-gate.sh <PIN>` (default `--soak-seconds 15`): **PASS** (`3/3` unit/contract tests, `10/10` cold trials, `20/20` input trials, `100/100` `NSWindow` cycles, `0` leaked leases/GPU textures; `#20` explicitly flagged `PARTIAL_PENDING_2H_SOAK` until run with `--soak-seconds 7200`).
- `bash scripts/mac-inspector.sh <PIN>`: **PASS** (`5/5` portable tests + native 10k Metal inspector).
- `bash scripts/identity.sh <PIN>`: **PASS** (positive + 7 compiler-negative linearity/copy checks).
