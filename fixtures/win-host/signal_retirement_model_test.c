#include "signal_retirement_model.h"
#include <assert.h>
#include <stdio.h>

static VeinSignalRetirement fresh(uint64_t previous) {
    return (VeinSignalRetirement){.state=VEIN_SIG_READY,.device_epoch=7,.owner_token=42,.last_queued=previous};
}
int main(void) {
    VeinSignalRetirement m=fresh(17);
    assert(vein_signal_begin(&m,7,42) && m.candidate==18);
    assert(!vein_signal_gpu_retired(m));
    assert(!vein_signal_result(&m,8,42,18,true,false));
    assert(vein_signal_result(&m,7,42,18,true,false) && m.last_queued==18);
    assert(!vein_signal_observe(&m,7,42,17,false));
    assert(!vein_signal_observe(&m,8,42,18,false));
    assert(!vein_signal_observe(&m,7,42,UINT64_MAX,false));
    assert(vein_signal_observe(&m,7,42,18,false));
    assert(vein_signal_gpu_retired(m) && vein_signal_display_witness_eligible(m));
    assert(!vein_signal_observe(&m,7,42,19,false)); /* terminal once */
    puts("normal_exact_fence PASS");

    m=fresh(17); assert(vein_signal_begin(&m,7,42));
    assert(vein_signal_result(&m,7,42,18,false,false));
    assert(m.state==VEIN_SIG_RETRY_ONCE && m.candidate==19 && m.last_queued==17);
    assert(!vein_signal_resource_release_allowed(m));
    assert(!vein_signal_result(&m,7,42,18,true,false)); /* old token cannot settle retry */
    assert(vein_signal_result(&m,7,42,19,true,false));
    assert(m.last_queued==19 && m.state==VEIN_SIG_WAIT_FENCE);
    assert(!vein_signal_observe(&m,7,42,18,false));
    assert(vein_signal_observe(&m,7,42,19,false));
    assert(vein_signal_gpu_retired(m) && !vein_signal_display_witness_eligible(m));
    puts("single_rescue_requires_actual_completion PASS");

    m=fresh(17); assert(vein_signal_begin(&m,7,42));
    assert(vein_signal_result(&m,7,42,18,false,false));
    assert(vein_signal_result(&m,7,42,19,false,false));
    assert(m.state==VEIN_SIG_QUARANTINED && m.last_queued==17);
    assert(!vein_signal_result(&m,7,42,20,true,false));
    assert(!vein_signal_begin(&m,7,42));
    assert(!vein_signal_observe(&m,7,42,UINT64_MAX,false));
    assert(!vein_signal_observe(&m,7,42,500,false));
    assert(!vein_signal_resource_release_allowed(m));
    assert(vein_signal_observe(&m,7,42,0,true));
    assert(!vein_signal_gpu_retired(m) && vein_signal_resource_release_allowed(m));
    assert(!vein_signal_display_witness_eligible(m));
    puts("double_failure_quarantines_until_proven_removal PASS");

    m=fresh(17); assert(vein_signal_begin(&m,7,42));
    assert(vein_signal_result(&m,7,42,18,false,true));
    assert(m.last_queued==17 && m.state==VEIN_SIG_REMOVED);
    assert(vein_signal_resource_release_allowed(m) && !vein_signal_gpu_retired(m));
    puts("real_removed_is_cancellation_not_completion PASS");

    m=fresh(UINT64_MAX-1); assert(!vein_signal_begin(&m,7,42));
    m=fresh(UINT64_MAX-2); assert(vein_signal_begin(&m,7,42));
    assert(m.candidate==UINT64_MAX-1);
    assert(vein_signal_result(&m,7,42,UINT64_MAX-1,false,false));
    assert(m.state==VEIN_SIG_QUARANTINED && m.last_queued==UINT64_MAX-2);
    assert(!vein_signal_resource_release_allowed(m));
    puts("wrap_and_reserved_removal_sentinel PASS");

    m=fresh(17);
    assert(!vein_signal_begin(&m,0,42) && !vein_signal_begin(&m,8,42));
    assert(vein_signal_begin(&m,7,42));
    assert(!vein_signal_observe(&m,8,42,0,true));
    assert(!vein_signal_resource_release_allowed(m));
    puts("foreign_generation_refusal PASS");
    m=fresh(17);
    assert(!vein_signal_begin(&m,7,0) && !vein_signal_begin(&m,7,43));
    assert(vein_signal_begin(&m,7,42));
    assert(!vein_signal_result(&m,7,43,18,true,false));
    assert(vein_signal_result(&m,7,42,18,true,false));
    assert(!vein_signal_observe(&m,7,43,99,false));
    assert(!vein_signal_observe(&m,7,43,0,true));
    assert(!vein_signal_resource_release_allowed(m));
    assert(vein_signal_observe(&m,7,42,18,false));
    assert(vein_signal_gpu_retired(m));
    puts("same_generation_foreign_queue_or_fence_refusal PASS");
    return 0;
}
