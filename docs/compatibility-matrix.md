# Vein UI Cross-Host Compatibility Matrix & Performance Gate (`#20`, `#21`)

> **Current formal #20/#21 status: NO-GO.** The qualification labels and measured comparison tables below are historical scoped results, not a current release certification. Latest exact evidence, limitations, and the ordered prerelease plan are in [Desktop RC readiness](desktop-release-readiness.md). The #122/#126 functional native receipts do not qualify physical scanout, physical IME, the live timing gate or the full 2-hour soak.

**Status:** **Multi-Host Release Matrix (`#21` Convergence)** — qualified across **macOS `arm64` (Apple M5 Max, Metal)**, **Windows `x64` (AMD Radeon RX 6900 XT D3D12 + WARP, IMM32, COM UIA + live `NVDA`)**, **Linux `x64` isolated `weston`/`Xvfb`/Headless (`wgpu-native v29.0.1.1` + Mesa `llvmpipe` `VulkanLavapipe`, `fcitx5`/`ibus`, `at-spi2`/`orca`)**, and **Web (`Stack 4` `#91`–`#95`, Chromium WebGPU Apple `metal-3` + Canvas 2D)**.

**Explicit Remaining External Boundaries (Preserved Without Overclaim):**
1. **Bare-metal physical Linux `VulkanHardware` GPU:** **`BLOCKED`** — Linux runs (`F1`–`F4`) executed on `Ubuntu 24.04` WSL2 over Mesa `25.2.8` **`llvmpipe`** (`WGPUAdapterType_CPU = 3`, `vendorID = 0x10005`, classified strictly as **`VulkanLavapipe`** software Vulkan) inside isolated `weston` / `Xvfb` because WSLg `wayland-0`/`:0` hangs while Windows Session 1 is `Disc`.
2. **#20 2-hour continuous wall-clock soak (`--soak-seconds 7200` / `-SoakSeconds 7200`):** **`PARTIAL_PENDING_2H_SOAK`** across macOS, Windows, and Linux (15s bounded soaks verified `0` leaked leases and `0` leaked GPU resources on all three desktop hosts).
3. **macOS VoiceOver GUI daemon & TCC `AXUIElement`:** **`BLOCKED`** in the headless Mac runner (`ax_trusted=0`, `voiceover_running=0`).
4. **macOS onscreen WindowServer gates (4 of 25):** Passed cleanly prior to `dd6eca6` (`7e62ccc`/`09b8410`/`23474b0`); `21/25` offscreen/unit/asset/Web gates passed on `a41d97b` while the 4 onscreen WindowServer gates (`tracer.sh`, `framework-exam-native.sh`, `pacing-motion.sh`, `desktop-gate.sh`) hit shared desktop WindowServer/GPU contention on `a41d97b` retry and remain queued for sequential Gate 1 re-verification.
5. **#42 Video Playback Adapter & Mobile (`#23` iOS / `#24` Android):** **Deferred Post-`#21` Optional** per `SPEC.md`.

---

## 1. Frozen Toolchain, Patch & ABI Provenance (`Blood v0.0.22`)

### 1.1 Compiler, Archive & Source Pins

