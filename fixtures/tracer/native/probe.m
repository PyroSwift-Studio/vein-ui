// Fixture only: no system-wide input injection, display capture, or process selection.
#import <AppKit/AppKit.h>
#import <QuartzCore/CAMetalLayer.h>
#import <Metal/Metal.h>
#include <mach/mach.h>
#include <sys/resource.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

uint64_t vein_probe_enabled(void) {
    const char *value = getenv("VEIN_TRACER_PROBE");
    return value && strcmp(value, "1") == 0;
}

static NSWindow *fixture_window(void) {
    for (NSWindow *w in NSApp.windows) {
        if ([w.title isEqualToString:@"Vein UI native tracer"] && w.visible) return w;
    }
    return nil;
}

static NSView *metal_view(NSView *view) {
    if ([view.layer isKindOfClass:CAMetalLayer.class]) return view;
    for (NSView *child in view.subviews) {
        NSView *found = metal_view(child);
        if (found) return found;
    }
    return nil;
}

// Query WindowServer metadata for exactly our own window ID. No other windows or pixels.
static BOOL owned_onscreen(NSWindow *w) {
    if (w.windowNumber <= 0) return NO;
    CFArrayRef info = CGWindowListCopyWindowInfo(kCGWindowListOptionIncludingWindow, (CGWindowID)w.windowNumber);
    NSArray *windows = CFBridgingRelease(info);
    if (windows.count != 1) return NO;
    NSDictionary *entry = windows.firstObject;
    return [entry[(__bridge NSString *)kCGWindowOwnerPID] intValue] == getpid() &&
           [entry[(__bridge NSString *)kCGWindowIsOnscreen] boolValue];
}

static uint64_t ns(void) { return clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW); }
static void sample(const char *name, uint64_t submits, uint64_t idle, BOOL key) {
    struct rusage r = {0};
    task_vm_info_data_t vm = {0};
    mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
    if (getrusage(RUSAGE_SELF, &r) != 0 ||
        task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&vm, &count) != KERN_SUCCESS) return;
    uint64_t cpu = (uint64_t)(r.ru_utime.tv_sec + r.ru_stime.tv_sec) * 1000000 + r.ru_utime.tv_usec + r.ru_stime.tv_usec;
    fprintf(stderr, "sample=%s mono_ns=%llu cpu_us=%llu rss_bytes=%llu footprint_bytes=%llu peak_rss_bytes=%ld submit_calls=%llu idle_turns=%llu key=%d\n",
            name, (unsigned long long)ns(), (unsigned long long)cpu, (unsigned long long)vm.resident_size,
            (unsigned long long)vm.phys_footprint, r.ru_maxrss, (unsigned long long)submits, (unsigned long long)idle, key);
    fflush(stderr);
}

