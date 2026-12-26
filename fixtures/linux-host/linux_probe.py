#!/usr/bin/env python3
"""Bounded dual-lane Linux host probe (headless, isolated Weston, isolated Xvfb) + C input wire check."""
from __future__ import annotations

import os
from pathlib import Path
import re
import shutil
import socket
import subprocess
import sys
import tempfile
import time


EXPECTED_MARKERS = [
    "ADAPTER_INFO ",
    "PRESENTED_1 ",
    "RESIZED_2 ",
    "INPUT_PARITY_3 ",
    "DPI_SCALE_4 ",
    "SUSPEND_RESUME_5 ",
    "ADOPT_RECREATE_6 ",
    "WINDOW_RECREATE_7 ",
    "DEVICE_LOSS_RECOVER_8 ",
    "TEARDOWN_ZERO_LEAKS_9 ",
    "LINUX_HOST_NATIVE_OK ",
]


def verify_lane_output(lane: str, log: str) -> dict[str, object]:
    pos = 0
    for marker in EXPECTED_MARKERS:
        idx = log.find(marker, pos)
        if idx < 0:
            raise AssertionError(f"[{lane}] missing or out-of-order marker: {marker}\n{log}")
        pos = idx + len(marker)

    adapter_m = re.search(
        r"ADAPTER_INFO lane=(\S+) backend=(\S+) classification=(\S+) adapter_type=(\d+) vendor_id=(\d+) name=(.+)",
        log,
    )
    if not adapter_m:
        raise AssertionError(f"[{lane}] missing ADAPTER_INFO line")
    got_lane, backend, cls, atype, vid, name = adapter_m.groups()
    if got_lane != lane or cls != "SoftwareLavapipe" or int(atype) != 3 or int(vid) != 0x10005:
        raise AssertionError(f"[{lane}] unexpected adapter classification: {adapter_m.groups()}")
    if "llvmpipe" not in name.lower():
        raise AssertionError(f"[{lane}] expected Mesa llvmpipe software adapter, got: {name}")

    times = [int(x) for x in re.findall(r"presented_ns=(\d+)", log)]
    if len(times) != 8 or any(t <= 0 for t in times) or not all(times[i] < times[i + 1] for i in range(7)):
        raise AssertionError(f"[{lane}] non-monotonic presented_ns sequence: {times}")

    p1 = int(re.search(r"PRESENTED_1 .*pixel_w=(\d+)", log)[1])
    p2 = int(re.search(r"RESIZED_2 .*pixel_w=(\d+)", log)[1])
    if p2 <= p1:
        raise AssertionError(f"[{lane}] expected resize pixel_w growth: {p1} -> {p2}")

    dpi_m = re.search(r"DPI_SCALE_4 .*pixel_w_1x=(\d+) pixel_w_15x=(\d+)", log)
    if not dpi_m or int(dpi_m[2]) <= int(dpi_m[1]):
        raise AssertionError(f"[{lane}] expected DPI 1.5x pixel_w growth: {dpi_m}")

    td_m = re.search(
        r"TEARDOWN_ZERO_LEAKS_9 lane=\S+ allocated=(\d+) reclaimed=(\d+) gpu_uploads=(\d+) gpu_reclaimed=(\d+) active=(\d+) pending=(\d+) explicit_errors=(\d+)",
        log,
    )
    if not td_m:
        raise AssertionError(f"[{lane}] missing TEARDOWN_ZERO_LEAKS_9 line")
    alloc, recl, up, rel, act, pend, errs = map(int, td_m.groups())
    if alloc == 0 or alloc != recl or up != rel or act != 0 or pend != 0 or errs < 3:
        raise AssertionError(f"[{lane}] resource leak or recovery check failed: {td_m.groups()}")

    return {
        "lane": lane,
        "backend": backend,
        "classification": cls,
        "adapter": name.strip(),
        "presented_ns": times,
        "pixel_w": (p1, p2, int(dpi_m[2])),
        "leases": (alloc, recl),
        "gpu": (up, rel),
        "explicit_errors": errs,
    }


