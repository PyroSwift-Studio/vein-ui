# Linux #20 scoped software gate — 2026-12-26

**Scoped short native software validation: PASS. Formal #20 qualification: NO-GO / pending.** Neither physical Vulkan nor a two-hour run is established. The existing soak workload is unpaced, not the retained consumer at a verified physical 60 Hz.

## Provenance

- Frozen source `ff174dbbb31ec7efff048f1656d2e83216effca5` (tree `5a23748bbe648c4c848aad1dd86b738aaddd8832`).
- Reviewed Linux gate candidate `32a65a9509bae55a9de737677203b9a87746a6e3` (tree `746de2051f8a4dac7c67561c515f4d8aad7efc4a`).
- Ubuntu 24.04.5 x86-64, kernel 6.18.58.1-microsoft-standard-WSL2; pinned Blood 0.0.22 source `0d07ddcf89721ce27cff19f8a346029fc0f28937`.
- Actual Vulkan adapter: llvmpipe LLVM 20.1.2 / Mesa 25.2.8, CPU type 3, vendor 0x10005, device 0. WSL device interfaces are not physical Vulkan proof.
- Native binary SHA-256: `2216cfbff0802f6c298df61cad4960f80ca747d7ec49ee532b711ca081d93a31`.
- Retained successful original report SHA-256: `b152e80053c87bb3fca1d82404ed501d0ee4ab9e37fc97f951a28308465e4764`. This note summarizes the agent's actual run; raw report is retained privately, not reconstructed here.

The earlier frozen Python gate accepted a synthetic zero-frame 0.01s/lane replay as complete when 7200s was requested. The first repaired native trial compiled but correctly failed closed because the parser expected shorthand rather than fully qualified backend enums. The final parser uses exact native enum names, unchanged compiled native binary, and validates adapter identity on every cycle and soak. Blood 3/3, WSL Python 22/22; independent source review GO. Earlier failed receipt and raw logs retained. The cloud socket isolation test was denied in the cloud sandbox; WSL owned Unix-socket test did pass. No native 2h run was started.

| Metric | Isolated Wayland | Isolated X11 |
| --- | ---: | ---: |
| Actual backend | LinuxBackendKind.Wayland | LinuxBackendKind.X11 |
| Actual classification | SoftwareLavapipe | SoftwareLavapipe |
| Window cycles | 100/100 | 100/100 |
| Leases / GPU uploads reclaimed | 101/101 each | 101/101 each |
| Cold p95 | 65.61 ms | 72.00 ms |
| Input p95, receipt metric (not scanout) | 9.28 ms | 2.18 ms |
| Idle process CPU, single-core | 0% | 0% |
| Reported RSS | 222,416,896 B | 223,977,472 B |
| Sync p95 | 25.18 ms | 1.02 ms |
| Actual native / host-observed soak | 15.010863732 / 15.011 s | 15.000200968 / 15.000 s |
| Frames, unpaced | 600 | 14,114 |
| Soak process CPU, single-core | 19.85% | 417.4% |

X11 was authenticated local Unix socket only, not an unauthenticated or TCP fallback. Report status `NON_HW_LLVMPYPE_PARTIAL`; owned compositor, fixture and probe processes verified absent after teardown. The high unpaced CPU and uneven timing are not successful 60Hz resource acceptance. Do not close #20 or #21; physical Vulkan, paced retained workload, and continuous 7200s evidence remain necessary.