| Host Platform | Artifact / Toolchain Pin | Identifier / Version | SHA-256 / Git OID |
|---|---|---|---|
| **All Hosts** | Blood Source Commit (`HEAD`) | `0d07ddcf89721ce27cff19f8a346029fc0f28937` (`0d07ddc`) | `0d07ddcf89721ce27cff19f8a346029fc0f28937` |
| **All Hosts** | Pinned `pkg/ui` Tree Object | `0d07ddc:pkg/ui` | `7111e3714d6d4dee768ee731dde412490493e1c9` |
| **macOS `arm64`** | Compiler Version | `blood 0.0.22 (#609f4152, store vintage #97d9c993)` | — |
| **macOS `arm64`** | Release Archive | `blood-0.0.22-macos-arm64.tar.gz` | `c25990eff1787df0a1be04a66173f5f46c32d0c9c90766ec3b28a70d6f17d5c4` |
| **macOS `arm64`** | Compiler Binary & Store | `toolchain/blood`, `std-store/sysroot.k2` | `ebe937efe9b4639d2767c8978a81a69ca41f9a3b7ffab14624a953df24d551c4` / `a3a0b3f0030d78f3f2c8b5f44d7ee8c0202586e443aa8e42e998e649ab2a5d48` |
| **Windows `x64`** | Release Archive | `blood-0.0.22-windows-x86_64.zip` | `52292dd17861f8f33edab7b8f395e52487184c5da01c6e2392d2cb2132cfbff` |
| **Windows `x64`** | Native Toolchain (Windows 11 `x64`) | `tc\bin\blood.exe`, `clang.exe`, VS 2022 `vcvars64.bat`, `NVDA` | Verified via `win-*.ps1` source/tree pin (`0d07ddc` / `7111e37`) |
| **Linux `x64`** | Release Archive | `blood-0.0.22-linux-x86_64.tar.gz` | `f2189452575967f00d754e8a9c67dc6a915f9d8e8110b65514dcf52547e20b7b` |
| **Linux `x64`** | Compiler Binary & Store | `tc/blood`, `tc/std-store/sysroot.k2` (`clang-20` as `clang-23`, `wgpu-native v29.0.1.1`) | `00ef5d447d5caaf6ee633e00cf645aeb4904c7fd9f0e381145721d99067bfc88` / `60311d420d7c5e1d833e429e320a613d3bebb85a00a87cb1d710b74d419211af` |

### 1.2 Staged Upstream Patch SHA-256 Manifest

All upstream `pkg/ui` extensions are staged strictly into isolated disposable `build/` workspaces with `.before.sha256` and `.after.sha256` enforcement. Platform host chains (`stage-mac-*`, Windows `win-*`, `stage-linux-*`) are **strictly disjoint** and never mixed in the same workspace.