// Return 0 = wait, 1 = queued native action, 2 = rejected. Coordinates are the fixture node's
// logical points, converted by the actual flipped AppKit Metal view; no global event is posted.
uint64_t vein_probe_tick(uint64_t stage, float x, float y, uint64_t submits, uint64_t idle) {
    @autoreleasepool {
        static uint64_t idle_start;
        static uint64_t ready_since;
        static uint64_t last_stage = UINT64_MAX;
        static uint64_t stage_start;
        if (!vein_probe_enabled() || !NSThread.isMainThread) return 2;
        if (stage != last_stage) { last_stage = stage; stage_start = ns(); }
        NSWindow *w = fixture_window();
        NSView *v = metal_view(w.contentView);
        CAMetalLayer *layer = (CAMetalLayer *)v.layer;
        if (!w || !v || !layer.device || (stage < 2 && (!w.keyWindow || !NSApp.active))) {
            if (ns() - stage_start <= 4000000000ULL) return 0;
            fprintf(stderr, "native_reject=not_ready stage=%llu window=%d view=%d device=%d key=%d application_active=%d\n",
                    (unsigned long long)stage, w != nil, v != nil, layer.device != nil, w.keyWindow, NSApp.active);
            return 2;
        }
        if (stage == 0) {
            if (!owned_onscreen(w)) {
                if (ns() - stage_start <= 4000000000ULL) return 0;
                fprintf(stderr, "native_reject=owned_onscreen_not_confirmed\n");
                return 2;
            }
            if (!ready_since) {
                ready_since = ns();
                fprintf(stderr, "native_window=visible key=1 windowserver_own_onscreen=1 number=%ld layer=%s metal_device=%s drawable=%0.fx%0.f scale=%.2f\n",
                    (long)w.windowNumber, NSStringFromClass(layer.class).UTF8String,
                    layer.device.name.UTF8String, layer.drawableSize.width, layer.drawableSize.height, w.backingScaleFactor);
                sample("startup", submits, idle, w.keyWindow);
                return 0;
            }
            // AppKit must have completed native activation and pumped its queue; no forced focus.
            if (ns() - ready_since < 250000000ULL) return 0;
            NSPoint p = [v convertPoint:NSMakePoint(x, y) toView:nil];
            if (!NSPointInRect(NSMakePoint(x, y), v.bounds)) return 2;
            NSView *root = w.contentView.superview ?: w.contentView;
            NSPoint hitPoint = root.superview ? [root.superview convertPoint:p fromView:nil] : p;
            NSView *hit = [root hitTest:hitPoint];
            if (hit != v) {
                fprintf(stderr, "native_reject=wrong_hit expected=%s actual=%s\n", NSStringFromClass(v.class).UTF8String, hit ? NSStringFromClass(hit.class).UTF8String : "none");
                return 2;
            }
            // Mirror the FakeShell replay sequence via actual owned NSApp event dispatch.
            NSArray<NSEvent *> *events = @[
                [NSEvent mouseEventWithType:NSEventTypeMouseMoved location:p modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:w.windowNumber context:nil eventNumber:99 clickCount:0 pressure:0],
                [NSEvent mouseEventWithType:NSEventTypeLeftMouseDown location:p modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:w.windowNumber context:nil eventNumber:100 clickCount:1 pressure:1],
                [NSEvent mouseEventWithType:NSEventTypeLeftMouseUp location:p modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:w.windowNumber context:nil eventNumber:101 clickCount:1 pressure:0]
            ];
            for (NSEvent *event in events) if (event.window != w) return 2;
            fprintf(stderr, "native_hit=%s application_active=1 owned_events=3 key=%d responder=%s logical_x=%.2f logical_y=%.2f window_x=%.2f window_y=%.2f\n",
                    NSStringFromClass(hit.class).UTF8String, w.keyWindow,
                    NSStringFromClass(w.firstResponder.class).UTF8String, x, y, p.x, p.y);
            for (NSEvent *event in events) [NSApp postEvent:event atStart:NO];
            fprintf(stderr, "native_event=mouse_move_down_up logical_x=%.2f logical_y=%.2f\n", x, y);
            return 1;
        }
        if (stage == 1) {
            for (int i = 0; i < 2; ++i) {
                NSEvent *event = [NSEvent keyEventWithType:i == 0 ? NSEventTypeKeyDown : NSEventTypeKeyUp
                    location:NSZeroPoint modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime
                    windowNumber:w.windowNumber context:nil characters:@" " charactersIgnoringModifiers:@" " isARepeat:NO keyCode:49];
                if (event.window != w) return 2;
                [NSApp postEvent:event atStart:NO];
            }
            fprintf(stderr, "native_event=space_down_up application_active=%d key=%d responder=%s\n", NSApp.active, w.keyWindow, NSStringFromClass(w.firstResponder.class).UTF8String);
            return 1;
        }
        if (stage == 2) {
            // Settle the last frame before measuring idle. It is safe if the user has
            // returned focus to their own app; record actual focus, never reclaim it.
            if (!idle_start) {
                if (ns() - stage_start < 500000000ULL) return 0;
                idle_start = ns();
                sample("idle_begin", submits, idle, w.keyWindow);
                return 0;
            }
            if (ns() - idle_start < 2500000000ULL) return 0;
            sample("idle_end", submits, idle, w.keyWindow);
            [w performClose:nil];
            fprintf(stderr, "native_event=perform_close\n");
            return 1;
        }
        return 2;
    }
}
