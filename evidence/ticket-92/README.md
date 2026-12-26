# Spatial paint evidence

Implementation commit 5ea040e12998816b1b1ced209d584b6546112e90, tree
217e03e0423412f86ca8df18ec479557b6114f0b. No hosted CI was run.

A fresh pinned build-only gate ran two spatial tests, framework exam (1/1),
portable keyed collection (16/16) and identity (22/22), built the Headless
fixture, and recertified its source manifest. The implementation, independent
regression fixtures, native fixture, script and patches did not change after
that gate. The **only** completed-gate manifest mismatch in the implementation
commit is `fixtures/spatial-paint/paint_tests.blood`. The final version adds:
an ordinary Text sibling; an exact receipt test preserving the previously
displayed control until the matching replacement is confirmed, then rejecting
a stale pick; invalid stroke width and color; a positive 512/256 limit check.
The final test source was copied into the same staged workspace and tested 3/3.
Its hash is in final-test-source.sha256 (the staged file hash matched).

The checksum in native-executable.sha256 identifies the exact fresh build-only
gate executable, not the earlier development executable. It was run once
more with approved Headless Metal device access after the implementation
commit was frozen. The raw positive result is native-run.txt; executable
checksum matched before and after execution. The earlier ordinary sandbox
unavailable result is separately recorded in native-unavailable.txt and is
not successful rendering evidence. No physical display, foreground window,
actual screen-reader interaction, or cross-backend GPU qualification is
claimed. The portable #71 fixture passed; the separate combined browser
collection acceptance gate was not rerun. Shadow was configured alongside the
gradient; an isolated shadow-pixel oracle was not exercised.
