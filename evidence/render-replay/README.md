# Partial #19/#41 replay and rendering-mode witness

Base main `3b44e555c52baef947ab6560c2b6ff78b85cb263`; exact checked source hashes
are in `sources.sha256`, verified again after both gates. Blood pin 0.0.22
(`#609f4152`, store vintage `#97d9c993`), source
`0d07ddcf89721ce27cff19f8a346029fc0f28937`; archive/compiler/store hashes verified
by the local script. Host macOS 26.5.2 arm64, Apple Clang 21. No hosted CI.

- `scripts/render-replay.sh <pin> --build-only` — exit 0; three native-compiled
  logical tests, all passed; exact native Headless executable built (SHA-256
  `72ce80114c70a79141532226267512dab630abc8b0201e04f4b320b0773e3d7d`).
- `python3 scripts/render-replay-offscreen.py <that executable>` — exit 0;
  0.440225 s wall time, 30,982,144 bytes maximum process RSS (not GPU memory).
  Two Metal offscreen submissions, zero drops; matching logical snapshot and
  76,800 bytes genuine readback, red asset interior within 2 LSB and 137 white
  title-ink pixels. No onscreen Window or displayed confirmation.
- Earlier development run in restricted sandbox: closed Headless Window,
  typed unavailable, exit 10, no renderer claimed. The final native-only
  command ran with approved permissions on the same Mac; no system changes.
- Initial replay test failed when the independent consumer attempted a field
  read without focus. The final test asserts that refusal before submitting
  the admitted focus route. No production focus behavior was changed.

The logical test injects absence/loss and proves the exact existing receipt,
asset-generation and lease refusals; the native Metal path is actual offscreen
readback, not actual device-loss injection, GPU identity or physical scanout.
No WARP/lavapipe execution, CPU scene renderer, independent font raster oracle,
physical accessibility or performance acceptance is certified. #19/#41 remain
open. See `docs/render-replay.md` for the contract and predeclared bounds.