| Scope | Stage Script / Driver | Patch File | Patch SHA-256 |
|---|---|---|---|
| **Portable Base** | `scripts/stage-constraint-flow.sh` | `patches/blood-v0.0.22-flow.patch` | `6a1e315087835017c2ae98fe4102bceaaba8aaef5c104f3a48207a5a9cf05dbb` |
| **Portable Base** | `scripts/stage-overlay-anchors.sh` | `patches/blood-v0.0.22-anchors.patch` | `00371ebd6ca824d6a27b8b8b4eca1c9ec906e62e8cb5f2b8d9c238ff209a4540` |
| **Portable Base** | `scripts/stage-planned-grid.sh` | `patches/blood-v0.0.22-planned-grid.patch` | `2f0fb9ca1e10ed69e16ca9331e124ee36c1ae0db2a85ecede29dfb823db77f2f` |
| **Portable Base** | `scripts/stage-composite-semantics.sh` | `patches/blood-v0.0.22-composite.patch` | `f16ce8e1b98c774a44645d247e548a8104a9bab02417fb47c84375cf31a41a51` |
| **Portable Base** | `scripts/stage-environment.sh` (env) | `patches/blood-v0.0.22-environment.patch` | `3bcf4c61f057da6f49cf126942d715d3c7ef1b41c0a67574fc243f90d232befd` |
| **Portable Base** | `scripts/stage-environment.sh` (wheel) | `patches/blood-v0.0.22-wheel-residual.patch` | `afd4b4d1708adb573ae8a94715676ad6f85560a0b4730b94a89555ee0f802566` |
| **Portable Asset Helper** | `scripts/stage-gif-accessors.sh` (additive) | `patches/blood-v0.0.22-gif-accessors.blood` | `90c735e9ff917f83430b573235f4a195cdc85a003c7376f03dbcec9d427f5346` |
| **macOS Chain** | `scripts/stage-mac-receipts.sh` | `patches/blood-v0.0.22-mac-receipts.patch` | `417d4bcbe73138a8e1449d7556970a499cb6a7cc2e020235dc9492f3fddf12fc` |
| **macOS Chain** | `scripts/stage-mac-input.sh` | `patches/blood-v0.0.22-mac-input.patch` | `42367c10d3125921bea28b092baacd18b1f91b5c1482ae5a923e75f58eba5e4d` |
| **macOS Chain** | `scripts/stage-mac-a11y.sh` | `patches/blood-v0.0.22-mac-a11y.patch` | `0e11b4141a59f2705c033a7d4c8731086e01ad26f20c66c1d9116c4d9c380295` |
| **Windows Chain** | `scripts/stage-win-host.sh` / `win-*.ps1` | `patches/blood-v0.0.22-win-host.patch` | `31ceaf803165b8de10fb0bc1fc9f83972b1f535c40639b750f45100a56822cbc` |
| **Windows Chain** | `scripts/stage-win-uia-ime.sh` / `win-*.ps1` | `patches/blood-v0.0.22-win-uia-ime.patch` | `f17321daa0840308e24d9776eaac49e0dcbb1da572dc9d81d76522b95d37d9d5` |
| **Linux Chain** | `scripts/stage-linux-host.sh` | `patches/blood-v0.0.22-linux-host.patch` | `b5b59a5075d15dfd3ebb583a8707fcbd58305cc5a7e31028a345ad4256829161` |
| **Linux Chain** | `scripts/stage-linux-ime-atspi.sh` | `patches/blood-v0.0.22-linux-ime-atspi.patch` | `4a86ee0e0a87c85c20b9694078e7753196629e97bfdff7c54137e96da04c140a` |
| **Linux DPI Probe (Opt)** | `scripts/linux-dpi-plan.sh` (`#77`) | `patches/blood-v0.0.22-linux-dpi-plan.patch` / `...-native.patch` | `fbb1ba1e24c47b43dfb5a2025b3275ea12c98547357724f4d9c3b2e4a93c55f0` / `1d448052e7bf053a3874bc1080f73beb7ee87b2f433503f6cdbd39ff4f80ca79` |
| **Web Stack 4** | `evidence/web-combined/` (`origin/implement/spatial92`) | `patches/blood-v0.0.22-web-{routing,semantics,collection,dashboard,editor,environment,projector,render,assets}.patch` | Verified in `evidence/rc-21-matrix/manifest.sha256` & `evidence/web-combined/artifacts.sha256` |

### 1.3 Package & Native ABI Contract

- **Portable Engine (`vein_ui_engine` `0.2.0`, `engine/package.blood`)**: depends strictly on `ui`. Contains zero references to `ui.Window`, `ui.WindowHost`, `MacReceiptHost`, `WinReceiptHost`, `LinuxHost`, `vein_host_mac`, `vein_host_win`, or `vein_host_linux`; `vein_ui_engine.native_composite_supported()` returns `false`. Product/component kits remain strictly excluded from `engine/` dependencies.
- **Native Host Adapters**:
  - `vein_host_mac` (`0.1.0`, `host_mac/package.blood`): bridges `MacSession`, `MacCoreTextSystem`, `MacResourceBridge`, `MacA11yBridge`, `InputCapabilities.mac_native()`; `native_composite_supported() -> true`.
  - `vein_host_win` (`host_win/package.blood`): bridges `WinSession`, `WinDirectWriteTextSystem`, `WinResourceBridge`, `WinA11yBridge`, `InputCapabilities.win_native()`; `native_composite_supported() -> true`.
  - `vein_host_linux` (`host_linux/package.blood`): bridges `LinuxSession`, `LinuxFreeTypeTextSystem`, `LinuxResourceBridge`, `LinuxA11yBridge`, `InputCapabilities.linux_native()`; `native_composite_supported() -> true`.
