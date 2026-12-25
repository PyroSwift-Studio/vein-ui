# #36 deterministic portable GIF asset slice

Verified on Apple Silicon Mac, Blood v0.0.22 exact release and source
with the explicit staged additive accessor patch described in
[contract](../../docs/gif-assets-contract.md).

* TDD red: missing sample API (`red.txt`); real sealed upstream access
  refusal (`green-attempt.txt`); first pixel slice green; finite loop
  boundary red before implementation; common clock red before
  implementation; shared handoff red before extension. Refused access
  and native build attempts preserved separately.
* Fresh isolated staging: 9 static + 14 identity + 6 async + 7 GIF =
  **36/36** pass, no skipped/refused. Original 138-byte GIF89a fixture is
  embedded as literal bytes; 3x1 indexed canvas, black transparent entry,
  red/green/blue opaque entries, four rectangles, explicit disposal modes
  1/3/2/1, delays 0/1/3/4 cs, NETSCAPE count 1. Its clipped fourth
  rectangle begins at x=2 and extends to x=3. Literal expected RGBA bytes
  in the tests are derived from these declared rectangles, not sampled
  from the implementation.
* Real native executable: five timed pixel samples from actual CPU worker
  thread different from host pass, including finite end and loop reset.
  Headless `Window.open` returned closed, exit 10: **BLOCKED** offscreen
  GPU pixels, no completion or display claim. Process high-water RSS
  14,532,608 bytes from wait4 is for this bounded fixture only (not a cap
  or performance qualification). No foreground, CI or external effects.

Run `scripts/gif-assets.sh <verified-Blood-v0.0.22-directory>`. Status
10 means the logical/CPU gates completed but the genuine offscreen device
lane is blocked. `sources.sha256` binds changed implementation,
fixture, staged patch and replay scripts. `gif-accessor-patch.txt` binds
the original and patched pinned GIF source bytes. Prior #34/#35 evidence
is historical; this run replays those test suites against this exact
candidate and staged accessor patch.
