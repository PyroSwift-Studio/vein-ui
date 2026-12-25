# Editor typography correction: full local browser proof

Runtime/test commit `68948de682d6f72b08ba9c1525e6c0a28fd5edcf`, tree
`5b35186e9507a562553127d15f0eb5216a162769`. Independent reviewer reproduced
the previous fixed 13px editor under 200% font scale. The correction derives
font size, text insets and fallback line metrics from the retained field,
uses intrinsic height for the fixture, and verifies the actual computed
DOM style before composition. The backing DPR is independently 1.25.

The full pinned gate exited 0: 118 verified IR shards, 55 source file and
15 artifact hashes verified, zero imports (raw contract), 1,889,783-byte
Wasm SHA256 `ac1687dbb36d7834665681e3dfd4d8d4c7ef9faa0696cc8537ce03a7496af0af`.
All 14 local browser lanes pass, including the prior seven editor checks
and the new real screenshot + native edit check on each backend.

| Browser | Font | Line | Logical box height | Bright ink pixels | Ink height (physical px) |
| --- | --- | --- | --- | --- | --- |
| Canvas 2D | 13 → 26 | 16 → 32 | 24 → 40 | 189 → 738 | 16 → 29 |
| Apple Metal WebGPU (nonfallback) | 13 → 26 | 16 → 32 | 24 → 40 | 186 → 738 | 16 → 29 |

The same 64-bit field identity and the full Unicode string remained intact;
the native edit after enlargement succeeded. The raw metric witness rejects
wrong epoch, owner and metric index. Chrome screenshots cover the actual
editable field interior, not a fabricated rendering. Real OS-specific IME,
physical screen readers and physical scanout remain outside this local proof.
No native ABI changes or remote CI. Refs #68; composite projection is separate.