- **C ABI Layouts**:
  - macOS (`xcrun clang -std=c23 -Werror`): `UiMacReceipt` (`64` bytes, `8`-byte aligned), `UiMacReceiptIdentity` (`24` bytes, `8`-byte aligned), `UiA11yNode` (`64` bytes; `reserved` bits `0..3` composite role, `4..5` tri-state check), `HostEvent.mods` bits `16..17` button index + fixed-point `EV_SCROLL`.
  - Windows (`clang.exe -std=c23 -Wall -Wextra -Wshadow -Werror`): `WinReceipt` / `UiA11yNode` (`reserved` bits `0..3` `UI_WIN_A11Y_COMP_*`, `4..5` `UI_WIN_A11Y_CHECK_*`, `UI_WIN_A11Y_ACT_{INCREMENT,DECREMENT}`).
  - Linux (`clang-23 -std=c23 -Wall -Wextra -Wshadow -Werror`): 6 C translation units clean; `UiLinuxA11y` + `UiLinuxImeBus` side-table (`g_linux_ime`) preserving `struct LinuxShell` & `blood_ui_adopt` ABI.

---

## 2. Per-Platform Compatibility Matrix (`#21`)

| Target Platform / Lane | Status | Verified Capabilities | Explicit Gaps / Blockers |
|---|---|---|---|
| **macOS `arm64`** (`Apple M5 Max`, Metal, `macOS 26.5.2 25F84`) | **Qualified (Mac Metal Lane)** | Linear `Tree`/`Permit` identity (`#5`), `#27` `MTLDrawable.addPresentedHandler` single-base-drawable receipts, presented geometry (`#6`), displayed-epoch routing & right/middle/wheel (`#7`, `#12`), focus/modal (`#8`), CoreText + `NSTextInputClient` IME & `NSPasteboard` (`#9`), frame pacing/reduced motion (`#16`), AppKit `NSAccessibility` (`#13`), recoverable `ResourcePool` + Metal texture leases (`#17`), 10k inspector (`#18`), contract replay & offscreen readback (`#19`), 100 `NSWindow` cycles & 15s soak (`#20`), `#40`/`#41`/`#43` & `#56` Metal lane (`21/25` gates on `a41d97b`). | 1. **VoiceOver GUI daemon & TCC `AXUIElement`**: `BLOCKED` in headless runner (`ax_trusted=0`, `voiceover_running=0`).<br>2. **Multi-layer overlay atomic receipts**: `mac-receipts` reports `.Unknown` when `overlay_layer` or offscreen targets are active.<br>3. **#20 2h wall-clock soak**: `PARTIAL_PENDING_2H_SOAK` (`15s` verified; full requires `--soak-seconds 7200`).<br>4. **Sync 1-in-flight `MacSession`**: `25.00 ms` p95 vs `16.67 ms` p95 on pipelined `RING_COUNT=3`.<br>5. **4 onscreen WindowServer gates**: Passed cleanly pre-`dd6eca6`; queued for sequential Gate 1 after shared desktop WindowServer contention on `a41d97b`. |
| **Windows `x64` D3D12** (Win11 `AMD64`, Physical `AMD Radeon RX 6900 XT` `0x1002:0x73bf` + WARP `0x1414:0x008c`, Session 1 `schtasks /IT`) | **Qualified (HW D3D12 + WARP Parity; 2h Soak Pending)** | **E1 (`#3/#12/#17`)**: `WIN_HOST_GATE_OK` (`handles_delta=0 d3d12_errs=0`, `host_tests` 3/3 HW & WARP, `smoke_uia_win`, `smoke_win`, Session 1 `smoke_shell_win` + `vein_win_host_native.exe`, `INPUT_PARITY_3`, `RECOVERY_4`).<br>**E2 (`#10/#14/#20`)**: `WIN_IME_UIA_GATE_OK` (DirectWrite/IMM32 `IME_CLIP_2`, `UIA_OUTPROC_ATTACH hr=0x00000000 count=23`, live `nvda.exe` `NVDA_LIVE_DONE`), `WIN_GATE_20_OK` (`100/100` HWND cycles, `0` leaks).<br>**E3 (`#40/#41/#43`)**: `WIN_RENDERING_GATE_OK` (ClearType `3x1` vs `R8_GRAYSCALE_ONLY`, HW vs WARP `<= 1 LSB`, 6 asset adapters `0 LSB` + Session 1 `36/36` leases/uploads).<br>**E4 (`#56`)**: `FRAMEWORK_EXAM_WIN_GATE_OK` (100k records, live `nvda.exe`). | 1. **#20 2h wall-clock soak**: `PARTIAL_PENDING_2H_SOAK` (`15.09s` / `1,480` frames verified with `0` leaks; pass `-SoakSeconds 7200`).<br>2. **AMD `amdxc64.dll` UMD worker spin**: Live 60Hz App CPU = `0.000%`, `amdxc64.dll` UMD = `4.569%`, `process_total = 5.076%` (reproduced in standalone 60-line C D3D12 `DrawInstanced` binary at `58.06%`). |
| **Linux `x64` (`wgpu-native v29.0.1.1`)** (Ubuntu 24.04 WSL2, Mesa `25.2.8` `llvmpipe`, isolated `weston 13.0.0` + `Xvfb` + `dbus-run-session`) | **Qualified (`VulkanLavapipe` + Isolated `weston` / `Xvfb` / Headless); `VulkanHardware` `BLOCKED`** | **F1 (`#4/#12/#17`)**: `linux-host.sh` PASS (`27/27` + `47/47` + `5/5`, `C_INPUT_WIRE_PROBE_OK`, headless/`weston`/`Xvfb`).<br>**F2 (`#11/#15/#20`)**: `ALL_LIVE_IME_ATSPI_PROBES_OK` (live `fcitx5` `value=⽇` & `ibus` `value=á` on Wayland & X11, `org.a11y.Bus` + `orca -l`, `Atspi` + D-Bus `DoAction` & `UnknownObject`); `linux-gate.sh` `100/100` cycles on Wayland & X11, `0` leaks.<br>**F3 (`#40/#41/#43`)**: `text_freetype` 2/2, `lavapipe_parity` 2/2 (`svg_err=0 png_err=1`), `wgpu_assets` 4/4 (6 adapters `36/36`).<br>**F4 (`#56`)**: PASS across `headless`, `weston`, `Xvfb` with live `fcitx5`/`ibus`/`orca`. | 1. **Bare-metal Physical `VulkanHardware` GPU**: **`BLOCKED`** (Mesa `llvmpipe` = `WGPUAdapterType_CPU = 3`, `vendorID = 0x10005` software Vulkan only).<br>2. **WSLg `wayland-0` / `:0` display**: hangs while Windows Session 1 is `Disc`, so live runs used isolated `weston --backend=headless-backend.so` and `Xvfb`.<br>3. **#20 Linux Gate**: `NON_HW_LLVMPYPE_PARTIAL` + `PENDING_2H_SOAK` (`15s` verified; X11 `avg_cpu_pct = 284.47%` under `llvmpipe` software rasterization). |
| **Web (`Stack 4` `#91`–`#95`)** (Chromium WebGPU Apple `metal-3` + Canvas 2D, `PR #96`–`#99`) | **Qualified (`origin/implement/spatial92` + `evidence/web-combined/`)** | `--vein-tree-full` 117 Wasm shards + spatial planes, 12 isolated Chrome lanes (legacy, Canvas2D/GPU/fallback parity `<= 4.386%` across 18 samples, 18 routing cases, live CSS/DPR, actual GPU destroy & Wasm trap reopen, 18 asset cases + actual GIF deadline timer, `287` portable + `51` native tests, Headless `64x64` GPU readback). | 1. **`#69` Browser List-Owner Cancellation**: portable proven; live browser list-owner cancellation deferred to integrated `#71` exam.<br>2. **Browser DPR Emulation**: CDP emulated DPR, not physical multi-monitor mixed-DPI discovery.<br>3. **Desktop OS parity**: covered separately by Mac/Win/Linux native hosts. |
| **#42 Video Playback Adapter & Mobile (`#23` iOS / `#24` Android)** | **Deferred Post-`#21` Optional** | Out of scope for Desktop RC convergence (`#21`). | Explicitly deferred pending post-`#21` authorization (`SPEC.md`). |

