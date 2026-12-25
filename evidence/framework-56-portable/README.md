# #56 portable tranche evidence

**GO for the portable fixture only; native acceptance still BLOCKED.** No
#56 closure, GPU/compositor presentation, native input/IME/accessibility,
true device/monitor recovery or real native performance claim.

The exact repaired #54/#55 source was 09d60978bdc8535f92eb63a432631ecaa0b9edb9;
the fixture source was last changed at 5f3ec002277da34167a83a5b4639c85926c42221.
The prior portable run remains in history at 248188d16a28da4638dadffdeed5a828a5cfd68a.
This fresh rerun uses the linear KeyedList owner with explicit scoped close,
following independent review of clone/replay risk; unchanged workload and budgets.
The recorded test/benchmark ran from the clean merged source recorded in
git.txt. The separate evidence-only commits do not change these source hashes.

Fresh pinned Blood v0.0.22, five verified upstream patches, fresh caches.
One actual compiled executable portable scenario tested one time by the test
runner and again by the standalone binary. Same raw fixture used both times.
No mock native bridge and no user data/window access.

Actual last-projection observed peaks: 13 realized rows of 100,000 records,
15 hits, 55 quads, 37 text runs and 12 rows measured in the selected
measurement. All are within predeclared portable bounds. Settled idle 60
ticks makes no additional fake presentations. The 27 FakeShell presentations
are synthetic projection counts, not physical frames. Wall clock, cumulative
allocated bytes and peak process RSS describe this complete local CPU session,
not steady-state CPU, GPU memory, cold native first-interactive or host
input-to-visible latency. See bench.txt for actual observations.

The literal foreign/drop receipt, cycle, retired branch/action, modal boundary,
stale edit, hidden pending action and bounded settle negative controls were
executed by test and standalone runner. None bypass the same Tree's public
interfaces.

Reproduce with scripts/framework-exam.sh and the pinned release/source.
Verify source hashes from repo root (shasum -a 256 -c
evidence/framework-56-portable/sources.sha256), and receipt hashes from this
directory. Fixture workloads and native #20 budgets are frozen in
docs/framework-exam-budgets.md. Native #13–15/#20/#27 remain independently
blocked and #1/#33/#40–43 remain separate.
