# Windows #20 short native resource gate — 2026-12-26

**NO-GO for the Windows desktop performance gate.** No 2h soak run; no physical
scanout or formal #20 qualification. Actual D3D12 hardware rendering, bounded
owned native windows, resource/cycle and fence timing evidence on an RDP lane
are narrower than the public acceptance bar.

## Frozen environment

- Candidate `ff174dbbb31ec7efff048f1656d2e83216effca5`, tree
  `5a23748bbe648c4c848aad1dd86b738aaddd8832`, clean before and after native run.
- Windows 11 Pro 23H2 build 22631, 16 logical CPUs, 31.92 GiB RAM, Balanced
  power scheme. AMD Radeon RX 6900 XT driver 32.0.21045.35002 reports 60 Hz;
  Microsoft Remote Display Adapter reports 32 Hz, selected Session 1 is RDP.
- Blood v0.0.22 Windows archive SHA256
  `52292dd17861f8f33edab7b8f395e52487184c5da01c6e2392d2cb2132cfbff`;
  compiler `c2126a3dcee206c40d7cc2f692b40ea5d200628b51aa944fc9017a485e36823c`.
  Pinned source `0d07ddcf89721ce27cff19f8a346029fc0f28937`, pkg/ui tree
  `7111e3714d6d4dee768ee731dde412490493e1c9`. All eight staged
  before/after patch manifests verified. Headless Blood fixture 3/3; native build succeeded.
- Native executable SHA256
  `b79833fee9a41f02b441cd3210c3842b69e2208f426c21bfec59044b06bc758f`;
  DXGI probe SHA256 `ef30ff94997a99a4ce9a5438ef6540c98eac294807c6e5ba387d6ebae02793d1`.
- Exact staged original native fixture; build-only copy of gate script and
  direct process-owned runner. The latter only adds deadline, stdout progress
  and stderr drain, not native code, test workload or old summary computation.
  No scheduled task, global process cleanup, system settings or installation.
  Build-only wrapper SHA256
  `dbbd32f65e712ce6a84440a425754cbfa11946637338000110f76e8894e6bbf0`;
  direct runner copy `b074597a6545b4773e587648d0b563f6939385070695c23830c727484d15c6b8`.
  Run existing runner against built artifact with arguments
  `--soak-seconds 60 --idle-seconds 20 --live-seconds 15 --json-out report.json`.
  All five actual child phases exited 0; complete gate runner exited 1.

## Results

| Metric | Actual | Gate interpretation |
|---|---:|---|
| Hardware | RX 6900 XT `is_warp=0` | Native hardware path, not scanout proof |
| Cold (10/10) | p95 159.79 ms | To first fence-poll receipt, not visible display |
| Input (20/20) | p95 32.73 ms | To fence-poll receipt, not visible display |
| Sync actual retained 10k, 60 frames | p95 32.38 ms; 59/60 over target | **FAIL** 16.7 ms target; RDP cadence |
| Pipeline diagnostic 60 frames | p95 34.53 ms; 57/60 over target | **FAIL**; separate simplified scene |
| Idle | 20.0093501 s; zero submit/encode; disarmed; 0.000% CPU | Narrow **PASS**, no GPU leak |
| Live | 900 frames, 901 receipts, 28.2148527 s; p95 62.41 ms | **FAIL**, actual duration is not 15 s at 60 Hz |
| Live process CPU | 6.981827% single-core (sampled app 0%, AMD UMD 6.981827%) | **FAIL** ≤5%; do not exclude driver |
| Cycles | 100/100; zero tracked GPU/lease leaks | Narrow process-owned **PASS**; RSS reserve not release proof |
| Cycles OS peak memory | working set 364,892,160 B (347.99 MiB); private 374,034,432 B (356.71 MiB) | <512 MiB peak-RSS ceiling; no physical/long soak |
| 60 s soak | actual 60.1498232 s, 1,707 frames; 18 uploads, 17 reclaimed during run, 0 leaked GPU/lease on exit | Short-only; no 2h claim |
| Soak CPU | process 9.208877% (app 3.268503%, AMD UMD 5.940374%) | Total observed phase CPU, not a pure 60 Hz lane |
| Soak RSS | 112,181,248 →117,911,552 B, max 117,964,800 B; private peak 135,450,624 B | Bounded observed interval, not proof plateau for 2h |
| WDDM GPU live | local 37,683,200 / shared 45,060,096 / commit 82,743,296 B | One sampled point |
| WDDM GPU soak | local 34,537,472 / shared 45,060,096 / commit 79,597,568 B | One sampled point |