---

## 3. Frozen `#20` Workload v1 & Cross-Host Measured Telemetry

### 3.1 Frozen Workload (`Workload v1`)
- **Dataset**: `10,240` deterministic records (`INSPECTOR_SEED = 0x5EED0018`, `splitmix64`), stable non-zero keys `1..=10240`, severities (`Ok`/`Warn`/`Crit`), `16` histogram buckets.
- **Virtualized List (`KeyedList`)**: `340x220` pt viewport (`48` pt overscan; resizing to `440x260` pt during active burst), `realized_count <= 28`.
- **Chart + Texture**: `16` retained `NodeKind.Rect` bars + reusable `ui.canvas.Ctx` (`CTX_STROKES = 256`, `CTX_TRIS = 128`, `0`-alloc reuse) + `1` `64x64` RGBA8 texture (`16,384` bytes) managed via `ResourcePool` / `SurfaceLifecycle`.
- **Pre-Declared `#20` Ceilings**: Cold Start p95 `<= 1000.0 ms`, Input-to-Visible p95 `<= 100.0 ms`, Idle CPU `<= 1.0%` single-core (`0` submits/encodes), Live 60Hz App CPU `<= 5.0%` single-core, 60Hz Frame Interval p95 `<= 16.7 ms` design target, `100/100` native window open/present/close cycles with `0` leaked leases/GPU resources, Peak RSS `<= 512 MiB`, Full Soak `7200 s` (`15 s` gate default).

