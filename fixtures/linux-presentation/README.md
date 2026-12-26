# Linux compositor presentation witness (#125, fixture only)

This fixture is not the production renderer or a second UI framework. It checks the transport-level protocol needed by the existing retained scene host. It deliberately does not modify the current Vulkan WSI, shared Tree, input/IME routes, renderer preference, or resource-pool behavior. It never promotes a Vein displayed epoch.

## Run

On a Linux host with **existing** Weston 13, Pixman renderer, cc, wayland-client development headers, wayland-scanner and stable xdg-shell + presentation-time XML:

```sh
python3 fixtures/linux-presentation/run_fixture.py --out /tmp/vein125-NEW
```

Optional --build-only compiles and runs the pure receipt reducer without starting Weston. --protocol-root can select an already installed stable protocol directory. The output directory must not exist. The runner compiles against the local protocol XML and records its hashes; no installation, download, GPU, user display, server setting or network listener is involved. Private XDG_RUNTIME_DIR (0700), unique owned socket, headless Pixman Weston and owned process group; cleanup checked. Source is native C fixture only.

## Semantics

- Frame records contain host/window/device/layer/geometry/revision/serial key, feedback object ID, actual submitted state and clock-domain tag. Pure reducer rejects foreign, stale, duplicate, wrong-clock, zero/overflow or out-of-bracket feedback. Invalidating one receipt does not mutate another Tree/receipt; valid fresh generation can recover. Unknown and Dropped never manufacture display.
- This specific positive witness uses explicit wl_shm attach, damage_buffer, wp_presentation feedback request, then direct wl_surface.commit, so protocol feedback corresponds to the exact next surface commit. No second hidden commit occurs in the fixture. Actual compositor-supplied timestamp may be accepted only against the same negotiated clock domain and same-domain host pre/post bracket. Frame callback and wl_buffer.release represent scheduling and storage ownership, not displayed authority.
- Existing Vulkan WSI may own the native commit internally; requesting feedback around a generic GPU render call is not automatically exact commit proof. Production match must be independently established. X11 PutImage and MIT-SHM completion do not prove display; explicit Unknown until a matched X Present compositor/scanout witness exists. No X11 native lane in this fixture.
- Scope is compositor protocol events on headless virtual output, not physical scanout; feedback flags are 0 in this fixture. No engine MONOTONIC conversion is implied by the RAW clock witness. No UI/input/IME/A11y, hardware GPU, #20, #122 or CPU-renderer #124 qualification. Externally visible application frame authority must not rely on this fixture directly.

## Recorded native evidence (WSL2)

Ubuntu 24.04.5 / WSL2 Linux 6.18.58.1-microsoft-standard-WSL2 x86_64, Weston 13.0.0 headless Pixman, wayland-client 1.22.0, existing stable protocol XML.
Pinned Vein source reference 43c7825189d410b6c4f193e3812726ea75f405d0. Fixture-independent C and Wayland only; not a Blood build.
Pure reducer executable compiled with -std=c11 -Wall -Wextra -Werror -pedantic; output RECEIPT_REDUCER_OK. Native fixture compiled -O2 with scanner-generated protocol code and existing wayland-client.

Initial strict CLOCK_MONOTONIC-only attempt **correctly refused** actual compositor CLOCK_MONOTONIC_RAW (clock_id 4, Linux); positive/destroy exit 77, no-feedback actual submitted, frame callback and buffer release both true, status UNKNOWN and presented_ns=0. All owned processes exited and socket removed. Archive [initial numeric report](initial-clock-mismatch.json) SHA-256 5f8fa3bf6a321fa631cfa5a341e933ec7b10e2fd5466ab2e3551d2cf8acb80a3. Initial source SHA c03f7300c9912bff62aeeeb4f5d2086eba497ee912e2bf510619171054b2ef23; the small diff from final is retained in initial-to-final.patch.

Final fixture explicitly supports MONOTONIC or MONOTONIC_RAW as separate known domains, samples host pre/post using **the exact same compositor-announced clock**, and never translates RAW into an engine clock. Actual compositor RAW id4; [final raw numeric report](native-report.json) SHA-256 530b4e50b1268abdd3d68bf5ae8f1d99a85134109ba94a906bd46202f0d0f4d0.

| Mode | Direct commits | Actual presented events | Discarded events | Result |
|---|---:|---:|---:|---|
| presented | 2 (serials 1, 2; feedback IDs 13,14) | 2 | 0 | exact DISPLAYED in RAW domain; 26.030180ms and 24.904284ms commit-to-presentation |
| no-feedback | 1 | 0 | 0 | submitted UNKNOWN, timestamp 0, frame callback and buffer release true |
| destroy | 1 | 0 | 1 | invalidated then DROPPED, timestamp 0, release true, frame callback false |

