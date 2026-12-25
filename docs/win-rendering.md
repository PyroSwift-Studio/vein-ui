# Windows Rendering Qualification (`#40`, `#41`, `#43`)

Verification gate for Milestone E3 (`#40` Win text / conditional ClearType policy, `#41` Win `D3D12Hardware` vs `D3D12Warp` parity, and `#43` Win D3D12 asset qualification on physical hardware) against pinned Blood `0d07ddcf89721ce27cff19f8a346029fc0f28937` (`pkg/ui` tree `7111e3714d6d4dee768ee731dde412490493e1c9`) and `formd-win` (`AMD Radeon RX 6900 XT` + `Microsoft Basic Render Driver`).

## Gate Command

Run on `formd-win` with isolated staging under `-Work`:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\win-rendering.ps1 -Pin C:\Users\tiany\vein-pin -Work C:\Users\tiany\vein-work-e3
```

Zero modifications are made to `engine/*.blood`, `host_mac/`, `web/`, `host_linux/`, `host_win/*.blood`, `patches/blood-v0.0.22-win-*`, or `C:\Users\tiany\vein-pin\source`.

## `#40` Windows Text & Conditional ClearType

- **Pinned D3D12 glyph substrate (`d3d12_win.c` + `shaders.hlsl`):** Pinned Blood `0d07ddc` compiles `glyph_pso` with `DXGI_FORMAT_R8_UNORM` coverage and DirectWrite grayscale antialiasing (`DWRITE_TEXT_ANTIALIAS_MODE_GRAYSCALE` / `DWRITE_TEXTURE_ALIASED_1x1` — telemetry reports `d3d12_glyph_pso=R8_GRAYSCALE_ONLY`).
- **Specimen & coherence verification (`win_text_specimen.c`):**
  - Verified on both `D3D12Hardware` (`AMD Radeon RX 6900 XT`) and `D3D12Warp` (`BLOOD_UI_FORCE_WARP=1`, `Microsoft Basic Render Driver`) across `1.00x`, `1.25x`, and `2.00x` scales (`16pt`/`14pt`/`12pt`, Segoe UI / Consolas): `gray_fringe=0`, `fresh_equal=1`.
  - Verified editable selection, IME composition underline, and caret geometry across opaque light, translucent, and opaque dark backgrounds (`adv=77.00000`, matching pixel spans across modes).
  - Verified DirectWrite `IDWriteFactory3::CreateGlyphRunAnalysis` ClearType capability against Windows OS metrics (`SPI_GETFONTSMOOTHING=1`, `type=2` ClearType, `orient=RGB`): `DWRITE_TEXTURE_CLEARTYPE_3x1` produces `8x7` RGB masks with `subpixel_diff_px=34`, contrasting with `DWRITE_TEXTURE_ALIASED_1x1` (`7x7`, `gs_partial=25`).
- **Policy enforcement (`fixtures/win-rendering/text_cleartype_tests.blood`):** Verified 3/3 tests on both HW and WARP enforcing grayscale fallback on alpha/translucent/transformed/offscreen/unknown surfaces while permitting ClearType only on opaque, untransformed, windowed RGB/BGR surfaces (and explicitly recording the pinned R8 grayscale ceiling).

## `#41` Windows D3D12 Hardware vs WARP Parity

- **Adapter telemetry (`IDXGIAdapter1::GetDesc1`):**
  - Hardware lane: `AMD Radeon RX 6900 XT` (`vendor=0x1002`, `device=0x73bf`, `flags=0`, `is_warp=false`).
  - WARP lane (`BLOOD_UI_FORCE_WARP=1`): `Microsoft Basic Render Driver` (`vendor=0x1414`, `device=0x008c`, `flags=2`, `is_warp=true`).
- **Deterministic `#19` replay & CPU oracle (`fixtures/win-rendering/verify_win_rendering.py`):**
  - Offscreen `160x120` framebuffer clear is `BGRA = [24, 22, 22, 255]` (`RGB(22, 22, 24)`).
  - HW vs CPU oracle: `svg_max_err=0`, `png_max_err=0`, `swatch_max_err=0`, `margin_max_err=0`, `bright_title_px=115`, `run_opaque_px=1224`, `field_opaque_px=1728`.
  - WARP vs CPU oracle: `svg_max_err=0`, `png_max_err=1`, `swatch_max_err=0`, `margin_max_err=0`.
  - **HW vs WARP parity:** offscreen `160x120` max absolute channel error = `1 LSB`; Session 1 DirectComposition windowed `320x220` screenshot parity = `1 LSB` (threshold `<= 2 LSB`); twice-run determinism verified for both replay bundles and pixel buffers.
- **Typed refusals (`engine/render_mode.blood` + `warp_parity_tests.blood`):** Verified `active_renderer(.Windows, ...)` returning `Err(WrongMode)`, `Err(Unavailable)` (no adapter), and `Err(DeviceLost)` (3/3 tests pass on both HW and WARP), plus stale/duplicate/foreign receipt rejection and zero-leak pool teardown.

## `#43` Windows D3D12 Asset Qualification

Verified across pinned fixtures matching `docs/native-assets-qualification.md`: `static_png`, `static_svg`, `async_svg`, `gif`, `apng`, `webp_mixed`, and `motion_svg`.

- **Offscreen `1x` (`320x240`) & `2x` (`640x480`) CPU oracle checks:** Every adapter region and margin pixel matched the CPU reference oracle within `0 LSB` max error on both `1x` and `2x` (`physical_display=false`, `display_receipt_promoted=false`). `50 ms` timeline advance verified animated WebP frame 2 and `t=50ms` SVG motion box position.
- **Session 1 physical `AMD Radeon RX 6900 XT` qualification (`assets_windowed`):**
  1. `NATIVE_LIVE_1`: initial 1x present of all 7 rendered asset/UI nodes (`dgen=1`, `lgen=1`, `rects_ok=7`).
  2. `ANIM_STEP_2`: bounded async coalescing + in-flight lease replacement (`reclaimed=4`, stale lease `StaleHandle` check).
  3. `RESIZE_DPR_3`: Win32/DComp resize (`320x240` -> `480x360`, `BlockedOnResize` guard, `set_ui_scale(1600)` clamped at `1.60x`, `lgen=3`) + stale epoch input rejection.
  4. `HIDDEN_REDUCED_4`: hidden suspend (`0` D3D12 encodes while hidden, `Hidden` schedule decision) + `Motion.Reduced` poster-frame clamp (`poster_t=0`, `deadline=None`).
  5. `SOURCE_REPLACE_RECREATE_5`: live editable `Field` mutation preserved across `adopt_surface` and full HWND/DComp `recreate_window` (`dgen=2`, old lease `StaleHandle` refused).
  6. `NEGATIVE_CONTROLS_6`: `NoAdapter`, real `DXGI_ERROR_DEVICE_REMOVED` recovery (`trigger_real_device_removed`), simulated `DeviceLost`, and clean `recover_from_device_loss` (`dgen=4`, `explicit_errors=11`) with non-empty PNG screenshot capture.
  7. `TEARDOWN_7`: `allocated=36 reclaimed=36 gpu_uploads=36 gpu_reclaimed=36 warm_alloc_delta=0 prep_p95_ns=104500 prep_max_ns=120700 cache_bytes=2048`.

## Owned Artifacts

- `fixtures/win-rendering/package.blood`
- `fixtures/win-rendering/text_cleartype_tests.blood`
- `fixtures/win-rendering/warp_parity_tests.blood`
- `fixtures/win-rendering/d3d12_assets_tests.blood`
- `fixtures/win-rendering/native_main.blood.txt`
- `fixtures/win-rendering/win_text_specimen.c`
- `fixtures/win-rendering/verify_win_rendering.py`
- `scripts/win-rendering.ps1`
- `docs/win-rendering.md`
