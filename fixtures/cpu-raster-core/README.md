# Shared CPU raster prerequisite (#124 / #125)

The native Windows opt-in CPU packet renderer now calls the portable
`pkg/ui/ui_cpu_raster.h` for its existing pixel-center opaque rectangle/core
spans, bounded coordinate admission, RGBA byte conversion and linear
premultiplied source-over. The exact float expressions and iteration order
are retained. Windows-specific rounded SDF edges, text, DIB/paint, packet
and surface lifecycle ownership remain in the existing adapter.

There is one source of truth: the header in the pinned native CPU patch.
`scripts/cpu-raster-core.sh` extracts only that header, checks its exact
SHA256 from the staged patch manifest, and tests against a separate scalar
pixel-center oracle. It needs only a C11 compiler and Git. No Blood compiler,
native window, GPU or OS SDK is needed. The existing Windows CPU staging
script applies the whole updated patch. A later Linux CPU stage can use the
same header selection before integrating the existing native Wayland shell.

The helpers are internal raster operations, not a packet or display API.
A caller must admit finite geometry, bounded storage, valid scale and
premultiplied ink before writing. A span is clipped to its backing
dimensions; an empty span performs no writes. Unrecognized render primitives
remain the caller's responsibility to reject atomically. No X11 or Wayland
surface/feedback, text shaping, image handling, complete Linux renderer or
display authority is introduced here.

Portable verification: 512 deterministic rectangle/clip/shrunken-core cases
each at 1x, 1.25x and 2x, all compared byte-for-byte to the scalar reference;
invalid rectangles and premultiplied alpha assertions. The actual pinned
Blood source 0d07ddcf89721ce27cff19f8a346029fc0f28937 (pkg/ui tree
7111e3714d6d4dee768ee731dde412490493e1c9) also accepts the full updated patch:
five before and seven after SHA256 entries verified. No native Windows SDK
compile or timing rerun on these bytes yet. Existing native evidence is
historical, not requalified by this portable test.
