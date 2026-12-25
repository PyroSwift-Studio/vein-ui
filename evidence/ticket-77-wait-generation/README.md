# #77: stale Wayland backing during the compositor wait

Base main `3b44e555c52baef947ab6560c2b6ff78b85cb263`, tree
`4f4bc00dbf8d5b6cde5a77ea2c4d7b175baed6ad`; exact pinned Blood source
`0d07ddcf89721ce27cff19f8a346029fc0f28937`.

**Source defect:** the previously compiled/intercepted #77 configure fixture
demonstrated that 121×120 at nominal 2x can switch from buffer scale 2 with
unset viewport to buffer scale 1 with destination 121×120, without changing
logical size or nominal scale. But `present_scene`'s check after
`wayland_frame_ready` compared only width, height and nominal density. The
callback can change the backing protocol mapping during that wait while
those three checks still pass. A transition away and back similarly fools
old/current value equality. This is a source-level stale-frame defect,
not an observed physical compositor failure.

**Correction:** the existing optional Wayland planner records one internal
owner-thread generation when its logical/renderer geometry and scale or
protocol mapping changes. Capture it before the existing compositor wait
and reject a frame when it is no longer current, retaining the previous
width/height/density checks. An unchanged observation doesn't rotate it;
zero/uninitialized and saturated generations cannot authorize a submission.
No new scene, renderer, host polling or platform public API.

## Reproduce

```sh
scripts/linux-dpi-plan.sh /path/to/Blood-v0.0.22
```

Mac arm64, Apple clang 21.0.0, C11 with `-Wall -Wextra -Werror -Wconversion
-fsanitize=undefined`. Test-first [red](red.txt) compilation refused the
missing generation contract on the old planner. Exact final [green](green.txt)
verified all source-stage/patch hashes and passed generation controls
(unchanged, same-density mapping change, ABA, effective zoom, resize,
generation saturation), plus existing seven scale, global availability,
two-surface, extent/zoom and limit controls. The existing generated Wayland
protocol sources and previous physical/fixture evidence have not been
changed.

The native intercepted configure fixture is extended to check the actual
`wayland_gpu_dims`, `surf_configure` and `preferred_scale` paths using the
same guard, including equal-density transitions and ABA. **Not rerun:**
fresh Linux x86_64 Debian 13 environment had GCC but no Clang and
`pkg-config` could not resolve wayland-client, xkbcommon or xcb. Existing
OrbStack guest list was empty. No SDK/toolchain/package downloads or
system/environment changes. Native source compile and intercepted fixture
remain pending; run `scripts/linux-dpi-plan.sh PIN --native` with existing
Linux headers/Clang. No compositor was launched.

#77 remains open. This does not cover renderer/device remap, host ownership
renewal, an old frame prepared before the wait begins, or actual compositor
receipt. #27 Mac prior parked candidate included deterministic callback
mailbox code, but the owned shown window returned no visible occlusion
witness; no new visible host attempt was made. #6/#76 physical gates remain
open. No hosted CI, remote writes or user display interaction.