The loader/driver module attribution is sampled by owned-process thread start
addresses; process total GetProcessTimes is the primary CPU gate, not the
estimated module split. The idle/live marker windows include observed owned
phase cleanup. On the pinned upstream `std/perf.blood`, `heap_bytes()` and
`heap_allocs()` are explicitly cumulative thread allocations. Thus 544,159,496
B cumulative at cycle end and 449,618,880 B at soak end are allocation churn,
not retained RAM. The same device's RDP lane makes 16.7 ms visible claims
inapplicable; don't revise the acceptance ceiling after seeing the result.

## Raw integrity

- `report.json` is the LF-normalized copy of the old runner output; committed copy SHA256 `6ba8aca416f064da88006ad6a93fb9f4c9414ed622d662ead18aa6d643edf71b`. Original CRLF output SHA256
  `8e6f2966590052722ac1391331f259e7822b7fd53f6029d9b89e5b4e8965d491`.
  Old field names retain the historical contract; do not interpret them as good
  physical display evidence. The old report did not retain independent whole-process
  soak wall time. A later synthetic verifier improvement does not upgrade it.
- Private raw native log SHA256
  `0d3ffbaca5b3f0b4fe98c8109b45967848b47a73ffd20aea35484931094ff796`;
  build log SHA256 `1d0c3f0be4ecc448dbe1334c4a7cc5356d7f8637192387cdd6053bac67b8e42a`.
  Logs with test process IDs or local paths are not committed.
- The 2h run is deliberately stopped at the short phase due to cadence and
  process CPU failures. No paid CI.

## P1 presentation authority follow-up

The existing pinned Windows host patch calls Present, signals a D3D12 fence,
and emits DISPLAYED/PRESENTED_TIME with the *time of fence observation*:
`patches/blood-v0.0.22-win-host.patch` lines 410–454 and 608–650 at the
frozen SHA. The WinSession then confirms the stamp from that receipt
(`host_win/session.blood` lines 479–538). GPU completion does not establish
that compositor-visible content has changed. A previous 3 ms "displayed" interval
on a 60 Hz host is a reason to distinguish these clocks, not a display claim.

**Ticket:** Separate exact visible frame authority from Windows GPU completion
(#3/#20). Keep GPU resource-fence retirement independent of presentation; require
a uniquely matching native present identity/usable platform display witness for
promotion. When witness is absent, stale, disjoint, superseded or unknown, represent
that honestly and refuse ambiguous state-changing hit targets without silently
advancing the visible stamp. Do not break all input by merely changing every
existing receipt to UNKNOWN without a compatible replacement.

Acceptance: deterministic early-fence/delayed-display negative (overlapping old
and new actions), exact current display positive, stale/foreign/missing/disjoint
present ID, resize/device-loss and superseded frames, zero resource leaks when
display is unknown. Investigate exact DXGI GetLastPresentCount /
GetFrameStatistics support on the current composition swap chain, preserving
counter/epoch provenance; if unsupported, fail closed rather than fabricating
time. Explicitly distinguish observed upper-bound timestamp, compositor witness
and physically observed scanout. Re-measure the exact 10k retained consumer on
an independently verified 60 Hz local host once the witness exists.

Primary sources:
- [DXGI_FRAME_STATISTICS](https://learn.microsoft.com/en-us/windows/win32/api/dxgi/ns-dxgi-dxgi_frame_statistics)
- [IDXGISwapChain::GetFrameStatistics](https://learn.microsoft.com/en-us/windows/win32/api/dxgi/nf-dxgi-idxgiswapchain-getframestatistics)
- [IDXGISwapChain::Present](https://learn.microsoft.com/en-us/windows/win32/api/dxgi/nf-dxgi-idxgiswapchain-present)
## Gate integrity correction (source-only; not a rerun)

The updated runner refuses to score live cadence when its native diagnostic
does not prove an exact matching receipt ledger. Exact nominal frame/receipt/
interval cardinality and a wall-clock floor (requested live duration minus
one nominal 60 Hz interval) reject short or overcounted samples, but these
counts do not establish serial/stamp/epoch matching. The native diagnostic
currently decrements in-flight count for arbitrary same-device terminal
receipts. The output is diagnostic only until that ledger is fixed.

The follow-up harness uses an explicit interactive desktop session and a
direct owned Python interpreter; it does not create, delete or end any
scheduled tasks. It binds an independent finite timeout and waits for the
interpreter to retire before any fallback cleanup of an exact staged executable
path. Session 0 is explicitly unsupported for this native gate. The new
validation is verified by offline synthetic tests and language parsers, not
by re-running the native hardware gate.
The historical RC-21 manifest referenced the mutable live Windows gate script.
To preserve rather than re-sign historical evidence, the old exact bytes are
archived as `evidence/rc-21-matrix/win-gate-at-ff174db.ps1.txt`, with the original
SHA-256 unchanged. This archive is provenance, not an executable instruction
or a new test pass; the revised live gate is reviewed separately.
