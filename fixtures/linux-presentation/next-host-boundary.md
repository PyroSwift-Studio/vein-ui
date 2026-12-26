# Exact presentation boundary for Linux (#125 / #77)

Status: source research + pure receipt reducer regression. No native compositor rerun, production renderer change, physical scanout, or performance qualification.

## Decision

A submitted GPU command, released buffer, and displayed window snapshot are three different events. Keep strict WSI `Submitted/Unknown`, with GPU resource retirement independent of input and semantic authority, until the writer of the native presentation request can bind the exact frame to a presentation event. The default legacy route remains explicitly unqualified. Never infer display from a successful WGPU present, a Wayland frame callback, a buffer release, a counter advancing, or an offscreen render.

### Pinned GPU renderer: no exact witness exposed

Vein's Linux host is pinned to wgpu-native v29.0.1.1. The native host patch calls the receipt completion path after the WGPU submit/present succeeds. Its C extension header explicitly leaves VulkanGoogleDisplayTiming unexposed pending a C API change: [pinned header](https://github.com/gfx-rs/wgpu-native/blob/v29.0.1.1/ffi/wgpu.h). Adding feedback outside WGPU would not identify the exact swapchain request. Do not use opaque-handle casts, an injection layer, another renderer, or a non-pinned library to manufacture this association.

- [Vulkan present wait](https://docs.vulkan.org/refpages/latest/refpages/source/vkWaitForPresentKHR.html): completion can correspond to a later replacement or a delivered image that was not seen; it is not a timestamp or exact light-emission witness. Useful for pacing only.
- [Vulkan past presentation timing](https://docs.vulkan.org/refpages/latest/refpages/source/VkPastPresentationTimingGOOGLE.html): the present-ID and actual presentation time can support exact swapchain generation + request admission if the feature is available, enabled, and exposed by the backend. The C API pin currently blocks a supported route. The next upstream/API effort must supply an exact per-swapchain request token and a nonblocking completion/timing query, not just expose a raw pointer. Missing/wrapped/stale identifiers or unproved time domain stay Unknown.

### First viable actual Linux witness: direct Wayland CPU host

The existing fixture owns the surface and its content-producing commit. The [Wayland presentation protocol](https://github.com/wayland-mirror/wayland-protocols/blob/18c75ca1ac8eb1aaa5f9ef0bb0ceaf01bf4fec95/stable/presentation-time/presentation-time.xml#L73-L137) associates a feedback object with that next commit on that surface. A dedicated direct host can attach a buffer, damage, request feedback, bind its object ID and issue exactly that commit in one serialized owner; no intervening commits (including configure or null-buffer commits). A native GPU WSI owns its own attachment/commit; an outer host cannot assume the feedback is for its desired GPU frame.

Reuse the same encoder/scene packet, actual buffer ownership, and bounded per-window receipt reducer. No duplicate UI tree. The CPU host must explicitly opt in, reject unsupported packets atomically and leave current WSI untouched. Its compositor feedback owns display status only. Buffer release makes a buffer reusable; callback scheduling may request another render, never authorize input. Initial direct fixture accepted compositor CLOCK_MONOTONIC_RAW, whereas strict engine monotonic time admission had refused it. Keep the actual clock domain explicit. Never substitute receipt time for presentation time or combine RAW with MONOTONIC through a fixed offset. A production receipt may use the engine time domain only after a documented bounded conversion and uncertainty/ordering test; otherwise its typed result is Unknown.

### X11 explicit boundary

[X Present protocol](https://cgit.freedesktop.org/xorg/proto/presentproto/tree/presentproto.txt) can witness a request it owns: PresentPixmap correlates a CompleteNotify via event ID, window, kind and caller serial; Skip is not display, and IdleNotify concerns pixmap ownership. Copy/Flip report X-server presentation to a window, not automatically a downstream compositing manager/media output. Distinguish server-presentation evidence from actual compositor/physical scanout. XPutImage, MIT-SHM completion and XSync provide no equivalent display proof. Start a dedicated isolated Xvfb/X Present fixture only if the extension and a private display are available; do not change system socket permissions or use a user's real screen. Do not promote strict WSI on this basis.

## One-step acceptance

1. Determine actual boundary/capability at startup, per session. Unknown backend or clock leaves the affected strict session without authority, not all windows.
2. Preserve complete exact frame key (host/window/device/layer/geometry/revision/serial), surface or swapchain generation, native feedback identity, clock domain, bounded deadline. Receipt must be for one actually-issued commit. One submission acknowledgement and one terminal completion per request; cancel or timeout retire authority once. Do not reuse identifiers while outstanding.
3. Delayed, discarded, duplicate, foreign, invalid time, missed deadline, resize/DPI, hide, surface removal or backend recreation must not authorize stale input/A11y. A later fresh witnessed frame recovers only its own window. Resource release is independent; bounded outstanding buffers, no repeated commits for an unchanged/occluded frame.
4. Build the exact supported CPU packet in a private Weston fixture; compare pixels, verify two actual feedback IDs, no-feedback Unknown, discard, stale/resize/timeout and independent windows. Only then connect the exact event to the existing strict session authority. Verify actual host receipt before any state-changing input. No physical qualification from virtual Weston/Xvfb.

## Reducer regression on this branch

The old fixture accepted a second submission result, so a contradictory callback could overwrite submission and terminal presentation status. A revoked Displayed status also retained a nonzero timestamp. Add one-shot submission recording and clear the timestamp on revocation, preserving independent buffer release. Test first failure followed by success, duplicate failure after success/Displayed/timeout, and revoked display. Old source with new test failed at receipt_test.c:48 (assert, exit 134); corrected source passed `RECEIPT_REDUCER_OK` (exit 0), using existing WSL clang-23 with C11, Wall/Wextra/Werror. No GPU or native window was launched. Historical #128 direct Wayland receipts remain bound to their original source; not rerun or rewritten here.
Independent review found timeout before the first submission result could overwrite Unknown with Dropped. The new test also covers invalid initial feedback identity and clock. Red assertion at receipt_test.c:60, exit 134; green RECEIPT_REDUCER_OK, exit 0. Submission facts remain recorded without changing an already-terminal status.
