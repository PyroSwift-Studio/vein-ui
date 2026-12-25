# Ticket 76 portable slice: independent review repair

Prior candidate `78cbc6d` failed the independent reviewer repro
(17/18 passed): after Resize(99,101), a theme-only update copied the old
101×103 backing from `Tree.environment()`, cleared the pending flag, and
re-enabled the old target. The old evidence directory is historical.

The repaired interface deliberately separates a normal Environment update
from a host backing observation. A raw exact-surface Resize rotates an
opaque owner/generation/dimension request. While waiting, theme/font/
visibility/direction may update, but ordinary Environment updates cannot
release the gate or replace exact geometry. Only the latest unused request,
matching the requested logical dimensions and validated exact target,
allows observation. A second same-size callback supersedes the request.
Observation preserves the most recent nongeometry environment and still
must follow the existing presentation authority, including drop/retry.
Generation exhaustion refuses observation rather than reuse a request.

Exact fresh replay (source hashes in `sources.sha256`): 278/278 across
14 groups, environment 19/19. Regressions cover the review's copied
theme update, font/visibility update during wait, obsolete logical extent,
wrong effective scale, changed geometry via ordinary Environment,
owner/foreign/expired/superseded/reused request, identical size/geometry
refresh, stale frame, and fresh presentation. Existing 1x–3x portable
matrix, no layout on pure backing change, resize/drop/close and font scale
checks remain green.

Exact rebuilt Web legacy artifact: 72 pinned WASM IR shards, zero imports,
raw and malformed controls green; private isolated Chrome legacy action/
reorder plus 18/18 comparisons across WebGPU, Canvas2D, intentional Canvas2D
fallback and six width/DPR samples per lane. Actual non-fallback Apple
Metal adapter; exact frame planes, text ink and interior pixels, worst
color coverage delta 4.386% beneath 6% fixed tolerance. Build-only followed
by locally authorized private localhost; no paid CI or external runtime
network, no physical output or native monitor qualification. Native adapter
receipt, font-cache behavior, and physical Mac/Windows host tests remain
open under #76 and related gates.

Reproduce with `scripts/environment.sh PIN` and
`WEB_PREVIEW_PARITY=1 scripts/web-preview.sh PIN --vein-tree`; if localhost
is restricted, use `WEB_PREVIEW_BUILD_ONLY=1` then the emitted private
browser command and the three parity lanes as in the script.
