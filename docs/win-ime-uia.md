# Windows DirectWrite/IMM32 IME, COM UIA + NVDA, and Resource Gate (`#10`, `#14`, `#20` Win)

Milestone **E2** (`implement/engine-10-14-win-ime-uia`) delivers `#10` (Windows DirectWrite metrics, IMM32 IME, UTF-16 surrogate delivery, Win32 clipboard), `#14` (COM UIA composite roles/patterns + live Session 1 NVDA verification), and `#20` Win (Frozen Workload v1 latency, CPU, WDDM GPU memory, and 100 Win32/DComp `HWND` lifecycle gate) on `AMD Radeon RX 6900 XT`.

---

## 1. Strict Isolation & Patched C Runtime (`pkg/ui/win`)

- **Owned patch:** `patches/blood-v0.0.22-win-uia-ime.patch` (guarded by `.before.sha256` and `.after.sha256`) applied via `scripts/stage-win-uia-ime.sh` strictly **after** `scripts/stage-win-host.sh` into a disposable staging workspace (`build/`). `C:\Users\tiany\vein-pin\source` is never mutated in place, and Windows staging never mixes with `stage-mac-*` or `stage-linux-*`.
- **`pkg/ui/win/ui_win.h`:**
  - Encodes composite control kinds (`UI_WIN_A11Y_COMP_NONE..TEXT_ENTRY`, 0..10 in `UiA11yNode.reserved` bits `0..3`) and tri-state checkbox flags (`UI_WIN_A11Y_CHECK_UNSET..MIXED`, bits `4..5`).
  - Adds `UI_WIN_A11Y_ACT_INCREMENT` (`4u`) and `UI_WIN_A11Y_ACT_DECREMENT` (`5u`).
- **`pkg/ui/win/uia_win.c`:**
  - Implements `IRangeValueProvider` (`UIA_IID_RangeValue`, parsing `"value|min|max|step"` UTF-16 tuples), `ISelectionItemProvider` (`UIA_IID_SelectionItem`), `IToggleProvider` (including tri-state `ToggleState_Indeterminate` for `UI_WIN_A11Y_CHECK_MIXED`), and `IValueProvider`.
  - Projects composite `ControlType` / `LocalizedControlType` (`TabControl`, `TabItem`, `Slider`, `CheckBox`, `RadioButton`, `Text` + `"alert"`, `Group` + `"tab panel"`) and raises UIA property-change events (`ToggleState`, `RangeValue`, `IsSelected`) while preserving all existing `smoke_uia_win` and `smoke_shell_win` contracts for `reserved == 0`.
- **`pkg/ui/win/shell_win.c`:**
  - `handle_ime_composition` emits composition cancel (`UI_EV_PREEDIT` with `mods=0`) when `lp == 0`.
  - `WM_DPICHANGED` and `blood_ui_set_ui_scale` immediately call `sync_ime_windows(s)` so IMM32 `COMPOSITIONFORM` / `CANDIDATEFORM` coordinates track live DPI / UI-scale toggles.

---

## 2. `#10` DirectWrite IME & Clipboard (`host_win/ime_clipboard.blood`)

- **`WinDirectWriteTextSystem`:** Implements `ui.engine.TextSystem` over `WinSession.window`'s DirectWrite (`text_win.c`) `measure_bytes` and `font_metrics`.
- **IME & Text Routing:** `WinSession.ime_cursor_rect`, `sync_ime_cursor`, `measure_field_offsets`, `apply_preedit`, `apply_commit`, `route_text_key`, `undo_field` / `redo_field`, and `route_ime_host_event` (routing `Ctrl+C`/`X`/`V` via `mods.cmd` on Windows, `Escape` preedit cancel without mutating committed value/revision, `EV_PREEDIT`, `EV_COMMIT`, and UTF-16 surrogate pair `EV_TEXT` such as `U+1F600`).
- **Presentation Gating:** `step_and_present_dwrite`, `step_and_present_dwrite_offscreen`, and `step_and_present_headless_dwrite` gate IMM32 candidate positioning and clipboard operations behind `#27` receipt confirmation.

---

## 3. `#14` COM UIA & Live Session 1 NVDA (`host_win/a11y_bridge.blood`)

- **`WinA11yBridge`:** Exposes `vein_host_win.native_composite_supported() == true` while `vein_ui_engine.native_composite_supported()` stays `false` (engine portability preserved).
- **Confirmed-Only UIA Projection:** `step_and_present_a11y` / `step_and_present_dwrite_a11y` defer `window.a11y_update` until `sync_confirmed_a11y(mut bridge)` runs on a `#27` `Promoted` `D3D12` receipt.
- **Semantic Action Routing:** `route_a11y_host_event` and `invoke_semantic_action` reject stale, disabled, modal-occluded, and dynamically removed nodes with `.Err(.Stale | .Disabled | .Occluded)`.
- **STA COM Message Pumping Rule:** `WinShell` initializes STA COM (`COINIT_APARTMENTTHREADED`), so live interactive UIA windows must continuously pump `poll_events` rather than blocking in `Sleep` while cross-process UIA clients (`NVDA`, `IUIAutomation`) query the tree.

