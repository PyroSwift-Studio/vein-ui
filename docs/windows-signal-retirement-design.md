# Exceptional Windows queue Signal and present ledger: release blocker

Scope: #122/#126 follow-up against Vein main
`41beb31469a955a57350577e44523cbe0fee27b8`. This is a source audit and
pure C decision fixture, **not** a production correction or native GPU test.
Do not close either issue or #20 from it.

## Actual source defect

The pinned Windows host patch changes `ui_gpu_render` to return immediately
with `UI_WIN_RECEIPT_DROPPED` on any failed queue Signal, even though
`ExecuteCommandLists` already ran. Removed/reset receives special handling,
but a generic failed HRESULT does not set device_lost or change
`ring_fence[ri]` / `atlas_fence`. The next render can reach
`wait_fence_value(g, g->ring_fence[ri])`, reuse the prior allocation and
overwrite mapped upload bytes still owned by the GPU. It also creates a
terminal receipt before actual completion, incompatible with retaining the
armed frame's external resource lease. This is a P0 exceptional-path risk.

Exact source anchors: `patches/blood-v0.0.22-win-host.patch` (Signal failure
hunk), `patches/blood-v0.0.22-win-present-witness.patch` (post-Present
witness and inflight registration). Pinned upstream
`0d07ddcf89721ce27cff19f8a346029fc0f28937:pkg/ui/win/d3d12_win.c`:
`wait_fence_value` 562, `wait_gpu_idle` 577, `release_gpu_objects` 912,
`ui_gpu_destroy` 1053, `ui_gpu_recover_device_removed` 1107,
ring/atlas waits 1545/1622, image/external/readback waits 1771/1798/1831/1865
(line anchors refer to the immutable upstream file, not generated patch).

## Correct ownership contract

- Reserve a nonzero next fence value before executing, with room below the
  reserved removal sentinel UINT64_MAX. Only the successful queue Signal
  commits last_queued. Never substitute ID3D12Fence::Signal from CPU, infer
  completion from Present or force a fake device_lost boolean.
- After generic queue failure, keep the exact frame/resource ownership and
  mark display authority ambiguous. One bounded rescue on the same queue and
  same device generation may use a fresh monotonically increasing token.
  A successful queue enqueue is not completion. Record the rescue target and
  retire only after actual GetCompletedValue for that exact fence/generation
  reaches it. Every admission/result/observation has an opaque nonzero queue/fence identity token in addition to the generation. A same-generation foreign fence or removal report cannot retire this owner. This conservative path reports Unknown presentation separately.
- Double generic failure leaves the original work **unfenced**; preserve the
  last known queue token. Neither a completed older fence nor even an
  unrelated newer value proves the outstanding work. Disable resource reuse
  on that owner; do not issue a terminal release until a later explicitly
  reviewed same-generation drain proves completion or actual device removal
  terminates it. The decision fixture currently admits only proven removal in
  the quarantined state, deliberately no recovery shortcut.
- GetCompletedValue UINT64_MAX is the documented device-removal sentinel,
  not a very large successful completion. In the pure fixture a native
  caller must separately prove actual same-generation removal on this exact owner; the bool is
  not an action or an invented removal state. Cancellation allows resource
  release under true device-loss rules, never displayed authority.
- No forced RemoveDevice, driver restart, global settings, or unbounded
  retries. A queue fence and exact DXGI presented witness remain independent.

Primary references:
- https://learn.microsoft.com/en-us/windows/win32/api/d3d12/nf-d3d12-id3d12commandqueue-signal
- https://learn.microsoft.com/en-us/windows/win32/api/d3d12/nf-d3d12-id3d12fence-getcompletedvalue
- https://learn.microsoft.com/en-us/windows/win32/api/d3d12/nf-d3d12-id3d12device-getdeviceremovedreason
- https://learn.microsoft.com/en-us/windows/desktop/direct3d12/user-mode-heap-synchronization

## Why a production one-line fix is a no-go

Even if render alone retries successfully, the upstream `wait_gpu_idle`
void helper can silently return after a failed fresh Signal and callers
continue resource destruction. `wait_fence_value` also assumes a successful
event wait even if its wait result fails; on SetEventOnCompletion failure its
fallback spins. A genuine generic error is not device removal. The recovery
path calls `release_gpu_objects(g,old_removed)` and then acquires a newer
shared generation; it is unsafe to treat a fake lost flag as proof that old
queue work is gone. Conversely, forcing removal of an app-shared D3D device
could invalidate other windows. Not acceptable without ownership proof.

