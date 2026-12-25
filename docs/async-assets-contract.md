# Bounded async static asset handoff (#35)

This optional extension of `vein_assets` uses the same strict #34 decode
functions. There is no other scene, decoder, GPU owner, texture lifetime
authority, or required native dependency.

## Owner and worker split

One `Handoff` is owned by the retained consumer's host thread. The host
submits the live owner, source, device and exact raster extent stamp with
`request`; content changes advance source generation. Requests are assigned a
runtime-unique ticket, including repeated requests of the same stamp.
`take` transfers at most one owned job (no borrow, UI or device handle) to
a CPU worker. `prepare_job` returns the owned immutable raster or typed
failure. The host calls `finish` with the current stamp immediately before
upload, not with a remembered worker stamp. A foreign result cannot free
the running slot; an exact but superseded or cancelled result frees it
without ever yielding pixels. Invalid admission invalidates previous
pending eligibility as well. Preparation success alone yields no texture,
GPU fence, geometry publication or display receipt.

The native fixture demonstrates the scoped Blood `PoolTasks` worker
using two capacity-one channels: one job and one completion, with one
outstanding ticket. Its worker returns through the result channel and the
host can service input before waiting. Use a completion event/drain on
the host loop, not an animation or per-frame poll. On the pinned native
Window integration the application's future event-loop adapter must wake
its existing host inbox/poll path on the completion edge, not transfer
the Window to a worker. This fixture's scoped worker uses one bounded
receive when the host has no more synthetic input; it does not certify
real native event-loop latency. Worker task and channel ownership end
on every iteration. No perpetual worker, polling timer or scene is added.
Close/hide cancels pending work immediately and denies publication of
the one active job; the bounded operation may finish naturally and be
drained, rather than unsafely destroying an in-use buffer. Reopening or
changing device generation uses a fresh request. A caller must consume
exactly one completion for every taken job (including decoder errors),
then dispose worker/channel ownership on close, even if hidden. No
new jobs are dispatched until the previous completion is drained.

## Limits

Per handoff: a single active reservation (queued to worker, running, or
completed but not consumed) plus one pending encoded request. A newer
pending request drops the preceding encoded input before allocation.
Both are each <=65,536 encoded bytes. The single active result is
<=256×256×4 = 262,144 bytes. Thus the retained encoded payload plus
output is conservatively <=393,216 bytes, not counting metadata,
allocator capacity/header, the caller's source, or upstream scratch
and stack. Blood's strict bounded source/extent/chunk/rectangle decode
admission remains in effect. Scratch is algorithmically bounded at
that pin, not a measured per-allocator quota; process RSS is measured
separately. The caller must upload/drop the yielded raster immediately
and not accumulate decoded outputs. This is a per-consumer working-set
contract, not an application-wide quota or an unbounded animation cache.
The fixture reserves at most one in-flight output and does not populate
the synchronous #34 two-entry cache concurrently.

## Outcomes; no parallel presentation authority

| Outcome | Authoritative seam |
|---|---|
| Requested | `Handoff.state == Requested` |
| Prepared / malformed / unsupported / over budget / cancelled | typed `PrepState`, exact `finish` produces pixels only on eligible success |
| Submitted | existing Blood `RenderQueue.submit`/native Window render submission (not preparation) |
| GPU-completed | exact existing `RenderQueue.complete`/native token landing; no geometry or route promotion |
| Actually displayed / dropped / unknown | separate native presentation receipt through `Scene.submit_present` / `confirm_present`; synthetic receipts occur only in deterministic tests |

Only accepted CPU results cause consumer invalidation. Use the existing
Blood retained `Scene.wants_frame_now` (same underlying demand exposed
by Vein Tree) and deadline APIs; loading/cancellation is not frame demand.
The portable integration test uses one existing Scene, one external slot
with the real pinned RenderQueue/LeaseTracker, and synthetic receipt
controls: wrong fence and wrong displayed receipt fail, exact GPU
completion reclaims a retired generation but cannot promote the route.
The next exact synthetic display receipt promotes the route. It does
not demonstrate a native GPU/display. Real upload uses the existing
Window image path; the native fixture attempts Headless only and
compares opaque interior BGRA readback (<=2 LSB, exact alpha) if available.
It never uses native display receipt for a CPU result or an offscreen
readback. Original #16/#17/#27 gates remain separate. No foreground
window or original RC workload modifications.

Run `scripts/async-assets.sh <verified Blood v0.0.22 directory>`. See
[evidence](../evidence/async-assets/README.md) for red/green, numeric
hostless evidence and genuine Headless result.
