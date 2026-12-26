# Scoped native CPU rounded/border parity

Prior actual NKTM packet census, saved in NKTM local diagnostic commit 1612195fbd5ccae86c412e7e5a99bce3fad149d1, established exactly 11 of 15/25 solid rounded and bordered quads in every owned/synthetic Activity frame. The old strict CPU path correctly refused all frames (no paints). This slice adds only solid rectangle corner/border coverage, preserving strict text admission and the read-only host controls.

Runtime source 1be0a70d8dc43729cdab08ec953a8b9ffdf7b0ed tree 5792b55c8baea9b4e2a2a80aee5aa5f548ad6b07. Native strict first build found missing canonical clip-flag include in fixture, corrected only that; exact tested e9cd233cd760836dd83a20bc9a7b5ce2da19b0bc tree 2cbf2ce3d15c3598f3e5bd1983fb05d5472bed7e. Pinned archive before/after hashes, strict C23 build/link and native owned-HWND smoke passed exit0. Exact owned process count after 0.

The numerical offscreen test uses actual UiGpu CPU adapter at scales 1 and 2 and independent oracle: pinned shader SDF, all four radii, optional squircle, outer AA and premultiplied shared border/fill coverage, indexed rectangular clipping incl shader all-zero sentinel. Edge expected ~225/188 sRGB; actual 225/189. Sampled circular corner 210/83 and matching squircle 255/255. Asymmetric corners, clip cut, translucent ring composition, invalid negative/NaN radius and unsupported frost preserve prior output; actual read-only/IME/UIA producer denial, reserved face refusal, injected partial glyph failure, CPU fence0, owned input rejection, resize and same-HWND paint remain green. No physical displayed authority.

- Executable SHA256 59cde36826d7a7ece1cc2586addb6e32775e209004b0cac62735aab968c8f54e
- Staged cpu_win.c SHA256 5711ae582efa1d7aaa8c739e1d994b3f77ce4696da18c7873c0278ae556af9ef
- Native smoke C SHA256 56c1da1b9a08c31a372b718766e00f980f0189853f2dcaa7f6c1a44a39ec1438
- Patch SHA256 5f5c769a59c7231d548c277b3d10df13cc515bd06ce95eec5bc14a9e076242c4
- Raw anonymous receipt SHA256 cf96e68d33589b07b1eb9c224a9caad2fd5cc6c118203f1b7065f36a2c698338, preserved verbatim.

Scoped GO for solid rounded and border diagnostic only; no shadow, gradient, frost, advanced clip, production timing/physical pixels or input authority. Remaining observed NKTM gap is native Unicode/face text (separate agent); actual integrated product fixture not yet rendered.
