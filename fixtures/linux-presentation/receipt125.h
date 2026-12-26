/* Fixture-only presentation authority; no production host behavior changes. */
#ifndef VEIN_RECEIPT125_H
#define VEIN_RECEIPT125_H
#include <stdbool.h>
#include <stdint.h>
#include <limits.h>

typedef struct {
    uint64_t host, window, device_gen, layer_gen, geometry_gen, revision, serial;
} FrameKey;
typedef enum { PENDING, UNKNOWN, DROPPED, DISPLAYED } Status;
typedef struct {
    FrameKey key;
    uint64_t feedback_id, commit_ns, presented_ns;
    int32_t clock_id;
    Status status;
    bool submission_recorded, submitted, invalidated, buffer_released, frame_called;
} Receipt;

static inline bool key_equal(FrameKey a, FrameKey b) {
    return a.host==b.host && a.window==b.window && a.device_gen==b.device_gen &&
        a.layer_gen==b.layer_gen && a.geometry_gen==b.geometry_gen && a.revision==b.revision &&
        a.serial==b.serial;
}
static inline bool key_valid(FrameKey k) {
    return k.host && k.window && k.device_gen && k.layer_gen && k.geometry_gen && k.revision && k.serial;
}
static inline Receipt receipt_begin(FrameKey k,uint64_t feedback_id,int32_t clock_id,
                                   int32_t expected_clock,uint64_t commit_ns) {
    Receipt r={.key=k,.feedback_id=feedback_id,.clock_id=clock_id,.commit_ns=commit_ns,
               .status=UNKNOWN};
    if(key_valid(k)&&feedback_id&&clock_id==expected_clock&&commit_ns) r.status=PENDING;
    return r;
}
static inline void receipt_submitted(Receipt *r,bool ok) {
    if(r->submission_recorded)return;
    r->submission_recorded=true;
    r->submitted=ok;
    if(!ok&&r->status==PENDING)r->status=DROPPED;
}
static inline void receipt_invalidate(Receipt *r) {
    r->invalidated=true;
    if(r->status==DISPLAYED){r->status=UNKNOWN;r->presented_ns=0;}
}
static inline void receipt_timeout(Receipt *r) {
    if(r->status==PENDING)r->status=UNKNOWN;
}
static inline bool matches(const Receipt *r,FrameKey k,uint64_t id) {
    return r->status==PENDING && r->submitted && key_equal(r->key,k) &&
        id!=0 && r->feedback_id==id;
}
static inline bool receipt_presented(Receipt *r,FrameKey k,uint64_t id,int32_t clock_id,
                                  uint32_t hi,uint32_t lo,uint32_t nsec,uint64_t receipt_ns) {
    if(!matches(r,k,id))return false;
    uint64_t sec=((uint64_t)hi<<32)|lo;
    if(r->invalidated || clock_id!=r->clock_id || nsec>=1000000000u ||
       sec>(UINT64_MAX-nsec)/1000000000u) {r->status=UNKNOWN;return false;}
    uint64_t stamp=sec*1000000000u+nsec;
    if(!stamp || stamp<r->commit_ns || stamp>receipt_ns) {r->status=UNKNOWN;return false;}
    r->presented_ns=stamp;
    r->status=DISPLAYED;
    return true;
}
static inline bool receipt_discarded(Receipt *r,FrameKey k,uint64_t id) {
    if(!matches(r,k,id))return false;
    r->status=DROPPED;
    return true;
}
static inline void receipt_buffer_release(Receipt *r) {r->buffer_released=true;}
static inline void receipt_frame_done(Receipt *r) {r->frame_called=true;}
#endif