Required next change is a coordinated small set of ownership APIs, before
actual fault injection on GPU:
1. Add typed queue/drain result (Completed, DeviceRemoved, Pending,
   Unfenced) and return it through render plus every allocator/atlas reuse
   path; owner refuses or defers on all uncertain results. Add deterministic
   mock Queue::Signal and GetCompletedValue; test same queue rescue, old and
   foreign fence, failed wait, actual removal and no display promotion.
2. Audit resize/target rebuild, image/external descriptor destruction,
   readback staging, release_gpu_objects, ui_gpu_destroy and recovery.
   All retain ownership until proven retirement; unresolved close requires
   explicit bounded deferred-owner lifetime with no unbounded leaks or
   freeing in-flight work. Test two windows sharing a generation, only one
   quarantined, no impact to unrelated session, then terminal release of
   each exact resource once. Do not ship until this contract is implemented.
3. Keep native enqueue authority revoked during ambiguity and extend existing
   #126 tests with the exceptional retirement path. No CPU-side fabricated
   display timestamp or synthetic GPU fence.

## Windows live ledger remains incomplete (historical base and current recheck)

At base 41beb31, `fixtures/win-ime-uia/win_gate_integrity.py` expressly keeps
`live_receipt_ledger_verified=False`; exact counts, requested duration and
terminal markers are insufficient. The pinned native live fixture uses
same-device terminal receipts to reduce the pending count; it has no full
per-present key ledger. Preserve negative evidence and never change the flag
without exact lists.

At base 41beb31, the proposed next fixture was to emit each submitted tuple (host, device generation,
layer generation, window, revision, submit serial, actual queue token) and
each terminal receipt keyed to that tuple; duplicate, foreign, early and
missing keys refuse. Retire GPU ownership separately from exact presentation
observation. Store a native independent elapsed wall witness; counts alone
cannot qualify. Keep physical 60Hz/scanout and two-hour gate distinct; no
native test in this design fixture.

## This fixture's limited result

`fixtures/win-host/signal_retirement_model.{h}` and
`signal_retirement_model_test.c` are standalone decision fixtures, not
compiled into any production package. Existing Windows Clang, C11,
-Wall -Wextra -Werror. Seven groups passed: normal exact fence, one rescue,
double failure quarantine, actual removal cancellation, wrap/sentinel,
foreign generation, same-generation foreign opaque queue/fence owner. No actual D3D API calls, HWND creation, user data,
or driver mutation. No native exceptional Signal claim. Full P0 remains OPEN.

### Main recheck after #135

Main advanced to 74418307d7ca646fe3c2e272cb966cb6c383f28d during this
audit. The strict live and bench verifier now invokes verify_pipe_ledger for
exact records, and the physical display status remains
BLOCKED_PHYSICAL_SCANOUT_NOT_ESTABLISHED. The prior hardcoded false is
historical, not the current source. #135 replaces that proposed verifier;
do not duplicate it. Native RDP historical NO-GO remains separate. The
win-host, win-present-witness and win-input-authority patch Git blobs are
unchanged across these two heads; the exceptional Signal ownership defect
and decision fixture still apply. A qualifying actual live/physical ledger
and integrated exceptional GPU ownership are still not established here.
## Shared logical ownership prerequisite (opt-in only)

`NativeResourcePool` is the sole public strict native-owner API. It is a
linear wrapper around the existing `ResourcePool`, creates its own fresh
private inner pool, and never exposes or converts an existing clonable pool.
It binds one opaque, nonzero, never-reused native queue/fence owner token.
The host reserves a bounded `GpuFlight` (pool, owner, logical fence, complete
stamp, submission serial, device/layer generations) **before** executing.
`gpu_fence_enqueued` records only a successful actual queue Signal, including
an actual successful bounded rescue; the value must be nonzero, monotonic
and below the removal sentinel. `gpu_mark_unfenced` seals a failed submission.
`observe_gpu_retirement` consumes an exact flight once, only on a native
observation for that owner and actual completed fence value (at least the
accepted value) or proven genuine device removal. Removed counts as canceled,
not completed; no status here confers presentation/input authority.

