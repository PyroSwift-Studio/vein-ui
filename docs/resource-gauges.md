# Resource gauge ledger (#140)

The first slice is an opt-in, allocation-free observation of the existing
bounded `ResourcePool` and `SurfaceLifecycle`. It does not create, retire, or
release resources, change the default render path, or confer a displayed
receipt. Each ledger pins one pool ID and the supplied operational window ID
and native host handle. Conflicting pool binding, host handle, generations
and regressed surface epoch are refused. A record
has fixed fields and no history allocation or global registry.

Use `ResourceGaugeLedger.open(pool, surface)` with an operational surface.
Observe through `ledger.observe(pool, surface, .Live)` at named checkpoints;
`.Idle` is a caller's workload label (not measured frame cadence), `.Hidden`
requires Hidden/Suspended lifecycle state, `.Restored` follows a hidden
checkpoint exactly once and requires Ready, and `.Closed` requires Closed
with cleared native handle and generations. A close with
residual resources is recorded with `closed_balanced=false`; no reset or
unconditional device release is performed. Opening before the first
admitted submission is permitted for a startup diagnostic, but the supplied
window label is provisional: `pool_window_bound=false`. Multiple callers
can label an unbound pool, and those labels are not native identity proof.
Only after the existing pool binds its first logical submitted stamp does
`pool_window_bound=true` attest that the pool's logical window matches the
observer; an observer with a conflicting window is then refused. This is
not display authority, and cannot detect spoofed lifecycle copies or reuse
of identical external tokens. A replaced host handle needs a new observer.
Every accepted record has a
monotonic sequence. Rejects do not advance it. Use the pool and lifecycle
already owned by native resource bridges, not copies of device objects from
unrelated windows.

## Accounting boundary

| Gauge | Meaning |
| --- | --- |
| Image, external texture, canvas surface | Bounded logical RGBA8 byte estimates split by active and retired-pending leases |
| In-flight count | Number of logical resource flights, *not* additional bytes |
| Allocated/reclaimed total | Existing ownership counts, not OS allocator calls or newly overflow-checked cumulative counters |
| Closed balance | No active/pending/flight entries and equal reported cumulative counters |
| Scene/text/glyph/atlas/backing/software allocations | Uninstrumented: unavailable in this slice |
| GPU allocated/resident, UMA, RSS/private/physical footprint | Separate measurement domains; never infer or add to logical estimates |

No additional GPU release is introduced. A logical completion/drop and
logical zero balance are **not** proof of driver allocation release; including
exceptional submission failure, existing resource/presentation authority
must be handled independently. Host-cache and driver-owned categories need
separate allocation/retirement receipts before full #140 qualification.

## Reproduce the bounded baseline

`scripts/resource-gauges.sh <Blood-v0.0.22-pin>` verifies release checksums,
stages exact source, runs portable tests, and builds a synthetic lease/surface
fixture. No window, GPU context, UI interaction, scanout, process census or
unrelated-process sampling. The fixture uses three small logical leases,
a synthetic confirmed receipt, and five lifecycle checkpoints. The native
compiled tests check actual pool ownership boundaries, pending submission
and stale owners. The fixture runs 100,000 cycles per arm and alternates
three enabled/disabled pairs. It checks zero additional observer heap
allocations; disclose elapsed times as noisy diagnostic data rather than
claiming a production performance budget. The separate Python helper
observes only its single child via process CPU and peak RSS, not native phase
memory or physical footprint. A numerical result is retained for failed
trials without copying unvalidated child output. The source manifest and
binary hash pin each trial.

The first slice is a portable proof only. Renderer/scene/text/OS-resident
category instrumentation, per-phase native attribution, actual dimensions/DPI
and frame cadence still require separate owned native fixtures. Physical #20
and full #140 qualification remain BLOCKED. No trim policy or renderer
change belongs in this slice.
