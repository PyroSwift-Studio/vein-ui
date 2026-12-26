# Native layer paint witness

Optional CPU host successor, exact pinned patch; GPU default unchanged. The ordinary
NSView drawRect path gave zero callbacks in the owned native polling fixture. The
existing CPU backing layer now uses a scoped CALayer subclass. Its actual display
callback installs the immutable accepted CGImage into that layer and records
accepted frame ordinal plus geometry generation. Calling displayIfNeeded is a
bounded synchronous native layer paint request; this is **not** evidence of
compositor scanout, actual display, input readiness or accessibility semantics.

Fixed app zoom (1x logical) and geometry key includes logical width, height and
effective scale; retirement clears image, last result and paint witness. Rejected
packets leave the previous accepted immutable image and witness unchanged; callers
must check current submission success as well as exact accepted/generation identity.
Native controls, AX and clipboard remain disabled. The geometry test resized an
owned 960×680 logical window from 1920×1360 to 2000×1440 backing; physical mixed-DPI
monitor moves remain untested.

Actual M5 Max native desktop: seven accepted packets, seven native layer callbacks,
seven installs, two refused packets, zero callbacks in the 2-second idle interval.
After resize witness (0,0), generation 2; next fresh frame (7,2) recorded.
The live 5.103s five-update interval consumed 192.286ms process CPU (~3.77% of one
core); idle 2.008s consumed 12.573ms (~0.63%). RSS endpoint ~116 MiB, physical
footprint ~55 MiB. Same scene as preceding fixture; no RSS improvement claimed.
Owned window exited normally, no Metal device, no GPU receipt armed.

Reproduce: `scripts/mac-native-cpu-paint.sh <Blood-pin> --confirm-owned-window`.
Run in an actual macOS desktop session. No screen capture, no user process access.

Follow-up: CPU clipboard read now returns before touching NSPasteboard. Exact
clean stage compiled with all pinned hashes verified. The native fixture asserts
zero for length query and buffer query, and verifies the sentinel buffer remains
unchanged. Native rerun exit 0 with seven matching frame/generation callbacks and
zero idle callbacks; this rerun is correctness-only (do not use it as a controlled
performance comparison). See clipboard-recheck-build.txt / clipboard-recheck.txt.
