# Integrated Native Rendering Qualification for Portable Asset Adapters (`#43`)

**Status:** **Qualified on macOS `arm64` Metal**; Windows D3D12 (`#3`) and Linux Wayland/X11 Vulkan (`#4`) remain **`BLOCKED`**.  
**Scope:** Qualifies the six portable asset adapters (`#34` static PNG/SVG, `#35` async handoff, `#36` GIF, `#37` APNG, `#38` animated WebP, `#39` scriptless SVG motion) through one identical retained consumer (`fixtures/native-assets/asset_consumer.blood`) over Vein's `#16`/`#17`/`#27` engine & Mac host contracts. Original `#1` / `#21` desktop RC contracts remain unchanged.

---

## 1. Capability Matrix (Real Native Support Only)

| Host / Backend Lane | Qualification Status | Evidence & Contracts | Explicit Blockers / Scope Limits |
|---|---|---|---|
| **macOS `arm64` Metal** (`Apple Silicon`, `macOS 26.5.2 25F84`) | **Supported / Qualified** | `SurfaceMode.Standard` owned `NSWindow` with `#27` `MTLDrawable.addPresentedHandler` (`presentedTime > 0`) receipts correlated to exact `(host_handle, device_gen, layer_gen, window_id, stamp_rev, submit_serial)` + `#17` `ResourcePool` lease retirement + separate `1x`/`2x` Metal offscreen readback (`physical_display=false`) + CPU worker reference oracle. | 1. Offscreen Metal readback is strictly `physical_display=false` and never mints `#27` display receipts.<br>2. Multi-layer overlay atomic receipts remain `.Unknown` per `#27`. |
| **Windows `x64` D3D12 (`#3`)** | **`BLOCKED`** | None executed on this host. | No physical Windows `x64` + D3D12 GPU host available. D3D12 WARP and compile-only checks are not substituted for physical qualification. |
| **Linux Wayland Vulkan (`#4`)** | **`BLOCKED`** | None executed on this host. | No physical Linux Wayland + Vulkan GPU host available. `lavapipe` and headless renders are not substituted for physical qualification. |
| **Linux X11 Vulkan (`#4`)** | **`BLOCKED`** | None executed on this host. | No physical Linux X11 + Vulkan GPU host available. `lavapipe` and headless renders are not substituted for physical qualification. |

---

## 2. Frozen Pins, Consumer Sources & Policy Limits

### 2.1 Pinned Toolchain & Source Checksums

| Artifact | Version / Identifier | SHA-256 / Git OID |
|---|---|---|
| Blood Release Archive (`macos-arm64`) | `blood-0.0.22-macos-arm64.tar.gz` | `c25990eff1787df0a1be04a66173f5f46c32d0c9c90766ec3b28a70d6f17d5c4` |
| Blood Compiler (`blood`) | `blood 0.0.22 (#609f4152, store vintage #97d9c993)` | `ebe937efe9b4639d2767c8978a81a69ca41f9a3b7ffab14624a953df24d551c4` |
| Standard Store (`sysroot.k2`) | `std-store/sysroot.k2` | `a3a0b3f0030d78f3f2c8b5f44d7ee8c0202586e443aa8e42e998e649ab2a5d48` |
| Blood Source Commit / `pkg/ui` Tree | `0d07ddcf89721ce27cff19f8a346029fc0f28937` | `pkg/ui` = `7111e3714d6d4dee768ee731dde412490493e1c9` |

### 2.2 Frozen Fixture Asset Hashes (Verified Cross-Fixture in `asset_consumer.blood` & `verify_assets.py`)

