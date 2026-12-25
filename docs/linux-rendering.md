# Linux Rendering & Asset Qualification (`#40`, `#41`, `#43`)

Linux Milestone F3 qualifies FreeType/HarfBuzz grayscale text quality (`#40`), Mesa `llvmpipe` software Vulkan parity against `#19` replay and CPU oracles (`#41`), and the integrated Linux asset qualification suite (`#43`) using staged Blood `0d07ddc` (`pkg/ui` `7111e37`) without modifying upstream `pkg/ui` or F1/F2 host code.

## Scope & Capability Matrix

| Surface / Backend | Status | Evidence Lane |
| --- | --- | --- |
| Headless FreeType/HarfBuzz (`R8` grayscale atlas) + `wgpu-native` `llvmpipe` | Supported (`VulkanLavapipe`) | `scripts/linux-rendering.sh` (`#40`) |
| Headless `wgpu-native` `llvmpipe` offscreen parity & CPU oracle | Supported (`VulkanLavapipe`) | `scripts/linux-rendering.sh` (`#41`, `#43`) |
| Isolated `weston --backend=headless-backend.so` (Wayland + `llvmpipe`) | Supported (`VulkanLavapipe`) | `scripts/linux-rendering.sh` (`#43`) |
| Isolated `Xvfb` (X11 + `llvmpipe`) | Supported (`VulkanLavapipe`) | `scripts/linux-rendering.sh` (`#43`) |
| Physical bare-metal Linux Vulkan GPU (`VulkanHardware`) | **BLOCKED** | Bare-metal physical Linux Vulkan GPU hardware unavailable (`#4` policy) |

Mesa `llvmpipe` (`adapterType = 3` / `PHYSICAL_DEVICE_TYPE_CPU`, `vendorID = 0x10005`, `65541`) is explicitly classified as `VulkanLavapipe` (`SoftwareLavapipe`) through `engine/render_mode.blood` (`active_renderer`), never as `VulkanHardware`.

## Pinned Host Environment & Checksums (`formd-wsl`, Ubuntu 24.04)

- Evidence run: `/home/tian/vein-work-f3/repo/build/linux-rendering.x8Xf6R`
- Pinned Blood Linux release archive: `blood-0.0.22-linux-x86_64.tar.gz` (`f2189452575967f00d754e8a9c67dc6a915f9d8e8110b65514dcf52547e20b7b`)
  - `source = 0d07ddcf89721ce27cff19f8a346029fc0f28937`
  - `ui_tree = 7111e3714d6d4dee768ee731dde412490493e1c9`
- Compiler & stdlib: `/home/tian/vein-pin/tc/blood` (`00ef5d447d5caaf6ee633e00cf645aeb4904c7fd9f0e381145721d99067bfc88`, `blood 0.0.22 (#22a8a91f, store vintage #97d9c993)`), `sysroot.k2` (`60311d420d7c5e1d833e429e320a613d3bebb85a00a87cb1d710b74d419211af`)
- C compiler & native runtime: `Ubuntu clang version 20.1.2 (0ubuntu1~24.04.3)` (`/usr/local/bin/clang-23`), `wgpu-native v29.0.1.1`, `weston 13.0.0`, Mesa `25.2.8` `llvmpipe (LLVM 20.1.2, 256 bits)`
- System fonts:
  - `DejaVuSans.ttf`: `ae7b7855e115a5966d8b1b3f80f254ccc117ec86f9965e202ee2940453837280`
  - `DejaVuSansMono.ttf`: `c805f9436dbc268644c1d9584f01a601a653e028e08fd74b9b949f6cf8304d88`
- Source hashes (`fixtures/linux-rendering/` & `scripts/linux-rendering.sh`):
  - `fixtures/linux-rendering/package.blood`: `7002d5cad69eba3111cced6260362f20ef56e0c8ef5d529d01b445a879b24c1f`
  - `fixtures/linux-rendering/text_freetype_tests.blood`: `ab200ce25861d10f77d344b852cfa643c0e2531c1cf9c3917a0985375200ccf6`
  - `fixtures/linux-rendering/lavapipe_parity_tests.blood`: `40bbe71c2372c8eda85148dc49ef26cd0b5eaa65ed797979c03c2cfe1bcd9766`
  - `fixtures/linux-rendering/wgpu_assets_tests.blood`: `4d2882045762f23aa13007ef63f165dadc5211290cce966bda145fb3d7075219`
  - `fixtures/linux-rendering/native_main.blood.txt`: `e363f1e4108c7465d5f43f5544791d9811c944be5bef9e482aa3178b6ace9ab4`
  - `fixtures/linux-rendering/verify_linux_rendering.py`: `e2f2ef82f56a43cefd0e47f5ec7fdf1f5228efca11ffca44da1de4e3a1a92789`
  - `scripts/linux-rendering.sh`: `6dc03dae9f221d698974081efa91824b87086f9c363418a7768ca3138f697ecf`
- Fixture media hashes (`fixtures/native-assets/media/`):
  - `static_png`: `1cbb602ed487cec5d237cdc577a98edd7da905105c5abbb4f8d02af21fec3ccc`
  - `gif`: `cf90231772bb148111193fec033efb5c280ef9d938a21abfaff11c396cb25a74`
  - `apng`: `400092911ad17c2869a9cf1d61ff2fb3685165b802f99b12e75d68f14269896b`
  - `webp_mixed`: `2c7220e59920da58745f4ec58ccf880cb7185b3b17b56cc61d19bb70291e7c59`

## Verification Gates & Observed Results

Command:

