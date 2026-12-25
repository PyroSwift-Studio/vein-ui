# Partial #19/#41 replay and rendering-mode witness, repaired

Base main `3b44e555c52baef947ab6560c2b6ff78b85cb263`; exact checked source hashes
are in `sources.sha256`, verified again after both gates. Blood pin 0.0.22
(`#609f4152`, store vintage `#97d9c993`), source
`0d07ddcf89721ce27cff19f8a346029fc0f28937`; archive/compiler/store hashes verified
by the local script. Host macOS 26.5.2 arm64, Apple Clang 21. No hosted CI.

Initial independent review found the public offscreen forwarding method could
mix one Tree's text with another Window's already encoded frame. The repair
removes that production method entirely; a staged, closed replay-fixture runner
creates and owns the exact Tree and Window itself. It accepts neither caller
Tree nor caller Window. The original, superseded positive run is retained in
[`initial/`](initial/README.md), not claimed as repaired evidence.

- `scripts/render-replay.sh <pin> --build-only` — exit 0; three native-compiled
  logical tests all passed; three separately compiled negative consumers were
  each refused with exit 2 and zero execution. `cross-window.txt` and
  `fakeshell-window.txt` reject the nonexistent forwarding method;
  `private-scene.txt` rejects a write to the private Scene. Exact native
  Headless executable built, SHA-256
  `6a192f9d37068b4439ead6f2afe5859be4929e5ed609415bb32ff1d03c9d7aba`.
- `python3 scripts/render-replay-offscreen.py <that executable>` — exit 0;
  0.425674 s wall time, 30,359,552 bytes maximum process RSS (not GPU memory).
  Two Metal offscreen submissions, zero drops; matching logical snapshot and
  76,800 bytes genuine readback, red asset interior within 2 LSB and 137 white
  title-ink pixels. No onscreen Window or displayed confirmation; the native
  runner explicitly refuses if any control/display authority appears.
- During initial development the restricted sandbox returned a closed Headless
  Window, typed unavailable, exit 10, with no renderer claimed. The exact
  repaired native-only command ran with approved permissions on the same Mac;
  no system changes.
- Initial logical replay refused an unfocused field route. The final test
  asserts that refusal before the admitted focus route. No production focus
  behavior changed.

The logical test injects absence/loss and proves the exact existing receipt,
asset-generation and lease refusals; the native Metal path is actual offscreen
readback, not actual device-loss injection, GPU identity or physical scanout.
No WARP/lavapipe execution, CPU scene renderer, independent font raster oracle,
physical accessibility or performance acceptance is certified. #19/#41 remain
open. See `docs/render-replay.md` for the contract and predeclared bounds.
