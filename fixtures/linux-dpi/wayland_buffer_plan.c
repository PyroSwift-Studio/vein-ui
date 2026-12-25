#include "wayland_buffer_plan.h"
#include <assert.h>
#include <stdio.h>

static UiWlBufferPlan get(uint32_t w, uint32_t h, bool fs, bool vp, bool have,
                          uint32_t numerator, uint32_t integer) {
    UiWlBufferPlan p = {0};
    assert(ui_wl_buffer_plan(w, h, fs, vp, have, numerator, integer,
                             16384u, 16384ull * 16384ull, &p));
    return p;
}

static void generation_controls(void) {
    UiWlBackingEpoch epoch = {0};
    UiWlBackingKey integer = { .w=121, .h=120, .gpu_w=121, .gpu_h=120, .scale=2, .effective_scale=2, .buffer_scale=2,
        .destination_w=-1, .destination_h=-1 };
    UiWlBackingKey fractional = integer;
    fractional.buffer_scale=1; fractional.destination_w=121; fractional.destination_h=120;
    assert(!ui_wl_backing_current(&epoch, 0));
    ui_wl_backing_observe(&epoch, integer);
    uint64_t old = epoch.generation;
    assert(ui_wl_backing_current(&epoch, old));
    ui_wl_backing_observe(&epoch, integer);
    assert(ui_wl_backing_current(&epoch, old));
    // Same w/h and density; only protocol mapping changed. Reject prior frame.
    ui_wl_backing_observe(&epoch, fractional);
    assert(!ui_wl_backing_current(&epoch, old));
    const uint64_t newer = epoch.generation;
    assert(ui_wl_backing_current(&epoch, newer));
    // ABA transition cannot re-admit a frame with the same geometry.
    ui_wl_backing_observe(&epoch, integer);
    assert(!ui_wl_backing_current(&epoch, old) && !ui_wl_backing_current(&epoch, newer));
    uint64_t fresh=epoch.generation;
    integer.effective_scale=2.5f;
    ui_wl_backing_observe(&epoch, integer);
    assert(!ui_wl_backing_current(&epoch, fresh));
    fresh=epoch.generation;
    integer.w=120;
    ui_wl_backing_observe(&epoch, integer);
    assert(!ui_wl_backing_current(&epoch, fresh));
    // Saturation permanently refuses old or wrapped authority.
    epoch.generation=UINT64_MAX-1;
    integer.h=119;
    ui_wl_backing_observe(&epoch, integer);
    assert(!ui_wl_backing_current(&epoch, UINT64_MAX));
    integer.w=101;
    ui_wl_backing_observe(&epoch, integer);
    assert(epoch.generation==UINT64_MAX && !ui_wl_backing_current(&epoch, old));
    puts("PASS unchanged, same-density protocol transition, ABA, zoom, resize, generation saturation");
}