| Adapter | Source Fixture | Bytes | SHA-256 |
|---|---|---|---|
| **Static PNG (`#34`)** | `fixtures/static-assets/fixture.png` (`2x2` RGBA8) | `79` | `1cbb602ed487cec5d237cdc577a98edd7da905105c5abbb4f8d02af21fec3ccc` |
| **Static SVG (`#34`)** | `fixtures/static-assets/consumer.blood` (`2x2` 2-rect SVG) | `177` | `86ddd8b87ead35778fc8bfb7ceecf2b76f095cbf13c3408b48db1284c7581e2d` |
| **Async SVG (`#35`)** | `fixtures/async-assets/main.blood` (`256x256` 16-bar SVG) | `988` | `214b7bfc7174cd3874a6a77891820d45f8506c3d8f868ef00ccfa0d1744d5b63` |
| **Animated GIF (`#36`)** | `fixtures/gif-assets/fixture.blood` (`3x1` 4-frame NETSCAPE2.0) | `138` | `cf90231772bb148111193fec033efb5c280ef9d938a21abfaff11c396cb25a74` |
| **Animated APNG (`#37`)** | `fixtures/apng-assets/fixture.blood` (`3x1` 4-frame APNG) | `338` | `400092911ad17c2869a9cf1d61ff2fb3685165b802f99b12e75d68f14269896b` |
| **Animated WebP (`#38`)** | `fixtures/webp-assets/fixture.blood` (`4x2` mixed VP8L+VP8/ALPH) | `288` | `2c7220e59920da58745f4ec58ccf880cb7185b3b17b56cc61d19bb70291e7c59` |
| **Scriptless SVG Motion (`#39`)** | `fixtures/svg-motion/fixture.blood` (`8x8` rect + linear tracks) | `94` | `c10cd56430942f3be5e937f29ea31892d988c1c802b76ca2a636b038bbbe696f` |

### 2.3 DPR, Clock, Color/Tolerance & Resource Policies

- **Retained Consumer Layout (`320x240` pt)**: `panel` (`Column`) -> `title` (`Text`), `row_primary` (`static_png` `16x16`, `static_svg` `16x16`, `async_svg` `32x32`), `row_timed` (`gif_asset` `48x16`, `apng_asset` `48x16`, `webp_asset` `64x32`, `motion_svg` `32x32`), `status_field` (`Field`), `apply_btn` (`Button`).
- **DPR Targets**: `1x` (`Scale1x`, `320x240` px) and `2x` (`Retina2x`, `640x480` px); all scaled asset extents stay within `vein_assets.SIDE = 256` px.
- **Clock Policy (`vein_assets.AnimationClock`)**: monotonic host timestamps; `visible == false` freezes elapsed time and returns `.None` from `sample_at`/`deadline`; `reduced == true` freezes elapsed time and pins `sample_at` to `0` ns (poster frame) with `deadline == .None`.
- **Color & Tolerance**: assumed-sRGB RGBA8 CPU decode vs BGRA8 Metal readback; `0` LSB exact on CPU static/GIF/APNG/motion, `<= 2` LSB Metal offscreen tolerance (`<= 4` LSB for lossy VP8+ALPH WebP blended frame).
- **Memory & Latency Ceilings**: `vein_assets.Cache.used_bytes() <= 524,288` B; `ResourcePool` (`max_textures=16`, `max_flights=4`, `max_uses=16`); `warm_heap_allocs_delta == 0`; `prep_p95_ns <= 50,000,000` ns (`50 ms`); peak process RSS `<= 256 MiB`.

---

## 3. Separate Oracle Evidence & Measured Results

Executed on `arm64` macOS `26.5.2 (25F84)` via `bash scripts/native-assets.sh <Blood-v0.0.22-directory>`:

1. **Portable & Seam Unit/Integration Tests (`fixtures/native-assets/native_asset_tests.blood`)**:
   - `6/6` passed (`0` failed, `0` skipped, `0` refused), covering pinned SHA-256 hashes, `1x`/`2x` CPU oracle pixel assertions, `AnimationClock` hidden/reduced-motion policies, `Handoff` worker backpressure coalescing & stale completion rejection, `#17` `ResourcePool`/`SurfaceLifecycle` replace/resize/hidden/device-loss/stale-epoch recovery, and `#27` `ReceiptTestSeam` negative injections.
