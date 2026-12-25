# Combined portable rendering replay (#37–39)

Tested functional integration: `5fb122798f35e0be08fe9c44051a902577ec27c7`
(tree `e9f6bfb1c0ca57a3020ef5eb0b2fa9846bb7f912`).
Base `73c95ce4a528daf170a062c7257541cc45c583d1` has the same source
tree as merged main `6523318` (#46). Merge resolution retains all source
variants and one pending/active ticket authority; every enqueue/cancel
invalidates normalized motion deduplication. The cross-format test replaces
motion with APNG/WebP and back under the same stamp, guarding against
inadvertent deduplication or old completion publication.

## Historical evidence

The original per-ticket manifests/logs remain unchanged. All three
historical source manifests were checked against Git blobs at these exact
candidate commits; every hash matched:

| Ticket | Candidate commit | Candidate tree |
|---|---|---|
| #37 | `70674f2d940d72698bd7219444ccaec303decc8b` | `e6d4e215afa822cc0a8c23fd689619fc4c23bed0` |
| #38 | `68050dcf5c159feaf37fbc85408757183bf81801` | `43294cdbad96efd41f6198a9a59f1f4b08a59884` |
| #39 | `def177620d8e116c239fbe181032e572a515fb10` | `c2ed0bd532f357bb3da816cf013da9dbb61eac1d` |

Those historical source manifests are not manifests for the combined tree.
See each original directory for independent frame references and source
contract. APNG and WebP currently use identical straight-alpha integer
blend/rectangle-clear arithmetic in separate format adapters; a later
cleanup could share those primitives without changing timing, disposal,
limits, or the existing single host handoff. No new renderer or scheduler.

## Fresh local gates

Environment in each pin receipt: arm64 Mac, macOS 26.5.2, exact Blood
v0.0.22 archive/compiler/sysroot, pinned source and UI tree, isolated
GIF accessor patch. No network or paid CI; each gate stages independently,
disables cached test verdicts, and uses only Headless window attempts.
The APNG/WebP and prior gates ran on the combined source before the
SVG-only cross-format regression and its gate extension were committed;
their recorded source manifests were rechecked against the final tested
integration and all matched. The final SVG gate includes the new test.

| Gate / replay script | Logical/CPU test cases | Actual worker fixture | Actual Headless |
|---|---:|---|---|
| static-assets.sh | 9/9 | not part of static fixture | BLOCKED (10) |
| async-assets.sh | 29/29 | PASS, 40 input events and exact bounded handoff | BLOCKED (10) |
| gif-assets.sh | 36/36 | PASS, five timed composites | BLOCKED (10) |
| apng-assets.sh | 43/43 | PASS, six timed composites | BLOCKED (10) |
| webp-assets.sh | 43/43 | PASS, six timed composites | BLOCKED (10) |
| svg-motion.sh | 43/43 | PASS, normalized red/midpoint/loop/end and no unchanged reraster | BLOCKED (10) |

57 distinct tests: 9 static + 14 identity + 6 async + 7 GIF + 7 APNG +
7 WebP + 6 motion + 1 cross-format. Repeated cases across gates are not
additional unique tests. No failures, skips, or refused cases. All six gate
processes actually returned exit 10, because actual Headless Window.open
returned closed; exit 10 is NOT a passing GPU result. Each lane's test/build/
native-run/exit/manifest receipts are preserved here. The per-gate source
manifests are exact for the files each gate hashes; the combined source
manifest binds all tracked production+fixture+gate code and reference bytes.

Replay each script from the repository with the verified Blood directory as
its only argument, e.g. `scripts/apng-assets.sh /path/to/blood-pin`.
Verify the combined source manifest from the repository root:
`shasum -a 256 -c evidence/combined-assets/sources.sha256`.
The source tree before adding these evidence-only files is the tested
functional integration above.

## Remaining acceptance boundaries

* #37 and #38: bounded strict format subsets, alpha/loop/disposal and
  literal/independent composited CPU pixel references, retained logical
  consumer and generation/lease controls verified. Actual headless
  rendering/readback is BLOCKED; no physical-display qualification.
  Later malformed compressed entropy is rejected when required history
  reaches it (not eagerly decoding every frame at load).
* #39: one-rect declarative typed SVG subset, sampled transforms,
  color/opacity, timing and rejection controls verified, including pose
  deduplication and cross-format invalidation. No full SMIL/browser SVG
  parity. Actual headless rendering/readback is BLOCKED.
* The exact host-native GPU submission/completion/presentation, full driver/
  device recovery and physical display qualification remain separate.
  CPU raster pixels and FakeShell image IDs prove neither native texture
  upload nor display pixels. No foreground window opened and no display
  receipt claimed. Parent #33 includes other unimplemented vertical slices;
  this is only the combined portable #37–39 slice.