Reserved/unfenced work blocks further logical resource admissions and
reclamation conservatively. Strict mode exposes no legacy presentation,
completion or recovery API, and its private inner pool cannot escape.
Strict callers must use typed `recover_gpu_owner`, which refuses until all
tracked native flights have terminal evidence and requires a newer device
and different owner after removal. `try_close(move owner)` returns the same
still-owned linear value on `.Err` if any flight or lease remains. Only a
clean pool returns the separate empty linear `ClosedNativeResourcePool`
which can be consumed by `dispose`. Neither path performs native teardown;
process termination is not native retirement evidence. The existing default
receipt-based pool behavior is unchanged; no host opts into this mode yet.

A per-pool monotonic fence check is not a global queue allocator. A native
adapter must enforce one pool per exact queue/fence owner, or allocate
monotonic fence values globally for that actual queue across every pool
and resource submission. The portable layer has no global registry, and
same-owner foreign pool tests only establish logical token isolation.

**Not a Windows runtime fix.** The native adapter must establish the truth of
these typed observations. A token, enum value, earlier fence, Present result,
logical zero balance or window closure is not GPU completion. This prerequisite
has no native queue or resource pointer. Before adopting it, the Windows host
must unify retirement/drain for every Execute path and pre-execution refusal,
ring/atlas reuse, upload staging + image descriptors, readback mapping and
staging, resize/target rebuilding, device recovery, and close/destroy. It must
reserve bounded ownership before work, retain every outstanding COM/resource
owner until actual fence completion or genuine removal, explicitly separate a
pre-Execute cancellation (no work enqueued) from an unfenced post-Execute
failure, and prevent stale input authority; a complete reviewed teardown
design with explicit transfer of unresolved owners is still required. Until
then, none of the production renderer paths may call this strict API or infer
qualification for #122/#126/#20 from its portable tests.

Portable checks on the pinned Blood v0.0.22 compiler: four strict selected
cases (exact/early/foreign retirement, unfenced/removal/recovery, bounded
scratch and foreign pool, refused close and continued exact retirement)
passed; the two existing host-independent ResourcePool and simulated Tree
lifecycle cases also passed. The previous clonable strict API was reproduced
as accepting the same exact proof and reclaiming the same logical lease in
two clones. Both compile-negative files under
`fixtures/resource-lifetime/negative/` now refuse `.clone` with `not_copyable`
(exit 2, exactly one refused and zero executed), on construction and on a
pending flight. Run by replacing the isolated stage's resource test file with
one negative file at a time (never the checkout), then checking the exact
compiler refusal. The linear wrapper is constructed already bound; there is
no public unbound strict state or legacy-to-strict conversion. The historical
#138 C decision fixture independently passed its seven groups. The initial
file-level red selection also picked the existing headless Metal availability
case, which failed; it is not a strict-resource result or physical evidence.
All subsequent commands selected only exact portable test names, never the
headless Metal case. Native Windows integration and all physical gates
remain unqualified.

## Native close/drain prerequisite (not wired)

The Win present-witness patch stages `pkg/ui/win/retirement_owner.h`, a
portable C owner tracker and caller-bounded close-slot contract. It does not
change `d3d12_win.c`, `shell_win.c`, the default path or any FFI. It extends
the earlier single-signal decision fixture to multiple submitted values and
three mock operation kinds (render, upload, readback). A tracker has one
stable embedded address per actual UiGpu/fence incarnation, a distinct
nonzero device generation/owner identity, a candidate reserved before
Execute, last successful enqueue, and independently observed completion.
The native adapter must never copy/move the tracker or reuse its identity;
self-address checks also refuse accidental copies. Only explicit pre-Execute
cancel permits abandoning a reservation. Post-Execute generic failures may
attempt one fresh same-fence rescue; double failure/wrap remains Unfenced.
A successful rescue is still pending until actual completion, and cannot
promote presentation authority. Older/foreign values or UINT64_MAX do not
retire uncertain work. No timer, unbounded wait, fabricated removal, CPU
Signal, driver reset or actual GPU call is present in this header.

Its bounded close table reserves one slot *before* admitting a native owner
(including initial dummy texture upload); no reservation means no Execute.
The reservation stores only borrowed pointer identity. Close transfers the
single actual owning pointer to the exact slot, clearing the original
storage, and marks the owner closing so no new work is admitted. Pending or
Unfenced cannot be taken for destruction. On Retired or actual Removed,
the same pointer is taken once, without creating a second COM reference;
the slot remains unavailable until the exact destructor acknowledges
completion. Close slots also refuse accidental copies. All operations need
one serialized native ownership lane and a fixed, preallocated table; this
portable helper does not allocate a global registry or prove the caller's
owning pointer actually encapsulates every required object.

