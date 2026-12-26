# #76: retire captured gestures on geometry epoch changes

Base main `1564d5ba2ba5c077f35b819400da6ab93cb2e49c` (tree
`5429378090f8d4e1bfefd089a4c223fe51dab553`).

The exact resize path cancelled the Blood Scene gesture but retained Vein's
separate captured owner. When the keyed owner survived a same-logical-size
native resize callback, the fresh displayed stamp still routed the old captured
move/release as delivered. The same lifetime mistake existed for font reflow.
This was a portable source defect, not a claim of a reproduced physical monitor
event.

Use one geometry cancellation helper to revoke the route capture and cancel the
underlying gesture together. Exact resize notification (including same-size
native backing change), changed nominal viewport, backing geometry/scale,
font scale, direction and hide revoke. Identical environment, redundant nominal
resize and palette-only repaint preserve a still-live capture; ordinary press
repaint is unchanged. The former gesture's subsequent move/release cannot
re-enter through a fresh displayed stamp, and a new press starts normally.

Test-first red: two new routed-gesture assertions fail on original source
(18/20 passed). Exact local arm64 Mac pinned Blood v0.0.22 compiler and sysroot
hashes (compiler `ebe937efe9b4639d2767c8978a81a69ca41f9a3b7ffab14624a953df24d551c4`,
sysroot `a3a0b3f0030d78f3f2c8b5f44d7ee8c0202586e443aa8e42e998e649ab2a5d48`).
Focused portable environment fixture: **21/21** green; geometry-input
capture/overlay regressions **5/5** green. All tests use the public Tree
and FakeShell, not actual native input. No renderer/window created or OS
configuration changed.

The existing pinned native Wayland pre-wait backing-generation guard stays
unchanged. #76 still needs actual mixed-monitor and native 200% app-zoom,
logical/backing event, input epoch and displayed receipt tests. #77 still needs
actual fractional-scale + viewporter on a compositor with exact target binding,
non-unit app zoom target seam, layer/HUD, X11 desktop-global DPI policy, and
same-generation presentation and input authority. This portable fix does not
close either ticket or qualify physical scanout.
