# Linux IME, FreeType/HarfBuzz Text, AT-SPI2 / Orca Accessibility, and Linux `#20` Gate (`#11`, `#15`, `#20`)

## Overview

Milestone **F2** wires Vein's portable UI engine (`vein_ui_engine`) to Linux native editable text (`#11`: FreeType/HarfBuzz metrics, grapheme/RTL offsets, Wayland `zwp_text_input_v3`, X11/Wayland clipboard, and live `fcitx5` / `ibus` D-Bus composition), Linux AT-SPI2 / Orca accessibility (`#15`: `org.a11y.Bus` registration, `org.a11y.atspi.Socket.Embed`, composite roles/states/ranges, `siiva{sv}` D-Bus events, and confirmed-snapshot action dispatch), and the frozen `#20` Workload v1 Linux gate (`10,240` records, `INSPECTOR_SEED = 0x5EED0018`, `64x64` RGBA8 texture, §3.1 ceilings) across isolated Wayland (`weston --backend=headless-backend.so`) and X11 (`Xvfb`) under Mesa `llvmpipe`.

`engine/*.blood`, `host_mac/`, `web/`, `host_win/`, and F1's existing `host_linux/{package,session,input_bridge,resource_bridge}.blood` remain untouched.

## Portability & Qualification Boundaries

- **Portable Engine Unchanged**: `engine/*.blood` has zero references to `ui.Window`, `ui.WindowHost`, `LinuxHost`, `vein_host_linux`, `fcitx5`, `ibus`, or AT-SPI2; `vein_ui_engine.native_composite_supported()` stays `false`, while `vein_host_linux.native_composite_supported()` returns `true`.
- **Chained Additive Patch (`patches/blood-v0.0.22-linux-ime-atspi.patch`)**: Applied via `scripts/stage-linux-ime-atspi.sh` strictly after `scripts/stage-linux-host.sh` into a disposable `build/` workspace without mutating `~/vein-pin/source` or mixing macOS/Windows patches.
  - Note: F1's standalone `scripts/linux-host.sh` stages only up to `stage-linux-host.sh` (predating F2's `ui.LinuxHost` additions used by `host_linux/{ime_clipboard,a11y_bridge}.blood`); F1's `fixtures/linux-host/{host_tests.blood,linux_probe.py}` pass `5/5` + all 3 backend probes when `stage-linux-ime-atspi.sh` is chained after `stage-linux-host.sh`.
- **WSLg Hang Avoidance & Isolated Compositors**: Never connects to WSLg `wayland-0` or `:0` while Windows Session 1 is `Disc`. All live probes run inside isolated `dbus-run-session` + private `HOME`/`XDG_*` runtime directories under headless `weston 13.0.0` (`--backend=headless-backend.so`) and `Xvfb`, with bounded timeouts and strict `trap` child cleanup.
- **Hardware GPU vs `llvmpipe` Honesty (`#20` Linux)**:
  - **Software Vulkan (`NON_HW_LLVMPYPE_PARTIAL`)**: Verified on `formd-wsl` (`Ubuntu 24.04` WSL2) against Mesa `25.2.8` `llvmpipe` (`WGPUAdapterType_CPU = 3`, `vendorID = 0x10005`). Default run executes 100 full window open/close cycles + 2s idle-CPU check + 15s soak (`--soak-seconds 7200` flag supported for full 2h wall-clock soak -> `PENDING_2H_SOAK`).
  - **Bare-metal Physical Linux Vulkan GPU**: `BLOCKED` (no physical Linux Vulkan GPU attached in this WSL2 host).

---

## 1. Blood Linux IME & AT-SPI2 Patch (`patches/blood-v0.0.22-linux-ime-atspi.patch`)