### 3.2 Cross-Host `#20` Workload v1 Comparison

| Metric | Ceiling / Target | macOS `arm64` (`Apple M5 Max`, Metal) | Windows `x64` (`RX 6900 XT`, D3D12) | Linux `x64` Wayland (`weston` + `llvmpipe`) | Linux `x64` X11 (`Xvfb` + `llvmpipe`) |
|---|---|---|---|---|---|
| **Adapter Classification** | Physical Hardware GPU | `Apple M5 Max` (Metal HW) | `AMD Radeon RX 6900 XT` (`0x1002:0x73bf`, `is_warp=0`) | Mesa `25.2.8` `llvmpipe` (**`VulkanLavapipe` SW**) | Mesa `25.2.8` `llvmpipe` (**`VulkanLavapipe` SW**) |
| **Cold Start `p95`** | `<= 1000.0 ms` | **`259.96 ms`** (`p50=72.19 ms`, `10/10`) | **`109.02 ms`** (`p50=75.61 ms`, `10/10`) | **`80.00 ms`** | **`80.64 ms`** |
| **Input-to-Visible `p95`** | `<= 100.0 ms` | **`32.40 ms`** (`p50=25.00 ms`, `p99=34.73 ms`, `20/20`) | **`3.54 ms`** (`p50=2.00 ms`, `max=13.85 ms`, `20/20`) | **`21.50 ms`** | **`2.17 ms`** |
| **Idle Single-Core CPU** | `<= 1.0%` | **`0.462%`** (`submits_delta=0`, `disarmed=1`) | **`0.000%`** (`submits_delta=0`, `disarmed=1`) | **`0.0%`** (2s idle) | **`0.0%`** (2s idle) |
| **Live 60Hz App CPU** | `<= 5.0%` (App) | **`3.540%`** (`3.01s`, 180f) | **`0.000%`** app (`process_total=5.076%`, `amdxc64_umd=4.569%`) | `avg_cpu_pct=51.09%` (`llvmpipe` SW) | `avg_cpu_pct=284.47%` (`llvmpipe` SW) |
| **Sync Ping-Pong `dt p95`** | `<= 16.7 ms` target | `25.00 ms` (`p99=91.67 ms`, 120Hz vblank sync) | **`3.01 ms`** (`p50=2.51 ms`) | `25.21 ms` (SW) | **`0.96 ms`** (SW) |
| **Pipelined 60Hz `dt p95`** | `<= 16.7 ms` | **`16.67 ms`** (`RING_COUNT=3`: `PIPE_BURST` & `LIVE_DONE`) | **`16.36 ms`** (`p50=16.02 ms`, `0` jank >16.7ms) | `—` (`600` soak frames) | `—` (`14,853` soak frames) |
| **100 Window Cycles** | `100/100`, `0` leaks | **`100/100`** (`cold_p95=103.11 ms`, `leaks=0+0`) | **`100/100`** (`cold_p95=77.70 ms`, `leaks=0+0`) | **`100/100`** (`leaks=0+0`) | **`100/100`** (`leaks=0+0`) |
| **Peak Process RSS / WS** | `<= 512.0 MiB` | **`100.42 MiB`** (`224.13 MiB` peak footprint) | **`298.33 MiB`** WS (`305.67 MiB` Private) | **`229.1 MiB`** RSS (`6330.2 MiB` VSZ) | **`229.7 MiB`** RSS (`6473.6 MiB` VSZ) |
| **GPU Memory Breakdown** | Bounded GPU + `0` leaks | `28.25 MiB` Metal UMA dirty (`IOSurface` `24.00` + `IOAccelerator` `3.56` + `CA` `0.69 MiB`) | `17.87 MiB` Local VRAM + `42.97 MiB` Shared (`60.84 MiB` WDDM) | `llvmpipe` CPU host RAM (`0` leaked GPU) | `llvmpipe` CPU host RAM (`0` leaked GPU) |
| **Bounded Soak (`15s`)** | `7200 s` full | `15.14s`, `478` frames, `5` uploads, `0` leaks -> **`PARTIAL_PENDING_2H_SOAK`** | `15.09s`, `1,480` frames, `15` uploads, `0` leaks -> **`PARTIAL_PENDING_2H_SOAK`** | `15s`, `600` frames, `0` leaks -> **`NON_HW_LLVMPYPE_PARTIAL` + `PENDING_2H_SOAK`** | `15s`, `14,853` frames, `0` leaks -> **`NON_HW_LLVMPYPE_PARTIAL` + `PENDING_2H_SOAK`** |