Next integration must gate **all** of the following together before enabling
this contract (line numbers are staged Windows source at 0a59f2d, D3D12 SHA
8342224ed4afa5af6f2b87c1f78ac68435c84d9c88aafaaa0d74261a6d129663;
shell SHA c61cea149873e76c360333f103e815a6a9ed0665737aea4e2001bf521825b941):

- `d3d12_win.c:641–665`: typed bounded wait/drain, actual same-fence value or
  genuine removal, explicit timeout/failure; never infer proof from the
  existing void helpers or scheduler's zero pending token.
- Render `1924–1938, 2005–2011, 2081–2140`: guard ring/allocator and atlas
  reuse; reserve native record before Execute and every post-Execute path
  (including failed Present) through actual enqueue/result. Preserve dirty
  ranges if no work executed; never emit terminal resource release on
  presentation/mailbox registration alone.
- Upload `952–990, 1099, 2175–2215`: guard allocator, retain local stage and
  destination after Execute until exact proof (including dummy create failure);
  defer old image/external release and descriptor replacement, return release
  acknowledgment only after real retirement. Readback `2237–2294`: guard old
  buffer release/allocation, allocator reset, target state, copy and Map;
  retain unresolved staging and refuse CPU data until completion.
- Resize `823–824, 1159–1167`, target release `765–781`, teardown and
  recovery `993–1022, 1125–1156, 1191–1240`: all exact typed drain or real
  cancellation. Shell `1083–1087, 1895–1908, 1974–1984` must propagate failure
  and transfer the complete unresolved owner (UiGpu, necessary DComp/HWND and
  all retained locals/shared ref) into a reserved quarantine slot before any
  destructive cleanup. No fake removal or implicit unbounded storage.
- Present and authority `1473–1548, 1567–1575, 1611–1663, 1716–1726`:
  display receipt and native retirement acknowledgment must be separate, and
  an old layer/presentation loss does not cancel GPU ownership. Keep the
  exact old retirement identity; revoke affected input authority during
  ambiguity. Shell image-release `3503–3507` must not return fabricated success.
- Blood `host_win/resource_bridge.blood:326–334`: real presentation currently
  precedes logical reservation. Split prepare/arm/reserve before Execute;
  native POD owner/fence/serial acknowledgments feed the linear Blood owner
  only after trusted observation (not a linear Blood object across C ABI).
  Its legacy settle/invalidation/reclaim paths must not authorize native
  release. One Blood strict pool per corresponding native fence incarnation;
  native-only upload/readback work still belongs to C's owner/drain contract.

Run `scripts/win-retirement-owner.sh` to extract and verify the exact new
header SHA and compile its C11 mock fixture with strict warnings. Five groups
cover all three mock Execute kinds, double failure, same-fence rescue with
pending early completion, foreign same-generation fence owner, bounded close
transfer/destructor acknowledgment, pre-Execute cancel and fence wrap, close
reservation before work and attempted tracker/slot copies. The exact pinned
source accepts the full ten-patch Windows stage and unchanged renderer/shell
hashes. These are mock predicates/ownership transfers, NOT actual D3D12
callsite integration, COM destruction, real device-removal operation or
native qualification. Do not close #122/#126/#20 from this slice.

## Native D3D12 headless integration slice (source prerequisite)

The next patch routes the actual D3D12 renderer through the owner tracker,
but **only when both** `UI_WIN_TEST` and the dedicated compile-time
`UI_WIN_RETIREMENT_HEADLESS_TEST` are defined, and only for a headless
`UiGpu`. Neither production nor WinShell/Desktop opts in. No build script
enables the new macro. This stage deliberately serializes each strict
headless frame behind a complete drain, rather than changing desktop
pipelining. It has no performance or physical-presentation claim.

- `strict_observe` checks the exact same device/fence, genuine native device
  removal, and actual GetCompletedValue. `strict_wait` makes one bounded
  250ms event wait and re-observes the exact fence on every outcome; timeout,
  wake, sentinel, registration failure or previous completion alone are NOT
  retirement. `strict_signal_executed` marks one successful queue enqueue
  and may issue one fresh same-fence rescue, never CPU Signal or fake removal.
- All three actual ExecuteCommandLists callsites reserve and mark execution
  before the void call: initial/dynamic texture upload, render, readback.
  On uncertain upload the exact two local COM references move to the existing
  UiGpu, not a second owner; neither is published, reset or released.
  Uncertain readback is never mapped; the prior readback allocation is
  drained before replacement. Render ring and atlas overwrite, reset, and
  resize/texture mutation require valid proof. Pre-execution refusal does
  not commit recorded target transitions; dirty atlas rows are restored.
