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