```bash
BLOOD_CC=/usr/local/bin/clang-23 BLOOD_TEST_TIMEOUT_MS=240000 \
  bash scripts/linux-rendering.sh ~/vein-pin
```

### 1. Staged Blood Test Suites (`8/8` tests pass)

- `fixtures/linux-rendering/text_freetype_tests.blood`: `ok listed=0 picked=2 executed=2 passed=2 failed=0 skipped=0 refused=0`
- `fixtures/linux-rendering/lavapipe_parity_tests.blood`: `ok listed=0 picked=2 executed=2 passed=2 failed=0 skipped=0 refused=0`
- `fixtures/linux-rendering/wgpu_assets_tests.blood`: `ok listed=0 picked=4 executed=4 passed=4 failed=0 skipped=0 refused=0`

### 2. `#40` FreeType/HarfBuzz Grayscale Text Quality (`text_linux.c`)

- Profile: `FreeType/HarfBuzz R8 grayscale atlas; RGB LCD subpixel AA unsupported; adapter=llvmpipe (LLVM 20.1.2, 256 bits)`
- Shaping / font metrics (`text_linux.c` via `LinuxFreeTypeTextSystem`): `adv12=69.0625`, `adv14=80.578125`, `adv16=92.15625`, `ascent=13.0`, `descent=4.0`, `ltr_end=52.90625`, `rtl_start=23.21875`, `rtl_end=0.0`
- Quarter-pixel horizontal binning (`4` subpixel bins): fractional-x shift `+0.5px` measured centroid displacement `0.6030659017363433` px
- Rendered surface specimens at `1x` (`360x44`), `1.25x` (`450x55`), and `2x` (`576x70`) across `SURF_DARK`, `OPAQUE_DARK`, `HALF_MID`, `OPAQUE_LIGHT`, and `HALF_SURF` showed non-zero partial grayscale AA ink pixels with `rgb_fringing=0` (no RGB LCD fringing on neutral ink or translucent quads)

### 3. `#41` Mesa `llvmpipe` Parity & Policy Matrix

- Live adapter classification: `VulkanLavapipe` (`SoftwareLavapipe`, `adapter_type=3`, `vendor_id=65541`, `name="llvmpipe (LLVM 20.1.2, 256 bits)"`, `vulkan_hardware="BLOCKED"`)
- `engine/render_mode.blood` policy checks verify `VulkanHardware` absence returns typed refusal without silent fallback, while `PreferHardware` / `RequireSoftware` select `VulkanLavapipe` cleanly when `SoftwareLavapipe` is observed
- Offscreen parity vs CPU `pkg/svg` and `pkg/image` oracles:
  - `svg_asset_vs_pkg_svg`: `checked_pixels=196`, `max_abs_err=0` (`<= 2` LSB)
  - `png_asset_vs_pkg_image`: `checked_pixels=144`, `max_abs_err=1` (`<= 2` LSB)
  - `swatch_interior`: `checked_pixels=220`, `max_abs_err=0` (`<= 2` LSB)
  - `clear_margin`: `checked_pixels=1920`, `max_abs_err=0` (`<= 2` LSB)
  - Repeated headless captures are byte-identical (`determinism=byte_identical`)

### 4. `#43` Integrated Linux Asset Suite (`Offscreen`, `Weston`, `Xvfb`)

- Offscreen `1x` & `2x` CPU oracle comparison across all 6 adapters + static SVG (`<= 2` LSB, `<= 4` LSB WebP):
  - `1x`: `static_png` (`196px`, `max_abs_err=1`), `static_svg` (`196px`, `err=0`), `async_svg` (`900px`, `err=0`), `gif_asset` (`644px`, `err=0`), `apng_asset` (`644px`, `err=0`), `webp_asset` (`1860px`, `err=0`), `motion_svg` (`900px`, `err=0`), `margin_px=19200` (`margin_err=0`)
  - `2x`: `static_png` (`784px`, `max_abs_err=1`), `static_svg` (`784px`, `err=0`), `async_svg` (`3600px`, `err=0`), `gif_asset` (`2576px`, `err=0`), `apng_asset` (`2576px`, `err=0`), `webp_asset` (`7440px`, `err=0`), `motion_svg` (`3600px`, `err=0`), `margin_px=76800` (`margin_err=0`)
- Live isolated headless `weston` (`wayland`, `VulkanLavapipe`):
  - `presented_ns=[5505403954216, 5505444457155, 5505471753247, 5505519788424, 5505630371310, 5505737599593]`
  - `leases=36/36`, `gpu=36/36`, `warm_alloc=0`, `errs=7`, `prep_p95_ms=0.072`, `prep_max_ms=0.125`, `cache_bytes=2048`, `elapsed_s=0.477`
- Live isolated `Xvfb` (`x11`, `VulkanLavapipe`):
  - `presented_ns=[5506316918005, 5506320100458, 5506337015431, 5506352325032, 5506464512681, 5506569354331]`
  - `leases=36/36`, `gpu=36/36`, `warm_alloc=0`, `errs=7`, `prep_p95_ms=0.087`, `prep_max_ms=0.107`, `cache_bytes=2048`, `elapsed_s=0.426`

## Notes & Boundaries

- All probes launch isolated `weston --backend=headless-backend.so` (`DISPLAY` unset) or `Xvfb` (`WAYLAND_DISPLAY` unset) with process-group cleanup (`trap cleanup EXIT`) and bounded timeouts to avoid WSLg `wayland-0` / `:0` hangs while Session 1 is disconnected.
- Physical Linux Vulkan GPU qualification remains **BLOCKED** until bare-metal hardware is available.
