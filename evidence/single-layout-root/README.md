# Single layout root and canonical ID migration (#6 prerequisite)

Base main: 7b7490f24c4ebdf68ffec4af4cf22ad28642531b.

The pinned Blood layout pipeline gives viewport bounds to its first declaration.
Vein had emitted multiple root declarations, leaving later groups overlapping
earlier rows. Before the fix, append the preserved test to the base fixture.
All 13 existing tests pass; the new test fails: actual second-group row
y=0.0, required at least 64.0 points (the second row bottom).
The width/height-positive check passed.

The fix creates a single root stack and a content column using public
Blood View APIs. No private declaration mutation, upstream fork, native
renderer change, or alias table. The root stack leaves an explicit structural
overlay seam for later modal work; no modal functionality is implemented here.

The public 0.2.0 pre-release group/node constructors supersede the incorrect
0.1.0 raw upstream IDs. At migration the public repo had no tags, releases,
forks or stars, and no other organizational code-search result for
vein_ui_engine; this does not guarantee absence of external unindexed users.
Consumers retain source keys and rebuild/discard old numeric picks and
permits. A group reorder does not retire owner generations within the new
contract. The parked native receipt candidate requires rebase before reuse.

Final pinned Blood logical gate on arm64 macOS: 14/14 positive, 6/6 intended
compiler refusals. Distinct nonempty rectangles, second-group synthetic
pointer dispatch, reorder/geometry, old route until acknowledgment, same owner
generation and new route after synthetic acknowledgment, legacy ID rejection.
No native window, physical pointer or actual displayed geometry proof.

Only isolated temporary-stage paths redacted from execution logs.
