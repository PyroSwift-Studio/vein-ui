# #37 APNG local replay

Run `scripts/apng-assets.sh <verified Blood v0.0.22 directory>`.
Exact release SHA, compiler/sysroot SHA, matching source and UI tree
are checked by the gate. The staged #36 GIF accessor patch is the
existing required dependency adjustment, not an APNG modification.
Source hashes for this run are in [sources.sha256](sources.sha256).

Environment: arm64 macOS 26.5.2 / Blood v0.0.22, source 0d07ddc,
integration base 73c95ce (identical merged #46 tree). The test command
first refused an unbound namespace before sample_apng existed;
after adding the decoder the first independent RGBA/timing test
passed. The next red check picked five tests: four passed and the
shared handoff test was refused on missing request_apng. Adding the
dispatcher variant/entrypoint completed that slice. The final
replay includes strengthened nontrivial BACKGROUND disposal, split
data and exact synthetic receipt controls.

Portable suite: 43/43 (9 static, 14 identity, 6 async, 7 GIF, 7 APNG).
APNG CPU sample tests use independent literal RGBA and rational
timestamp values; the fixtures contain only synthetic pixels. The
retained scene and resource evidence is deterministic synthetic
logic, not rendered GPU pixels. The executable built and ran a real
scoped CPU worker on a different thread than the host, checking six
timed composited outputs. Then native Headless Window.open returned
closed (exit 10): genuine offscreen pixel/texture lane **BLOCKED**.
Process high-water RSS for this bounded six-sample workload:
14,696,448 bytes (not an allocation guarantee or native GPU RSS).
No foreground/display receipt or paid CI attempted. Actual physical
display remains the native qualification ticket.

See [portable tests](tests.txt), [native run](native-run.txt),
[toolchain](pin.txt), and [build](native-build.txt). The nonzero
replay exit 10 intentionally preserves the unavailable native lane.
