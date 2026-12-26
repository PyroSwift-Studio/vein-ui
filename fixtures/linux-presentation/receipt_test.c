#include "receipt125.h"
#include <assert.h>
#include <stdio.h>
#define CLK 1
static FrameKey key(uint64_t serial) {
    return (FrameKey){1,2,3,4,5,6,serial};
}
static Receipt ready(FrameKey k) {
    Receipt r=receipt_begin(k,9,CLK,CLK,1000000000ull);
    receipt_submitted(&r,true);
    return r;
}
int main(void) {
    FrameKey k=key(7); Receipt r=ready(k);
    receipt_buffer_release(&r);
    receipt_frame_done(&r);
    assert(r.status==PENDING&&r.buffer_released&&r.frame_called);
    assert(!receipt_presented(&r,key(8),9,CLK,0,1,1,2000000000ull));
    FrameKey other=k;other.window++;
    assert(!receipt_presented(&r,other,9,CLK,0,1,1,2000000000ull));
    assert(!receipt_presented(&r,k,10,CLK,0,1,1,2000000000ull));
    assert(r.status==PENDING);
    assert(receipt_presented(&r,k,9,CLK,0,1,1,2000000000ull));
    assert(r.status==DISPLAYED&&r.presented_ns==1000000001ull);
    assert(!receipt_presented(&r,k,9,CLK,0,1,2,2000000000ull));
    r=ready(k);assert(receipt_discarded(&r,k,9));assert(r.status==DROPPED);
    r=ready(k);receipt_invalidate(&r);
    assert(!receipt_presented(&r,k,9,CLK,0,1,1,2000000000ull)&&r.status==UNKNOWN);
    // A fresh exact generation can recover without altering another tree.
    FrameKey fresh=k;fresh.geometry_gen++;fresh.serial++;
    Receipt f=ready(fresh);Receipt untouched=ready(other);
    assert(receipt_presented(&f,fresh,9,CLK,0,1,2,2000000000ull));
    assert(untouched.status==PENDING&&r.status==UNKNOWN);
    r=ready(k);assert(!receipt_presented(&r,k,9,CLK+1,0,1,1,2000000000ull)&&r.status==UNKNOWN);
    r=ready(k);assert(!receipt_presented(&r,k,9,CLK,0,1,1000000000u,4000000000ull)&&r.status==UNKNOWN);
    r=ready(k);assert(!receipt_presented(&r,k,9,CLK,UINT32_MAX,UINT32_MAX,1,UINT64_MAX)&&r.status==UNKNOWN);
    r=ready(k);assert(!receipt_presented(&r,k,9,CLK,0,0,0,2000000000ull)&&r.status==UNKNOWN);
    r=ready(k);assert(!receipt_presented(&r,k,9,CLK,0,0,1,2000000000ull)&&r.status==UNKNOWN);
    r=ready(k);assert(!receipt_presented(&r,k,9,CLK,0,3,1,2000000000ull)&&r.status==UNKNOWN);
    r=ready(k);receipt_timeout(&r);assert(r.status==UNKNOWN&&!receipt_discarded(&r,k,9));
    r=receipt_begin(k,0,CLK,CLK,1000000000ull);receipt_submitted(&r,true);
    assert(r.submitted&&r.status==UNKNOWN);receipt_frame_done(&r);receipt_buffer_release(&r);
    assert(r.status==UNKNOWN&&!receipt_presented(&r,k,9,CLK,0,1,1,2000000000ull));
    r=receipt_begin(k,9,CLK+1,CLK,1000000000ull);receipt_submitted(&r,true);
    assert(r.status==UNKNOWN);
    r=receipt_begin(k,9,CLK,CLK,1000000000ull);receipt_submitted(&r,false);
    assert(r.status==DROPPED&&!r.submitted);
    receipt_submitted(&r,true);assert(r.status==DROPPED&&!r.submitted);
    r=ready(k);receipt_submitted(&r,false);assert(r.status==PENDING&&r.submitted);
    assert(receipt_presented(&r,k,9,CLK,0,1,1,2000000000ull));
    receipt_submitted(&r,false);receipt_timeout(&r);
    assert(r.status==DISPLAYED&&r.submitted&&r.presented_ns==1000000001ull);
    receipt_invalidate(&r);assert(r.status==UNKNOWN&&r.presented_ns==0);
    receipt_submitted(&r,false);receipt_buffer_release(&r);
    assert(r.status==UNKNOWN&&r.submitted&&r.buffer_released);
    r=ready(k);receipt_timeout(&r);receipt_submitted(&r,false);
    assert(r.status==UNKNOWN&&r.submitted);
    r=ready(k);receipt_invalidate(&r);assert(receipt_discarded(&r,k,9)&&r.status==DROPPED);
    r=receipt_begin(k,9,CLK,CLK,1000000000ull);receipt_timeout(&r);
    receipt_submitted(&r,false);assert(r.status==UNKNOWN&&!r.submitted);
    r=receipt_begin(k,0,CLK,CLK,1000000000ull);receipt_submitted(&r,false);
    assert(r.status==UNKNOWN&&!r.submitted);
    r=receipt_begin(k,9,CLK+1,CLK,1000000000ull);receipt_submitted(&r,false);
    assert(r.status==UNKNOWN&&!r.submitted);
    puts("RECEIPT_REDUCER_OK");
    return 0;
}
