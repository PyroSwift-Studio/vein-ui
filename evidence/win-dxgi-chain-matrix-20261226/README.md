# DXGI chain configuration matrix - diagnostic only

Exact source d1470d96ac04ba586e0adc7098f772fd19f2a58b, tree 8394d8ce4756a71f754abf07828fcb813d989a3b. Binary SHA256 b50ea1ce3ec4e07d17240383329fe7185cef6f07630e279254789a14b55fdff6. Existing SDK cl /W4 /WX passed. One bounded round, each owned process under 15-second watchdog, all exited 0, no timeout.

Actual Windows RDP diagnostic (not physical scanout), 24/24 exact matching OS statistics:
- Original two-buffer sequential opaque positive control: 4/4.
- FLIP_DISCARD, three premultiplied buffers, plain: 4/4.
- FLIP_DISCARD, three premultiplied buffers, waitable: 4/4.
- FLIP_SEQUENTIAL, three premultiplied buffers, plain: 4/4.
- FLIP_SEQUENTIAL, three premultiplied buffers, waitable: 4/4.
- FLIP_DISCARD waitable plus one DwmFlush call after each completed GPU fence: 4/4.

All exact requested matrix settings verified through GetDesc1. Waitable case returns valid frame latency handle / max latency 1. DComp visual SetContent, SetRoot, Commit and WaitForCommitCompletion all returned S_OK. DwmFlush is not itself a presentation witness.

The production-style configuration can report exact OS statistics in this standalone test. This rules out a universal FLIP_DISCARD/three-buffer/premultiplied/waitable incompatibility, and does not justify switching renderer configuration or inserting a per-frame DwmFlush. Actual host integration remains NO-GO: native fixture got 539 S_OK zero-valued observations and one DISJOINT. Compare its owned HWND visibility, style, attachment and launch ordering. Both diagnostic methods remain remote/software-qualified only, not evidence of physical display timing or #20 completion.

Raw owned stdout/stderr and verifier receipts are retained unchanged. No production changes.
