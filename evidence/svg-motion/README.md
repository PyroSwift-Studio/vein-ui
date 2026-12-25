# #39 fixture replay

Tested candidate: `fbdbcc6445dca10119cb814abfe233a5675136af`, tree
`1b934e1aff9b9d2e55981b38d02865f5e027937f` (before evidence/docs-only commit).
Run `scripts/svg-motion.sh /path/to/blood-0.0.22-pin` on an arm64 Mac. The
fresh gate extracted the pinned archive, validated both release and source
hashes, applied the existing GIF accessor patch in the isolated staging tree,
and checked current source hashes at the end. No network or hosted CI.

* Red: new public `normalize_motion` seam absent, then first independent 8×8
  pixel oracle passed. Additional pose/discrete/loop tests passed. A negative
  fixture compilation error (varying-size literal byte arrays in an inferred
  array) was fixed by independent calls to the same public seam.
* Fresh tests: 9 static + 14 identity + 6 async + 7 GIF + 6 motion = **42/42**.
  No skipped/refused cases or cached verdicts in that run.
* CPU worker native executable: PASS, separate worker thread and exact
  red, interpolated half-opacity purple, loop red, finite-end clear pixel
  checks; no additional request on unchanged frozen pose.
* Native GPU fixture: **BLOCKED**, `Headless Window.open` returned closed;
  process exit **10**, max RSS **14,811,136 bytes** in Apple `wait4` units.
  No offscreen render, GPU completion, presentation or physical-display claim.
* Retained FakeShell: changed pixels checked on CPU, stable logical key and
  geometry, one image instance across samples; hidden/reduced/remove stop
  deadline/demand. Synthetic image IDs are not drawn GPU pixels.

`native-build.txt`, `native-libs.txt`, `native-run.txt`, `pin.txt`, `tests.txt`,
`sources.sha256` and patch log are from the fresh run. Initial incremental
red/green files are developmental, not fresh replay evidence. No user window
was opened, no permissions changed, and no native platform receipt verified.
