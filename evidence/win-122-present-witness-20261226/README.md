# Windows #122 exact presentation witness: native NO-GO

Candidate tested: 7aba45c6b93dbf8c7e657199a638bfd26d49e430, tree c52d698e24c1f89901471afb9f2640b4b81f9cc6, based on merged main 43c7825189d410b6c4f193e3812726ea75f405d0. Native SDK and Blood v0.0.22 pinned source checks passed. Strict C syntax compilation passed, headless WinHost tests 3/3 passed, native host fixture successfully linked.

Native binary SHA256: c7783f1787a9d1c8c32d5adcf1c1e885e843281e712da525d8bc5031f11937dd.
Actual Session 1 Radeon RX 6900 XT D3D12 hardware test: **exit 18**, first warmup, armed=10, promoted=0, dropped=0, stale=0, active=0, pending=0. The two further native authority assertions were not reached. Owned process exited; no user windows or other process termination.

One subsequent **diagnostic-only** copy of the staged C source (not a production change) added raw printf records of present-ID queries, Present result, statistics status/values, QPC and GPU fence values. Diagnostic source SHA256 88032d499f5ad325072540121bfbdc7145e24c2447eb1b1c7ecb9df4f313a948; binary SHA256 409f19b5e571c92d377ea6fe60b141bf5d4e7de8f0da74f3972855a553a78de2. It preserved all matching logic and failed at the same stage (exit 18).

- All 10 submitted present IDs advanced by one; before/Present/after HRESULTs were S_OK.
- 540 GetFrameStatistics observations: 1 DXGI_ERROR_FRAME_STATISTICS_DISJOINT, 539 S_OK but PresentCount, PresentRefreshCount, SyncRefreshCount and SyncQPCTime were all zero.
- The GPU fence completed; unavailable display evidence correctly prevented promotion. None of the ten submissions obtained an exact statistics witness.
- The production path requests DComp FLIP_DISCARD, three buffers, premultiplied alpha and waitable flag (with a no-waitable fallback). Actual resolved flags were not logged. The separate prior FLIP_SEQUENTIAL standalone experiment is not evidence that this production chain supports exact statistics. The causal difference is unproven.

This is a genuine product blocker against merging #122, not a successful qualification. Do not replace unavailable statistics with fence or polling timestamps. Next experiment: smallest standalone/owned production-chain A/B, record actual GetDesc1, visual attachment and exact IDs/statistics for FLIP_DISCARD versus FLIP_SEQUENTIAL and waitable flag; only propose a behavior change when demonstrated. No physical scanout/60Hz/2h claim.

The initial staging attempt under a parent Git clone was refused by the after-patch SHA check (no build executed); the successful subsequent stage was outside that clone. Build log redacts only the disposable staging prefix. Raw native/diagnostic stdout/stderr are byte-for-byte original. No further native work after the single diagnostic.

Evidence hygiene: the repository build log also redacts the truncated local staging path in the final SHA256 table; the executable digest and all test output are unchanged. The pre-redaction repository build.log SHA256 was `2836d99f63dd7d1b6f4bd9f05134d1d555b92f0f7ed0863721cd8162f278b73d`. Manifest hashes refer to the sanitized repository copies.