def run_c_input_wire_probe(ws: Path, out_dir: Path) -> None:
    """Directly exercises Wayland ptr_button/ptr_axis & X11 XCB button/wheel handlers."""
    cflags = subprocess.check_output(
        ["pkg-config", "--cflags", "freetype2", "harfbuzz", "fontconfig", "wayland-client", "xkbcommon", "xcb", "xcb-randr"],
        text=True,
    ).split()
    src = out_dir / "c_input_wire_probe.c"
    exe = out_dir / "c_input_wire_probe"
    src.write_text(
        r"""
#define _POSIX_C_SOURCE 200809L
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <xcb/xcb.h>

static xcb_generic_event_t *g_pending_x11 = NULL;
static xcb_generic_event_t *probe_xcb_poll(xcb_connection_t *c) {
    (void)c;
    xcb_generic_event_t *e = g_pending_x11;
    g_pending_x11 = NULL;
    return e;
}
#define xcb_poll_for_event probe_xcb_poll
#include "pkg/ui/linux/shell_linux.c"
#undef xcb_poll_for_event

static void noop_resize(UiGpu *g, uint32_t w, uint32_t h, float s) { (void)g; (void)w; (void)h; (void)s; }
void ui_gpu_resize(UiGpu *g, uint32_t w, uint32_t h, float s) { noop_resize(g, w, h, s); }
uint32_t ui_gpu_max_dim(const UiGpu *g) { (void)g; return 8192u; }

static void push_x11(LinuxShell *s, uint8_t type, uint8_t detail, uint16_t state, int16_t x, int16_t y) {
    xcb_button_press_event_t *ev = calloc(1, sizeof(*ev));
    assert(ev);
    ev->response_type = type;
    ev->detail = detail;
    ev->state = state;
    ev->event_x = x;
    ev->event_y = y;
    g_pending_x11 = (xcb_generic_event_t *)ev;
    pump_x11(s);
}

static HostEvent pop_ev(LinuxShell *s) {
    assert(s->head != s->tail);
    HostEvent ev = s->inbox[s->head];
    s->head = (s->head + 1u) % INBOX_CAP;
    return ev;
}

int main(void) {
    LinuxShell s = { 0 };
    assert(pthread_mutex_init(&s.mu, NULL) == 0);
    s.scale = 1.0f;
    s.ui_scale = 1.0f;
    s.xkb_ctx = xkb_context_new(XKB_CONTEXT_NO_FLAGS);
    assert(s.xkb_ctx);
    struct xkb_rule_names rn = { .layout = "us" };
    s.xkb_map = xkb_keymap_new_from_names(s.xkb_ctx, &rn, XKB_KEYMAP_COMPILE_NO_FLAGS);
    assert(s.xkb_map);
    s.xkb_st = xkb_state_new(s.xkb_map);
    assert(s.xkb_st);

    // 1. Wayland L/R/M buttons + V/H scroll.
    ptr_motion(&s, NULL, 0u, wl_fixed_from_int(50), wl_fixed_from_int(60));
    HostEvent m = pop_ev(&s);
    assert(m.kind == EV_MOVE && m.a == 50 * 16 && m.b == 60 * 16);

    ptr_button(&s, NULL, 1u, 0u, 0x110u, WL_POINTER_BUTTON_STATE_PRESSED);
    ptr_button(&s, NULL, 2u, 0u, 0x111u, WL_POINTER_BUTTON_STATE_PRESSED);
    ptr_button(&s, NULL, 3u, 0u, 0x112u, WL_POINTER_BUTTON_STATE_PRESSED);
    assert(s.ptr_down && s.ptr_button_mask == 7u);
    ptr_button(&s, NULL, 4u, 0u, 0x111u, WL_POINTER_BUTTON_STATE_RELEASED);
    assert(s.ptr_down && s.ptr_button_mask == 5u);
    ptr_button(&s, NULL, 5u, 0u, 0x110u, WL_POINTER_BUTTON_STATE_RELEASED);
    ptr_button(&s, NULL, 6u, 0u, 0x112u, WL_POINTER_BUTTON_STATE_RELEASED);
    assert(!s.ptr_down && s.ptr_button_mask == 0u);

    HostEvent wl_l_dn = pop_ev(&s);
    HostEvent wl_r_dn = pop_ev(&s);
    HostEvent wl_m_dn = pop_ev(&s);
    HostEvent wl_r_up = pop_ev(&s);
    HostEvent wl_l_up = pop_ev(&s);
    HostEvent wl_m_up = pop_ev(&s);
    assert(wl_l_dn.kind == EV_DOWN && (wl_l_dn.mods & UI_BUTTON_MASK) == UI_BUTTON_LEFT);
    assert(wl_r_dn.kind == EV_DOWN && (wl_r_dn.mods & UI_BUTTON_MASK) == UI_BUTTON_RIGHT);
    assert(wl_m_dn.kind == EV_DOWN && (wl_m_dn.mods & UI_BUTTON_MASK) == UI_BUTTON_MIDDLE);
    assert(wl_r_up.kind == EV_UP && (wl_r_up.mods & UI_BUTTON_MASK) == UI_BUTTON_RIGHT);
    assert(wl_l_up.kind == EV_UP && (wl_l_up.mods & UI_BUTTON_MASK) == UI_BUTTON_LEFT);
    assert(wl_m_up.kind == EV_UP && (wl_m_up.mods & UI_BUTTON_MASK) == UI_BUTTON_MIDDLE);

    ptr_source(&s, NULL, WL_POINTER_AXIS_SOURCE_FINGER);
    ptr_axis(&s, NULL, 0u, WL_POINTER_AXIS_VERTICAL_SCROLL, wl_fixed_from_int(12));
    ptr_axis(&s, NULL, 0u, WL_POINTER_AXIS_HORIZONTAL_SCROLL, wl_fixed_from_int(8));
    HostEvent wl_vs = pop_ev(&s);
    HostEvent wl_hs = pop_ev(&s);
    assert(wl_vs.kind == EV_SCROLL && wl_vs.b == -12 * 16 && (wl_vs.mods & UI_WHEEL_PRECISE) != 0u);
    assert(wl_hs.kind == EV_SCROLL && wl_hs.a == -8 * 16 && (wl_hs.mods & UI_WHEEL_PRECISE) != 0u);

    // 2. X11 L/M/R buttons (detail 1/2/3) + V/H scroll (detail 4/5/6/7).
    push_x11(&s, XCB_BUTTON_PRESS, 1u, 0u, 20, 30);
    push_x11(&s, XCB_BUTTON_PRESS, 2u, 0u, 20, 30);
    push_x11(&s, XCB_BUTTON_PRESS, 3u, 0u, 20, 30);
    push_x11(&s, XCB_BUTTON_RELEASE, 3u, 0u, 20, 30);
    push_x11(&s, XCB_BUTTON_PRESS, 6u, 0u, 20, 30);
    push_x11(&s, XCB_BUTTON_PRESS, 7u, 0u, 20, 30);
    push_x11(&s, XCB_BUTTON_PRESS, 4u, 0u, 20, 30);
    push_x11(&s, XCB_BUTTON_PRESS, 5u, 0u, 20, 30);

    HostEvent x_l = pop_ev(&s);
    HostEvent x_m = pop_ev(&s);
    HostEvent x_r = pop_ev(&s);
    HostEvent x_ru = pop_ev(&s);
    HostEvent x_hl = pop_ev(&s);
    HostEvent x_hr = pop_ev(&s);
    HostEvent x_vu = pop_ev(&s);
    HostEvent x_vd = pop_ev(&s);
    assert(x_l.kind == EV_DOWN && (x_l.mods & UI_BUTTON_MASK) == UI_BUTTON_LEFT);
    assert(x_m.kind == EV_DOWN && (x_m.mods & UI_BUTTON_MASK) == UI_BUTTON_MIDDLE);
    assert(x_r.kind == EV_DOWN && (x_r.mods & UI_BUTTON_MASK) == UI_BUTTON_RIGHT);
    assert(x_ru.kind == EV_UP && (x_ru.mods & UI_BUTTON_MASK) == UI_BUTTON_RIGHT);
    assert(x_hl.kind == EV_SCROLL && x_hl.a == 24 * 16 && x_hl.b == 0);
    assert(x_hr.kind == EV_SCROLL && x_hr.a == -24 * 16 && x_hr.b == 0);
    assert(x_vu.kind == EV_SCROLL && x_vu.b == 24 * 16 && x_vu.a == 0);
    assert(x_vd.kind == EV_SCROLL && x_vd.b == -24 * 16 && x_vd.a == 0);

    xkb_state_unref(s.xkb_st);
    xkb_keymap_unref(s.xkb_map);
    xkb_context_unref(s.xkb_ctx);
    pthread_mutex_destroy(&s.mu);
    puts("C_INPUT_WIRE_PROBE_OK");
    return 0;
}
""".lstrip()
    )
    cc = os.environ.get("BLOOD_CC", "/usr/local/bin/clang-23")
    libs = subprocess.check_output(
        ["pkg-config", "--libs", "freetype2", "harfbuzz", "fontconfig", "wayland-client", "xkbcommon", "xcb", "xcb-randr"],
        text=True,
    ).split()
    subprocess.run(
        [cc, "-std=c23", "-Wall", "-Wextra", "-Wshadow", "-Werror", "-pthread", f"-I{ws}",
         "-ffunction-sections", "-Wl,--gc-sections",
         str(src), str(ws / "pkg/ui/linux/protocols_linux.c"), "-lm", "-o", str(exe)] + cflags + libs,
        check=True,
    )
    res = subprocess.run([str(exe)], text=True, capture_output=True, timeout=15, check=True)
    if "C_INPUT_WIRE_PROBE_OK" not in res.stdout:
        raise AssertionError(f"C input wire probe failed: {res.stdout}\n{res.stderr}")
    print(res.stdout.strip())


