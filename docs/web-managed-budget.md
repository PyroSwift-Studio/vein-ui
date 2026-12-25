# Browser managed collection tracer (#71, first tranche)

Frozen workload before profiling: #56's existing deterministic seed 0,
100,000 records (key 1..100000, 16/24/32pt repeating estimates, section every
100 records), 280x160pt viewport +40pt overscan, target record 55555. The
ordinary controls request/complete/measure the same managed collection and
show selected identity. Browser fixture marker `data-height=800` reserves this
mode at surface creation, not general host behavior. No new list store.

Count envelopes inherit #56: <=32 realized rows (including sticky clone),
<=128 projected controls, <=512 quads, <=128 text runs. No record-wide work on
scroll. Require one request activation after confirmed browser compose; deny
request before confirmation and after any changed environment (including
hidden/resize), or explicit cancellation. A focus-owned Up/Down request must realize the
next nonheader stable key, wait for that exact successful browser receipt,
then restore focus on a following tick without changing selection. Drop,
hidden, environment change or intervening input cancels deferred keyboard
focus. The named listbox and realized Option ownership must be observable
through actual browser AX; its native row-seat ancestor and stable 64-bit
identity must agree with the retained Tree. Logical row positions include
section headers, so the first tracer does not misrepresent them as ARIA
option ordinals. Scroll pointer scope must be within the exact list
rectangle. Check the original partially clipped option at the actual
delivered browser wire coordinates, plus immediately inside the viewport.
Preserve keyed anchor and cancel a real pending request on theme/motion,
DPR, CSS resize and actual hidden-tab transitions; the emulated DPR may
need a resize notification injection, which must be reported, not assumed
to be a physical monitor change. Zero additional
browser steps while settled idle. Capture cold ready and action-to-composed
latencies, Wasm memory sizes and projected counts; report measurements, not
physical presentation or native #20 budgets. Conservative browser qualification
slice envelope: cold composition <=30 s (compiler excluded); <=200ms action to
new DOM observation at p95 over 20 local scroll steps; <=256MiB Wasm linear
memory peak; no >16MiB further growth during those steps after initial mount.
These are local tracer pass/fail budgets, not a product performance promise.
Browser lanes: Chromium actual Canvas2D and non-fallback WebGPU; emulated
viewport/DPR are not physical devices. The managed collection's direct
mobile touch, Home/End/typeahead, full dashboard editor/modal/alert
combination, other browser engines, native physical AT and phone tests
remain unqualified. #71 stays open; #56 native exam is independent. The
additional keyboard and clipped-edge functional regressions do not change
the originally frozen resource/latency envelopes.
