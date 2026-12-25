#define _POSIX_C_SOURCE 200809L
#include <assert.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include "pkg/ui/linux/shell_linux.c"

static int surface_obj, viewport_obj, fractional_obj, xdg_obj, layer_obj, gpu_obj;
static unsigned acks;
static unsigned scale_requests, viewport_requests;
static int32_t last_scale, last_w, last_h;

// Intercept generated client marshaling only. The production shell function
// and protocol opcodes are actual pinned/native C; no compositor is simulated.
uint32_t wl_proxy_get_version(struct wl_proxy *p) { (void)p; return 4; }
struct wl_proxy *wl_proxy_marshal_flags(struct wl_proxy *p, uint32_t opcode,
                                       const struct wl_interface *iface,
                                       uint32_t version, uint32_t flags, ...) {
    (void)iface; (void)version; (void)flags;
    va_list ap;
    va_start(ap, flags);
    if ((void *)p == (void *)&surface_obj) {
        assert(opcode == WL_SURFACE_SET_BUFFER_SCALE);
        ++scale_requests;
        last_scale = va_arg(ap, int32_t);
    } else if ((void *)p == (void *)&xdg_obj) {
        assert(opcode == XDG_SURFACE_ACK_CONFIGURE);
        (void)va_arg(ap, uint32_t);
        ++acks;
    } else if ((void *)p == (void *)&layer_obj) {
        assert(opcode == ZWLR_LAYER_SURFACE_V1_ACK_CONFIGURE);
        (void)va_arg(ap, uint32_t);
        ++acks;
    } else {
        assert((void *)p == (void *)&viewport_obj);
        assert(opcode == WP_VIEWPORT_SET_DESTINATION);
        ++viewport_requests;
        last_w = va_arg(ap, int32_t);
        last_h = va_arg(ap, int32_t);
    }
    va_end(ap);
    return NULL;
}
uint32_t ui_gpu_max_dim(const UiGpu *g) { (void)g; return 16384; }
void ui_gpu_resize(UiGpu *g, uint32_t w, uint32_t h, float scale) {
    assert((void *)g == (void *)&gpu_obj && w && h && scale > 0);
}