- **`pkg/ui/linux/third_party/text-input-unstable-v3-{client-protocol.h,protocol.c}`**: Generated via `wayland-scanner 1.22.0` from `/usr/share/wayland-protocols/unstable/text-input/text-input-unstable-v3.xml`, activating `UI_LINUX_HAS_TEXT_INPUT 1` and `UI_CAP_IME`.
- **`pkg/ui/linux/{ui_linux.h,shell_linux.h,shell_linux.c,wayland_linux.c,x11_linux.c}`**:
  - Enables `UI_LINUX_A11Y_ENABLED 1` (`UI_CAP_A11Y` and `UI_CAP_IME` reported by `blood_ui_capabilities()`).
  - Wires Wayland `zwp_text_input_v3` preedit/commit/cancel/cursor-rectangle, `blood_ui_set_ime_cursor` scaling across Wayland/X11/Headless, `g_linux_ime` side-table (preserving `struct LinuxShell` & `blood_ui_adopt` single-TU C test compatibility), and weak-guarded `UI_LINUX_ATSPI_WEAK` hooks for standalone `shell_linux.c` builds.
- **`pkg/ui/linux/a11y_linux.c` & `pkg/ui/package.blood`**:
  - Links `-ldbus-1` (`UI_LINUX_DEP_LIB("dbus-1")`) and implements `UiLinuxA11y`: `org.a11y.Bus.GetAddress()`, `org.a11y.atspi.Socket.Embed`, `/org/a11y/atspi/accessible/{root,frame,n<id>}`, `/org/a11y/atspi/cache` (`GetItems`), AT-SPI2 `Accessible`, `Application`, `Component`, `Action`, `Value`, `Text` interfaces, exact `/usr/include/at-spi-2.0/atspi/atspi-constants.h` role/state bitsets (`Checkable = 41`, `Indeterminate = 32`, etc.), `siiva{sv}` Object signals, and `UnknownObject` rejection on removed nodes.
  - Implements `UiLinuxImeBus` D-Bus client for live **Fcitx5** (`org.fcitx.Fcitx.InputMethod1` / `InputContext1`, `UpdateFormattedPreedit`, `CommitString`, `SetCursorRect`, `ProcessKeyEvent`) and **IBus** (`org.freedesktop.IBus` / `InputContext`, `UpdatePreeditText`, `CommitText`, `SetCursorLocation`, `SetEngine`/`SetGlobalEngine`, `ProcessKeyEvent`) with bounded D-Bus timeouts.
- **`pkg/ui/host/abi.blood`**: Adds `LINUX_IME_*`, `LINUX_A11Y_COMP_*`, `LINUX_A11Y_CHECK_*`, `LINUX_A11Y_ACT_*`, and 5 `LinuxHost` service methods (`ime_daemon_kind`, `ime_process_key`, `ime_cursor_read`, `ime_set_engine`, `a11y_bus_status`).

---

## 2. Host Linux Bridges & Fixtures (`host_linux/`, `fixtures/linux-ime-atspi/`)

- **`host_linux/ime_clipboard.blood`**: `LinuxFreeTypeTextSystem` (`ui.engine.TextSystem` backed by `Window.measure_bytes` + `Window.font_metrics`), `LinuxSession.step_and_present_freetype{,_offscreen}`, `measure_field_offsets` (`ui.host_field_offsets`), `sync_ime_cursor` + `host_ime_cursor`, Wayland/X11 clipboard sync (`copy_selection_to_clipboard`, fail-closed `cut_selection_to_clipboard`, `paste_from_clipboard`), `ime_daemon` / `ime_set_engine` / `ime_process_key`, and `route_ime_host_event`.
- **`host_linux/a11y_bridge.blood`**: `native_composite_supported() -> true`, `LinuxA11yBridge`, receipt-deferred `step_and_present_a11y` / `step_and_present_freetype_a11y{,_offscreen}`, `sync_confirmed_a11y`, `a11y_bus_status`, `a11y_announce`, and `route_a11y_host_event` (`PRESS`, `FOCUS`, `VOICE`, `INCREMENT`, `DECREMENT`).
- **`fixtures/linux-ime-atspi/`**: `package.blood`, `ime_atspi_tests.blood` (`#11` + `#15` + portability guard), `gate_tests.blood` (`#20` Workload v1 portable 100-cycle + ceiling + zero-alloc `ui.canvas.Ctx` tests), `native_main.blood.txt`, and `linux_cycle_soak.py`.

---

## 3. Verified Execution Evidence (`formd-wsl`, Ubuntu 24.04)