- Strict headless owners reserve one of 16 table slots under its lock
  before their first dummy-texture Execute. The token incorporates the
  actual device generation and a never-reused process-local owner serial.
  A failed reservation cannot issue work. Destruction transfers the actual
  UiGpu pointer (shared device/queue reference, resources, local retained
  upload pair and fence event) into the already-reserved slot. Only a fresh
  observation of Retired/Removed permits the table to take it for the
  exact destructor and acknowledge slot release. A failed transfer or
  double-signal failure never forces COM destruction. Reaping is opportunistic
  on subsequent strict create/close; no independent background drain or
  guarantee of eventual reclamation is claimed. Capacity is deliberately
  bounded, and recovery refuses replacing a fence incarnation in this
  diagnostic stage.
- Strict mode refuses armed logical frames **before Execute**; no present
  or resource-lease authority is acquired and no replacement FFI is added.
  The native image-release function still has its legacy void ABI; the
  desktop host cannot enable this path until honest release acknowledgment,
  durable retire notifications and linear Blood pre-admission are wired.
  Full WinShell / DComp / HWND owner transfer and desktop close/recovery
  remain separate blockers. The old scheduler pending-fence API is not a
  strict retirement witness; it cannot enter the new authority contract.

Evidence: exact original pre-witness D3D12 source SHA
`83ce25557c7a4b4a2590a6b52ecb59bbb05b8ba9486ab371d2bb17f871c5a036`
was recovered and verified against the pin. The full replacement witness
patch applied cleanly, and all three resulting file hashes matched the
manifest. The five existing pure C owner tests passed again. Static source
inspection found three actual Execute sites, one each with the exact
Upload/Render/Readback guard and typed enqueue/result path. This is **not**
a native runtime fault-injection, SDK compile or display/close qualification.
No physical launch, device or driver changes, or production activation
occurred.

Remaining order: independent source review; actual Windows compile of both
normal and headless-test variants; deterministic injected HRESULT and
completion sequences through actual C callsites, including creation failure,
timeout, double signal failure, exact removal, quarantine-cap exhaustion
and cleanup. Then integrate the full shell ownership transfer, release and
retirement acknowledgments, input gating, and Blood owner pre-admission
before considering any production opt-in. #122, #126 and #20 stay open.

## Actual-callsite fault fixture (compile/source stage only)

The next narrow test seam adds a third macro,
`UI_WIN_RETIREMENT_FAULT_TEST`, requiring both prior diagnostic macros.
It is absent from all stock/desktop builds and even the normal strict
headless test build. It is deliberately a denial-of-evidence seam:
the white-box fixture arms one exact work kind, then skips **one** native
Queue::Signal call (returns E_FAIL locally), lets the real queue perform
its bounded same-fence rescue Signal, and withholds completion observation
until released. No success/rescue/completion value or actual-removal
HRESULT is injected. The bounded deterministic wait branch represents a
timeout/refusal; it does not claim the native event itself timed out.
Genuine native removal is checked before the hold and is not masked.
No fake GPU error, forced removal, CPU fence Signal, driver change, or
GPU-backed double-fault injection is used.

`fixtures/win-host/retirement_native_fault_test.c` includes the actual staged
`d3d12_win.c` as one translation unit, so no public test FFI or second
native owner is introduced. These three scenarios are intentionally small:

1. Render: actual submitted command list, omitted first Signal, actual
   rescue; verify exact ring fence and counters, no further work or resize
   on pending evidence. Release the hold, observe the real fence, read.
2. Readback: same actual rescue, no bytes changed in a sentinel-filled
   CPU destination; pending resize preserves readback allocation and
   candidate count. Only real same-fence completion permits subsequent
   mapping/readback.
3. Existing-image replacement upload + close: withhold completion and
   verify both retained new upload references, old image and no release
   while held. Close moves the **same** owner to its pre-reserved table slot.
   A same-device peer has a distinct fence token, and its completion does
   not advance the held owner. Release the hold, wait for the actual old
   owner's fence, reap; require every close slot free.

The fixture does not run a real double Signal failure: without a genuine
removal that would intentionally leave GPU work unfenced and quarantined.
The existing portable five-group owner fixture covers no-reuse/no-release
on two failures, old/foreign/sentinel values, removal proof predicate,
and bounded close-table exhaustion. No claim of real native double-fault
cleanup follows from that portable coverage.

