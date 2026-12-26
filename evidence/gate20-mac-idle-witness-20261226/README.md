# Mac #20 native idle witness: scoped pass, not the performance gate

Exact source: 52d754287c7117cb9983dbb1a93ad4a0b05b306d, tree 3a51850d8489da30a061bb589b18cddfd17a322b; Blood v0.0.22 pinned source and archive verified, Mac ARM64. The isolated gate build used the verified staging sequence and only the build/test portion of scripts/desktop-gate.sh. The gate-only diagnostic patch hash is 952acfc78e013a5fb6ff9d63d3ed5b7dbc1ec4a5f81da7fed15fb9ac8b0c53b5.

- Strict C syntax check passed; all source pre/post checksums passed; 5/5 Blood tests; 24/24 Python tests.
- Built executable SHA256 e160c1f7e314f8f356fd2154221faaa1493261bf7ffbffd00291b4eb32795024, 1,888,608 bytes.
- Both attempts used the same binary and VEIN_GATE_MODE=idle, VEIN_GATE_IDLE_SECONDS=6, monotonic external watchdog 35s; no other project windows accessed or changed.
- First attempt from restricted session failed before readiness (native exit 2, wrapper 125, missing_ready, cleanup verified, IOSurface event-listener failure). No evidence of display-link state; retained in sandbox-blocked.json.
- One authorized native GUI retry: a truthful initial mapping DROPPED receipt; successful subsequent warmup. Native idle witness before=1, after=1 (link exists and paused), needs_before=0, needs_after=0, delivered_ticks=0, quiet=1. Engine and host both disarmed. Actual idle duration 6.000887208s, zero submits/encodes. RSS 97,222,656 bytes (92.72MiB); sampled physical footprint 45MiB; zero lease/GPU retirement leaks. Native/runner exit 0, cleanup verified. Self CPU 0.214% single core, diagnostic only.
- Mac desktop may be shared with other apps; no personal process scan or desktop inspection was conducted. No system-level quiet-host condition guaranteed. Do not treat this six-second observation as formal CPU, latency or two-hour soak qualification.

The native display-link disarm coverage gap is fixed at the fixture level. A residual running display link was not reproduced and no production disarm change is justified. Native presentation drop root cause and full #20 qualification remain open. No additional native work was performed after this scoped pass.

Raw original build log SHA256 b791a40104fb0462a6b8782660eeb3890a00dc35b02c2cbe646c24b25efe1b59; only absolute temporary staging prefix replaced in build.log. JSON artifacts are unchanged.