int main(void) {
    LinuxShell s = {0};
    s.w_pt = 101; s.h_pt = 103;
    s.scale = 2; s.ui_scale = 1;
    s.wl_comp_ver = 4;
    s.wl_buffer_scale = s.wl_integer_scale = 2;
    s.wl_destination_w = s.wl_destination_h = -1;
    s.wl_surf = (void *)&surface_obj;
    s.wl_viewport = (void *)&viewport_obj;
    s.wl_fractional = (void *)&fractional_obj;
    s.wl_preferred_120 = 150;
    s.wl_preferred_seen = true;
    s.wl_configured_w = 101; s.wl_configured_h = 103;
    uint32_t gw, gh;
    float e;
    wayland_gpu_dims(&s, effective_scale(&s), &gw, &gh, &e);
    assert(s.scale == 1.25f && e == 1.25f && gw == 101 && gh == 103);
    assert(gpu_px_for_pt(gw,e,16384) == 126 && gpu_px_for_pt(gh,e,16384) == 129);
    assert(scale_requests == 1 && last_scale == 1 && viewport_requests == 1 &&
           last_w == 101 && last_h == 103 && s.wl_scale_pending);
    uint64_t initial_backing = s.wl_backing.generation;
    assert(ui_wl_backing_current(&s.wl_backing, initial_backing));
    s.wl_scale_pending = false;
    wayland_gpu_dims(&s, effective_scale(&s), &gw, &gh, &e);
    assert(scale_requests == 1 && viewport_requests == 1 && !s.wl_scale_pending);
    assert(ui_wl_backing_current(&s.wl_backing, initial_backing));
    s.ui_scale = 1.25f;
    wayland_gpu_dims(&s, effective_scale(&s), &gw, &gh, &e);
    assert(s.scale == 2.0f && s.wl_fractional_fallback && s.wl_scale_pending);
    assert(!ui_wl_backing_current(&s.wl_backing, initial_backing));
    assert(scale_requests == 2 && last_scale == 2 && viewport_requests == 2 && last_w == -1 && last_h == -1);
    s.ui_scale = 1;
    s.wl_configured_w = 16385;
    wayland_gpu_dims(&s, effective_scale(&s), &gw, &gh, &e);
    assert(s.wl_fractional_fallback && scale_requests == 2 && viewport_requests == 2);
    s.wl_configured_w = s.w_pt;
    wayland_gpu_dims(&s, effective_scale(&s), &gw, &gh, &e);
    assert(s.scale == 1.25f && !s.wl_fractional_fallback);
    assert(scale_requests == 3 && viewport_requests == 3 && last_scale == 1 && last_w == 101 && last_h == 103);
    // Same logical geometry can change selected backing after a raw configure has been
    // cleared. Exercise actual callback, queue and repaint path, not another model.
    assert(pthread_mutex_init(&s.mu, NULL) == 0);
    ui_shell_core_init(&s.core, true);
    atomic_init(&s.dead, false);
    s.wake_fds[0] = s.wake_fds[1] = -1;
    s.kind = UI_SURFACE_WAYLAND;
    s.gpu = (void *)&gpu_obj;
    s.w_pt = s.h_pt = 120;
    wayland_gpu_dims(&s, effective_scale(&s), &gw, &gh, &e);
    assert(s.wl_fractional_fallback && s.scale == 2.0f);
    s.pending_w = s.pending_h = 0;
    surf_configure(&s, (void *)&xdg_obj, 11);
    assert(acks == 1 && s.w_pt == 120 && s.h_pt == 120 && s.scale == 1.25f);
    assert(s.tail == 1 && s.inbox[0].kind == EV_RESIZE &&
           s.inbox[0].a == 120 * 16 && s.inbox[0].b == 120 * 16 && s.repaint_pending);
    s.head = s.tail;
    s.repaint_pending = false;
    surf_configure(&s, (void *)&xdg_obj, 12);
    assert(acks == 2 && s.tail == s.head && !s.repaint_pending);
    // Force layer fallback, then repeat the unchanged configure.
    s.is_panel = true;
    layer_configure(&s, (void *)&layer_obj, 13, 120, 120);
    assert(acks == 3 && s.scale == 2.0f && s.tail == 2 &&
           s.inbox[1].kind == EV_RESIZE && s.repaint_pending);
    s.head = s.tail;
    s.repaint_pending = false;
    layer_configure(&s, (void *)&layer_obj, 14, 120, 120);
    assert(acks == 4 && s.tail == s.head && !s.repaint_pending);
    // Changed logical geometry uses existing set_size queue exactly once.
    layer_configure(&s, (void *)&layer_obj, 15, 121, 120);
    assert(acks == 5 && s.w_pt == 121 && s.h_pt == 120 && s.tail == 3 &&
           s.inbox[2].kind == EV_RESIZE && s.inbox[2].a == 121 * 16);
    s.head = s.tail;
    s.repaint_pending = false;
    // Equal nominal density is insufficient: a different buffer scale/destination
    // still needs one host resize notification even when the target count matches.
    uint64_t frame_before_wait = s.wl_backing.generation;
    assert(ui_wl_backing_current(&s.wl_backing, frame_before_wait));
    s.is_panel = false;
    s.wl_preferred_120 = 240;
    s.pending_w = s.pending_h = 0;
    surf_configure(&s, (void *)&xdg_obj, 16);
    assert(acks == 6 && s.scale == 2.0f && s.wl_buffer_scale == 1 &&
           s.wl_destination_w == 121 && s.wl_destination_h == 120 &&
           s.tail == 4 && s.inbox[3].kind == EV_RESIZE && s.repaint_pending);
    // Production present_scene's wait guard must reject the pending old
    // frame despite unchanged logical dimensions and nominal density.
    assert(!ui_wl_backing_current(&s.wl_backing, frame_before_wait));
    uint64_t fresh_epoch = s.wl_backing.generation;
    assert(ui_wl_backing_current(&s.wl_backing, fresh_epoch));
    s.head = s.tail;
    s.repaint_pending = false;
    surf_configure(&s, (void *)&xdg_obj, 17);
    assert(acks == 7 && s.tail == s.head && !s.repaint_pending);
    assert(ui_wl_backing_current(&s.wl_backing, fresh_epoch));
    // Two actual preference callbacks return to the original state before
    // the pending frame can submit; its generation must still be stale.
    preferred_scale(&s, s.wl_fractional, 180);
    assert(s.scale == 1.5f && !ui_wl_backing_current(&s.wl_backing, fresh_epoch));
    preferred_scale(&s, s.wl_fractional, 240);
    assert(s.scale == 2.0f && !ui_wl_backing_current(&s.wl_backing, fresh_epoch));
    uint64_t after_aba = s.wl_backing.generation;
    preferred_scale(&s, s.wl_fractional, 240);
    assert(ui_wl_backing_current(&s.wl_backing, after_aba));
    assert(pthread_mutex_destroy(&s.mu) == 0);
    puts("PASS actual configure same-density and preference ABA invalidate pre-wait backing");
    puts("PASS configure changed backing notifies exactly once; identical configure idle");
    puts("PASS actual native wayland_gpu_dims: matching fractional plan, buffer-scale/viewport requests, no repeated requests, zoom/raw-size fallback, re-entry");
}
