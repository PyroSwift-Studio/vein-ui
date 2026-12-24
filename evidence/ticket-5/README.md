# Ticket #5: typed declaration logical replay

Run `scripts/identity.sh <pin-directory>` from the checkout. A fresh verified
Blood v0.0.22 archive/compiler/store and matching Git source are staged; the
five consumer-seam tests are native compiled on arm64 Mac, with FakeShell,
OutlineText and synthetic receipts. No native window or GPU is opened.

- Hover-dependent consumer builds a real desired proposal using Tree.hovered
  after a logical Move. The duplicate is rejected before any live scene
  mutation: prior geometry, semantic label, control Pick, prepared stamp,
  revision and FakeShell counters survive.
- Insert, reorder, edit and remove use the same Tree API: local name under
  different parent is legal; owner generation and focus survive reorder; Space
  delivers original action; removal and reinsert change lifetime and stale
  Pick is rejected; the fresh Pick delivers.
- Deferred authority: old route survives new prepared label; exact in-flight
  receipt survives a rejected invalid request after submit; old receipt fails,
  drop leaves prior authority, later confirmed receipt advances it.
- Invalid child/parent, repeated parent, stale revision and sealed stale or
  foreign permit are rejected; failing consumer data construction never
  submits. Old geometry, label, authority, prepared stamp, counters and revision
  survive; a later good request retains owner generation.
- Closed-origin permit rejected against a new Tree at the same revision; cancel
  an unused permit without mutation, then make a fresh accepted commit. Both
  Tree and Permit are compiler-enforced linear owners, not ordinary affine owners.

## Linear lifetime correction

The prior affine candidate `c831330766d30480f1d73a1a77158f646b875120`
allowed a public Tree clone, despite its private Scene. The independently
reproduced `affine-clone-test.blood.txt` with the original
`affine-engine.blood.txt` fails at runtime (not a compiler refusal):
`affine-clone-repro.txt` shows a heap-budget trap in pinned
`ui.engine.init_axes` reached from Tree.accept. The original four-test run
and source, gate, contract and manifest are preserved under `affine-*`.
This is not attributed to a new GPU or native host test.

The corrected public API makes Tree and Permit linear, using explicit close,
cancel and complete move-destructuring. The gate requires each independently
staged fixture to be refused by the compiler with exit 2 and zero execution:
Tree/Permit clone (`not_copyable`), Tree/Permit Copy wrapper (`invalid_copy`),
and unclosed Tree/unconsumed Permit (`linear_not_consumed`). The actual test
inputs are `fixtures/identity/negative/*.blood.txt` and the recorded results are
named after each input. The compiler will not copy either through ordinary
`@derive(Copy)`; `.copy()` is itself retired in the pinned language.
The fifth live replay checks closed-lifetime rejection and cancellation through
the public API. Prior four runtime tests continue to exercise the original
stable identity and commit/presentation boundary.

## Red / negative controls

- `typed-red.txt`: initial absence of the new public API prevented loading.
- `typed-red2.txt`: actual native-compiled hover test with no-op validator
  failed at the required duplicate rejection assertion (line 26); the
  `typed-red-engine.blood.txt` and `typed-red-test.blood.txt` are its exact source.
- `typed-green.txt`: the same one-test native replay passed after validating
  the exact derived keys; source companions preserve the green tracer slice.
- `typed-bypass.txt`: first compile refusal for a forged permit; then
  `typed-bypass2.txt` and `typed-bypass3.txt` independently refuse fabricated
  Permit, mutation of sealed Permit.groups, access to private Tree.scene,
  and a callback submitted to commit (named and literal attempts). Each
  negative test source is retained and shares `typed-bypass-engine.blood.txt`.
- `typed-receipt-exploratory.txt`: initial enhanced test compared a prepared
  stamp taken before submit, even though upstream submit consumes that prepared
  slot. The raw failure and source are retained. Final test checkpoints after
  submit and proves the still-in-flight exact receipt remains confirmable.
- The prior preflight's red-duplicate, red-invalid, red-upstream-unwind and
  red-hover trials are retained with original exact source companions. Its
  historical five-test implementation, logs and documented limits are under
  retired-preflight-* and are **not** the current engine. Actual hover divergence
  and pinned callback rollback loss remain real upstream problems, not fixed
  by this typed API. The old preflight is no longer a public supported path.

To reproduce a negative or historical trial in a disposable checkout, replace
the normal test and engine with the accompanying saved source (the initial
unbound API refusal uses retired-preflight-engine). Then run the pinned historical gate (`affine-gate.sh.txt`, placed at
`scripts/identity.sh` in that disposable checkout); the new gate requires
linear-negative results that the historical source cannot satisfy. Do not
overwrite the current checkout. Only machine-local build-path
prefixes in logs were redacted; source companions and SHA manifests are retained.

The current five-test run proves the supported typed transaction, not arbitrary
Blood callback rollback, host text retry, native compositor presentation,
physical input, GPU, device failure recovery, or performance. The [contract](../../docs/identity-contract.md)
defines the exact supported boundary. Ticket #2 remains unchanged.
