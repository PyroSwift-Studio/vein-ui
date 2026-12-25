# #56 portable tranche evidence

**GO for the portable fixture only; native acceptance still BLOCKED.** No
#56 closure, GPU/compositor presentation, native input/IME/accessibility,
true device/monitor recovery or real native performance claim.

The exact combined #54/#55 source was ad819dc4ba1d4e417fd096a273c7168f26a28d14;
the fixture source was last changed at 8733d45678735b2f671ac99be01729bbf6cb16cc.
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
