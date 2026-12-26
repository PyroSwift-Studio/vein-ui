# Linux strict WSI (opt-in) — submission is not display

Base: Vein main `1564d5ba2ba5c077f35b819400da6ab93cb2e49c`, Blood source
`0d07ddcf89721ce27cff19f8a346029fc0f28937`, Blood v0.0.22 linux-x86_64
binary SHA256 `00ef5d447d5caaf6ee633e00cf645aeb4904c7fd9f0e381145721d99067bfc88`.
WSL2 Ubuntu 24.04.5, software Vulkan (llvmpipe); no bare-metal or physical scanout claim.

- Exact staged patch chain through Linux IME verified; native `shell_linux.c`
  C23 syntax check `-Wall -Wextra -Wshadow -Werror` passed. Existing IME patch
  applied unchanged; only its affected before/after manifest hashes updated.
- Host Blood suite: **8/8 passed**. First strict suite 7/7 explicit exit0;
  final 8/8 test added lease retirement, then native scratch fixture initial
  build refused a logging method. Corrected `eprintln` and rebuilt successfully.
  Tests prove typed SUBMITTED (zero presentation timestamp), no confirmed
  snapshot, input rejected, foreign/duplicate/injected receipt guard, strict
  vs independent legacy window, bounded retry/idle, fresh model update,
  zero leaked API-flight lease and no lifecycle confirmation.
- The exact native source is `fixtures/linux-host/strict_wsi_main.blood.txt`.
  Copy as `strict_wsi_main.blood` into an isolated staged workspace with
  `fixtures/linux-host` package; do not copy the legacy `native_main` entry.
  Build `vein_linux_host.main`; binary SHA256
  `9511dda17b9d1e0d2b5a546a9c7a7636ff50fbc64d6f4be6571e28d01e48fefc`.
- **Wayland strict native exit0** in owned Weston headless Pixman compositor:
  backend matched Wayland; llvmpipe adapter; Submitted 1, Promoted 0, witness
  Unsupported. The compositor was stopped with SIGTERM and socket retired;
  Weston emitted a layer-finalization warning on shutdown, not counted as
  a production lifecycle pass. No X11/Wayland user session was used.
- **X11 blocked**, native fixture exit3: auto-display Xvfb could not bind its
  Unix socket (messages included /tmp/.X11-unix mode and bind failure). No
  socket permissions were changed, no retry on user's real display. Owned Xvfb
  terminated. This is not evidence of a failure inside strict X11 rendering.
- Default compatibility remains explicitly unqualified and unchanged. The
  opt-in strict path can render and retire, but cannot authorize user input
  from an actual WSI frame until exact compositor feedback is integrated.
  Standalone #128 wl_shm direct-commit witness does not qualify Vulkan WSI.
  No production #125 close, no physical GPU/scanout/2h soak claim.

Raw test, Wayland and X11 notes preserved beside this document. Additional
raw staging and native-build receipts (not included, scratch paths only):
stage SHA256 `e5c3844521314802c65077bad2eca2fa2f83c54722a06e7a3bb1c62a1063a955`;
native build SHA256 `42e93f9faf20d67eb42dcefc15e2c4901a9595423a8034cfffa926552e21b2eb`.


### FreeType alternate path correction

Independent review found an alternate arm in `ime_clipboard.blood`. Both
OutlineText and FreeType now use one package-internal strict arm/hold/pending
helper, and both resource bridge entry points use the same lease-flight path.
The first retry refused three tests because the helper was file-private;
package-internal visibility fixed that without changing behavior.

Exact headless native regression suite: **9/9 passed, Blood exit0, WSL exit0**.
The added case verifies strict FreeType texture lease in flight, retired and
reclaimed once after Submitted/Unknown, zero confirmed lifecycle; strict
FreeType offscreen also never promotes. The legacy FreeType window retains
unqualified compatibility behavior. The Wayland receipt above is from the
previous source commit before this shared-helper refactor; no native Wayland
or X11 rerun in this follow-up. No new native C patch.


### Accessibility alternate path correction

All three native host rendering entry points now share the same receipt arm
helper; grep of `host_linux` has only the strict and legacy service calls in
that helper. Strict ordinary OutlineText and FreeType discard staged A11y
state immediately after encoding before the native Window flush, while
the existing A11y variants always defer projection. Blood's Window flush
would otherwise automatically send staged accessibility updates.

The scoped native headless test exercises six paths: two ordinary render
paths and four accessibility variants (OutlineText and FreeType each
onscreen/offscreen). Each receives Submitted/Unknown, no display or
semantic snapshot, and no explicit confirmed A11y projection. It confirms
idle settles and a legacy FreeType accessibility session is unchanged.
This is headless process evidence, not a real AT-SPI bus or physical
screen-reader qualification. No compositor rerun in this follow-up.
