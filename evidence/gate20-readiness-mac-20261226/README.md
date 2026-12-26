# Mac native short on-screen gate diagnostics

Runtime source 935991bd7415a7c2817e30415c94ad9165d22fed, tree 547b534040f0121a531e1fc2513dafdb8c3d181c. Pinned Blood v0.0.22 compiled native executable SHA256 38eb3c8e9e76500c62972ad8bd8b0a812287514baceaf6d4da0d44e6ffd58dea. Staged exact SDK source and applicable gate patches checked against pinned before/after hashes. Raw receipts are retained; both owned children exited 0 and were reaped.

- Idle 8.000087583 s, measured CPU window 7.886589208 s, single-core CPU 0.2006766%, zero submits, encodes, delivered ticks, leaked leases and GPU handles; native display link paused before/after. First warmup Drop retained, followed by native idle-ready.
- Live 900/900 target frames plus warmup, 901 receipts, wall 15.012418375 s, p95 interval 16.666709 ms, nine intervals above 16.7 ms; measured CPU window 14.920613875 s at 4.909119% single-core. Total-process CPU including startup/teardown 5.447210% diagnostic only.
- Peak RSS 97,665,024 bytes idle and 94,158,848 bytes live. Physical scanout and matched host-load qualification are not established. Aggregate host load was unavailable; no 100-window cycle run, 2h soak, physical IME/AX or complete release qualification claimed. This is scoped diagnostic evidence only.

Native numeric telemetry is byte-exact. Only ephemeral local paths were removed from the build/pin metadata before publication; original metadata SHA256 values were `22ea36a304a2474ce5f217dae584617ed9be3f8b2a042ff77ce9c43dcf06f9f7` (build) and `63aced46a9988154f6ccf4c78675645fe8fc04a688774c547ff5a0698f87495e` (pin). Current published file hashes are in `raw.sha256`.
