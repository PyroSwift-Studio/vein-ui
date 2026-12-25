# Vein UI

A thin native retained UI engine contract over Blood's existing `pkg/ui`. The first tracer is a raw keyed text node, not a component kit or a second renderer.

## Run the Mac tracer

Requirements: Apple Silicon Mac with an active, logged-in AppKit session and Metal GPU; Xcode command-line tools, Git, Bash, Python 3. Obtain the [Blood v0.0.22 release](https://github.com/anomalyco/blood/releases/tag/v0.0.22) archive and SHA256SUMS, and checkout source `0d07ddcf89721ce27cff19f8a346029fc0f28937` separately:

```
<pin>/blood-0.0.22-macos-arm64.tar.gz
<pin>/SHA256SUMS.txt
<pin>/source/                  # Blood Git checkout at exact pin
```

```sh
scripts/tracer.sh /path/to/pin
```

The script stages the exact verified archive and the required upstream Git tree into an ignored `build/tracer.*` directory. It runs deterministic replay, builds the same executable you can launch interactively, then opens its own short-lived native window. Leave the fixture's window focused during the automated run. The probe posts only AppKit events to its own window (no system-wide input or unrelated window capture). A failed trial is retained, not overwritten. The output has the interactive binary, raw native/test logs, process timings, metrics and the fixture's own renderer readback images. Launch the printed binary without `VEIN_TRACER_PROBE=1` for manual use: click `OFF`, then press Space, then close the window.

See [the engine contract](docs/native-tracer-contract.md) and [ticket evidence](evidence/ticket-2/README.md) for scope and limitations. Windows/Linux native proof is not claimed by this tracer.

## Upstream WebAssembly preview

Run `scripts/web-preview.sh /path/to/pin` for the pinned Blood browser fixture.
See [local toolchain and browser qualification](docs/web-preview-tracer.md). This is upstream preview evidence, not Vein browser support.

The separate raw Vein Tree tracer runs with `scripts/web-preview.sh /path/to/pin --vein-tree`. See [browser receipt and ownership](docs/web-tree-host.md) for its qualified Canvas 2D subset.

## Stable identity replay

For the typed keyed declaration, validated ownership permit, owner lifetime, and
deferred receipt contract, run `scripts/identity.sh /path/to/pin` (arm64 Mac;
no window required). See [identity contract](docs/identity-contract.md) for the
supported transaction boundary, pinned upstream callback rollback limitation, and [replay evidence](evidence/ticket-5/README.md).

The engine supports [owned nested declarations](docs/nested-declarations.md)
through the same linear Permit and retained Scene.

The 0.2.0 pre-release engine uses one retained layout root. Use the canonical
`vein_ui_engine.group_id` and `vein_ui_engine.node_id` constructors instead of
computing upstream IDs directly; see the [identity migration](docs/identity-contract.md#keys-generations-revisions).

## Static asset tracer (portable)

`scripts/static-assets.sh /path/to/pin` stages and tests the optional bounded
PNG / simple SVG consumer, then attempts a genuine Headless offscreen fixture
(no user-visible window). See [static asset contract](docs/static-assets-contract.md).
An unavailable Headless device is a blocked lane, not an on-screen proof.

Optional responsive foundations: [constraint sizing and weighted flow](docs/constraint-flow.md) (portable logical evidence, not native qualification).

## Anchored overlays (portable)

`scripts/anchored-overlays.sh /path/to/pinned-blood` exercises the typed
scroll and root-layer portal seam: same-frame anchors, collision, modal
routing, dismissal and focus restoration. See [anchored overlays](docs/anchored-overlays.md).

The responsive and planned-grid primitive tracer is documented in
[responsive containers and planned grids](docs/responsive-grid.md).
`scripts/responsive-grid.sh` runs the public logical-engine gate and existing
flow/overlay/layout/identity regression fixtures against the same pinned source.

- [Host-injected environment, logical direction, paint-only palette and device edges](docs/environment.md)
The [keyed collection contract](docs/keyed-collections.md) binds Blood's
existing variable-height list and sticky geometry to exact retained frame
receipts, with a bounded synthetic collection gate.

- [Mixed retained replay and explicit native renderer reporting](docs/render-replay.md) (logical + bounded offscreen; physical adapter qualification remains open).
- [Bounded retained spatial paint](docs/spatial-paint.md) (portable + Headless Metal tracer; Web parity is separate).
