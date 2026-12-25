# Spec: Rendering capability adapters beyond the desktop core

## Problem statement

Existing native apps need fast, readable text, static/vector/animated assets and safe fallback without shipping a browser or an additional full scene renderer. Current Vein is a retained-engine pre-release with partial logical frame/text behavior. Blood already provides the base native renderers and much of the image/vector machinery. The engine needs explicit capability results and bounded resources, rather than silently flattening an animation or reporting software/offscreen output as physical GPU presentation.

## Solution

Expose a narrow optional asset preparation/playback seam over the existing Blood image, SVG, native text and render-plan/resource APIs. Use upstream facilities first, add gaps upstream or pin minimal optional adapters only when a fixture demonstrates need. Keep existing scene, model identity, frame receipt, and host ownership. No independent renderer, component kit, media playback SDK or browser is a required core dependency.

This is a **follow-on parent**, referencing rather than modifying original desktop MVP #1. Its native qualifications depend on original #6, #9, #16, #17, #19 and #27 as relevant. Portable vertical development is split from real display qualification so missing hardware/foreground access does not stop deterministic feature work. It does not add requirements to #1 or #21. Optional video is explicitly post-#21.

## User stories

1. As an app author, I can present bounded PNG/raster and simple static SVG assets through one retained node, so I do not implement an image stack.
2. As an app author, I can detect unsupported SVG features or oversized/malformed assets and show a stable placeholder.
3. As a user, an icon remains sharp as display backing scale changes without inflating memory indefinitely.
4. As a developer, an asset's content, target scale, generation and decode failure are traceable.
5. As a user, loading large assets does not block input and resize.
6. As a developer, stale asynchronous results cannot upload into a replaced node or dead device.
7. As a developer, resource retirement is backed by exact in-flight completion and distinct native presentation.
8. As a user, an animated GIF renders complete composited frames with correct delay and loop semantics.
9. As a user, APNG retains alpha and correctly handles frame rectangles, disposal and blend.
10. As a user, an animated WebP plays beyond its poster frame.
11. As an app author, a basic declarative SVG motion asset can run on a deterministic clock without JavaScript or full SVG DOM.
12. As a motion-sensitive user, hidden/paused/reduced-motion assets do not trigger perpetual rendering.
13. As a developer, fixed-clock frame replay and pixel oracle can reproduce a failed animation.
14. As a user, UI and terminal text remain readable on light/dark and transparent targets, at actual DPI.
15. As a developer, I can distinguish grayscale, positioning, hinting and optional platform-specific subpixel raster mode.
16. As a user on unsupported or weak graphics hardware, I receive a clear fallback mode or typed unsupported result, not a broken/blank screen.
17. As a maintainer, actual hardware, software driver, CPU asset reference, GPU offscreen and display-confirmed lanes are clearly separated.
18. As an optional media consumer author, I can hand off a bounded native decoded frame to an existing external texture slot after desktop RC.
19. As a developer, I can determine whether media frame handoff incurs copies and when its storage is releasable.
20. As a maintainer, additional codec/renderer dependencies are traceable, pinned and justified by a representative fixture.

## Implementation decisions

- Source research: docs/rendering-capability-research.md; Blood v0.0.22 pin 0d07ddc, Vein main 5253a2c. No hidden compatibility or performance claims.
- Pure Blood assets first. Strict feature/cost validation and complete-success status, no silent partial SVG; no network or script. Raster at backing size; own/cache RGBA8 with explicit color contract. Reuse Blood upload/replace and #17 lease retirement.
- One bounded asynchronous handoff and timeline policy using existing scene demand/deadlines, generation, render-plan/fences and exact native receipt. Only host thread owns GPU and publication. Portable tests use the existing Blood LeaseTracker, FakeShell logical output, CPU pixel oracles and the headless offscreen route without asserting native display or introducing a new lifetime system. No extra queue/renderer or speculative multi-in-flight displayed snapshots.
- Use Blood GIF composited iterator; extend existing PNG and WebP packages or use a separately justified adapter. No claim of animation from still decode. Keep SVG timeline subset scriptless and explicit, no CSS/full SMIL promise.
- Native text quality defaults to compositable grayscale; platform-specific quality profile and actual font/scale evidence. Optional ClearType only when its opacity/geometry preconditions are proven, not a mandatory cross-platform encoding.
- Hardware native renderers remain Metal, D3D12 and Vulkan/wgpu. Explicit WARP/lavapipe diagnostic or fallback lanes; Mac no software Metal assertion. Whole-scene CPU renderer requires separate evidence-driven decision. CPU SVG/images are asset prep or reference, not whole UI fallback.
- Optional video adapter owns codec/PTS/frame production outside Vein core; integrate through leased native frame surfaces or a documented copied fallback. No public arbitrary native handle.
- Ready-for-agent label only for a ticket with all its own prerequisites closed, matching actual tracker convention. Portable first ticket can start after closed #5 without waiting for native #17/#27. Preserve those original gates; integrate the actual native asset matrix in a separate qualification ticket after all portable feature slices, #17 and #27. Preserve parent #1 untouched; references to the proposed parent and child local IDs must be replaced with real GitHub issue numbers at publication. Blocked children remain unlabelled, not falsely agent-ready.

## Testing decisions

Highest seam: one thin independent retained asset consumer, existing Blood/Vein logical state, frame receipt/resource gate, actual host pixel outputs and native behavior. Fixed clock, source hashes, seeded fixture pixels, licensed pinned fonts, exact versions, predeclared tolerances, resource and time budgets before optimization. Source-only/compile-only, logical replay, CPU reference, offscreen GPU, software driver and actual physical display are distinct. Verify malformed inputs, stale generation, wrong receipt, disposal/blend, hidden pause, resource retire, no-device and cancellation via public paths. No paid CI, actual permission changes, external release or fabricated hardware evidence.

## Out of scope

Changing original desktop RC or existing issues; universal SVG/CSS/JS/browser DOM; new widget kit; codecs from scratch when upstream exists; arbitrary media playback stack, network streaming, audio synchronization, protected content/DRM; custom text shaping; unconditional LCD/true CPU fallback promise; new universal RHI; GPU backend migration; optional mobile/web port.

## Further notes

Publish one follow-on parent and ten vertical child tickets with explicit blocking edges (nine feature/policy slices and one integrated native asset qualification). Tracker is GitHub PyroSwift-Studio/vein-ui; checked live label semantics. See ticket manifest for topological publication order. This is a drafting artifact; no issue created or edited by this research run.
