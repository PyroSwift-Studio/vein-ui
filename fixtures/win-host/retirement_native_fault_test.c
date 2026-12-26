/* White-box fixture: include actual pinned D3D12 source in exactly one TU.
 * Compile only under the three diagnostic flags; do not link a second copy.
 * Execution requires separate approval on an isolated WARP headless owner.
 * Withheld evidence and skipped first Signal never forge retirement/removal. */
#if !defined(UI_WIN_TEST) || !defined(UI_WIN_RETIREMENT_HEADLESS_TEST) || !defined(UI_WIN_RETIREMENT_FAULT_TEST)
#error retirement_native_fault_test requires all three diagnostic macros
#endif
#include "d3d12_win.c"
#include <objbase.h>

#define CHECK(test) do { if (!(test)) { fprintf(stderr,"FAIL line %d\n",__LINE__); goto cleanup; } } while (0)

typedef struct {
    uint64_t candidate, executed, skipped, real;
} Counts;

static Counts counts(const UiGpu *g) {
    return (Counts){g->retirement.candidate,g->fault_executions,g->fault_signals_skipped,g->fault_real_signals};
}
static bool arm(UiGpu *g, UiWinWorkKind kind) {
    if (!strict_active(g) || g->fault_armed || g->fault_hold_completion ||
        !strict_drain(g,false)) return false;
    g->fault_armed=true;
    g->fault_kind=kind;
    return true;
}
static bool held(const UiGpu *g, UiWinWorkKind kind, Counts old) {
    return !g->fault_armed && !g->fault_skip_first_signal && g->fault_hold_completion &&
        g->retirement.kind==kind && g->retirement.rescue_used &&
        ui_win_retire_status(&g->retirement)==UI_WIN_RETIRE_PENDING &&
        g->retirement.candidate==old.candidate+2u &&
        g->retirement.last_queued==g->retirement.candidate &&
        g->retirement.completed<g->retirement.last_queued &&
        g->fence_next==g->retirement.last_queued &&
        g->fault_executions==old.executed+1u &&
        g->fault_signals_skipped==old.skipped+1u &&
        g->fault_real_signals==old.real+1u;
}
static bool unchanged(const UiGpu *g, Counts old) {
    Counts now=counts(g);
    return now.candidate==old.candidate && now.executed==old.executed &&
        now.skipped==old.skipped && now.real==old.real;
}
static bool clear_hold(UiGpu *g) {
    /* Goes back to real, same-fence GetCompletedValue, never changes tracker. */
    g->fault_hold_completion=false;
    return strict_drain(g,false);
}
static bool all_bytes(const uint8_t *p,size_t n,uint8_t value) {
    for(size_t i=0;i<n;i++) if(p[i]!=value) return false;
    return true;
}
static bool warp_owner(UiGpu *g) {
    UiWinAdapterInfo info={0};
    return g && ui_gpu_adapter_info(g,&info,NULL,0uLL) && info.is_warp==1u;
}