All three clients exited 0; Weston exited 0, private socket removed and owned process group gone. All buffers released; feedback flags 0, virtual 640x480 backing. No physical monitor output.

Final source SHA-256:
- receipt125.h 9da05dcbff19f975901c13a7d7fd61c649a8788ff8c6fc46e9361f66d9354bdf
- receipt_test.c f57d6b7e937f213a30bb8381a4bf2023ad39cc325baa568f7a4bec4a938fffe3
- presentation_fixture.c 1dd5f7910710024f5db3c9e3a25695718796b25897217470fb36f7e9596612cb
- native binary f85307896f854b74593ecebd44742dec914b0614f87cee890624c4c072e44005
- installed presentation-time XML dffac93bcb2bb1d8c385e72b8a8c2c0d4d79a336866322f3ba886dce2b27b1e2
- installed xdg-shell XML 9d9e27038ca722f159a361293f8c6cd270dab907ab52de5b8ecfbb8d6b9651c2

The checked-in runner generalizes the tested isolated compile/run steps by requiring a fresh output directory; it was syntax-checked, not independently rerun after the host was released. The checked-in C reducer and native fixture are the exact sources executed.

**GO**: scoped actual compositor feedback witness on owned direct wl_shm commits and fail-closed negative controls.
**NO-GO**: production authority migration, WSI commit correlation, clock-domain conversion to engine MONOTONIC, physical output, X11 display proof, broad #125 closure.

Primary protocol: [presentation-time XML exact project mirror revision](https://github.com/wayland-mirror/wayland-protocols/blob/18c75ca1ac8eb1aaa5f9ef0bb0ceaf01bf4fec95/stable/presentation-time/presentation-time.xml#L73-L137) and [presented/discarded fields](https://github.com/wayland-mirror/wayland-protocols/blob/18c75ca1ac8eb1aaa5f9ef0bb0ceaf01bf4fec95/stable/presentation-time/presentation-time.xml#L223-L294), plus [Wayland core protocol](https://wayland.freedesktop.org/docs/html/apa.html). Existing [Vein Linux host patch](https://github.com/pyro-swift/vein-ui/blob/43c7825189d410b6c4f193e3812726ea75f405d0/patches/blood-v0.0.22-linux-host.patch#L189-L205) currently labels successful render return as display; this fixture only establishes a path toward replacing that with real exact evidence.

## Opt-in shared CPU packet witness (follow-up to #148 / #125)

The existing direct surface transport can now accept an explicitly scoped
CPU packet specimen before the exact content commit. This is not a new
shell or a production renderer. Use the existing isolated Weston runner
with an existing pinned Blood source checkout:

```sh
python3 fixtures/linux-presentation/run_fixture.py --out /tmp/vein125-CPU-NEW \
  --cpu-core-source /path/to/already-pinned-blood-source
```

The optional mode stages the actual pinned Blood `QuadInst`/clip ABI and
extracts only the exact shared `ui_cpu_raster.h` from #148, checking the
known source UI tree and the patch header SHA. No downloads or extra
dependencies. CPU source stage/pure tests and optional real Weston run
remain independent of the Windows witness/CPU and Linux WGPU patch
chains. The existing three solid-color receipt modes stay unchanged
without this opt-in.

The new `cpu-packet` native mode fills a fresh owned memfd-backed XRGB8888
buffer using the shared CPU core, comparing every pixel to a simple
scalar primary-color oracle and refusing the entire malformed last-quad
packet before touching backing pixels. A second valid packet uses a
different primary color. Only accepted bytes are attached and paired
with the exact next-content-commit feedback via the existing receipt
fixture. No unsupported packet type is silently ignored; this initial
helper deliberately admits only opaque flat quads, direct or indexed
clipping, one ordered layer/zero bands, little-endian output and bounded
geometry/counts. No text, stroke, overlay, rounding or image support is
implied. A known compositor feedback event proves that commit's
presentation protocol, not physical pixels or engine MONOTONIC
authority. Native compile/runner qualification and actual feedback
remain to be verified on an approved isolated Linux lane.

Production migration must retain the existing LinuxShell connection,
surface, configure/hide/resume and input/IME/A11y owner. The pinned
Wayland shell currently creates `UiGpu` unconditionally and has separate
surface commits for initial configure, min-size and hide/remap. A
future native CPU opt-in has to place the shared packet raster and
bounded wl_shm buffers inside that exact shell's content-commit owner,
with no intervening lifecycle commit between feedback request and
content commit; surface/geometry generations invalidate pending receipts
before each non-content transition. No WGPU submission, frame callback
or buffer release may stand in for display. Keep Strict WSI Submitted/
Unknown and the default renderer untouched until qualified. This
specimen neither imports a second presentation owner into the product
nor promotes a Tree or input route.
