# Responsive containers and planned grids

The engine exposes two opt-in primitives on the same owned declaration, linear
Permit, Blood View/Decl/Laid and Scene. There is no CSS parser, second tree, stale
rectangle read, arbitrary layout callback, or widget implementation.

## Local named width constraints

A container can declare `container_name: .Some("pane")`. A descendant
`NodeKind.Responsive { container: "pane", min_width: 500.0 }` is a keyed column
whose `children` render below 500pt and `wide_children` render at or above the
threshold. It reads its nearest named ancestor's definite **content** width.
This is independent of viewport width: a 280pt and a 580pt panel in a 900pt
window choose different branches.

```blood
vein_ui_engine.Node {
    key: "sidebar", kind: .Column,
    layout: ui.Box { w: .Fixed(280.0) },
    container_name: .Some("pane"),
    children: [
        vein_ui_engine.Node {
            key: "details",
            kind: .Responsive { container: "pane", min_width: 500.0 },
            children: [vein_ui_engine.Node {
                key: "compact", kind: .Button { label: "More", action: 1u64 }
            }],
            wide_children: [vein_ui_engine.Node {
                key: "expanded", kind: .Button { label: "Show detail", action: 2u64 }
            }]
        }
    ]
}
```

Deterministic width dependency, intentionally narrow:

- A fixed width independent of its descendants is definite; a Fill or explicit
  percentage in a column/stack can inherit a definite room. The same fixed and
  FlowOptions min/max clamps and content padding apply. A fixed child of a legacy
  unweighted row is definite. A padded non-fixed content-measured ancestor is
  conservative unknown (the legacy layout may widen its content room by natural
  width). A grid cell width, flexible-row child width, Hug without definite
  percentage, or intrinsic query owner is not guessed. Its descendant may still
  introduce a new independent Fixed constraint. Missing/unknown named source,
  self-reference, or invalid threshold rejects the entire owned declaration.
- Both alternatives are validated and budgeted before accepting a Permit.
  Keys are disjoint between the alternatives. Common persistent fields and
  controls can be declared as ordinary same-parent siblings; their owner remains
  stable as other children change. A branch removed by a resize is unmounted;
  reappearing has a fresh owner generation. Reparenting is an explicit remount.
- Lower only one branch into the existing View. `View.width()` marks resize
  dependency; resize rebuilds once without a model commit/revision increment or
  a second layout solve. No previously displayed rect determines a future
  choice. During a pending transition, ordinary receipt authority still controls
  which pick is Current, and live-owner revocation rejects a retired route.
- RTL logical direction, platform scale and native input/display qualification
  remain distinct later gates.

## Planned grid

```blood
vein_ui_engine.Node {
    key: "cards",
    kind: .Grid { plan: ui.GridPlan {
        columns: [
            ui.GridColumn.fixed(50.0),
            ui.GridColumn { min: 20.0, max: .Some(100.0), fraction: 1.0 },
            ui.GridColumn.fr(2.0)
        ],
        cells: [
            ui.GridCell { row: 0u64, col: 0u64 },
            ui.GridCell { row: 0u64, col: 1u64, col_span: 2u64 }
        ]
    }},
    layout: ui.Box { w: .Fill, h: .Hug, gap: 10.0 },
    children: [
        vein_ui_engine.Node { key: "name", kind: .Text { label: "Name" } },
        vein_ui_engine.Node { key: "detail", kind: .Text { label: "Detail" } }
    ]
}
```

- Explicit cells cover every direct child or none. The empty placement list is
  row-major automatic placement. Cell coordinates are zero-based; spans must be
  positive and entirely within the bounded grid. Explicit overlap rejects
  transactionally (no implicit relocation). Auto-fit repeats one positive-minimum
  column with `max_fit: .Some(limit)`, shrinks its track count against the actual
  inner width, and does not combine with explicit coordinates.
- Every grid is capped at 64 columns and 256 intrinsic rows. Auto-fit admits at
  most 256 children, guaranteeing the one-column narrow case stays bounded. The
  total declared track capacity shares the 16,384 node-size admission cap;
  children and both responsive alternatives also share ordinary node/byte caps.
- Track min/max are explicit (including zero maximum). Fixed tracks have equal
  bounds; intrinsic tracks use measured content; fractions distribute positive
  remaining room after minima and natural span contributions. Single-span
  contributions run before multi-span deficits, increasing eligible tracks
  equally up to max; weighted free room redistributes only among fractions.
  Minima are never silently shrunk below their declared floor. A fixed child or
  unresolved spanning demand can visibly overflow a cell/viewport instead of
  claiming impossible fit. Stable prefix sums yield adjacent shared edges,
  subject to ordinary f32 point tolerance. Row spans distribute intrinsic
  height deficits over the included rows. Explicit rows have content heights;
  percent height against an intrinsic planned row is rejected.
- Reuses Blood Kind.Grid and its existing `track_w` storage. Widths are resolved
  only in its existing width pass; height uses already wrapped text's natural
  sizes. Row scratch is reserved outside budgeted placement and reused across
  grids/relayout. The opted-in grid conservatively bypasses region memo reuse;
  legacy unplanned grids retain the pinned code path. Planned grid baseline is
  its content top (not cross-row text alignment).
- A grid is not a separate collection engine. Virtualization, sticky headers and
  native accessibility/host presentation remain #54/#55/#56.

## Evidence

```bash
scripts/responsive-grid.sh /path/to/Blood-v0.0.22-pin
```

The gate stages a fresh pinned source checkout plus reviewed flow patch and
the exact verified anchor and planned-grid overlays, in that order, then runs public logical Tree/FakeShell
and existing layout/memo/identity fixtures. No actual native GPU, desktop
presented pixels, OS input, IME, or screen-reader support is claimed here.