Pinned toolchain & patch SHA-256:
- `patches/blood-v0.0.22-linux-ime-atspi.patch`: `4a86ee0e0a87c85c20b9694078e7753196629e97bfdff7c54137e96da04c140a`
- `host_linux/ime_clipboard.blood`: `0d4b1c17794975c53acea744601523d2b56c10217b638961d78b336953a2e65d`
- `host_linux/a11y_bridge.blood`: `79847d99de76962ea815cd8bf4f961fe16453a9a195de5dff908c89874c43102`

### Gate 1: `BLOOD_CC=/usr/local/bin/clang-23 bash scripts/linux-ime-atspi.sh ~/vein-pin`
- 6 Linux C translation units (`clang-23 -std=c23 -Wall -Wextra -Wshadow -Werror -fsyntax-only`): **0 errors, 0 warnings**.
- `pkg/ui/window_host_tests.blood`: **27/27 passed** (`failed=0`).
- `pkg/ui/linux_shell_tests.blood`: **47/47 passed** (`failed=0`).
- `fixtures/linux-ime-atspi/ime_atspi_tests.blood`: **3/3 passed** (`failed=0`).
- Live isolated IME & AT-SPI2 / Orca probes (`ALL_LIVE_IME_ATSPI_PROBES_OK`):
  - `[FCITX5:wayland]` `rc=0`: `backend=Wayland daemon=Fcitx5 preedit=2 commit=1 cursor_active=1 clip_ok=1 value=⽇`
  - `[FCITX5:x11]` `rc=0`: `backend=X11 daemon=Fcitx5 preedit=2 commit=1 cursor_active=1 clip_ok=1 value=⽇`
  - `[IBUS:wayland]` `rc=0`: `backend=Wayland daemon=IBus eng_ok=true preedit=6 commit=1 value=á`
  - `[IBUS:x11]` `rc=0`: `backend=X11 daemon=IBus eng_ok=true preedit=6 commit=1 value=á`
  - `[ATSPI:wayland]` & `[ATSPI:x11]`: `bus_status=2 synced=true`; `orca -l` (`rc=0`) lists `"Vein Linux ATSPI Live"`; Python `Atspi` + D-Bus inspection passes (`items=13`, `Terms` = `check box` `CHECKABLE+INDETERMINATE`, `Volume` = `slider` `4.0 -> 6.0` via `Action.DoAction(1)`, `Apply` = `Action.DoAction(0)` removes `Live ATSPI Banner`, stale D-Bus path rejects with `UnknownObject`).

### Gate 2: `BLOOD_CC=/usr/local/bin/clang-23 bash scripts/linux-gate.sh ~/vein-pin`
- `fixtures/linux-ime-atspi/gate_tests.blood`: **3/3 passed** (`failed=0`).
- Live `#20` Workload v1 (`10,240` records, `INSPECTOR_SEED = 0x5EED0018`, `64x64` RGBA8 texture):
  - `LINUX_GATE_STATUS=NON_HW_LLVMPYPE_PARTIAL`
  - `PHYSICAL_GPU_STATUS=BLOCKED (software Mesa llvmpipe only; bare-metal physical Linux Vulkan GPU unavailable)`
  - `SOAK_2H_STATUS=PENDING_2H_SOAK (ran 15s per lane; pass --soak-seconds 7200 for full 2h wall-clock soak)`
  - **Wayland (`weston` + `llvmpipe`)**: `cycles=100/100 leaks=0+0 cold_p95_ms=80.00 input_p95_ms=21.50 soak_frames=600 sync_p95_ms=25.21 rss_mib=229.1 vmsize_mib=6330.2 idle_cpu_pct=0.0 avg_cpu_pct=51.09`
  - **X11 (`Xvfb` + `llvmpipe`)**: `cycles=100/100 leaks=0+0 cold_p95_ms=80.64 input_p95_ms=2.17 soak_frames=14853 sync_p95_ms=0.96 rss_mib=229.7 vmsize_mib=6473.6 idle_cpu_pct=0.0 avg_cpu_pct=284.47`

### F1 Regression Check (with `stage-linux-ime-atspi.sh` chained after `stage-linux-host.sh`)
- `fixtures/linux-host/host_tests.blood`: **5/5 passed** (`failed=0`).
- `fixtures/linux-host/linux_probe.py`: `C_INPUT_WIRE_PROBE_OK`, `headless` / `wayland` / `x11` all `VERIFIED` (`leases=(4, 4) gpu=(4, 4) errs=4`).
