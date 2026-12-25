# Ticket #64 qualification (2026-12-25)

Source: Blood v0.0.22, `0d07ddcf89721ce27cff19f8a346029fc0f28937`.
Apple Silicon macOS, Apple Clang 21.0.0 (no wasm32 codegen),
Rust LLD 23.1.5, Node v22.23.2, Chrome 159.0.8154.113.
The actual upstream switches WASM was built via the split IR/bitcode
lane. Size 674,671 B; reproducibly identical across two isolated
builds (SHA256 `b70534c7bd1db262bd931759d95bb721b53637add86ab28222b223aec0dda246`).
No downloads or paid CI. The stock preview failed with an explicit
missing WASM backend; direct linking of unnormalized metadata initially
failed for missing datalayout. The original metadata is kept and the
explicit derived copy adds only the runtime's exact target layout.
The sandbox denied loopback listen; the private local browser was run
separately with loopback permission. An early browser trial's strict DNS
rule also blocked the loopback IP; the final test explicitly excludes it.

Upstream replay: window_render_test OK; normal motion 51 settling ticks,
reduced motion 49; 3,735,552 bytes steady memory in each 2,000-step loop.
Actual ABI 2, zero imports, all 20 exports present, 32 words, 9 quads,
short header and short plane canaries intact, stale closed handle
rejected; grow detached the previously borrowed view and the next
frame exposed the fresh identical bytes.

Chrome reported `Blood / Wasm / Canvas 2D` and painted pixels.
The first two rows exchanged positions (IDs `52ec6ab98e374d23`,
`4bd4c2ed73c5411f`); action changed the moved original first switch
from checked to unchecked, pointer cancellation kept it unchecked.
The third row kept ID `95e6f437fa04fde1`. At-rest counter remains stable
for 350 ms. These are actual headless-browser observations, not GPU
or native screen evidence.

A follow-up independent review caught invalid initial manifest verification:
the seed uses domain-separated BLAKE3, not SHA-256, and Bash conditional
guards did not reliably abort. The initial count-only receipt is retained
as `initial-unreliable-seed-count.txt`, not acceptance evidence. The
corrected gate recomputes every manifest digest using pinned Blood's
native BLAKE3 helper and separately verifies all 68 SHA-256 receipts.
Corrupt copied seed, duplicate/omitted members, metadata definitions
(even with correct rehashed receipt), wrong layout/compiler/entry,
same-length corruption, and symlink are rejected. The wrong archive
and wrong source pin are rejected at the public entrypoint. The
hardened gate repeats the same WASM build/replay and Chrome qualification.

The local run retains all machine logs, original IR and compiler
manifest alongside hashed read-only browser assets. Re-run using
`scripts/web-preview.sh`; see the [contract](../../docs/web-preview-tracer.md).
