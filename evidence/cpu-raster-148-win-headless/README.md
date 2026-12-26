# #148 native shared CPU raster extraction, Windows headless witness

## Exact inputs

Reviewed PR source `8862bb8304a80c5ad28cd4c12618367dd48e2560`, tree
`3c7c82eb0fa3312ea6dbe234f39b3dd8001ceff4`. Actual Blood
`0d07ddcf89721ce27cff19f8a346029fc0f28937`, UI tree
`7111e3714d6d4dee768ee731dde412490493e1c9`; staged native CPU patch
5/5 before and 7/7 after SHA256 entries verified. Pinned compiler
binary SHA256 `c2126a3dcee206c40d7cc2f692b40ea5d200628b51aa944fc9017a485e36823c`
verified; native C fixture specifically built with installed clang/MSVC SDK
rather than Blood compiler. Exact staged fixture
`fixtures/win-cpu-shell/native_smoke.c` SHA256
`60a1cab39a8926dfd29106e103abc2735cc5ddebde26053c3c92a143ca8e9241`.

The first compile-only attempt stopped at a relative include error because the
fixture source was outside the staged workspace. No executable or native
run was produced. The separately approved corrected compile staged the same
fixture in the expected relative location and compiled/linked the existing
CPU adapter, D3D12 bridge, text, shell and UIA with C23,
`-O1 -Wall -Wextra -Werror`, Windows SDK x86_64 target. Exit 0.
Binary 415,744 bytes, SHA256
`44168a9d278f7f346827ea3c8b43a9604a1f8a69055e284efe8a1c155ad72820`.
No executable was run during compilation.

## One native run, 2026-12-26

Prior independent source review verified `argc=1` takes the existing
headless daemon host with NULL HWND and CPU backing buffers. After explicit
owner RC test authorization, exact binary and all 7 staged hashes checked
again. The fixture was launched exactly once, without arguments, in a
dedicated private working directory and hidden process; 20-second
retained-child timeout, no retry. It exited 0 without timing out. Only
allowlisted numeric/boolean markers archived in [native.txt](native.txt).

- Actual native rounded/border, clip, compositing and invalid packet tests at
  1x and 2x: PASS.
- Fast vs scalar native full-buffer comparison: 32 frames per scale, 204,800
  and 819,200 bytes respectively, equal on each frame.
- Existing headless host packet acceptance, owned CPU offscreen pixel readback,
  partial glyph/raster refusal, atomic unchanged buffer, unsupported
  face and ingress refusal: PASS. Fence 0, paint count 0, no display authority.
- Independent tool receipt: process exited; no timeout or extra launch.
  No visible-window flag, screen capture, clipboard, unrelated process
  census, system changes, paid/hosted CI or foreign data.

Scoped GO for the shared opaque-span/clip/premultiplied CPU math extraction
on this Windows headless fixture. This is not proof of compositor paint,
physical scanout, full native text/asset parity, GPU acceleration, Linux
native renderer, product overhead, full #124/#125 or RC qualification.

## Convergence

Locally merged independently reviewed `main` after #149,
`960c1dd8e3d880cd2d3a30ef754962fb4d245a75` (tree
`1477debb556a19dc9e815253398cebc5f1f2bbf2`), resulting
`50248db435c2f0c54e4e46660fa60a1640fda598`, tree
`4bf2e81b4f02e586e12cd013efe170cf6df01b4f`. The merge changes only the
three keyed collection files relative to the tested PR. All five original
patch/core files are byte-identical to the tested revision; hashes in
[source.sha256](source.sha256). Existing headless shell fixture is unchanged
too. No rebuild or retest needed to establish unchanged source bytes;
combined full application/native acceptance is not claimed.
