# Windows D3D12 / DirectComposition Host (`#3`, `#12` Win, `#17` Win)

## Purpose

Milestone E1 adds a **host-owned Windows native D3D12 / DirectComposition adapter** (`vein_host_win` in `host_win/`) alongside an additive Blood v0.0.22 Windows host patch (`patches/blood-v0.0.22-win-host.patch`), delivering:

- **`#3` (Real Windows D3D12 + Win32/DirectComposition host)**: Genuine `WinSession` owning `ui.Window` + `vein_ui_engine.Tree`, bounded `WinReceiptHost` DXGI/D3D12 fence receipt promotion (`host_handle, device_gen, layer_gen, window_id, stamp_rev, submit_serial, presented_ns > 0`), `IDXGIAdapter1::GetDesc1` hardware & WARP (`BLOOD_UI_FORCE_WARP=1`) reporting, and clean headless + interactive Session 1 Win32/DirectComposition rendering.
- **`#12` Win (Input & Geometry Parity)**: Explicit `windows_native_capabilities()` mapping left/right/middle mouse `mods` bits `16..17` (`BUTTON_SHIFT`), horizontal + vertical wheel `dx`/`dy`, pointer capture and `EV_BLUR` -> `.Cancel`, DPI + user UI scale synchronization (`window_scale()` = monitor `window_display().scale` * `ui_scale()`), modal portal occlusion, and occlusion/visibility gating.
- **`#17` Win (Resource Lifetime & D3D12 Recovery)**: `WinResourceBridge` wrapping Vein's portable `ResourcePool` and `SurfaceLifecycle`, retiring replaced or recovered GPU texture leases strictly after all referencing `#27` frames settle, tracking `layer_gen` across resize/DPI/`ui_scale` transitions, and recovering from live `DXGI_ERROR_DEVICE_REMOVED` / `DEVICE_RESET` events (`trigger_real_device_removed`) without losing consumer `Tree` state.

## Portability Invariant

`engine/*.blood` (`vein_ui_engine`) remains 100% platform-neutral with **zero** Windows/D3D12 symbols or `ui.WinReceiptHost` references. All Windows-specific host ABI bindings live behind `host_win/` (`package.blood`, `session.blood`, `input_bridge.blood`, `resource_bridge.blood`) and the additive Blood patch.

## Architecture

### 1. Additive Blood v0.0.22 Win Host Patch (`patches/blood-v0.0.22-win-host.patch`)

Staged via `scripts/stage-win-host.sh` (with `.before.sha256` / `.after.sha256` verification) on top of a disposable copy of Blood `v0.0.22` + the 5 portable base patches (`flow`, `anchors`, `planned-grid`, `composite`, `environment`) + `wheel-residual` (never mixed with `stage-mac-*` patches and never mutating the Blood pin in place):

- **`pkg/ui/host/abi.blood` & `pkg/ui/ui_host_abi.h` & `pkg/ui/win/ui_win.h`**:
  - `UiWinReceipt` / `ui.WinReceiptRecord` (`host_handle, device_gen, layer_gen, window_id, stamp_rev, submit_serial, presented_ns, status, flags`), `UiWinReceiptIdentity` / `ui.WinReceiptIdentity`, `UiWinAdapterInfo` / `ui.WinAdapterInfo` (`vendor_id, device_id, flags, device_gen, layer_gen, swapchain_gen, device_removed_count, is_warp`).
  - `ui.WinReceiptHost`: `identity`, `adapter_info`, `arm`, `poll`, `trigger_device_removed`, and `test_inject`.