---

## 4. `#20` Win Resource & Latency Gate (`AMD Radeon RX 6900 XT`)

Runs the frozen **`#20` Workload v1** (`10,240` records, `INSPECTOR_SEED = 0x5EED0018`, `64x64` RGBA texture via `ResourcePool`, §3.1 ceilings) in Session 1 via `scripts/win-gate.ps1` + `fixtures/win-ime-uia/win_cycle_soak.py`:

| Metric | Ceiling / Target | Measured (`win-gate-20261226_050028`) | Status |
|---|---|---|---|
| D3D12 Hardware Adapter | Non-WARP hardware | `AMD Radeon RX 6900 XT` (`0x1002:0x73BF`, `is_warp=0`) | PASS |
| Cold Start p95 (10 trials) | `<= 1000.0 ms` | `109.02 ms` (`p50 = 75.61 ms`, `max = 109.02 ms`) | PASS |
| Input-to-Visible p95 (20 trials) | `<= 100.0 ms` | `3.54 ms` (`p50 = 2.00 ms`, `max = 13.85 ms`) | PASS |
| Idle Single-Core CPU (4s) | `<= 1.0%` | `0.000%` (`submits_delta=0, encodes_delta=0, disarmed=1`) | PASS |
| Live 60Hz App CPU (3s, 180f) | `<= 5.0%` | `0.000%` app/shell/recording (`process_total=5.076%`, `amdxc64_umd=4.569%`) | PASS (App); see note |
| Sync Ping-Pong `dt` p95 (60f) | `<= 16.7 ms` | `3.01 ms` (`p50 = 2.51 ms`) | PASS |
| Pipelined 60+ Hz `dt` p95 (60f, 16.0ms) | `<= 16.7 ms` | `16.36 ms` (`p50 = 16.02 ms`, `0` jank frames `> 16.7 ms`) | PASS |
| 100 Win32/DComp HWND Cycles | `100/100`, `0` leaks | `100/100` (`leaked_leases=0, leaked_gpu=0`) | PASS |
| Peak WorkingSet (RSS) | `<= 512.0 MiB` | `298.33 MiB` (`312,819,712 B`; Private `305.67 MiB`) | PASS |
| WDDM GPU Memory (Live / Soak) | Bounded VRAM & shared | Live: `17.87 MiB` local / `42.97 MiB` shared (`60.84 MiB` committed); Soak: `17.88 / 42.97 / 60.86 MiB` | PASS |
| Bounded Soak (`15s` default) | `7200s` for full soak | `15.09s` (`1,480` frames, `15` texture replacements, `0` leaks) | **`PARTIAL_PENDING_2H_SOAK`** |

### External `amdxc64.dll` UMD Thread Attribution Note

On `formd-win` (AMD Software Adrenalin `25.10.45.35` / `amdxc64.dll` `32.0.21045.35002`), per-thread profiling (`GetThreadTimes` + `NtQueryInformationThread(ThreadQuerySetWin32StartAddress)`) and standalone C D3D12 control binaries established:
1. A minimal 50-line textbook C D3D12 `ClearRenderTargetView + Present` loop (`dx_min.exe`) consumes `1.21%` CPU.
2. A minimal 60-line textbook C D3D12 `DrawInstanced(3,1,0,0) + Present` loop (`dx_min2.exe`, zero Blood or `vein-ui` code) activates an `amdxc64.dll` UMD worker thread after frame 3 consuming `58.06%` CPU (`user=0.719s kernel=1.531s`).
3. `win_cycle_soak.py` reports **both** `app_single_core_pct` (`<= 5.0%` ceiling) and raw `process_total_pct` (`GetProcessTimes`) honestly without hiding the external driver spin.

---

## 5. Verification Commands

```bash
# Stage portable + win-host + win-uia-ime patches into disposable build/
bash scripts/stage-win-uia-ime.sh C:/Users/tiany/vein-pin/source build/win-uia-stage
```

```powershell
# Run #10 & #14 gate + live Session 1 NVDA verification on formd-win
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/win-ime-uia.ps1 -Pin C:\Users\tiany\vein-pin -Work C:\Users\tiany\vein-work-e2

# Run #20 Windows Resource & Latency Gate (add -SoakSeconds 7200 for full 2h soak)
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/win-gate.ps1 -Pin C:\Users\tiany\vein-pin -Work C:\Users\tiany\vein-work-e2
```
