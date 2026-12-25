# Web 02 qualification — raw retained Vein Tree

Local Apple Silicon, pinned Blood v0.0.22 and source commit
`0d07ddcf89721ce27cff19f8a346029fc0f28937`; exact tool/seed receipts
are in the adjacent files. Final unmodified Wasm: 816,548 bytes,
SHA-256 `56e40ebd5481dc88d78c96d2ca119ff5ad98b265c0bd41776f51a9d1ae767952`,
zero imports. The split lane is Blood IR → Clang bitcode → wasm-ld.
All original IR digest, SHA-256 and negative checks passed.

* Actual Chrome Canvas 2D: CDP pointer click moved the Alpha button after
  Beta; a semantic DOM action moved it back. Both 64-bit keyed IDs and
  the same DOM node survived reorder. Both canvas shape and text pixels
  were painted, idle stayed at 5 frames, and pagehide teardown removed
  controls. No physical scanout, human input, WebGPU or AT claim.
* Actual Wasm: exact versioned header and receipt rejection, memory.grow,
  stale/foreign/dropped/closed handles/routes. Disposable mutated copies
  of the actual module produced a real Wasm trap and malformed plane
  count; the real loader retired each instance before composition.
* Native portable identity replay: 22/22 plus all seven intended
  compiler refusals. Patched upstream surface tests: 24/24.
* Original #64 upstream path: Node normal/reduced motion replay and
  ABI contract passed; original independent Chrome browser replay
  passed again. No remote CI.

Independent review found ten same-count payload bypasses, including NaN
radius/alpha, infinity in ink/shadow, invalid flags/enum/control role,
and contradictory QUIT plus submitted stamp. The actual pre-fix red run
is preserved in `malformed-content-before.txt`. The frozen final artifacts
reject all ten before attempting composition; a valid packed banded
NO_CLIP run is admitted to a deliberately aborting callback, never given
a display receipt. The Wasm binary hash did not change; the strict
decoder and corresponding test/evidence changed.

The initial direct raw ABI trap test caught a boundary: Blood may trap
before entering the exported function, and a caller holding raw exports
can recover. That failed test is retained, rather than concealed.
The supported host never exposes raw exports, and irrevocably retires
its instance on trap, as exercised by the final actual loader test.
This is a browser tracer, not general user-facing app release readiness.
