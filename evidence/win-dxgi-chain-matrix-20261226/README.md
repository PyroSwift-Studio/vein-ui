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

Raw owned stdout/stderr and verifier receipts are retained in the external isolated run directory. Repository copies normalize line endings only; original SHA256 values below. No production changes.

e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855  baseline.stderr.log
2f55f2826e4304ad049adc42af56ce0e101e7b898f97ffaad6d71ed3e76be373  baseline.stdout.log
d3ec77f9227452c587fae60b029f5577d3bc4bde82e3116763fed67838056601  baseline.verifier.json
79b564cac5be8bc968772d8972131b02f81fb161bf82f38a13f35f1a45072bd8  discard-plain.stderr.log
7c57a42addf5f877f71d17e26059b1f12f02a7259c1f0b3fa7ab214ca44459bf  discard-plain.stdout.log
93faa5389c00b766e0de9edc7281846acb5d8d8262b9b178a09a21c3eb9ae6cd  discard-plain.verifier.json
22bc035325477181c15d7597d79e0e11b0dde5c97ceec7cd667b962ffbda1f2e  discard-waitable-flush.stderr.log
5ec1c0a9eb96408af77d49726419ee9d935a3ca30a30f6c133c9094302773459  discard-waitable-flush.stdout.log
1a4a9e6663d48de5d387e5cdd8663cf0b275878716f88e93e3968d9bff421d07  discard-waitable-flush.verifier.json
1d891b67aef179914f31a9e4389ad29af7d6b056a8c991aaab16daa9967a60d1  discard-waitable.stderr.log
293311158633ed4ccedad24565e4ff74c2b388cf83a080f9f313a58a60e4693f  discard-waitable.stdout.log
621cc85ad261eb11a1c4a36a15a71de4d92133bcf4cb4d3e0e262fd6a7a4ebdc  discard-waitable.verifier.json
4809f19ea531c0b8a59c64049c5feedb71b5db655d5fad7a6c5aec5ec5238927  sequential-plain.stderr.log
677fe3bf9999a4bbd9a4149df1e83c93c637fea4a9d633fdab3436f7697f2bfb  sequential-plain.stdout.log
1a4a9e6663d48de5d387e5cdd8663cf0b275878716f88e93e3968d9bff421d07  sequential-plain.verifier.json
353ae6b470a1cb93c922e3eaa8e1a6dab70f6ef245fb736dfd1a820d2f6cc830  sequential-waitable.stderr.log
580fb5437c0350e86dfce1cb7eaaf2254fadb7c68034d1de4b57fb841af24395  sequential-waitable.stdout.log
e36b8b09fdf6323ff5332e89e3148e8dc761057ea39bdc601376893b1b96d786  sequential-waitable.verifier.json
1c1f6e44e33645315f64cdc978ae8a3e08818689fbabb42fd5a3db263ed8e504  summary.json