2. **CPU Reference Oracle (`verify_assets.py` + `vein_assets`)**:
   - `Cache.used_bytes() = 2,048` B (`<= 524,288` B ceiling).
   - Worker thread preparation latency: `prep_p95 = 40,416 ns` (`0.040 ms`), `prep_max = 41,375 ns` (`<= 50 ms` ceiling).
   - Separate CPU half-opacity `motion_icon_alpha` check (`[128, 0, 128, 128]` at `t=50ms`) verified independently of opaque GPU readback.
3. **Mac Metal Offscreen Readback Oracle (`1x` & `2x` DPR, `physical_display=false`, `display_receipt_promoted=false`)**:
   - `1x` (`320x240`): all 7 asset nodes + `19,200` clear-margin pixels matched CPU oracle with `max_abs_err = 0` LSB; timed `t=50ms` WebP blue & SVG motion midpoint purple verified in BGRA readback; unmount left `fb.images.len() == 0`.
   - `2x` (`640x480`): all 7 asset nodes + `76,800` clear-margin pixels matched CPU oracle with `max_abs_err = 0` LSB; timed `t=50ms` verified.
4. **Mac Metal Owned `NSWindow` (`SurfaceMode.Standard`, `#27` Receipts + `#17` Retirement)**:
   - Six strictly increasing `#27` `MTLDrawable` `presentedTime` receipts confirmed across live lifecycle stages (`1587153592917250` -> `1587153659583751` -> `1587153767916917` -> `1587153892916709` -> `1587153959583334` -> `1587154017916542` ns):
     - `NATIVE_LIVE_1`: initial `1x` presentation of all 6 adapters (`rects_ok=7`).
     - `ANIM_STEP_2`: `AnimationClock` advance (`20ms`), `Handoff` backpressure coalescing (`superseded=1`, `dropped=1`), in-flight `replace_image` holding 4 replaced leases in `retired_pending` until `#27` receipt settled (`reclaimed=4`).
     - `RESIZE_DPR_3`: `begin_resize` (`BlockedOnResize`) -> `finish_resize` (`layer_gen` bumped `1 -> 2`), `2x` DPR asset replacement, pre-resize `Stamp` rejected as `StaleEpoch`.
     - `HIDDEN_REDUCED_4`: `suspend` (`FrameSchedule == .Hidden`, `encodes_during_hidden = 0`), reduced-motion poster pin (`sample_at == 0`), `resume` -> `#27` receipt.
     - `SOURCE_REPLACE_RECREATE_5`: `Field` edit (`"qualified-state-v2"`), static SVG source replacement, `adopt_surface` + `recreate_window` (`device_gen` bumped `3 -> 4`), old-device lease rejected (`StaleHandle`), logical field value preserved.
     - `NEGATIVE_CONTROLS_6`: simulated `NoAdapter`, simulated `DeviceLost`, recovery (`device_gen` `4 -> 5`), `12` explicit typed negative-control errors recorded.
     - `TEARDOWN_7`: `allocated=36 reclaimed=36`, `gpu_uploads=36 gpu_reclaimed=36` (`0` leaks), `warm_alloc_delta=0`, `peak_rss = 103,743,488` B (`98.94 MiB <= 256 MiB`), total wall time `22.798 s`.

---

## 4. Verification Commands

```bash
bash scripts/native-assets.sh <Blood-v0.0.22-directory>
bash scripts/static-assets.sh <Blood-v0.0.22-directory>
bash scripts/async-assets.sh <Blood-v0.0.22-directory>
bash scripts/gif-assets.sh <Blood-v0.0.22-directory>
bash scripts/apng-assets.sh <Blood-v0.0.22-directory>
bash scripts/webp-assets.sh <Blood-v0.0.22-directory>
bash scripts/svg-motion.sh <Blood-v0.0.22-directory>
```
