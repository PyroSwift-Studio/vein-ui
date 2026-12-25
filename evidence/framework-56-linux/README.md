# #56 Native Linux Qualification Evidence (`VulkanLavapipe`)

**SCOPED GO for the Linux `x86_64` isolated `weston` (Wayland), `Xvfb` (X11), and Headless `wgpu-native v29.0.1.1` + Mesa `llvmpipe` (`VulkanLavapipe`, software Vulkan) lanes of `#56`; bare-metal physical Linux `VulkanHardware` GPU remains explicitly `BLOCKED`.**

## 1. Isolated Linux Lanes vs Blocked Physical Hardware Lane

Executed on `formd-wsl` (`Ubuntu 24.04` WSL2 `6.18.58.1-microsoft-standard-WSL2 x86_64`) against pinned **Blood `v0.0.22`** (`0d07ddcf`) with 7 staged patches (`flow`, `anchors`, `planned-grid`, `composite`, `environment` + `wheel-residual`, `linux-host`, `linux-ime-atspi`), `wgpu-native v29.0.1.1`, Mesa `25.2.8` `llvmpipe` (`LLVM 20.1.2, 256 bits`, `WGPUAdapterType_CPU = 3`, `vendorID = 0x10005 = 65541`), `FreeType`/`HarfBuzz` (`LinuxFreeTypeTextSystem`), `fcitx5 5.1.7`, `IBus 1.5.29-rc2`, `at-spi2-core`, and `orca 46.1`.

To avoid WSLg `wayland-0` / `:0` hangs when Windows Session 1 is `Disc`, all display probes ran inside isolated `dbus-daemon` + headless `weston 13.0.0` (`--backend=headless-backend.so`, `DISPLAY=` unset) and `Xvfb` (`WAYLAND_DISPLAY=` unset) with bounded timeouts and child process cleanup.

| Lane | Substrate & Driver Classification | Cold Start (`<=1000ms`) | Input-to-Visible (`p95 <=100ms`) | Peak Bounds (`<=32` rows / `<=128` hits / `<=512` quads / `<=128` runs) | Peak Process RSS (`<=512MiB`) | Receipts & Leaks | Status |
|---|---|---|---|---|---|---|---|
| **Headless (`SurfaceMode.Headless`)** | `wgpu-native` offscreen + Mesa `llvmpipe` (`VulkanLavapipe`, software) | `291.51 ms` | `p50=1.34 ms`, `p95=34.03 ms` | `12` rows / `70` hits / `19` quads / `33` runs | `206.06 MiB` (`216,072,192 B`) | `7/7` monotonic `presented_ns > 0`, `0` leaks, `60` idle ticks (`0` submits/encodes) | **PASS** (software `VulkanLavapipe`; fail-closed `clipboard_ok=0`, `a11y_syncs=0`) |
| **Wayland (`weston` headless)** | `weston 13.0.0` + `at-spi-bus-launcher` + Mesa `llvmpipe` (`VulkanLavapipe`) | `291.39 ms` | `p50=24.97 ms`, `p95=33.95 ms` | `12` rows / `67` hits / `19` quads / `31` runs | `202.30 MiB` (`212,131,840 B`) | `7/7` monotonic `presented_ns > 0`, `0` leaks, `60` idle ticks (`0` submits/encodes), `clipboard_ok=1`, `a11y_syncs=2`, `announced=1` | **PASS** (isolated `weston` + `VulkanLavapipe`) |
| **X11 (`Xvfb`)** | `Xvfb` + `at-spi-bus-launcher` + Mesa `llvmpipe` (`VulkanLavapipe`) | `307.22 ms` | `p50=4.33 ms`, `p95=44.52 ms` | `12` rows / `67` hits / `19` quads / `31` runs | `204.84 MiB` (`214,794,240 B`) | `7/7` monotonic `presented_ns > 0`, `0` leaks, `60` idle ticks (`0` submits/encodes), `clipboard_ok=1`, `a11y_syncs=2`, `announced=1` | **PASS** (isolated `Xvfb` + `VulkanLavapipe`) |
| **Live `fcitx5` (`Wayland` + `X11`)** | `fcitx5 -D --keep` over `dbus-daemon` driving `#56` `modal.field` | — | — | — | — | `Wayland` & `X11`: `preedit=2`, QuickPhrase `Escape` cancel, `commit=1`, `cursor_active=1`, `clip_ok=1`, `value=⽇` (`FCITX5_EXAM_OK`) | **PASS** |
| **Live `IBus` (`Wayland` + `X11`)** | `ibus-daemon -x -r` (`xkb:us:intl:eng`) driving `#56` `modal.field` | — | — | — | — | `Wayland` & `X11`: `eng_ok=true`, `preedit=6`, `commit=1`, `value=á` (`IBUS_EXAM_OK`) | **PASS** |
| **Live `AT-SPI2` + `orca` (`Wayland` + `X11`)** | `/usr/libexec/at-spi-bus-launcher` + `orca -l` + `Atspi` + D-Bus `DoAction` on `#56` portals | — | — | — | — | `bus_status=2`, `synced=true`, `orca -l` lists `Vein #56 Framework Exam (Linux ATSPI)`, modal isolates background (`Records ready`/`Refresh` hidden), `Threshold` `8 -> 10`, `Unavailable` rejects `DoAction(0)`, `Second` dismisses modal & rejects stale read with `UnknownObject`, background `Records ready` & `Refresh` restored (`ATSPI_EXAM_PY_OK items=15 items_after=14`) | **PASS** |
| **Bare-metal Physical `VulkanHardware`** | Physical Linux Vulkan GPU ICD + physical display | — | — | — | — | No bare-metal physical Linux Vulkan GPU available (`llvmpipe` type=3 CPU only) | **`BLOCKED`** |