def clean_base_env(runtime_dir: Path) -> dict[str, str]:
    env = dict(os.environ)
    env.pop("WAYLAND_DISPLAY", None)
    env.pop("DISPLAY", None)
    env["XDG_RUNTIME_DIR"] = str(runtime_dir)
    env["LD_LIBRARY_PATH"] = "/usr/local/lib"
    return env


def run_headless_lane(binary: Path, out_dir: Path) -> dict[str, object]:
    rt = out_dir / "rt-headless"
    rt.mkdir(parents=True, exist_ok=True)
    os.chmod(rt, 0o700)
    env = clean_base_env(rt)
    env["VEIN_LINUX_HOST_LANE"] = "headless"
    res = subprocess.run([str(binary)], env=env, text=True, capture_output=True, timeout=45)
    log_path = out_dir / "lane_headless.txt"
    log_path.write_text(res.stdout + ("\n--- STDERR ---\n" + res.stderr if res.stderr else ""))
    if res.returncode != 0:
        raise AssertionError(f"headless lane exited {res.returncode}:\n{log_path.read_text()}")
    return verify_lane_output("headless", res.stdout)


def run_weston_lane(binary: Path, out_dir: Path) -> dict[str, object]:
    rt = out_dir / "rt-weston"
    rt.mkdir(parents=True, exist_ok=True)
    os.chmod(rt, 0o700)
    wl_sock = f"wayland-vein-{os.getpid()}"
    env = clean_base_env(rt)
    weston_log = out_dir / "weston.log"
    proc = subprocess.Popen(
        [
            "weston",
            "--backend=headless-backend.so",
            f"--socket={wl_sock}",
            "--width=960",
            "--height=640",
            "--idle-time=0",
        ],
        env=env,
        stdout=weston_log.open("w"),
        stderr=subprocess.STDOUT,
    )
    try:
        sock_path = rt / wl_sock
        deadline = time.monotonic() + 10.0
        while time.monotonic() < deadline:
            if proc.poll() is not None:
                raise AssertionError(f"weston exited early ({proc.returncode}):\n{weston_log.read_text()}")
            if sock_path.exists():
                break
            time.sleep(0.05)
        if not sock_path.exists():
            raise AssertionError(f"weston socket {sock_path} did not appear:\n{weston_log.read_text()}")

        run_env = clean_base_env(rt)
        run_env["WAYLAND_DISPLAY"] = wl_sock
        run_env["VEIN_LINUX_HOST_LANE"] = "wayland"
        res = subprocess.run([str(binary)], env=run_env, text=True, capture_output=True, timeout=45)
        log_path = out_dir / "lane_wayland.txt"
        log_path.write_text(res.stdout + ("\n--- STDERR ---\n" + res.stderr if res.stderr else ""))
        if res.returncode != 0:
            raise AssertionError(f"wayland lane exited {res.returncode}:\n{log_path.read_text()}")
        return verify_lane_output("wayland", res.stdout)
    finally:
        proc.terminate()
        try:
            proc.wait(timeout=5)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait(timeout=5)


