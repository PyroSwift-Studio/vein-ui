# Web environment qualification

- Pinned compiler/source, 72 emitted IR shards; zero Wasm imports; old 32-word ABI and guards, memory growth and partial plane/trap negatives pass.
- Actual isolated Chrome Canvas 2D and WebGPU. Seven live DPR samples each (1/1.25/1.5/1.75/2/3/1.25), 330.375 CSS px at DPR1 matches independently observed 330px width in all four canvases; changed viewport 397 CSS px+DPR2 naturally renders 794px, same keyed DOM. Constant-width CDP-only DPR overrides needed a synthetic resize notification (reported per sample); independent device box remained un-emulated, so backing fallback is justified. No physical monitor change proof.
- Actual browser second target hidden/foreground and CDP frozen/active; no clicks or frame counter progress while hidden; resume fresh composed receipt and stable owner, idle stable. CSS zero-size suspension and recovery. Live media theme/motion/contrast updates; raw text run 13→26pt and palette ink changed, actual 200% logical text browser drawing and action. No OS zoom or native text parity claim.
- Actual GPUDevice.destroy and actual Wasm trap retire; explicit fresh graphics context and Wasm reopen succeeds, old controls stale/no action. Canvas2D contextlost **injected** event tests same retirement path. Post-teardown viewport changes do not revive controls. Old #66 parity 18/18 (actual non-fallback Apple Metal-3, max color coverage delta 4.386%); legacy click/reorder also passes.
- Raw environment protocol: invalid/foreign/pending/old/hidden/closed rejects, out-of-order timestamp/resume recovers from fresh exact receipt.
- Keyed collection portable gate: 286 actual tests incl 15 list cases and three expected compile refusals. Existing default preserves a pending request until exact environment receipt; browser policy must explicitly cancel it. The new portable consumer regression proves cancellation and a fresh later request. **The browser tracer itself has no managed KeyedList**, so the #71 integrated browser consumer must wire that cancellation at its actual owner. The bounded existing timer path remains shared; this tracer has no asset deadline and does not measure actual timer scheduling under load.

Artifacts are hash-pinned build receipts rather than native desktop or physical scanout claims. All browser commands use private localhost and owned Chrome profiles and close in finally. No paid CI, external network, native screen or user's unrelated apps.

Independent review P1 corrections: initial display:none startup opens a
suspended owner with zero composed frame/control targets; visible resume
keeps the same live owned canvas and single Wasm instance. Same-task 488→
487.75 CSS width change (clientWidth still 488) refuses the stale Alpha
activation, then a fresh route reorders it. Both actual browser lanes
passed. Five same-geometry resize notifications result in zero additional
steps (including Canvas2D's replacement owned canvas).
