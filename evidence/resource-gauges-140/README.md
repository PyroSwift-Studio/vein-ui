# #140 portable resource-gauge baseline

Source `b7ad838099810ad7df3dec461bad269ab357a741`, tree
`f5729f97bfbcf630bfa4bd0fffbccd5498aaa50a`, pinned Blood v0.0.22
(upstream source `0d07ddcf89721ce27cff19f8a346029fc0f28937`).
Mac arm64 compiler and std-store checked against the published gate pin.
The process was a logical fixture, not a native window or GPU workload.

- TDD initial test refused the absent ledger API; final 5/5 tests passed
  with zero failures/refusals. Exact build and six paired fixture trials
  passed; all observed checkpoint records repeat exactly.
- Three disabled/enabled pairs, each 100,000 synthetic ownership cycles:
  all arms recorded 700,000 allocator calls and 196,800,000 cumulative
  Blood heap bytes. Every observed checkpoint had zero additional heap
  allocations. Each arm reclaimed all three logical leases per cycle.
- Median fixture elapsed 11.806 / 13.995 ms (off/on); independent owned
  child CPU 13.360 / 15.488 ms. Peak RSS was 1,687,552 bytes per child.
  These short, noisy timings include ordinary fixture work and are not
  an actual live-UI, driver-residency or performance-gate pass.
- Artifact SHA256
  `13bda6d14cc9040b9865522148370d2115f3bd6fe1fc5f9ba61c645539fea6f6`.
  Summary SHA256
  `458313af0696896177753e3b8724a6e4b3fe4edd528fda425850e5cb99cb6da7`.
  Source manifest SHA256
  `121f5574738d186584d429888ff352729cf7f322a24bb5ce1a4af393fa3d0a2f`.

The repository-wide `scripts/check-invariants.sh` is **not green**. Its
existing RC-21 historical manifest fails on `docs/compatibility-matrix.md`
and `patches/blood-v0.0.22-linux-host.patch`; their bytes are identical to
base `df0f80cbfe568c20398ec45228a2954ce8badb80`. No historical checksums
were rewritten or unrelated files changed. The new targeted gate verifies
its own exact manifest. Full #140 and physical #20 still BLOCKED: native
scene/glyph/backing/software bytes, GPU allocations/residency, UMA,
per-phase process memory, DPI/actual cadence, and driver retirement remain
unobserved. No broad process census, native GUI or external system change.

## Review repair: logical binding and restored checkpoint

Source `08868455b29ba9acb56600becfee46e9b94926d6`,
tree `f4742b4891870f8b2f03f7d7571fa81a593f14c6`.
Initial review-negative test reproduced consecutive Restored acceptance and
the new binding-label test refused the missing field. The repaired exact
portable tests passed 6/6, zero failures/refusals. The recorder pins the
supplied host handle and rejects a different handle or conflicting existing
pool binding. Before the pool admits any submitted stamp, a window label
is caller-supplied and explicitly unbound, not native ownership proof.
Existing cumulative ownership counters remain unmodified.

One focused enable-mode replay (not another before/after benchmark) passed
all five expected numeric checkpoints with `pool_window_bound=true` on the
synthetic already-bound pool. Initial six-arm evidence remains unchanged,
at its own source and artifact pin. New replay:
- Binary SHA256 `6f96c5c6d6c1f0c911724bc57ff8a7e2555974e3d25663903a29bf4c2070cb4a`.
- Replay SHA256 `4d4c8982b4f2f359e4bb1b0e5825b73126c17670aac16e1a2dc1879417573e43`.
- Manifest SHA256 `fcd1803cfc8e2b834436736cfc1ecab2218642b5f1170bc80172f2ba59916b98`.

No native authority or physical qualification was exercised. The historic
RC-21 manifest discrepancy was retained; no release gate is being updated.
