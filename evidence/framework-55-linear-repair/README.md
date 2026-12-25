# #55 Unique collection authority repair

Production/test source commit `09d60978bdc8535f92eb63a432631ecaa0b9edb9`,
tree `4946d34646bdd0dc02e1decf180ea9ff05af1f8d`, based on composed
`6b045c3479781bdb8b669ca00a54f17cda9e417f`. A clone of a collection after
request and confirmed commit retained enough authority to dispatch the same
pending action again. Independently staged the exact prior composed source
and appended the review's replay test (see `replay-red-append.blood.txt`);
actual native-compiled logical run executed 15 tests with **14 passing, one
assertion failure**, not a refusal. The first dispatch succeeded and the
duplicate's attempted dispatch violated the one-shot assertion.

The repair makes KeyedList linear, consumed explicitly via
`KeyedList.close(move l)`. No global registry, additional scene, or authority
store. Every successful open in the in-tree fixtures defers close. The exact
replay attempt, now with explicit cleanup on both hypothetical instances,
is a separate compile-negative; copy derivation and omitted close are both
separate negative cases. All three refused specifically and exited 2, with
no executed tests. Ordinary one-shot, stale, foreign, canceled, and
environment-pending or hidden requests remain exercised in the positive
collection suite.

Fresh pinned replays on the repaired source:

- **285/285** portable core positives, including 14 collection tests.
- **43/43** separate asset/motion positives using the five existing patches
  and the GIF accessor patch: **328 distinct positives** total.
- An independent identity suite repeat 22/22 and seven identity compile
  negatives; three new collection compile negatives: **10/10** individual
  expected refusals total.
- Fixed 100k-record, 64-frame FakeShell benchmark: peak realized/measured 23,
  64 simulated presents, p95 28.250 µs, cumulative allocation 6,102,888 B
  and child peak RSS 27,721,728 B. No native performance claim.

Reproduce using `scripts/keyed-collection.sh <pin>` and
`scripts/identity.sh <pin>`; the separate asset gate script is retained
(replace three absolute paths with the checkout, pin, and current fresh
core build). Source and evidence manifests verified. The earlier combined
gate remains historical. No foreground window, native display/GPU/IME,
OS accessibility, hardware or hosted CI qualification claimed.