int main(void) {
    generation_controls();
    // Protocol preference is in 120ths. The independent axes use top-level half-up rounding.
    const uint32_t n[] = {120, 150, 180, 210, 240, 300, 360};
    const uint32_t ws[] = {101, 126, 152, 177, 202, 253, 303};
    const uint32_t hs[] = {103, 129, 155, 180, 206, 258, 309};
    for (size_t i = 0; i < sizeof(n) / sizeof(n[0]); ++i) {
        UiWlBufferPlan p = get(101, 103, true, true, true, n[i], 3);
        assert(p.source == UI_WL_FRACTIONAL && p.scale_120 == n[i]);
        assert(p.buffer_scale == 1u && p.destination_w == 101 && p.destination_h == 103);
        assert(p.width_px == ws[i] && p.height_px == hs[i]);
        assert(ui_wl_buffer_matches(&p, ws[i], hs[i]));
        assert(!ui_wl_buffer_matches(&p, ws[i] + 1u, hs[i]));
    }
    // A compositor configured 101×103 surface-local, with app zoom 1.25.
    // Rounded engine points 81×82 followed by density*zoom would produce 127×128,
    // which is NOT the protocol's required 126×129.
    UiWlBufferPlan p = get(101, 103, true, true, true, 150, 2);
    assert(p.width_px == 126u && p.height_px == 129u);
    assert(!ui_wl_buffer_matches(&p, 127, 128));

    // Each optional global must be present; stale preferred event without the pair cannot
    // activate fractional mode. Integer fallback has no destination (reset if still bound).
    for (uint32_t mask = 0; mask < 3u; ++mask) {
        p = get(101, 103, (mask & 1u) != 0u, (mask & 2u) != 0u, true, 150, 2);
        assert(p.source == UI_WL_INTEGER_UNSUPPORTED && p.scale_120 == 240u);
        assert(p.buffer_scale == 2u && p.destination_w == -1 && p.destination_h == -1);
        assert(p.width_px == 202u && p.height_px == 206u);
    }

    // Start without preferred scale, acquire per-surface preference, duplicate event, then
    // configure/scale replacement and manager/viewport detach. No real commit is simulated.
    UiWlBufferPlan waiting = get(101, 103, true, true, false, 0, 3);
    assert(waiting.source == UI_WL_INTEGER_WAITING && waiting.buffer_scale == 3u);
    UiWlBufferPlan fractional = get(101, 103, true, true, true, 150, 3);
    UiWlBufferPlan repeated = get(101, 103, true, true, true, 150, 4);
    assert(repeated.source == fractional.source && repeated.scale_120 == fractional.scale_120);
    assert(repeated.width_px == fractional.width_px && repeated.height_px == fractional.height_px);
    assert(!ui_wl_buffer_matches(&fractional, waiting.width_px, waiting.height_px));
    UiWlBufferPlan resized = get(103, 105, true, true, true, 210, 3);
    assert(resized.destination_w == 103 && resized.destination_h == 105);
    assert(resized.width_px == 180u && resized.height_px == 184u);
    assert(!ui_wl_buffer_matches(&resized, fractional.width_px, fractional.height_px));
    UiWlBufferPlan detached = get(103, 105, true, false, true, 210, 3);
    assert(detached.buffer_scale == 3u && detached.destination_w == -1 && detached.destination_h == -1);
    assert(!ui_wl_buffer_matches(&detached, resized.width_px, resized.height_px));

    // A second independent surface must not inherit the first one's scale.
    UiWlBufferPlan other = get(103, 105, true, true, true, 120, 1);
    assert(other.width_px == 103u && other.height_px == 105u && resized.width_px == 180u);
    assert(!ui_wl_buffer_matches(NULL, 103, 105));
    assert(!ui_wl_buffer_matches(&(UiWlBufferPlan){0}, 0, 0));

    // Exact limits refuse, never advertise stretched or silently clamped backing. Preserve
    // the last usable plan on all refusals, including malformed observed scale values.
    UiWlBufferPlan keep = get(101, 103, true, true, true, 150, 2);
    assert(!ui_wl_buffer_plan(101, 103, true, true, true, 0, 2, 16384, UINT64_MAX, &keep));
    assert(!ui_wl_buffer_plan(101, 103, true, true, true, 961, 2, 16384, UINT64_MAX, &keep));
    assert(!ui_wl_buffer_plan(101, 103, true, true, true, 29, 2, 16384, UINT64_MAX, &keep));
    assert(!ui_wl_buffer_plan(101, 103, false, false, false, 0, 0, 16384, UINT64_MAX, &keep));
    assert(!ui_wl_buffer_plan(101, 103, false, false, false, 0, 5, 16384, UINT64_MAX, &keep));
    assert(!ui_wl_buffer_plan(101, 103, true, true, true, 150, 2, 128, UINT64_MAX, &keep));
    assert(!ui_wl_buffer_plan(101, 103, true, true, true, 150, 2, 129, 126ull * 129ull - 1ull, &keep));
    assert(!ui_wl_buffer_plan(0, 103, true, true, true, 150, 2, 16384, UINT64_MAX, &keep));
    assert(!ui_wl_buffer_plan(UINT32_MAX, 103, true, true, true, 150, 2, 16384, UINT64_MAX, &keep));
    assert(!ui_wl_buffer_plan(101, 103, true, true, true, 150, 2, 16384, UINT64_MAX, NULL));
    assert(!ui_wl_buffer_plan(1, 1, true, true, true, 30, 2, 16384, UINT64_MAX, &keep));
    assert(keep.source == UI_WL_FRACTIONAL && keep.width_px == 126u && keep.height_px == 129u);
    assert(ui_wl_buffer_plan(101, 103, true, true, true, 150, 2, 129, 126ull * 129ull, &keep));

    // Exact independent buffer axes near supported maximum. product arithmetic cannot wrap.
    assert(ui_wl_buffer_plan(INT32_MAX, INT32_MAX, true, true, true, 120, 1,
                              UINT32_MAX, UINT64_MAX, &p));
    assert(p.width_px == INT32_MAX && p.height_px == INT32_MAX);
    assert(!ui_wl_buffer_plan(INT32_MAX, INT32_MAX, true, true, true, 960, 1,
                               UINT32_MAX, UINT64_MAX, &p));
    puts("PASS 7 fractional scales, 3 missing-global combinations, configure/preference/detach, two surfaces, zoom counterexample, exact limits and refusal preservation");
}
