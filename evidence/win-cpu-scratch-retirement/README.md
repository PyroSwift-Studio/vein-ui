# Windows CPU scratch ownership witness

Scope: the existing opt-in CPU diagnostic renderer. One hidden, no-argument
offscreen text fixture ran on the authorized Windows host after source
and compile-only review. No HWND was created, no shell fixture ran, and no
GPU, display, clipboard, other-process enumeration or settings were accessed.
The actual DWrite system font collection and synthetic pixel buffers were
used. The 20-second retained process watchdog did not time out; the child
exited normally. Raw stdout/stderr were discarded after allowlist validation;
`receipt.json` is the sanitized receipt emitted by the runner.

The source candidate at build time was
`46920ee56439f8a0c869e0e336cd763ff15028c8` (tree
`5fe1c655ba9ccbd3a130b293b8639ba210d32521`).
The exact source archive transferred to the Windows build host had SHA256
`5e6735ab710c76404ce8e5be9b683ab7b87a9a8211e8c874203bf81ab4461f25`.
Both SDK executables linked with the existing Windows compile-only script.
The shell executable SHA256 was
`400b7064272cd4dd3704849a149b5ab8b842c2b15602af00561be7ee7bc64e15`
and was **not launched**. The text executable artifact is pinned in the
receipt before and after its one launch.

The selected pinned upstream source was
`0d07ddcf89721ce27cff19f8a346029fc0f28937`; the five pre- and seven
post-patch file SHA256 checks passed. Patched `cpu_win.c` SHA256:
`a072af171f2270b51f117ff59aedb4d59c6ad575b544e38e6b72a4fc2649318a`.
The exact tested patch, fixture source, and build script were verified
byte-identical when reapplied to main
`cb8ee380823d2ab05de71864dd2ac050fe8331d0`; see `sources.sha256`.
This is source equivalence for these files, not another build or launch.

The verifier required the following exact markers once, in order, with
the last marker terminal and exit 0:

- `LTR_CLUSTER_OWNERSHIP_AND_TRUNCATION_OK`
- `CPU_LINEAR_SCRATCH_RELEASED bytes_per_bitmap=122880`
- `ELLIPSIS_ONLY_EXACT_RASTER_OK`
- `POSITIVE_SUBPIXEL_CLIP_ATOMIC_REFUSAL_2X_OK`
- `WIN_CPU_STRICT_TEXT_OK`

The marker from `retained_scratch` follows three accepted byte-exact
opaque-red DIBs, a rejected oversized packet retaining the DIB pointer,
sequence and bytes, resize releasing both bitmap stores, and restored
exact DIB. Every readback asserts the linear scratch pointer is null.
Requested allocation returned is 122,880 bytes for the fixture's
320×96 bitmap. At 1920×1360, the size is 10,444,800 bytes by the source
allocation formula, **not a measured footprint/RSS saving**.
The portable scalar core also passed 512 cases each at 1x, 1.25x and 2x
before integration. No native display or GPU qualification, CPU default
activation, or #140/#141/#142 closure follows.