def pick_free_x11_display() -> int:
    for d in range(95, 130):
        if Path(f"/tmp/.X11-unix/X{d}").exists() or Path(f"/tmp/.X{d}-lock").exists():
            continue
        with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
            if s.connect_ex(("127.0.0.1", 6000 + d)) != 0:
                return d
    raise AssertionError("no free Xvfb display slot in :95..:129")


def x11_unix_socket_usable() -> bool:
    p = Path("/tmp/.X11-unix")
    if not p.exists() or not os.access(p, os.W_OK):
        return False
    return (p.stat().st_mode & 0o1000) != 0


def run_xvfb_lane(binary: Path, out_dir: Path) -> dict[str, object]:
    rt = out_dir / "rt-x11"
    rt.mkdir(parents=True, exist_ok=True)
    os.chmod(rt, 0o700)
    disp_num = pick_free_x11_display()
    disp = f":{disp_num}"
    xvfb_log = out_dir / "xvfb.log"
    use_unix = x11_unix_socket_usable()
    if use_unix:
        xvfb_cmd = ["Xvfb", disp, "-screen", "0", "1024x768x24", "-nolisten", "tcp"]
        client_disp = disp
    else:
        xvfb_cmd = ["Xvfb", disp, "-screen", "0", "1024x768x24", "-nolisten", "unix", "-listen", "tcp"]
        client_disp = f"127.0.0.1{disp}"

    proc = subprocess.Popen(
        xvfb_cmd,
        env=clean_base_env(rt),
        stdout=xvfb_log.open("w"),
        stderr=subprocess.STDOUT,
    )
    try:
        sock_path = Path(f"/tmp/.X11-unix/X{disp_num}")
        ready = False
        deadline = time.monotonic() + 10.0
        while time.monotonic() < deadline:
            if proc.poll() is not None:
                raise AssertionError(f"Xvfb exited early ({proc.returncode}):\n{xvfb_log.read_text()}")
            if use_unix:
                if sock_path.exists():
                    ready = True
                    break
            else:
                with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
                    if s.connect_ex(("127.0.0.1", 6000 + disp_num)) == 0:
                        ready = True
                        break
            time.sleep(0.05)
        if not ready:
            raise AssertionError(f"Xvfb listener for {client_disp} did not appear:\n{xvfb_log.read_text()}")

        run_env = clean_base_env(rt)
        run_env["DISPLAY"] = client_disp
        run_env["VEIN_LINUX_HOST_LANE"] = "x11"
        res = subprocess.run([str(binary)], env=run_env, text=True, capture_output=True, timeout=45)
        log_path = out_dir / "lane_x11.txt"
        log_path.write_text(res.stdout + ("\n--- STDERR ---\n" + res.stderr if res.stderr else ""))
        if res.returncode != 0:
            raise AssertionError(f"x11 lane exited {res.returncode}:\n{log_path.read_text()}")
        return verify_lane_output("x11", res.stdout)
    finally:
        proc.terminate()
        try:
            proc.wait(timeout=5)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait(timeout=5)


def main() -> None:
    if len(sys.argv) != 4:
        raise SystemExit(f"usage: {sys.argv[0]} <ws_dir> <linux_host_native_bin> <out_dir>")
    ws = Path(sys.argv[1]).resolve()
    binary = Path(sys.argv[2]).resolve()
    out_dir = Path(sys.argv[3]).resolve()

    run_c_input_wire_probe(ws, out_dir)
    headless = run_headless_lane(binary, out_dir)
    wayland = run_weston_lane(binary, out_dir)
    x11 = run_xvfb_lane(binary, out_dir)

    for r in (headless, wayland, x11):
        print(
            f"VERIFIED lane={r['lane']} backend={r['backend']} cls={r['classification']} "
            f"adapter='{r['adapter']}' pixel_w={r['pixel_w']} leases={r['leases']} "
            f"gpu={r['gpu']} errs={r['explicit_errors']}"
        )
    print("BLOCKED: bare-metal physical Linux Vulkan GPU hardware (Mesa llvmpipe type=4 software Vulkan only)")


if __name__ == "__main__":
    main()
