# Vein UI

A thin retained UI engine contract over Blood's `pkg/ui`. The portable core in `engine/` stays host-agnostic and exposes typed keyed identity, layout, routing, overlays, collections, asset adapters, and spatial canvas primitives to platform hosts.

## Platform status

See [docs/compatibility-matrix.md](docs/compatibility-matrix.md) for full measurements and open limits.

| Target | Host & renderer | Status |
| --- | --- | --- |
| macOS (`arm64`) | AppKit + Metal (`host_mac/`) | Qualified on Apple Silicon; VoiceOver TCC and 2h soak remain open |
| Windows (`x64`) | Win32/DComp + D3D12 + WARP (`host_win/`) | Qualified on RX 6900 XT + WARP + NVDA; 2h soak remains open |
| Linux (`x64`) | `wgpu-native` + Wayland/X11/Headless (`host_linux/`) | Qualified on Mesa `llvmpipe` + `fcitx5`/`ibus`/`orca`; physical Vulkan GPU and 2h soak remain open |
| Web (`wasm32`) | Browser host + Canvas 2D / WebGPU (`web/`) | Qualified across routing, collections, assets, and spatial planes |

## Toolchain pin

Native and Wasm gates build against Blood `v0.0.22` and upstream source commit `0d07ddcf89721ce27cff19f8a346029fc0f28937` (see [docs/release-pin-rollback.md](docs/release-pin-rollback.md) for checksums and rollback steps).

Stage the release archive and clean checkout outside this repository:

```text
<pin>/blood-0.0.22-<platform>.tar.gz   # or .zip on Windows
<pin>/SHA256SUMS.txt
<pin>/source/                          # Blood git checkout at 0d07ddcf89721ce27cff19f8a346029fc0f28937
```

Gate scripts extract into disposable `build/` directories and leave `<pin>/source` untouched.

## Running gates

Static invariants (no Blood pin needed, also enforced by CI):

```sh
./scripts/check-invariants.sh
```

Portable logical and asset gates:

```sh
scripts/identity.sh <pin>
scripts/framework-exam.sh <pin>
scripts/render-replay.sh <pin>
scripts/spatial-paint.sh <pin>
scripts/spatial-viewport.sh <pin>
scripts/spatial-pick.sh <pin>
```

Platform host gates:

- macOS: run onscreen AppKit/WindowServer timing gates serially with `scripts/run-mac-onscreen-gates.sh <pin>`, or run individual tracers such as `scripts/tracer.sh <pin>`.
- Windows: run `scripts/win-host.ps1`, `scripts/win-ime-uia.ps1`, `scripts/win-gate.ps1`, `scripts/win-rendering.ps1`, and `scripts/framework-exam-win.ps1` with `-Pin <pin>`.
- Linux: run `scripts/linux-host.sh <pin>`, `scripts/linux-ime-atspi.sh <pin>`, `scripts/linux-gate.sh <pin>`, `scripts/linux-rendering.sh <pin>`, and `scripts/framework-exam-linux.sh <pin>`.
- Web: run `scripts/web-preview.sh <pin> --vein-tree-full`.

## Documentation

- Core contracts: [native tracer](docs/native-tracer-contract.md), [identity & ownership](docs/identity-contract.md), [nested declarations](docs/nested-declarations.md), [geometry & input](docs/geometry-input-contract.md), [focus & modal](docs/focus-modal.md), [text & IME](docs/text-ime.md)
- Layout & collections: [constraint flow](docs/constraint-flow.md), [responsive grid](docs/responsive-grid.md), [anchored overlays](docs/anchored-overlays.md), [keyed collections](docs/keyed-collections.md), [environment](docs/environment.md), [framework exam budgets](docs/framework-exam-budgets.md)
- Rendering & spatial canvas: [render replay](docs/render-replay.md), [render parity](docs/render-parity.md), [static assets](docs/static-assets-contract.md), [spatial paint](docs/spatial-paint.md), [spatial viewport](docs/spatial-viewport.md), [spatial picking](docs/spatial-pick.md), [web spatial](docs/web-spatial.md)
- Platform hosts & release: [macOS receipts](docs/mac-receipts.md), [Windows host](docs/win-host.md), [Linux host](docs/linux-host.md), [Web host](docs/web-tree-host.md), [compatibility matrix](docs/compatibility-matrix.md), [pin & rollback](docs/release-pin-rollback.md)