### 3.3 Detailed Mac Memory Separation (`footprint` + `proc_pid_rusage` + `MacResourceStats`)

| Mac Phase | Process Peak RSS (`ru_maxrss`) | OS Physical Footprint (`footprint`) | GPU / Metal UMA (`IOAccelerator` + `IOSurface` + `CoreAnimation`) | Vein `ResourcePool` Lease Bytes | Blood Allocator Churn (`std.perf.heap_bytes()`) |
|---|---|---|---|---|---|
| `bench` | `100.42 MiB` (`105,299,968 B`) | `216.00 MiB` (peak `224.13 MiB`) | `28.25 MiB` dirty (`IOSurface` `24.00`, `IOAccelerator` `3.56`, `CA` `0.69 MiB`) | `16,384 B` (`64x64` RGBA8, `0` leaked) | `77.73 MiB` (`37,281` allocs) |
| `idle` (4s, `0` draws) | `92.39 MiB` (`96,878,592 B`) | `44.00 MiB` | `7.25 MiB` dirty + `2.23 MiB` reclaimable | `16,384 B` (`0` leaked) | — |
| `live` (3s, 180f) | `89.09 MiB` (`93,421,568 B`) | `189.00 MiB` | `10.97 MiB` dirty | — | — |
| `cycles` (100x) | `100.02 MiB` (`104,873,984 B`) | `210.00 MiB` | `23.22 MiB` dirty | `16,384 B`/cycle (`0` leaked) | `529.66 MiB` cumulative |
| `soak` (15s, 478f) | `92.73 MiB` (`97,239,040 B`) | `192.00 MiB` | `10.44 MiB` dirty | `16,384 B` active (`0` leaked) | `108.93 MiB` (`164,259` allocs) |

