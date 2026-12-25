#define _POSIX_C_SOURCE 200809L
#include <assert.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include "pkg/ui/linux/shell_linux.c"

static int surface_obj, viewport_obj, fractional_obj;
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
    s.wl_scale_pending = false;
    wayland_gpu_dims(&s, effective_scale(&s), &gw, &gh, &e);
    assert(scale_requests == 1 && viewport_requests == 1 && !s.wl_scale_pending);
    s.ui_scale = 1.25f;
    wayland_gpu_dims(&s, effective_scale(&s), &gw, &gh, &e);
    assert(s.scale == 2.0f && s.wl_fractional_fallback && s.wl_scale_pending);
    assert(scale_requests == 2 && last_scale == 2 && viewport_requests == 2 && last_w == -1 && last_h == -1);
    s.ui_scale = 1;
    s.wl_configured_w = 16385;
    wayland_gpu_dims(&s, effective_scale(&s), &gw, &gh, &e);
    assert(s.wl_fractional_fallback && scale_requests == 2 && viewport_requests == 2);
    s.wl_configured_w = s.w_pt;
    wayland_gpu_dims(&s, effective_scale(&s), &gw, &gh, &e);
    assert(s.scale == 1.25f && !s.wl_fractional_fallback);
    assert(scale_requests == 3 && viewport_requests == 3 && last_scale == 1 && last_w == 101 && last_h == 103);
    puts("PASS actual native wayland_gpu_dims: matching fractional plan, buffer-scale/viewport requests, no repeated requests, zoom/raw-size fallback, re-entry");
}
