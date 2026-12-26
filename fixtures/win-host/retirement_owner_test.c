#include "retirement_owner.h"
#include <assert.h>
#include <stdio.h>

typedef struct MockGpu {
    UiWinRetirement retirement;
    unsigned execute_calls, reset_calls, map_calls, destroy_calls;
} MockGpu;

static void init(MockGpu *gpu, UiWinRetireKey key) {
    *gpu=(MockGpu){0};
    assert(ui_win_retire_init(&gpu->retirement,key));
}
static void start(MockGpu *gpu, UiWinRetireKey key, UiWinWorkKind kind, uint64_t prior) {
    assert(ui_win_retire_can_reuse(&gpu->retirement,key,prior));
    assert(ui_win_retire_reserve(&gpu->retirement,key,kind));
    gpu->reset_calls++;
    assert(ui_win_retire_executing(&gpu->retirement,key,gpu->retirement.candidate));
    gpu->execute_calls++;
}
static void signal_ok(MockGpu *gpu, UiWinRetireKey key) {
    assert(ui_win_retire_signal_result(&gpu->retirement,key,gpu->retirement.candidate,true));
}
static void signal_fail(MockGpu *gpu, UiWinRetireKey key) {
    assert(ui_win_retire_signal_result(&gpu->retirement,key,gpu->retirement.candidate,false));
}
static void try_map(MockGpu *gpu, UiWinRetireKey key, uint64_t fence) {
    if (ui_win_retire_can_reuse(&gpu->retirement,key,fence)) gpu->map_calls++;
}
static void destroy(UiWinCloseSlot *slot, UiWinRetireKey key, MockGpu *expected) {
    void *owned=ui_win_close_take_ready(slot,key);
    assert(owned==expected);
    expected->destroy_calls++;
    assert(ui_win_close_take_ready(slot,key)==NULL);
    assert(ui_win_close_finish(slot,key));
    assert(!ui_win_close_finish(slot,key));
}

