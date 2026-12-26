# #124: Mac native retained packet CPU raster feasibility

**Scoped GO** for an isolated, low-refresh native packet tracer only. **NO-GO** for production renderer, default backend change, text parity, authoritative display receipt, control/input or a claim of NKTM product qualification.

- Base: `43c7825189d410b6c4f193e3812726ea75f405d0`, tree `314b46c206190466ec1b4fa4b95349ba26e4cc8f`.
- macOS 26.5.2 build 25F84, arm64. Pinned Blood 0.0.22 through the same hash-checked staging as existing fixtures. No added required dependencies or host setting changes.
- Exact final executable SHA-256: `735d93214ce2b2f948df838af41792f9c8470fbe052ae983bc7029931cbaa593`. No binary included in repository. Source hashes in `source.sha256`; native build exit 0 and fixture exit 0. The final build was incremental in the isolated staged workspace after diagnosing the pinned encoder's normalized stroke interval (0–1) and default no-dash duty (255).
- 27 quads, 78 encoded regular text runs, 59 straight strokes. The independent 50% red/opaque blue linear blend oracle, chart pixel neighborhood and text ink (179 at 1x, 716 at 2x) passed. Private 960×680 1x bitmap and actual native 1920×1360 2x backing. 13 visible, screen-context AppKit callbacks; 12 live, zero extra draws in both idle phases. Actual physical presentation timing was not measured.
- A rounded-quad plus button frame was refused; retained bitmap hash, draw count, and no-display-current/no-control state stayed unchanged. No native presentation or authority receipt was synthesized.

| Phase | Actual wall s | Full self-process CPU (% one logical core) | Resident MiB start→end | Physical footprint MiB start→end |
|---|---:|---:|---:|---:|
| initial idle after 2s warm-up | 6.002037 | 0.01976 | 112.484 → 112.375 | 57.360 → 57.251 |
| 12 retained commits at nominal 1 Hz | 12.092191 | 1.43732 | 112.375 → 102.812 | 57.251 → 212.688 |
| idle following a full-image hash witness | 6.000380 | 0.00852 | 112.750 → 112.703 | 222.626 → 56.173 |

CPU is process user+system delta from `getrusage(RUSAGE_SELF)` divided by actual monotonic wall interval; resident memory from `PROC_PIDTASKINFO`; physical footprint from `RUSAGE_INFO_V2`. These are phase-endpoint snapshots, not peak or p95. The intervening image-hash witness adds measurable CPU and transient memory and is excluded from the timed idle intervals. The live footprint transient fell after the final idle observation; neither allocator attribution nor absence of a long-run leak is established. RSS endpoints are above 100 MiB, and the full product (including sampling, native input, routing and actual display authority) is not measured. A production memory gate is not passed by these numbers. WindowServer/compositor load is not measured, and macOS graphics compositing may use the GPU despite app-process independent bitmap rasterization.

Raw numeric log: `native.txt`. No user interaction, unrelated process data, system profile changes, hosted CI or default product behavior changes. Follow-up priorities and exact supported/refused contract are in the [fixture README](../../fixtures/cpu-raster-mac/README.md).
