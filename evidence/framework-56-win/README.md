# #56 Native Windows D3D12 Qualification Evidence

**GO for the Windows `x86_64` D3D12 / Win32 / DirectComposition / IMM32 / COM UIA + NVDA lane of `#56`.**

## 1. Execution Summary (`AMD Radeon RX 6900 XT`, Session 1)

| Metric / Budget | Predeclared `#20` / `#56` Ceiling | Native Windows D3D12 Measurement | Status |
|---|---|---|---|
| D3D12 Adapter (`IDXGIAdapter1::GetDesc1`) | Physical hardware GPU | **`AMD Radeon RX 6900 XT`** (`0x1002:0x73bf`, `flags=0`, `warp=false`) | **PASS** |
| Cold Start (`COLD_1`) | `<= 1000.0 ms` | **`111.97 ms`** (`111,967,000 ns`) | **PASS** |
| Input-to-Visible (`p95`, 6 live trials) | `<= 100.0 ms` | `p50 = 8.44 ms`, **`p95 = 82.35 ms`**, `max = 82.35 ms` | **PASS** |
| Realized Collection Rows (`100,000` records) | `<= 32` | **`12`** (`COLD_1 = 10`, `LIST_4 = 11`, peak `12`) | **PASS** |
| Presented Nodes / GPU Quads / Text Runs | `<= 128` / `<= 512` / `<= 128` | **`67`** nodes / **`19`** quads / **`31`** runs | **PASS** |
| Peak Working Set (`RSS`) / Private | `<= 512.0 MiB` | **`135.03 MiB`** (`141,586,432 B`), Private `150.74 MiB` (`158,060,544 B`) | **PASS** |
| `#27` D3D12 / DXGI Receipts | Strictly monotonic `presented_ns > 0` | `7/7` strictly monotonic `presented_ns` (`29658008909100` .. `29658263085100`) | **PASS** |
| Negative Controls | All fail atomically without state corruption | Unconfirmed, foreign, dropped, cyclic, stale receipt, retired branch, stale edit, stale semantic action all rejected (`= 1`) | **PASS** |
| D3D12 Recovery & Leases | Zero leaks across adopt & `DEVICE_REMOVED` | `Window.adopt` + `trigger_device_removed` recovered, `leaked_leases=0`, `leaked_gpu=0` | **PASS** |
| Idle Settle (`60` ticks) | `0` submits / `0` encodes | `idle_ticks=60`, `idle_submits_delta=0`, `idle_encodes_delta=0` | **PASS** |
| COM UIA + Live `nvda.exe` | In-proc + out-proc `IUIAutomation` + live NVDA | `WIN_UIA_EXAM_OK`, `UIA_CLIENTS_LISTENING=1`, `UIA_OUTPROC_EXAM hr=0x00000000 count=14 field=1 alert=1 range=1/1`, `WIN_EXAM_NVDA_DONE syncs=10 actions=2 range_val=10` | **PASS** |

## 2. Verified Functional Coverage (`fixtures/framework-exam/win_main.blood.txt`)

- **Anonymous Diagnostics Board (`exam_before`, `exam_portals`, `exam_records`)**: Single `vein_ui_engine.Tree` combining responsive `board-width` (`<500` vs `>=500`) sidebar/compact branch, `GridPlan` (`100/260/520` pt tracks), `150x80` clipped scroller, `100,000`-record variable-height `KeyedList`, and 3-level anchored portal stack (`menu` -> modal `modal` -> `nested` choices).
- **Windows Input / DirectWrite / IMM32 / Clipboard**: `WinDirectWriteTextSystem` live text advances (`C:\Windows\Fonts\segoeui.ttf`), `apply_preedit` + `Escape` preedit-before-modal cancel, `CF_UNICODETEXT` clipboard write/read + `edit_field(.Paste)`, `presented_ime_cursor_rect()` + `set_ime_cursor()`, and `check_text_coherence()`.
- **COM UIA & Live `nvda.exe`**: Confirmed-snapshot semantic sync (`uia_win.c`), in-process COM UIA (`Alert`, `TextEntry`, `Range` `0..10` `SetValue`, `ListBox`/`Option`, disabled rejection, dynamic removal `UIA_E_ELEMENTNOTAVAILABLE`), and Session 1 live `nvda.exe` (`UIA_CLIENTS_LISTENING=1`) with out-of-process `IUIAutomation` inspecting and invoking `RangeValuePattern.SetValue(10.0)` on the `#56` board.
- **Environment & D3D12 Recovery**: Palette-only `Theme.Light` + `Contrast.High` (`0` layout/probe work), `Direction.Rtl` + `1.25x` backing scale (`1125px` mirrored card edges) + `1.5x` font scale anchor preservation, hidden suspend (`0` submits) / resume, `Window.detach` + `Window.adopt` recreation, and `WinReceiptHost.trigger_device_removed` D3D12 device-loss recovery with `0` leaked leases/GPU textures.

## 3. Reproducibility & Pinned Provenance

- **Toolchain Pin**: Blood `v0.0.22` (`0d07ddcf89721ce27cff19f8a346029fc0f28937`, `pkg/ui` tree `7111e3714d6d4dee768ee731dde412490493e1c9`), `clang.exe` + VS 2022 `vcvars64.bat`, `NVDA` (`C:\Program Files\NVDA\nvda.exe`).
- **Staged Patches (8)**: `flow`, `anchors`, `planned-grid`, `composite`, `environment`, `wheel-residual`, `win-host`, `win-uia-ime` (staged strictly into disposable `C:\Users\tiany\vein-work-e4\build\`).
- **Command**:
  ```powershell
  powershell -NoProfile -ExecutionPolicy Bypass -File scripts\framework-exam-win.ps1 -Pin C:\Users\tiany\vein-pin -Work C:\Users\tiany\vein-work-e4
  ```
- **Guard**: `fixtures/framework-exam/dashboard.blood`, `fixtures/framework-exam/exam_tests.blood`, `engine/*.blood`, `host_win/*.blood`, and Mac/Linux exam files remain untouched. Cross-OS Linux (`#15`) and unrun 2-hour continuous wall-clock soak (`#20`) remain tracked separately.