static void three_paths_double_failure(void) {
    const UiWinWorkKind kinds[]={UI_WIN_WORK_RENDER,UI_WIN_WORK_UPLOAD,UI_WIN_WORK_READBACK};
    for(unsigned i=0;i<3;i++) {
        UiWinRetireKey key={1u,10u+i};MockGpu gpu;init(&gpu,key);
        UiWinCloseSlot slots[1]={0};void *owner=&gpu;
        UiWinCloseSlot *slot=ui_win_close_reserve(slots,1,key,&gpu.retirement,owner);
        assert(slot);
        start(&gpu,key,UI_WIN_WORK_RENDER,0);signal_ok(&gpu,key);
        assert(ui_win_retire_observe_completed(&gpu.retirement,key,1));
        start(&gpu,key,kinds[i],1);signal_fail(&gpu,key);signal_fail(&gpu,key);
        assert(gpu.retirement.last_queued==1 && gpu.retirement.candidate==3);
        assert(ui_win_retire_status(&gpu.retirement)==UI_WIN_RETIRE_UNFENCED);
        assert(!ui_win_retire_can_reuse(&gpu.retirement,key,0));
        assert(!ui_win_retire_reserve(&gpu.retirement,key,UI_WIN_WORK_RENDER));
        assert(!ui_win_retire_observe_completed(&gpu.retirement,key,3));
        assert(!ui_win_retire_observe_completed(&gpu.retirement,key,UINT64_MAX));
        try_map(&gpu,key,1);assert(gpu.map_calls==0 && gpu.reset_calls==2);
        assert(ui_win_close_transfer(slot,key,&gpu.retirement,&owner));
        assert(!owner && ui_win_close_take_ready(slot,key)==NULL && gpu.destroy_calls==0);
        assert(!ui_win_close_finish(slot,key));
        assert(!ui_win_retire_removed(&gpu.retirement,(UiWinRetireKey){1,key.owner+100}));
        assert(ui_win_retire_removed(&gpu.retirement,key));
        assert(ui_win_retire_status(&gpu.retirement)==UI_WIN_RETIRE_REMOVED);
        destroy(slot,key,&gpu);assert(gpu.destroy_calls==1);
    }
    puts("THREE_EXECUTE_PATHS_DOUBLE_SIGNAL_FAILURE_QUARANTINE_OK");
}
static void rescue_pending_and_close(void) {
    UiWinRetireKey key={2,20};MockGpu gpu;init(&gpu,key);void *owner=&gpu;
    UiWinCloseSlot slots[1]={0};UiWinCloseSlot *slot=ui_win_close_reserve(slots,1,key,&gpu.retirement,owner);
    assert(slot);
    start(&gpu,key,UI_WIN_WORK_UPLOAD,0);signal_fail(&gpu,key);signal_ok(&gpu,key);
    assert(gpu.retirement.last_queued==2 && gpu.retirement.rescue_used && ui_win_retire_status(&gpu.retirement)==UI_WIN_RETIRE_PENDING);
    try_map(&gpu,key,2);assert(gpu.map_calls==0);
    assert(ui_win_retire_observe_completed(&gpu.retirement,key,1));
    try_map(&gpu,key,2);assert(gpu.map_calls==0);
    assert(ui_win_close_transfer(slot,key,&gpu.retirement,&owner));
    assert(!owner && ui_win_close_take_ready(slot,key)==NULL);
    assert(!ui_win_retire_reserve(&gpu.retirement,key,UI_WIN_WORK_READBACK));
    assert(ui_win_retire_observe_completed(&gpu.retirement,key,2));
    assert(ui_win_retire_status(&gpu.retirement)==UI_WIN_RETIRE_RETIRED);
    destroy(slot,key,&gpu);
    puts("SAME_QUEUE_RESCUE_PENDING_UNTIL_ACTUAL_COMPLETION_OK");
}
static void independent_window_fences(void) {
    UiWinRetireKey akey={5,41}, bkey={5,42}, ckey={5,43};MockGpu a,b,c;
    init(&a,akey);init(&b,bkey);init(&c,ckey);
    UiWinCloseSlot slots[2]={0};void *ap=&a,*bp=&b;
    UiWinCloseSlot *as=ui_win_close_reserve(slots,2,akey,&a.retirement,ap);
    UiWinCloseSlot *bs=ui_win_close_reserve(slots,2,bkey,&b.retirement,bp);
    assert(as && bs && as!=bs);
    assert(!ui_win_close_reserve(slots,2,ckey,&c.retirement,&c));
    assert(!ui_win_close_reserve(slots,2,akey,&a.retirement,ap));
    start(&a,akey,UI_WIN_WORK_RENDER,0);signal_ok(&a,akey);
    start(&b,bkey,UI_WIN_WORK_READBACK,0);signal_ok(&b,bkey);
    assert(!ui_win_retire_observe_completed(&a.retirement,bkey,1));
    assert(!ui_win_close_transfer(as,akey,&b.retirement,&bp) && bp==&b);
    assert(!ui_win_close_transfer(as,bkey,&a.retirement,&ap) && ap==&a);
    assert(ui_win_retire_observe_completed(&b.retirement,bkey,1));
    assert(ui_win_retire_status(&b.retirement)==UI_WIN_RETIRE_RETIRED);
    assert(ui_win_retire_status(&a.retirement)==UI_WIN_RETIRE_PENDING);
    assert(ui_win_close_transfer(bs,bkey,&b.retirement,&bp));
    assert(ui_win_close_take_ready(bs,bkey)==&b);
    assert(!ui_win_close_reserve(slots,2,ckey,&c.retirement,&c));
    assert(ui_win_close_finish(bs,bkey));
    UiWinCloseSlot *cs=ui_win_close_reserve(slots,2,ckey,&c.retirement,&c);
    assert(cs);
    void *cp=&c;
    assert(ui_win_close_transfer(cs,ckey,&c.retirement,&cp));destroy(cs,ckey,&c);
    assert(ui_win_close_transfer(as,akey,&a.retirement,&ap));
    assert(ui_win_close_take_ready(as,akey)==NULL);
    assert(ui_win_retire_observe_completed(&a.retirement,akey,1));destroy(as,akey,&a);
    puts("SAME_DEVICE_DISTINCT_FENCE_OWNER_AND_BOUNDED_CLOSE_TRANSFER_OK");
}
static void pre_execute_cancel_pipeline_and_wrap(void) {
    UiWinRetireKey key={1,1};MockGpu gpu;init(&gpu,key);
    UiWinCloseSlot slots[1]={0};void *owner=&gpu;
    assert(ui_win_close_reserve(slots,1,key,&gpu.retirement,owner));
    assert(ui_win_retire_reserve(&gpu.retirement,key,UI_WIN_WORK_RENDER));
    assert(!ui_win_retire_can_reuse(&gpu.retirement,key,0));
    assert(ui_win_retire_cancel(&gpu.retirement,key,1));
    assert(gpu.execute_calls==0 && gpu.retirement.last_queued==0);
    start(&gpu,key,UI_WIN_WORK_RENDER,0);assert(gpu.retirement.candidate==2);
    assert(!ui_win_retire_cancel(&gpu.retirement,key,2));signal_ok(&gpu,key);
    start(&gpu,key,UI_WIN_WORK_READBACK,0);signal_ok(&gpu,key);
    assert(ui_win_retire_observe_completed(&gpu.retirement,key,2));
    assert(ui_win_retire_can_reuse(&gpu.retirement,key,2));
    assert(!ui_win_retire_can_reuse(&gpu.retirement,key,3));
    assert(ui_win_retire_status(&gpu.retirement)==UI_WIN_RETIRE_PENDING);
    assert(ui_win_retire_observe_completed(&gpu.retirement,key,3));
    assert(ui_win_retire_status(&gpu.retirement)==UI_WIN_RETIRE_RETIRED);
    gpu.retirement.candidate=UINT64_MAX-2;
    start(&gpu,key,UI_WIN_WORK_RENDER,3);signal_fail(&gpu,key);
    assert(gpu.retirement.candidate==UINT64_MAX-1);
    assert(ui_win_retire_status(&gpu.retirement)==UI_WIN_RETIRE_UNFENCED);
    assert(!ui_win_retire_reserve(&gpu.retirement,key,UI_WIN_WORK_RENDER));
    assert(ui_win_close_transfer(slots,key,&gpu.retirement,&owner));
    assert(ui_win_close_take_ready(slots,key)==NULL);
    assert(ui_win_retire_removed(&gpu.retirement,key));destroy(slots,key,&gpu);
    puts("PRE_EXECUTE_CANCEL_PIPELINE_AND_RESERVED_SENTINEL_OK");
}
static void close_is_reserved_before_work_and_copy_rejected(void) {
    UiWinRetireKey key={7,9};MockGpu gpu;init(&gpu,key);void *owner=&gpu;
    assert(!ui_win_retire_reserve(&gpu.retirement,key,UI_WIN_WORK_RENDER));
    UiWinCloseSlot slots[1]={0};UiWinCloseSlot *slot=ui_win_close_reserve(slots,1,key,&gpu.retirement,owner);
    assert(slot);
    UiWinRetirement copied=gpu.retirement;
    assert(!ui_win_retire_reserve(&copied,key,UI_WIN_WORK_RENDER));
    assert(!ui_win_close_transfer(slot,key,&copied,&owner) && owner==&gpu);
    start(&gpu,key,UI_WIN_WORK_RENDER,0);
    assert(ui_win_close_transfer(slot,key,&gpu.retirement,&owner));
    assert(ui_win_close_take_ready(slot,key)==NULL);
    assert(!ui_win_retire_cancel(&gpu.retirement,key,gpu.retirement.candidate));
    signal_ok(&gpu,key);
    assert(ui_win_close_take_ready(slot,key)==NULL);
    assert(ui_win_retire_observe_completed(&gpu.retirement,key,1));
    UiWinCloseSlot copied_slot=*slot;
    assert(ui_win_close_take_ready(&copied_slot,key)==NULL);
    destroy(slot,key,&gpu);
    puts("PRE_RESERVED_CLOSE_AND_NONCOPYABLE_TRACKER_OK");
}
static void finalizer_refusal_restores_same_owner(void) {
    UiWinRetireKey key={8,11}, foreign={8,12};MockGpu gpu,other;
    init(&gpu,key);init(&other,foreign);
    UiWinCloseSlot slots[1]={0};void *owner=&gpu;
    UiWinCloseSlot *slot=ui_win_close_reserve(slots,1,key,&gpu.retirement,owner);
    assert(slot);
    assert(!ui_win_close_key_absent(slots,1,key));
    start(&gpu,key,UI_WIN_WORK_UPLOAD,0);signal_ok(&gpu,key);
    assert(ui_win_retire_observe_completed(&gpu.retirement,key,1));
    assert(ui_win_close_transfer(slot,key,&gpu.retirement,&owner) && !owner);
    void *taken=ui_win_close_take_ready(slot,key);
    assert(taken==&gpu && slot->phase==UI_WIN_CLOSE_RELEASING);
    /* A reentrant query during the tail sees the key even after take_ready
     * cleared payload/tracker. It cannot observe a close ACK yet. */
    assert(!ui_win_close_key_absent(slots,1,key));
    UiWinRetirement replacement={0};
    assert(ui_win_retire_init(&replacement,key));
    replacement.closing=true;
    assert(!ui_win_close_restore(slot,key,&replacement,taken));
    assert(!ui_win_close_reserve(slots,1,foreign,&other.retirement,&other));
    assert(!ui_win_close_restore(slot,foreign,&gpu.retirement,taken));
    assert(!ui_win_close_restore(slot,key,&other.retirement,taken));
    assert(!ui_win_close_restore(slot,key,&gpu.retirement,&other));
    UiWinRetirement copied=gpu.retirement;
    assert(!ui_win_close_restore(slot,key,&copied,taken));
    assert(ui_win_close_restore(slot,key,&gpu.retirement,taken));
    assert(slot->phase==UI_WIN_CLOSE_OWNED && slot->payload==&gpu && gpu.destroy_calls==0);
    assert(!ui_win_close_key_absent(slots,1,key));
    assert(!ui_win_close_finish(slot,key));
    assert(!ui_win_close_reserve(slots,1,foreign,&other.retirement,&other));
    assert(!ui_win_close_restore(slot,key,&gpu.retirement,taken));
    destroy(slot,key,&gpu);
    assert(gpu.destroy_calls==1 && slot->phase==UI_WIN_CLOSE_FREE);
    assert(ui_win_close_key_absent(slots,1,key));
    assert(!ui_win_close_key_absent(slots,1,(UiWinRetireKey){0}));
    puts("SHELL_FINALIZER_REFUSAL_RETAINS_EXACT_OWNER_AND_ACK_AFTER_FINISH_OK");
}
int main(void) {
    three_paths_double_failure();rescue_pending_and_close();independent_window_fences();pre_execute_cancel_pipeline_and_wrap();
    close_is_reserved_before_work_and_copy_rejected();finalizer_refusal_restores_same_owner();
    return 0;
}