For a future **compile-only** Windows check, after exact pinned staging,
compile the fixture as an object, not another copy of d3d12_win.c:

```text
clang.exe -std=c23 -O1 -Wall -Wextra -Wshadow -Werror -Wstrict-prototypes --target=x86_64-pc-windows-msvc -DUI_WIN_TEST -DUI_WIN_RETIREMENT_HEADLESS_TEST -DUI_WIN_RETIREMENT_FAULT_TEST -Ipkg/ui -Ipkg/ui/win -Ipkg/ui/mac -c fixtures/win-host/retirement_native_fault_test.c -o retirement_fault_test.obj
```

The source fixture uses only 17×13 headless WARP textures and explicitly
checks WARP identity, no HWND or app/device data. Native execution is a
separate, owner-approved, bounded operation; this change does **not** run
it. Any unexpected rescue failure or remaining close slot is a NO-GO,
not a reason to force cleanup, repeat or promote desktop routing.

## Strict image release ACK (separate desktop prerequisite)

This child slice replaces early logical reclaim with exact release
acknowledgment; it does not enable the desktop strict renderer.

- The pinned portable lease tracker adds `peek_reclaimable` and
  `reclaim_exact`, preserving the original single-scan binding order for
  the legacy `reclaim`. The additive portable patch rides the existing
  universally staged composite manifest, avoiding divergent platform
  staging. Peeking does not remove a binding or change allocation stats.
- Strict `NativeResourcePool.acquire` now requires a trusted native image
  key (exact owner, device generation, image slot, monotonically increasing
  slot incarnation). It reserves the logical binding until the matching
  native release ACK. A retired slot cannot be rebound even when no GPU
  flight remains. Strict replacement is allocate/claim a new slot, then
  retire the old one. The unreleased diagnostic wrapper no longer exposes
  consuming legacy reclaim or same-slot replacement. Recovery to a new
  owner requires all exact old-owner resource ACKs; actual removal alone
  is not an acknowledged COM release. All ordinary `ResourcePool` APIs
  retain the legacy route.
- The existing native D3D12 image slot gains one immutable incarnation and
  a claimed bit. The owner issues the ID on successful upload/claim.
  Claimed texture cannot be replaced or freed by the legacy raw slot path.
  `ui_gpu_native_image_release` returns typed Unsupported, Pending, Stale,
  Released or AlreadyReleased; it checks the exact owner/device/slot/token,
  refuses any unresolved drain, releases the actual COM reference only on
  proven same-owner queue completion or actual removal, and stores the
  last released token for idempotent retries while the slot is empty. New
  upload clears the last release token and assigns a new incarnation,
  so an old ACK request cannot release the replacement.
- The additive Windows-only receipt service carries four scalar identity
  fields and a typed native release status, not raw pointers. The owner
  thread calls the exact C release. `WinSession.release_native_image`
  acknowledges the current strict logical ticket only on Released or
  AlreadyReleased. Pending/Unsupported/Stale and duplicate/foreign logical
  tickets do not remove the reservation or alter its counters. The new
  claim/ACK route remains unsupported on normal desktop builds.
- The native renderer is still headless diagnostic only. The next native
  shell custody slice must bind the complete owner graph (including
  partial creation, DComp, HWND, STA lifetime, native images, pending
  uploads), and frame admission must reserve the logical/native flight
  before Execute. The strict adapter must pre-reserve logical allocation
  capacity **before** native image upload and claim a successful upload
  immediately, in native allocation order, to avoid an orphan claimed
  slot on logical rejection. This release slice does not pretend that
  allocation/close/flight handshake is already finished.

Tests: targeted portable strict release refusal/duplicate/foreign identity,
binding-order and old resource/Tree regressions; linear clone refusal before
and after pending. New `fixtures/win-host/retirement_native_release_test.c`
is a white-box strict headless WARP source fixture. It will test a claimed
slot against legacy bypass, exact pending native release during a real
rescue with withheld completion, actual native release/duplicate ACK, and
stale old incarnation after rebind. It requires the three diagnostic macros
and includes the actual staged D3D12 source exactly once. No runtime
execution or production opt-in is included in this child; SDK compilation
and the separately approved bounded owned test remain future gates.