- **`pkg/ui/win/d3d12_win.c`**:
  - Bounded `UiWinReceiptMailbox` (`SRWLOCK`-guarded ring buffer, `UI_WIN_RECEIPT_MAILBOX_CAP = 64`, `UI_WIN_RECEIPT_INFLIGHT_CAP = 32`, monotonic `device_gen` / `layer_gen` / `swapchain_gen`).
  - Captures real `IDXGIAdapter1::GetDesc1` (`Description`, `VendorId`, `DeviceId`, `Flags`) for the bound adapter (`AMD Radeon RX 6900 XT` or WARP under `BLOOD_UI_FORCE_WARP=1`).
  - Tracks genuine D3D12 device removal / recovery (`device_removed_count`, monotonic `device_gen` increment) and DirectComposition swapchain `layer_gen` / `swapchain_gen` updates across resize and recovery.
  - The follow-on `win-present-witness` patch (#122) requires a successful onscreen Present, exactly advanced DXGI present ID, and matching frame statistics with a plausible QPC scheduler sample. It records that sample (not a fabricated poll timestamp) and waits for the actual GPU fence before settling any ordinary terminal flight. Previous IDs wait, and skipped/disjoint/unavailable/timed-out statistics become Unknown. The OS observation is **not a physical scanout witness**.
  - Windows holds displayed input routes while the onscreen submission awaits exact settlement, then revokes the affected Tree on ambiguity or surface identity change. A fresh exact confirmation reauthorizes input; logical nodes stay intact. Offscreen readback does not promote displayed state.
  - Source-only correction; native full-host qualification and the #20 exact live pipeline ledger remain pending. The isolated DXGI experiment found 4/4 matching OS statistics, but native production integration still requires verification.
- **`pkg/ui/win/shell_win.c` & `pkg/ui/win/smoke_shell_win.c`**:
  - Exports the `blood_win_receipt_*` ABI entrypoints and wires `WM_SIZE`, `set_ui_scale`, and `adopt` lifecycle transitions to `UiWinReceiptMailbox`.
  - Pre-warms the offscreen render path and fullscreen toggle path once in `smoke_shell_win.c`'s `[win32_dcomp]` warmup window so steady-state `handles_delta == 0` holds deterministically.

### 2. Win Host Adapter (`host_win/`)

- **`host_win/package.blood`**: Defines `vein_host_win` depending strictly on `std`, `ui`, and `vein_ui_engine`.
- **`host_win/session.blood`**:
  - Linear `WinSession` owning `ui.Window` + `vein_ui_engine.Tree`, enforcing `#27` receipt validation (`RejectedClosed`, `RejectedForeign`, `RejectedStale`, `RejectedDuplicate`, `RejectedZeroTime`, `Promoted`) and `WinAdapterDesc` inspection via `IDXGIAdapter1::GetDesc1`.
  - Computes effective `window_scale()` = `window_display().scale * ui_scale()` matching `d3d12_win.c`'s `effective_scale(s)` backing pixel dimensions, and provides `render_offscreen_snapshot()` + `screenshot()` for PNG capture without disturbing swapchain receipt serials.
- **`host_win/input_bridge.blood`**:
  - Explicit `windows_native_capabilities()` (`windows_host_supported: true`, `left/right/middle_button`, `vertical_scroll`, `horizontal_scroll`, `pointer_capture`, `blur_cancel`).
  - `host_event_to_normalized` + `WinSession.route_host_event_displayed` mapping L/R/M `BUTTON_SHIFT` bits `16..17`, H/V `EV_SCROLL` deltas, `EV_BLUR` -> `.Cancel`, `EV_KEY` / `EV_TEXT`, and synchronizing `Environment.backing_scale` + `BackingGeometry` from live HWND / DComp pixel sizes.
- **`host_win/resource_bridge.blood`**:
  - `WinResourceBridge` pairing `ResourcePool` and `SurfaceLifecycle`: `upload_image`, `replace_image`, `retire_image`, `reclaim_retired`, `step_and_present_with`, `poll_and_settle`, `begin_resize` / `finish_resize`, `suspend` / `resume`, `adopt_surface`, `trigger_real_device_removed`, `recreate_window`, `simulate_device_loss` / `recover_from_device_loss`, and `sync_session` (which preserves active device-scoped textures when only `layer_gen` advances due to DPI / `set_ui_scale`, while retiring all textures on `device_gen` change).

## Diagnostics & Isolation Notes

### `handles_delta=8` Investigation in `smoke_shell_win[win32_dcomp]`

Initial Session 1 inspection of `smoke_shell_win[win32_dcomp]` reported `handles_delta=8` because the test's warmup iteration only opened and closed a hidden window (`UI_WINDOW_START_HIDDEN`) without exercising the first offscreen present or first `blood_ui_toggle_fullscreen`. Bisecting across 12 visible Win32/DirectComposition iterations proved that iterations 1..11 had `handles_delta=0`: the +8 delta was one-time OS/DXGI/DWM process initialization (`+2` on first `UI_PRESENT_OFFSCREEN`, `+6` on first `toggle_fullscreen`), **not** a handle leak in `shell_win.c` or `d3d12_win.c`. Exercising those two first-time operations in the warmup window establishes deterministic `handles_delta=0 d3d12_errs=0` on both RX 6900 XT and WARP.

### Isolation from Pinned `win_shell_tests.blood` Failures

The pinned upstream Blood `v0.0.22` test `pkg/ui/win_shell_tests.blood` fails in Session 0 due to pre-existing pin issues (`dxil_check` `IoError` at line 88 and `WM_CHAR`/`WM_UNICHAR` `8 != 0`). Milestone E1 keeps `win_shell_tests.blood` untouched and verifies Vein's Windows host via `smoke_uia_win.exe`, `smoke_win.exe --both`, `blood.exe test fixtures/win-host/host_tests.blood`, headless `vein_win_host_native.exe`, and temporary Session 1 (`schtasks /IT` with `finally { schtasks /Delete /F }`) `smoke_shell_win.exe` + windowed `vein_win_host_native.exe` on both hardware and WARP.

## Verified Adapter Metadata (`IDXGIAdapter1::GetDesc1`)

Observed on Windows 11 `x64` via `scripts/win-host.ps1`:

- **Physical Hardware GPU**: `Description = AMD Radeon RX 6900 XT`, `VendorId = 0x1002` (`4098`), `DeviceId = 0x73bf` (`29631`), `Flags = 0`, `is_warp = false`.
- **WARP Software Adapter (`BLOOD_UI_FORCE_WARP=1`)**: `Description = Microsoft Basic Render Driver`, `VendorId = 0x1414` (`5140`), `DeviceId = 0x008c` (`140`), `Flags = 2` (`DXGI_ADAPTER_FLAG_SOFTWARE`), `is_warp = true`.

## Verification

Run on Windows 11 `x64` with `vcvars64.bat`, `clang.exe`, and Blood `v0.0.22` toolchain:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\win-host.ps1 -Pin <pin> -Work <work>
```

`win-host.ps1` stages a clean disposable build directory (leaving `<pin>\source` unmodified), compiles `smoke_win.exe`, `smoke_shell_win.exe`, `smoke_uia_win.exe`, runs `blood.exe test fixtures/win-host/host_tests.blood` under both HW and WARP, builds `vein_win_host_native.exe`, verifies headless D3D12 execution on both HW and WARP, and (when running from Session 0) dispatches Session 1 interactive Win32/DirectComposition probes (`smoke_shell_win.exe` + `vein_win_host_native.exe` on HW and WARP + PNG screenshot checks) via temporary `schtasks /IT` with guaranteed deletion in `finally`.