int main(void) {
    /* Only the fixture's local process env may be set by its eventual runner.
     * No driver fault or actual remove-device call is made. */
    enum { W=17,H=13,PIXELS=W*H*4 };
    UiWinSurface surf={.kind=UI_WIN_SURFACE_HEADLESS,.hwnd=NULL,.prefer_warp=true};
    UiGpu *g=NULL,*peer=NULL;
    UiWinCloseSlot *detached=NULL;
    UiWinRetireKey detached_key={0};
    uint8_t pixels[PIXELS],rgba[16]={255,0,0,255,0,255,0,255,0,0,255,255,255,255,255,255};
    int rc=1;
    HRESULT co=CoInitializeEx(NULL,COINIT_MULTITHREADED);
    if(FAILED(co)) return 1;
    g=ui_gpu_create(&surf,W,H,1.0f);
    CHECK(warp_owner(g));
    CHECK(strict_drain(g,false));
    uint32_t image=ui_gpu_upload_image(g,0u,rgba,sizeof(rgba),2u,2u);
    CHECK(image!=0u);

    /* 1. Actual render: first Signal omitted, real rescue enqueued, withheld
     * completion prevents resize and new work; exact ring last-use retained. */
    QuadInst quad={0};
    quad.rect=(blood_f32x4){0,0,W,H};
    quad.fill=ui_f16x4(1.0f,0.0f,0.0f,1.0f);
    Counts before=counts(g);
    uint32_t ri=g->ring_ix;
    CHECK(arm(g,UI_WIN_WORK_RENDER));
    CHECK(ui_gpu_render(g,&quad,1u,NULL,0u,NULL,0u,NULL,0u,NULL,0u,NULL,0u,NULL,0u,0.0f,0uLL)==0uLL);
    CHECK(held(g,UI_WIN_WORK_RENDER,before));
    CHECK(g->ring_fence[ri]==g->retirement.last_queued);
    Counts pending=counts(g);
    CHECK(!ui_gpu_resize(g,W+1u,H+1u,1.0f));
    CHECK(g->px_w==W && g->px_h==H && unchanged(g,pending));
    CHECK(clear_hold(g));
    CHECK(ui_gpu_read_pixels(g,pixels,sizeof(pixels))==sizeof(pixels));
    puts("ACTUAL_RENDER_RESCUE_AND_GATED_RESIZE_OK");

    /* 2. Actual readback: Map/copy never reached under held completion;
     * original bytes remain untouched, then genuine fence permits read. */
    memset(pixels,0x7b,sizeof(pixels));
    before=counts(g);
    CHECK(arm(g,UI_WIN_WORK_READBACK));
    CHECK(ui_gpu_read_pixels(g,pixels,sizeof(pixels))==0uLL);
    CHECK(held(g,UI_WIN_WORK_READBACK,before));
    CHECK(all_bytes(pixels,sizeof(pixels),0x7b));
    ID3D12Resource *readback=g->readback_buf;
    CHECK(readback!=NULL);
    pending=counts(g);
    CHECK(!ui_gpu_resize(g,W+1u,H+1u,1.0f));
    CHECK(g->readback_buf==readback && unchanged(g,pending));
    CHECK(clear_hold(g));
    CHECK(ui_gpu_read_pixels(g,pixels,sizeof(pixels))==sizeof(pixels));
    CHECK(!all_bytes(pixels,sizeof(pixels),0x7b));
    puts("ACTUAL_READBACK_GATE_NO_CPU_BYTES_OK");

    /* 3. Actual replacement upload: neither local reference nor old image
     * is released, no descriptor replacement before proof. Close hands the
     * original owner and both references to its exact pre-reserved slot. */
    ID3D12Resource *old_image=g->images[image-1u].tex;
    CHECK(old_image!=NULL);
    before=counts(g);
    CHECK(arm(g,UI_WIN_WORK_UPLOAD));
    CHECK(ui_gpu_upload_image(g,image,rgba,sizeof(rgba),2u,2u)==0u);
    CHECK(held(g,UI_WIN_WORK_UPLOAD,before));
    CHECK(g->images[image-1u].tex==old_image);
    CHECK(g->retirement_upload_stage && g->retirement_upload_tex);
    pending=counts(g);
    ui_gpu_release_image(g,image);
    CHECK(g->images[image-1u].tex==old_image && unchanged(g,pending));

    detached=g->retirement_slot;detached_key=g->retirement.key;
    CHECK(detached && detached->phase==UI_WIN_CLOSE_RESERVED);
    UiGpu *identity=g;
    ui_gpu_destroy(g);g=NULL;
    CHECK(detached->phase==UI_WIN_CLOSE_OWNED && detached->payload==identity);
    UiGpu *held_owner=detached->payload;
    CHECK(held_owner->retirement_upload_stage && held_owner->retirement_upload_tex);
    CHECK(held_owner->images[image-1u].tex==old_image);
    CHECK(ui_win_retire_key_eq(detached_key,held_owner->retirement.key));

    /* Peer uses same adapter/device where shared generation is stable, but
     * a unique fence owner. Its completion must not release the held owner. */
    peer=ui_gpu_create(&surf,W,H,1.0f);
    CHECK(warp_owner(peer));
    CHECK(peer->retirement.key.device==detached_key.device);
    CHECK(!ui_win_retire_key_eq(peer->retirement.key,detached_key));
    CHECK(strict_drain(peer,false));
    CHECK(detached->phase==UI_WIN_CLOSE_OWNED && detached->payload==identity);

    /* Test removes only denial-of-evidence. Exact real same-fence completion
     * is still necessary before reaper may take and destroy the owner. */
    held_owner->fault_hold_completion=false;
    CHECK(strict_wait(held_owner,held_owner->retirement.last_queued)==UI_WIN_RETIRE_RETIRED);
    strict_reap_closed();
    CHECK(detached->phase==UI_WIN_CLOSE_FREE);
    detached=NULL;
    puts("ACTUAL_UPLOAD_CLOSE_CUSTODY_PEER_ISOLATION_OK");

    ui_gpu_destroy(peer);peer=NULL;
    for(size_t i=0;i<STRICT_CLOSE_CAP;i++) CHECK(strict_close_slots[i].phase==UI_WIN_CLOSE_FREE);
    rc=0;
cleanup:
    /* On failure, remove only fixture evidence holds; destruction remains
     * gated on actual proof. Never force removal or claim unknown cleanup. */
    if(g) { g->fault_hold_completion=false; ui_gpu_destroy(g); }
    if(peer) { peer->fault_hold_completion=false; ui_gpu_destroy(peer); }
    if(detached && detached->phase==UI_WIN_CLOSE_OWNED &&
       ui_win_retire_key_eq(detached->key,detached_key)) {
        UiGpu *owner=detached->payload;
        owner->fault_hold_completion=false;
        (void)strict_wait(owner,owner->retirement.last_queued);
    }
    strict_reap_closed();
    unsigned remaining=0;
    for(size_t i=0;i<STRICT_CLOSE_CAP;i++) if(strict_close_slots[i].phase!=UI_WIN_CLOSE_FREE) remaining++;
    printf("CLOSE_SLOTS_REMAINING=%u\n",remaining);
    CoUninitialize();
    return remaining ? 1 : rc;
}
