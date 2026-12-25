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
were unqualified by this first tracer; the second tranche below adds the dashboard and emulated touch. #56 native exam remains independent. The
additional keyboard and clipped-edge functional regressions do not change
the originally frozen resource/latency envelopes.

## Integrated dashboard (shared #56 declarations, second tranche)

'Dashboard' adds the same actual native #56 board and anchored portals to the
managed Tree: responsive navigation, grid/cards, clipped scroller, menu,
native modal TextEntry/range/alert and nested choices. Both native and browser
fixtures compile the shared declaration and record seed; the board retains
one model, not a second list or route system. Browser fixture reserves height
900 at creation and permits a 900px desktop viewport; responsive 390px mobile
emulation exercises the narrow branch. The managed first-tranche workload and
count/resource/latency ceilings above are unchanged.

In addition to 20 local wheel-to-observed-DOM samples, require fresh exact
list activation after responsive/modal cancellation, actual visible AX
listbox/options, modal textbox/alert/range (background list absent), native
CDP IME composition from a legitimate empty revision, stale/retired editor
refusal, current alert relation liveness, nested disabled-skip and selected
choice, then real CDP emulated touch scroll without activation. The browser
uses a new exact binding witness for text revision 0; forged revision and
alert-owner exports must fail closed. Physical screen readers, physical
mobile devices, non-Chromium browser engines and physical monitor movement
are distinct qualification lanes, not implied by CDP or native fixtures.