## 2. Verified Functional Coverage (`fixtures/framework-exam/linux_main.blood.txt`)

- **Anonymous Diagnostics Board (`exam_before`, `exam_portals`, `exam_records`)**: Single `vein_ui_engine.Tree` combining responsive `board-width` (`<500` vs `>=500`) compact/sidebar branch, `GridPlan` (`100`, `1fr`, `2fr` -> `100/260/520` pt), `150x80` clipped scroller, `100,000`-record variable-height `KeyedList` (`280x160`, `40` overscan), and 3-level anchored portal stack (`menu` -> modal `modal` -> `nested` choices).
- **Negative Controls**:
  - Unconfirmed `LinuxHost` receipt (`NotPresented` geometry, `Unconfirmed` routing, blocked `KeyedList.complete_request`).
  - Foreign window `Submission`, `.Dropped` receipt preserving prior `presented_stamp()`, and stale `Stamp` (`StaleEpoch`) rejection.
  - Cyclic named width constraint (`exam_before(true, 0)`) rejected atomically with `KeyError.Invalid` without mutating `Tree.revision()`, `prepared_stamp()`, `presented_stamp()`, or live controls.
  - Retired responsive branch `Pick` rejected, stale `edit_field` revision rejected, modal occlusion (`Occluded`) enforced, and stale semantic action (`Stale`) rejected.
- **Native Text / IME / Accessibility / Recovery**:
  - `LinuxFreeTypeTextSystem` live text metrics + IME `apply_preedit` + `Escape` preedit-before-modal cancel + Wayland/X11 compositor clipboard (`clipboard_ok=1`; headless fail-closed `clipboard_ok=0`) + `presented_ime_cursor_rect()` / `check_text_coherence()` / `set_ime_cursor()`.
  - `a11y_linux.c` AT-SPI2 tree sync (`EV_A11Y_ACTION`, `a11y_announce`), live `fcitx5` / `ibus` daemons, and live `at-spi2-core` / `orca` inspection.
  - Palette-only `Theme.Light` + `Contrast.High` update (`0` layout/probe work), `Direction.Rtl` + `1.25x` backing scale (`1125px` mirrored card edges) + `1.5x` font scale anchor preservation, hidden suspend (`0` submits) / resume (including X11 swapchain reconfigure retry on first post-unmap present), `Window.detach` + `Window.adopt` recovery, and `ResourcePool` zero-leak retirement.

## 3. Reproducibility & Pinned Provenance

- **Toolchain Pin**: Blood `v0.0.22` (`blood-0.0.22-linux-x86_64.tar.gz` SHA-256 `f2189452575967f00d754e8a9c67dc6a915f9d8e8110b65514dcf52547e20b7b`, `blood` SHA-256 `00ef5d447d5caaf6ee633e00cf645aeb4904c7fd9f0e381145721d99067bfc88`, `sysroot.k2` SHA-256 `60311d420d7c5e1d833e429e320a613d3bebb85a00a87cb1d710b74d419211af`, source commit `0d07ddcf89721ce27cff19f8a346029fc0f28937`, `pkg/ui` tree `7111e3714d6d4dee768ee731dde412490493e1c9`).
- **Compiler & Libraries**: `/usr/local/bin/clang-23` (`Ubuntu clang version 20.1.2`), `wgpu-native v29.0.1.1` (`/usr/local/{include/webgpu,lib}`).
- **Commands**:
  ```bash
  BLOOD_CC=/usr/local/bin/clang-23 BLOOD_TEST_TIMEOUT_MS=240000 bash scripts/framework-exam-linux.sh ~/vein-pin
  BLOOD_CC=/usr/local/bin/clang-23 BLOOD_TEST_TIMEOUT_MS=240000 bash scripts/linux-ime-atspi.sh ~/vein-pin
  BLOOD_CC=/usr/local/bin/clang-23 BLOOD_TEST_TIMEOUT_MS=240000 bash scripts/linux-rendering.sh ~/vein-pin
  ```
- **Guard**: `engine/*.blood`, `host_linux/*.blood`, `patches/`, `fixtures/framework-exam/dashboard.blood`, and Mac exam files remain untouched.
