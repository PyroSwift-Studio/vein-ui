# Framework 50: constraint and flow evidence

Fresh local arm64 macOS gate: pinned Blood archive/source and staged upstream source hashes checked with `scripts/constraint-flow.sh`. Exact #49 alias fix retained; no change to receipt authority.

- 16/16 new constraint-flow fixtures, including actual Tree/FakeShell public commit, negative validation with stable receipt/backend counters, resize/reorder retaining keyed owner and stale action rejection.
- 22/22 identity regression; 37/37 original pinned slab layout; 18/18 original pinned memo-layout. Total **93/93** portable test executions.
- 7/7 expected compiler refusals from the full patched `scripts/identity.sh` gate (no tests executed by each negative compiler case).
- Zero allocations in repeated warmed opt-in layout, asserted by the Blood budget on the fixture. Raw source/fixture checksums verified.
- Preserved red evidence: missing opt-in declarations, failed wrapping/percent/column analytic assertions, and the real initial Scene allocation budget trap; the final staging gate is green.

This is native-compiled logical layout/receipt evidence using OutlineText and FakeShell, not actual native presentation or OS text shaping. See [contract](../../docs/constraint-flow.md) for limits (whitespace min-content, bounded fallback, row wrap only, physical Box edges until #54). No GPU, screen or native input qualification claimed.
