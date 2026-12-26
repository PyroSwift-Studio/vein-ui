#ifndef VEIN_SIGNAL_RETIREMENT_MODEL_H
#define VEIN_SIGNAL_RETIREMENT_MODEL_H
#include <stdbool.h>
#include <stdint.h>

/* Design fixture only. Never promoted to the production D3D12 host until
 * all resource-owning paths honor the same gate (see design note). */
typedef enum {
    VEIN_SIG_READY,
    VEIN_SIG_EXECUTED,
    VEIN_SIG_RETRY_ONCE,
    VEIN_SIG_WAIT_FENCE,
    VEIN_SIG_QUARANTINED,
    VEIN_SIG_COMPLETE,
    VEIN_SIG_REMOVED
} VeinSignalState;

typedef struct {
    VeinSignalState state;
    uint64_t device_epoch;
    uint64_t owner_token; /* opaque exact queue + fence identity */
    uint64_t last_queued; /* only actual success, NOT completion */
    uint64_t candidate;   /* reserved, not yet proven enqueued */
    bool rescued;
} VeinSignalRetirement;

/* Reserve before ExecuteCommandLists; never reserve the removal sentinel.
 * The current fixture models a single submission only. */
static inline bool vein_signal_begin(VeinSignalRetirement *m, uint64_t epoch, uint64_t owner) {
    if (!m || !epoch || !owner || m->device_epoch != epoch || m->owner_token != owner || m->state != VEIN_SIG_READY ||
        m->last_queued >= UINT64_MAX - 1u) return false;
    m->candidate = m->last_queued + 1u;
    m->state = VEIN_SIG_EXECUTED;
    return true;
}

/* Process a real Queue::Signal result for this exact queue/device epoch.
 * A generic failure is not removal. Reserve at most one fresh rescue value.
 * A second failure retains last_queued and quarantines all affected work. */
static inline bool vein_signal_result(VeinSignalRetirement *m, uint64_t epoch, uint64_t owner,
        uint64_t attempted, bool enqueued, bool removal_proven) {
    if (!m || !owner || epoch != m->device_epoch || owner != m->owner_token || attempted != m->candidate ||
        (m->state != VEIN_SIG_EXECUTED && m->state != VEIN_SIG_RETRY_ONCE)) return false;
    if (removal_proven) {
        m->state = VEIN_SIG_REMOVED;
        return true;
    }
    if (enqueued) {
        m->last_queued = attempted;
        m->state = VEIN_SIG_WAIT_FENCE;
        return true;
    }
    if (m->state == VEIN_SIG_EXECUTED && attempted < UINT64_MAX - 1u) {
        m->candidate++;
        m->rescued = true;
        m->state = VEIN_SIG_RETRY_ONCE;
    } else {
        m->state = VEIN_SIG_QUARANTINED;
    }
    return true;
}

/* Proven same-device removal is terminal cancellation, NOT fence completion.
 * A healthy old completion value cannot release quarantined work. */
static inline bool vein_signal_observe(VeinSignalRetirement *m, uint64_t epoch, uint64_t owner,
        uint64_t completed, bool removal_proven) {
    if (!m || !owner || epoch != m->device_epoch || owner != m->owner_token || m->state == VEIN_SIG_READY ||
        m->state == VEIN_SIG_COMPLETE || m->state == VEIN_SIG_REMOVED) return false;
    if (removal_proven) {
        m->state = VEIN_SIG_REMOVED;
        return true;
    }
    if (m->state == VEIN_SIG_WAIT_FENCE && completed != UINT64_MAX &&
        completed >= m->last_queued) {
        m->state = VEIN_SIG_COMPLETE;
        return true;
    }
    return false;
}

/* This is GPU ownership only. A completed initial submission still requires
 * a separate reliable exact present witness to confer displayed authority. */
static inline bool vein_signal_gpu_retired(VeinSignalRetirement m) {
    return m.state == VEIN_SIG_COMPLETE;
}
static inline bool vein_signal_resource_release_allowed(VeinSignalRetirement m) {
    return m.state == VEIN_SIG_COMPLETE || m.state == VEIN_SIG_REMOVED;
}
static inline bool vein_signal_display_witness_eligible(VeinSignalRetirement m) {
    return m.state == VEIN_SIG_COMPLETE && !m.rescued;
}
#endif
