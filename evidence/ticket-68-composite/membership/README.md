# Independent-review correction: connected semantic relationship graph

Exact runtime/test commit `527fb1fdcf8c0f85c339d8d8e580399c883b326b`,
tree `775d7b9914fe0c6703875f898bfa49c339e7fc96`. The previous exact
artifact accepted a click when its disabled sibling had been detached,
despite an unchanged aria-owns string. The independent reviewer also
reproduced keyboard increment when the slider's live tabpanel had been
detached. Both are violations of the composed relationship graph.

One shared graph verifier now walks current parent/member/label/
description/control/active edges once per owner (cycles are legitimate),
requires connected same-host exact DOM IDs and roles, control geometry
and state, group membership and actual static label text. Missing,
hidden or retired graph nodes deny semantic dispatch. A legitimate
independent route can recompose the current Tree; only then may the
fresh option or range receive a request.

The same new sibling test fails on the unchanged prior artifact (exit 1:
actual Wasm action count 17 instead of 16). On both Canvas2D and actual
nonfallback Apple Metal WebGPU, the exact final artifact witnesses:

- removed sibling: Wasm semantic ingress count unchanged 16 → 16;
- removed parent: unchanged 20 → 20 after real CDP arrow key;
- valid newly composed option activation and range increment accepted,
  including the full unsigned IDs, with no stale action application.

Full pinned gate exit 0; all 16 local browser lanes including 6 composite
checks per backend and prior 8 editor checks per backend. 118 IR shards,
60 source and 16 artifact hashes checked. Wasm stays byte-identical to
the previously integrated DPI+editor+composite proof (1,905,973 bytes,
SHA256 `a1c8da874017388ce6ddce88d71bb1d2198411f9d72cd09dec95da248572b42f`).
Only host JS and test changed. The prior native logical 279/279 receipt
remains exact for its 37 unchanged native source hashes. No paid CI or
external browser access. Physical AT/OS IME remain explicitly BLOCKED.
