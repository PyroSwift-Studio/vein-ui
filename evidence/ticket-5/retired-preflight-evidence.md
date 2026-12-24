# Ticket #5: logical replay evidence

Run `scripts/identity.sh <pin-directory>` from the checkout. The script uses fresh
extraction of the verified release/compiler/store and exact source archive; it does
not launch a native window. The final run selects five consumer behavior tests.
The raw log and exact source/hash manifest accompany this note.

- Duplicate desired child: typed rejection before the logical commit; previous
  fake present/run counters, geometry, semantic label, route Pick and prepared stamp
  all agree; subsequent good declaration retains the original owner.
- Invalid named input: explicit empty-name rejection before mutation; previous
  frame and receipt unchanged.
- Keyed child insert/reorder/edit/delete/reinsert: same key under a different
  parent remains separate; owner key/gen unchanged across reordering; focused
  Space dispatches to the original action; removal invalidates geometry, semantics
  and focus; reinsert has a new owner generation, old Pick cannot dispatch, fresh
  Pick can.
- Deferred route promotion: no route until confirmation, new prepared semantic
  label is not a new displayed route; stale receipt and dropped frame do not
  change prior authority; new exact confirmation updates it.
- Consumer build failure: a partial unretained scratch declaration throws before
  the live Scene is touched; prior geometry, semantics, control, counters and
  stamp remain intact.

## Red controls (not erased by the final green)

- `red-duplicate.txt`: no-op validation; the assertion requiring duplicate
  rejection failed.
- `red-upstream-unwind.txt`: direct validation failure *inside* the Blood
  step draw did throw the correct enum, left present/run count and stamp
  unchanged, then failed at line 36 on previous `rect_of` equality. This is a
  pinned upstream rollback gap, not a failure of the subsequent preflight lane.
- `red-invalid.txt`: empty-name validation was a no-op, failure at the
  required rejection assertion. The recorded source companions for each trial
  are the exact staged files. These are real failed native-compiled replay
  tests, not synthetic explanatory outputs.

All final tests are **logical** replay, not a new offscreen image proof, native
Window display witness, physical input, Linux/Windows parity, or performance
benchmark. Generic draw/validation rollback remains blocked as documented
in the [identity contract](../../docs/identity-contract.md).

## Independent repair investigation: NO-GO

The following additional negative trials use the same pinned source and release,
the ordinary public `Scene.input_with`, `preflight`, `Scene.step_with` and receipt
APIs, with actual hover state established by the logical input route. No native
window/GPU or physical input is involved.

- `red-hover-1.txt`: initial exploratory trial took its prepared stamp before
  injecting hover, so the stamp-equality assertion was not a valid rejection
  witness. The raw failure and exact test are retained.
- `red-hover-2.txt`: corrected checkpoint after hover. The real preflight
  accepted, then the actual hover-seeded draw threw typed Duplicate (line 50
  passed), previous fake presentation counter and text run count stayed exactly
  one (line 51 passed), and prepared stamp equaled the post-input checkpoint
  (line 52 passed), but the previous geometry did not survive (line 53 failed).
  The following semantic/control assertions were not reached; no claim is made
  about their result. The initial deferred receipt was submitted and confirmed
  exactly once, and no new receipt was offered.
- Both red controls use the unchanged `red-hover-engine.blood.txt` companion.
  To reproduce either trial in an **isolated/disposable checkout only**, replace
  `fixtures/identity/identity_tests.blood` with its saved test companion and run
  `scripts/identity.sh <pin-directory>`. The checked-in five-test green fixture
  remains untouched. Machine-local temporary directory prefixes alone have
  been redacted from these logs and the previous ticket #5 logs.

These trials establish that the public preflight cannot be a commit permit:
the scratch callback and actual hover-aware callback can emit different nodes.
The upstream draft architecture investigation and minimal design proposal are
recorded in the [contract](../../docs/identity-contract.md). AC2 remains NO-GO.
