# Constraint sizing and weighted flow

This optional portable contract extends the pinned Blood width-up/width-down and height-up/height-down passes, not Vein's renderer, ownership tree or presentation receipt authority. `Node.flow: Option<ui.FlowOptions>` goes through the same owned `Tree.prepare_nodes / commit_nodes` transaction and single Scene. Existing nodes without flow options continue using Blood's existing Fixed/Fill/Hug and memo path.

```blood
vein_ui_engine.Node {
    key: "toolbar", kind: .Row,
    layout: ui.Box { w: .Fill, h: .Hug, gap: 10.0 },
    flow: .Some(ui.FlowOptions {
        bounds: ui.LayoutOptions { wrap: .Wrap },
        cross_gap: .Some(5.0)
    }),
    children: [
        vein_ui_engine.Node {
            key: "open", kind: .Button { label: "Open", action: 11u64 },
            layout: ui.Box.fixed(50.0, 20.0),
            flow: .Some(ui.FlowOptions {
                grow: 1.0, shrink: 1.0,
                bounds: ui.LayoutOptions { max_w: 6400 } // 100 points
            })
        },
        vein_ui_engine.Node {
            key: "save", kind: .Button { label: "Save", action: 12u64 },
            layout: ui.Box.fixed(50.0, 20.0),
            flow: .Some(ui.FlowOptions { grow: 2.0, shrink: 1.0 })
        }
    ]
}
```

- The existing `LayoutOptions` values are exact Pt64 (1/64 pt). A zero maximum is explicit; `LAYOUT_UNBOUNDED` is the sentinel. Vein rejects conflicting simultaneous legacy Box and extended bounds, malformed ratio (only one term zero), negative or non-finite inputs, unsupported sticky/positioned flags and wrapping or cross gaps outside wrapped rows before modifying the Scene. `FlowOptions` is a lazy indexed declaration sidecar; the original 64-byte Box and original LayoutOptions ABI are unchanged. The sidecar stores the existing LayoutOptions descriptor by value with extra inputs; it does not yet use LayoutOptionsTable interning.
- Optional percentages are fractions of the definite parent **content** extent; a root, fixed axis, or Fill/percentage chain from a definite ancestor is definite. Content-dependent Hug parents are indefinite: percentage resolves to intrinsic/legacy preferred size, not viewport. A ratio sets preferred Hug height from assigned width, subject to bounds. Fixed and Fill heights remain explicit.
- The opt-in row/column distributes free room by grow weight and deficits by shrink × basis. The explicit basis takes precedence; otherwise relative/intrinsic/legacy preferred size supplies the basis. Items initially clamp, then saturated items freeze (at most N+1 rounds); impossible minima produce observable overflow. Unspecified legacy Fill items have weight one only inside an opted-in main-axis stack. Explicit weighted values default to zero; the caller chooses how they flex. All normal Blood alignment/justify/gap behavior remains for default layout.
- Wrapped **horizontal** rows greedily form lines using clamped basis plus main-axis gap, then use that same weighting calculation per line. The width pass records membership used for vertical natural sizes and cross-axis positioning (including first-line baseline). Line height and child position use the same cross-height resolution, including percent of a definite parent. Baseline-aligned Fill children use intrinsic cross height to avoid a stretch/ascent feedback loop. Explicitly short rows retain overflow rather than placing later lines over earlier ones. Cross gap defaults to main-axis gap. There is no vertical wrapping in this slice. Padding/edges use existing physical Box Insets; logical start/end mirroring is deliberately #54.
- Intrinsic text width policies: MaxContent uses the same existing line/multiline probe, MinContent uses the longest whitespace-delimited UTF-8 span, FitContent limits max-content to available width without falling below min-content. Min-content spans are conservative on writing systems without ASCII whitespace; no UTF-8 byte split. The pinned host or OutlineText is the metric authority, not byte count. Intrinsic minimum and explicit bound widths below the measured full text extent still run its wrap probe; matching a reduced natural width is not evidence that the text fits. A text with over 120 separated spans falls back conservatively to already measured max-content to keep the u8 probe receipt bounded. Containers use widest child min-contribution, or sum plus gaps for a nonwrapping row. One-line button/field labels and grids retain their natural contributions, rather than claiming CSS's full intrinsic sizing algorithm. Native shaping and Unicode line-break fidelity are separate from the portable OutlineText oracle.
- Optional scratch reserves outside the zero-allocation placement phase and is reused at each relayout; warm fixture checks zero allocations. Extended declaration edits bypass legacy memo capture and extended frames bypass regional memo-layout reuse so an old cache cannot erase options. The normal path remains eligible for existing layout caching. There is no second solver or rectangle store.
- Actual platform geometry, IME/native text, presentation and GPU remain separately unqualified (#6/#9/#27). The fixture uses a genuine pinned Blood compiler and deterministic public Tree/FakeShell receipts; it does not claim actual native pixels.

## Reproduce (arm64 macOS, no window)

```sh
scripts/constraint-flow.sh /path/to/Blood-v0.0.22-pin
```

The gate verifies the release archive/toolchain/source pin and exact original and modified SHA-256 for each of the seven upstream files before/after applying `patches/blood-v0.0.22-flow.patch` to its disposable workspace. All scripts that build the engine apply this same staged extension; the shared upstream checkout is untouched. The fixture also reruns the original identity, Blood slab layout and memo-layout contracts.
