# Fixed-clock retained row motion (#16 prerequisite)

Base main: `8abe4a0335975f898e37aeaeab5537005d5cc9c4`.

Pinned Blood v0.0.22, verified compiler/std-store and source tree through
`scripts/identity.sh`. Apple Silicon macOS native-compiled logical replay,
FakeShell, no native window or device presentation.

- Red: six existing tests pass; new motion test refused for missing
  `Tree.prefer_motion`.
- Green: seven positive tests pass; expected six compiler refusals.
- Final: nine positive tests pass; expected six compiler refusals. The
  additional tests prove a real intermediate prepared position during keyed
  reordering, idle after settlement, same owner generation and unchanged
  declaration revision across animation ticks; mid-flight Reduced snaps
  position without a new commit; Instant default and plain rows under Full
  stay non-animated.
- Synthetic route confirmations only; no actual display witness, host
  occlusion/visibility behavior, native system reduced-motion setting,
  GPU pacing or other native hosts qualified. #16 remains open.

Only temporary stage paths redacted from raw execution logs.
