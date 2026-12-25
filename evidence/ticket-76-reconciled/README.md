# Ticket 76: reconciliation after combined Web merge

The previously repaired #76 portable exact-backing slice was reconciled with
main `065be0d034179d910860928897c2be870ab42ecd` (tree
`6cb4ee28c5ba1766f3bd54ebb0cb5c46bbe5b99c`), including combined input/
environment/asset and explicit full local gate. Merge
`1f9a9650ac3101fc7bbc7606743d5ab8dd2f0915` (tree
`b674ed37d51574947fc1460b0ca41d95e3137f56`) cleanly preserved the
new native wheel-residual patch, raster node and browser host/full mode.
Only evidence is subsequently recorded. Historical #76 evidence remains
available, with old Chrome version trailing presentation whitespace removed.

- One focused pinned native Environment run: 19/19 passed. This used the
  exact existing environment script's release/staging/hash checks (including
  the newly staged wheel-residual patch), with only its file loop restricted
  to `fixtures/environment/environment_tests.blood`. Earlier 278/278 native
  results on the previous source revision remain historical, not a claim
  that the entire native suite was repeated after merge.
- One exact `scripts/web-preview.sh PIN --vein-tree-full` completed rc=0:
  117 IR shards, zero imports, IR seed refusals/raw environment and asset
  contracts passed. Actual dedicated headless Chrome legacy interaction,
  18 parity samples (WebGPU, Canvas2D, explicit fallback), 18 routing
  conditions per Canvas2D and GPU lane, seven environment samples per lane,
  18 asset tests per lane, and both host asset deadline proofs passed.
  Non-fallback Apple Metal adapter; frame planes, text ink, interior pixels
  exact, worst color coverage delta 4.386% below the fixed 6% tolerance.
  Routing retains exact nested wheel and touch residual; full Web environment
  and asset lifecycle evidence is captured in the JSONs. Wasm build and
  source/artifact hashes preserved. No duplicate full-gate run.
- This is a portable P0/reconciliation witness plus real browser composition,
  not the native monitor/drawable receipt, physical scanout or physical
  Mac/Windows mixed-display qualification. #76 remains open. The current
  Web host's nominal environment path remains separate from the optional
  exact-backing host observation contract. No paid CI, system display
  modifications or remote writes.

Targeted native rerun: execute the pinned steps of `scripts/environment.sh`
with the test loop's file list restricted to the one environment test file.
Full browser rerun: `scripts/web-preview.sh PIN --vein-tree-full` with
private localhost access.
