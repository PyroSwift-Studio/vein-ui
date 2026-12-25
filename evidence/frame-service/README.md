# Deterministic frame-service prerequisite (#16)

Base main: `f8e736ee12816bf10efd9f46cc78baed89eb20ab`.

Blood v0.0.22 app/standard-library archive and source tree verified by the
existing `scripts/identity.sh` gate. The user Mac runs its compiled Blood
logical replay with FakeShell, not AppKit or Metal. No native window opened.

- Red: existing five positive tests passed, new test refused by the compiler
  because the Tree's frame demand query did not exist.
- Green: all six positive tests passed, all six expected compile-negative
  controls refused with their intended diagnostics. Input-driven hover paint
  and viewport resize serviced at unchanged consumer revision; 120 idle ticks
  produce no additional paint. One synthetic in-flight submission rejects a
  newer submission until released; a dropped/stale receipt cannot replace the
  previously confirmed route. The exact subsequent receipt can publish.
- No qualification of native presentation, motion/animation, host-hidden
  scheduling or Windows/Linux GUI. #16 and its dependency #6 remain open.

The only redaction in raw execution output is the isolated temporary stage
path. The original temporary output is retained on the test machine.