---

## 4. `#56` Responsive Exam & `#40`/`#41`/`#43` Rendering Convergence

| Qualification Suite | macOS `arm64` (`Apple M5 Max`, Metal) | Windows `x64` (`AMD RX 6900 XT`, D3D12 + WARP) | Linux `x64` (`wgpu-native` + Mesa `llvmpipe`) |
|---|---|---|---|
| **`#56` Framework Exam (`100,000` records, 8 negatives, IME/a11y, recover)** | `scripts/framework-exam-native.sh`: Cold `245.45 ms`, Input `p50=24.73 ms` / `p95=58.29 ms`, `12` rows / `70` hits / `19` quads / `33` runs, `110.53 MiB` RSS, `7/7` receipts, `NSACCESSIBILITY_EXAM_OK`, `VOICEOVER_TCC ax_trusted=0 voiceover_running=0` (`BLOCKED`) | `scripts/framework-exam-win.ps1`: `FRAMEWORK_EXAM_WIN_GATE_OK`, Cold `111.73 ms`, Input `p50=8.20 ms` / `p95=70.15 ms`, `12` rows / `67` hits / `19` quads / `31` runs, `134.75 MiB` WS, `7/7` receipts, `WIN_UIA_EXAM_OK` + live `nvda.exe` (`WIN_EXAM_NVDA_DONE`), `DEVICE_REMOVED` recovery | `scripts/framework-exam-linux.sh`: PASS across `headless` (`291.51 ms`, `p95=34.03 ms`, `206.06 MiB`), `weston` (`291.39 ms`, `p95=33.95 ms`, `202.30 MiB`), `Xvfb` (`307.22 ms`, `p95=44.52 ms`, `204.84 MiB`), `7/7` receipts, live `fcitx5` + `ibus` + `orca -l` (`items=15 -> 14`), `VulkanHardware` `BLOCKED` |
| **`#40` Native Text & IME Coherence** | CoreText (`scripts/text-quality.sh`: `2/2` PASS) | DirectWrite ClearType `3x1` capability specimen vs `R8_GRAYSCALE_ONLY` (`text_cleartype` `3/3` HW+WARP) | FreeType R8 (`text_freetype` `2/2`, `rgb_fringing=0`) |
| **`#41` Fallback / Software Parity** | Metal vs CPU parity (`scripts/render-parity.sh`: `3/3` PASS) | RX 6900 XT HW vs WARP `<= 1 LSB` offscreen + Session 1 DComp screenshot (`warp_parity` `3/3`) | `VulkanLavapipe` parity `svg_err=0 png_err=1` (`lavapipe_parity` `2/2`) |
| **`#43` Integrated 6-Asset Suite (Static, Async, GIF, APNG, WebP, SVG Motion)** | Offscreen `a41d97b` PASS (`native-assets` 6, `static` 9, `async` 37, `gif` 44, `apng` 51, `webp` 51, `svg-motion` 51) | `d3d12_assets` `2/2`: 6 adapters `0 LSB` offscreen + Session 1 RX 6900 XT `36/36` leases/uploads | `wgpu_assets` `4/4`: 6 adapters `36/36` on `weston` & `Xvfb` |
