# Explicit Hardware / Software Fallback Policy and CPU Parity Tracer (`#41`)

This document defines Vein UI's `#41` rendering mode reporting policy, CPU
reference oracle vs offscreen Metal GPU separation, forced-error negative
controls, and explicit `BLOCKED` status for unavailable cross-OS lanes.

## Fallback Policy (`engine/render_mode.blood`)

`vein_ui_engine.active_renderer(host, preference, observation) -> Result<Renderer, RenderFailure>`
is a strict observation-based reporting policy, never a flag-echo or a hidden
renderer swap:

- **No flag substitution**: Requesting `RenderPreference.HardwareOnly` or
  `RenderPreference.SoftwareDriverOnly` never manufactures a matching mode. If
  the observed adapter family does not match `host` or `preference`, it returns
  `.Err(.WrongMode)`.
- **Unverified / Absent / Lost**:
  - `RendererObservation.Unverified` -> `.Err(.UnverifiedAdapter)`
  - `RendererObservation.Unavailable` -> `.Err(.Unavailable)`
  - `RendererObservation.Lost` -> `.Err(.DeviceLost)`
  - On macOS, `RenderPreference.HardwareOnly` with `.Active(.Metal)` returns
    `.Err(.UnverifiedAdapter)` because backend name `Metal` alone does not
    certify physical hardware vs offscreen or unverified adapter provenance.
- **No Mac CPU whole-scene fallback (`Unsupported`)**:
  Blood `v0.0.22` provides no whole-scene CPU presentation backend on macOS.
  Calling `active_renderer(.Mac, .SoftwareDriverOnly, ...)` returns
  `.Err(.Unsupported)`. Pure CPU `pkg/svg` and `pkg/image` asset preparation is
  explicitly an **asset preparation and CPU pixel reference oracle**, never a
  substitute for whole-scene presentation.
- **Windows D3D12 WARP & Linux Vulkan lavapipe (`BLOCKED` on this host)**:
  While `active_renderer` models `.D3D12Warp` and `.VulkanLavapipe` policy
  transitions portably, executing matched consumers on D3D12 WARP and Vulkan
  lavapipe requires physical/host Windows x64 and Linux Wayland/X11 sessions and
  is explicitly `BLOCKED` on `arm64` macOS. Neither software driver may
  substitute for physical hardware acceptance (`#3`, `#4`, `#20`).

## Evidence Lane Separation

| Lane | Scope | Status on `arm64` macOS `25F84` |
|---|---|---|
| `pure_replay` | `active_renderer` matrix, `#19`-schema bundle, `ResourcePool` / `SurfaceLifecycle` / `image.diff` | **PASS** — deterministic across runs |
| `cpu_oracle` | Independent CPU reference from `pkg/svg` + `pkg/image` rasters vs Metal offscreen BGRA (`<= 2` LSB) | **PASS** — `svg_asset`, `png_asset` (including 50% alpha), `swatch`, clear margin |
| `offscreen_gpu` | `160x120` `SurfaceMode.Headless` Metal readback (`76,800` BGRA bytes) | **PASS (`backend=Metal adapter_identity=unverified physical_display=false`)** |
| `mac_cpu_whole_scene` | Whole-scene CPU renderer on macOS | **`Unsupported`** (`RenderFailure.Unsupported`) |
| `d3d12_warp` | Windows D3D12 WARP software driver parity | **`BLOCKED`** (no Windows x64 + D3D12 host) |
| `vulkan_lavapipe` | Linux Vulkan Mesa lavapipe parity | **`BLOCKED`** (no Linux Wayland/X11 + Vulkan host) |
| `physical_hardware` | Real physical scanout (`#27` / `#3` / `#4`) | **`BLOCKED_OR_NOT_CLAIMED`** |

## Mixed Asset / Text Parity Fixture (`fixtures/render-parity/`)

- **`staged_native.blood.txt`**: Staged into the disposable workspace as
  `engine/render_parity_fixture_native.blood` so the production `vein_ui_engine`
  package retains zero public offscreen-forwarding backdoors. Renders a
  `160x120` mixed scene (`title` text, 2-color `pkg/svg` raster, 4-quadrant
  translucent `pkg/image` PNG raster, `Run` button, `Mode` field, `#0080ff`
  rect swatch) via `SurfaceMode.Headless` Metal and verifies offscreen does not
  fabricate `#27` display receipts (`display_current() == false`).
- **`parity_tests.blood`**: Exercises `active_renderer`, `image.diff` (`exact()`
  and `within(2)` boundary checks), forced no-adapter (`device_gen == 0 -> .Err(.NoAdapter)`),
  forced device-loss (`.Err(.DeviceLost)` + `invalidate_for_recovery` preserving
  committed `Tree` state), stale lease (`.Err(.StaleHandle)`), and `#19`-schema
  deterministic parity bundle emission.
- **`cpu_oracle.py`**: Independently composites the CPU `pkg/svg` + `pkg/image`
  RGBA buffers (linear-sRGB premultiplied alpha over clear), verifies `<= 2` LSB
  tolerance across `svg_asset`, all 4 quadrants of `png_asset`, `swatch`, and
  clear margin, checks title ink and control opaqueness, and writes `parity_bundle.json`,
  `offscreen.bgra`, `offscreen.png`, `cpu_oracle.png`, and `oracle_diff.json`.

## Verification Commands

```bash
# Full #41 parity gate (portable tests + Metal offscreen + CPU pkg/svg+pkg/image oracle + determinism)
scripts/render-parity.sh /path/to/blood-v0.0.22

# Compile & logical tests only (no Metal execution)
scripts/render-parity.sh /path/to/blood-v0.0.22 --build-only
```
