# Managed virtual collection: first #71 browser tracer, #69 environment gate

Base exact merged #68 main `17eb78fbf00ecf7f242ac1a6401989f18e5bb93e`.
Runtime/test commit `fd573a9f4fad3e532129fe5129e5fb87a8f7b901`,
tree `bdb78616f335bdfaf6218ce91966e3492461b925`. Subsequent commit adds
documentation/evidence only.

Full pinned `scripts/web-preview.sh /path/to/pin --vein-tree-full` exit 0,
18 local browser lanes, 117 IR shards, 66 source and 17 artifact hashes
verified. Zero imports, 1,931,974-byte Wasm SHA256
`9ab695f6df2c652f444f22e4bbcf0a3fdb913be6a682d6c1ebe0871ce8f153f1`.
Previous renderer/routing/environment/assets/editor/composite lanes pass.

## Actual browser 100k tracer

Both renderers consume the same retained KeyedList and Tree. The browser
AX tree has a named Records listbox and six initially realized option
owners, derived from the exact existing native ListItem→List ancestry.
A real keyboard Down crosses the not-yet-projected boundary (7→8),
and skips header record 101 (100→102), without selecting either record.
A focus request commits/realizes, waits for the exact drawn receipt,
then restores focus on a later tick. Raw pending/drop/environment
negative controls deny stale focus. No duplicate list store or widened
native A11yNode ABI. Native logical row positions include headers; they
are not falsely advertised as ARIA option ordinals.

| Local browser | Cold ready | p95 of 20 actual wheel steps to new observed DOM |
| --- | ---: | ---: |
| Chrome Canvas2D | 70.0 ms | 53.69 ms |
| Chrome WebGPU, actual nonfallback Apple adapter | 125.3 ms | 51.93 ms |

Both: 100,000 logical records; at most 12 realized, 11 projected controls,
11 quads and 25 text runs in browser measurements; 21,626,880 bytes
(20.625 MiB) peak Wasm linear memory, no growth in the measured steps.
One final real pointer selection at exact current option; no additional
frame steps during the settled idle check. Budget remained the predeclared
32 realized/128 controls/512 quads/128 runs, cold <=30s, p95 <=200ms,
linear memory <=256MiB and further growth <=16MiB. Observed browser p95
includes CDP transport and the 50ms polling cadence; it is not internal
render cost or physical input-to-scanout latency.

## Real environment and clipped edge

Actual pending list requests cancelled by theme/motion change, emulated
DPR 2 (CSS 488, actual backing 976; CDP omitted OS monitor notification, so
the test injects only a resize event), actual CSS resize and an actual
second-tab hidden/foreground transition. Hidden stale callback refused
with zero further frame steps during the suspended sample. Keyed anchor
55551 survives; stale complete cannot select; fresh request completes.

The original first-option wheel failure was not hidden by selecting a
different test point. After row measurement that option is a 1/64pt
(0.015625pt) clipped sliver. Actual Chrome clientY 280 from CSS surface
origin 136.234375 maps to wire-coordinate 2300, outside exact native
list top 2304. Wheel at that actual point leaves anchor 55551 unchanged.
Immediately addressable inside point clientY 282 maps to 2332 and advances
55551→55555. Both backends produce these exact observations. Independent
raw exact top−1 wire-unit refusal and inclusive top acceptance also pass.

## Native logical fixtures

- Pinned keyed collection/related native gate: 295/295, including 16
  collection tests (named listbox + bounded exact keyboard owner added),
  3 expected compiler refusals; 43 native source hashes verified.
  100k batch keeps peak 23 slots, 15 hits, median 23.75µs, p95 27.67µs
  and 26,722,304-byte process peak RSS locally. These are fake-present
  portable logical timings, NOT browser timings or physical display.
- Existing anonymous native #56 framework exam unchanged and green:
  1/1 test, exact source candidate recorded, 30 hashes verified.
  Peak 13 rows, 15 hits, 55 quads, 37 runs, 27 fake presentations,
  exit 0, 31,637,504-byte process peak RSS. Not a native physical
  GUI/device qualification.

The completed actual pending virtual-request invalidation joins the
prior full browser #69 lifecycle/recovery/timed-host lanes. Refs #71:
the full anonymous dashboard editor/modal/alert in the same managed-list
browser scene, managed direct portable/mobile touch, Home/End/typeahead,
Firefox/Safari and physical phones/AT are not qualified by this first
tracer. No external CDN/network or paid CI. Harness-owned Chrome/test
processes cleanly terminated. Browser-composed receipt is not physical
scanout.