Final portable source checks for this slice: eight individually selected
tests passed (five strict including release refusal/duplicate/stale/capacity,
two ordinary resource/Tree regressions, one exact binding ordering test).
The before-bind and pending-flight clone-negative tests each refused
`not_copyable` (picked 1, executed 0, refused 1, exit 2).
`blood check host_win` passed with the actual updated Windows service ABI
in a Windows-only source workspace. No native tests were selected or run.
The final exact portable test log SHA-256 is
`4f721b7bd4754d326b464f08f44a33b8716bc1d43b0bfb283aebfe488fdda243`;
the host check log SHA-256 is
`6df7c4d4ff013dba756ec601a2aac50f7db529170292416bc0225f84d008ad90`.
The new plan hunk applied to byte-identical pinned source and all changed
Windows witness/input-authority pre/post manifest entries verified. The
five existing portable C retirement groups passed. The new actual native
release fixture remains uncompiled and unrun; none of these results is a
native runtime or desktop activation claim.

## Whole WinShell custody (four-macro source prototype)

This slice extends actual native ownership to an explicitly requested,
hidden WARP-only **diagnostic shell**, without changing the default
WindowHost route. The fourth flag `UI_WIN_RETIREMENT_SHELL_TEST` requires
the existing strict headless/test flags. Only the private
`ui_win_test_retirement_shell_open` selects a strict HWND or DComp shell;
ordinary `blood_ui_open` still uses the stock renderer/close behavior.
No build or release script activates this request.

- The root acquires a duplicate handle to its own original STA thread and
  verifies live handle plus thread ID before native custody and finalization.
  This is stronger than a reusable thread ID alone. Exact HWND property marks
  the owned window; close/reaper must not destroy a recycled foreign HWND.
  WARP and hidden mode are enforced by the private fixture request.
- Creation assigns HWND and DComp target/visual/device to the root before
  the actual GPU constructor starts, and attaches the actual `UiGpu` to
  that root before any possible initial upload Execute. A strict native
  close slot reserves the root (not a duplicate GPU/COM reference). Typed
  creation returns Ready, Failed (before admission), or OwnedFailure
  with the actual partial owner when any admitted initialization fails.
  No fallback or early DComp/HWND destruction is permitted after this
  ownership boundary; the outer root close must take custody of partial
  creation, including the local retained upload pair. Native readiness
  prevents reentrant resize/render against partially initialized targets.
- Existing host-table close drains borrowers on the closer/owner thread.
  Strict root teardown revokes input, hides the exact retained HWND,
  unregisters owned hotkeys, cancels owned IME, detaches UIA, and transfers
  the complete original WinShell to its pre-reserved native close slot.
  No DComp/HWND/GPU/STA final destruction occurs under Pending/Unfenced.
  A reaper on the same live STA observes the exact native fence/removal,
  takes the root once, and calls the root finalizer only on proven
  retirement. If exact HWND destruction fails before GPU release, the
  same root and tracker return to the same slot; capacity stays occupied,
  no duplicate owner or false destructor acknowledgment. Proven close
  destroys the exact HWND, releases DComp, then frees already-retired
  GPU, wake/owner-thread handles and the owned COM initialization.
- Reaping is opportunistic and owner-thread-affine: owner open/poll,
  an exact marked private HWND wake (one per deferred close), and explicit
  test status poll. No cross-thread COM teardown, unbounded poll/timer,
  forced RemoveDevice or background global drain. A thread that exits with
  unknown retirement cannot be safely reclaimed by a different STA; the
  bounded reservation remains. This prototype deliberately does not
  claim autonomous eventual close or a production multi-owner async ACK.
- The private fixture has one outstanding exact close ticket per owner
  lane and reports Rejected/Deferred/Retired. GPU-backed close is acknowledged
  only when the previously admitted exact close key is absent from the table
  after destructor return and slot finish; a reentrant observation during
  COM teardown still sees RELEASING. No-GPU close acknowledges only after
  the tail returns. Ordinary host close ABI stays unchanged.
  Strict resize refuses DComp sync when native resize fails, and the
  diagnostic route refuses logical armed receipts, synthetic device-loss
  and input authority promotion; no real application interaction is
  authorized by a test handle.

`fixtures/win-host/retirement_native_shell_test.c` is source-only. Future
compile/link with all four macros uses actual D3D12, text, shell and UIA
sources. Its intended separately approved **hidden window** test: initial
dummy upload omits first Signal locally, actual rescue runs, withheld
completion leaves a whole HWND root and then a DComp root retained,
including upload pair, exact original STA and marked HWND; WARP identity
must be confirmed. Releasing only the evidence hold permits actual
native proof and finalization. A third healthy shell closes normally with
exact typed acknowledgment. DComp absence is a NO-GO for that lane, not
a fallback success. This is a source prototype and must pass independent
review and SDK compile before any native window is launched.

Portable close restore regression: old header compilation refused the new
restore call (exit 1; log SHA-256
`64129d9a3eea19707e012e9429b0eb89257e85b33eaf747a7acc616f2a538703`).
Six groups then passed with strict C11 warnings, including wrong owner/key,
copied tracker, duplicate restore, no capacity release on failed finalizer,
and exact retry/destructor acknowledgment (log SHA-256
`f52c7167cdb1429ebb6bcd86829e0e2ab20b75a483a6e3b138ee727c9d1ff3da`).
All five witness and six input-authority manifest entries re-verified on
the exact pinned stage. The ACK-order correction additionally verifies
RELEASING remains unacknowledged, rejects an independently initialized
replacement tracker with the same key, and accepts exact absence only
after finish. All six groups pass (log SHA-256
`9ee4fc02a1818030d02e6e381908d9382c102b3dc00af31855ac1bea36b43919`).

Remaining production blockers: durable owner-thread close ACK that
survives normal app-loop/STA shutdown, event-driven pending reaping
without relying on opportunistic test poll, stricter native backing/resize
ack, and exact logical allocation/flight pre-admission plus separate
retirement observation before enabling desktop. No native SDK compile or
execution occurred for this child. Actual interactive/physical/long
qualification remains a separate gate.

## One no-image diagnostic frame admission

This child advances the actual strict shell renderer, not the stock Blood
window, display, or input route. A caller first reserves one sticky native
mailbox record (owner/device, host, layer, window/stamp, native-issued serial).
Only after the corresponding logical reservation succeeds may the trusted
adapter arm that exact key. A C-only test entry submits a quad/clear-only
offscreen packet to the existing D3D12 renderer, with no images. The legacy
unkeyed renderer cannot submit a strict shell frame. Native state becomes
Executed immediately before the actual ExecuteCommandLists; early returns
before that point yield NotExecuted, never a display receipt. After Execute,
only actual successful Signal (including rescue), exact fence completion, or
real device removal supplies evidence. Unfenced cannot retire on a later
apparent completion. Poll is nonconsuming; terminal ACK must match the whole
key, state, and fence, and cannot be repeated. An outstanding slot refuses
another reservation and private shell close, even after GPU retirement until
the exact logical consumer acknowledges. Strict shell image/external uploads
are unsupported, while earlier headless diagnostic and ordinary host paths
are unchanged. No framebuffer presentation or input promotion occurs here.

The portable NativeResourcePool accepts exact trusted NotExecuted evidence
only for a Reserved flight. Pending or Unfenced refuse it. It does not infer
a cancellation from Dropped, Unknown, a zero duration, or a display receipt.
The precise next step is a separate linear Blood bridge: reserve native
serial after preparing the Tree stamp but before Window.flush, reserve the
logical flight, arm with the exact key, submit one explicitly keyed packet,
then poll/settle/ACK in order. The current Window.flush ABI is unkeyed, and
the strict shell constructor is a private C fixture, so this child does not
claim end-to-end Blood/native admission. No generic WinResourceBridge
change yet: its existing step_and_present_with flushes before reserving
leases and its poll path uses display outcomes as completion. The strict
bridge must not route through it. Image allocation pre-admission and exact
packet incarnation coverage follow separately.

Source-only private fixture retirement_native_frame_test.c covers cancellation,
stale peer key, close gating and exact actual clear-only retirement, to be
compiled and run only in a separately approved hidden owned window. No SDK
compile or native run occurred for this child. Portable exact C mailbox test
passed (SHA-256 167821febfa6abc578eb140a1407821972d31313df7b79d9c38f30a3ebc316df);
existing six owner checks remained green. The individually selected Blood
NotExecuted test passed 1/1 (SHA-256
5a936ed1cb1c3225467947d2fd901078a0089449ce6264eddfd80c35dc3f0ec6).
All six witness and six input-authority post hashes and pre hashes verified.

Stock close on a strict private handle always refuses before host-table
consumption, including on its original STA, with the existing non-consuming
refusal code and ERROR_ACCESS_DENIED. The typed diagnostic close is the sole
admitted close route. The source-only native regression verifies this
before reservation, during Reserved, after exact terminal evidence but
before its ACK, and after ACK; the exact host/key remains usable. The
optional pinned shell source guard verifies this ordering (log SHA-256
ae8e7b4a53ddc621604621c94357b7ecfbf26b909fd4dd5b77410984c0fae35d).
