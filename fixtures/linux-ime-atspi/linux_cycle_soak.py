#!/usr/bin/env python3
"""Isolated Wayland (Weston headless) & X11 (Xvfb) #20 Workload v1 cycle & soak harness."""

import argparse
import json
import math
import os
import shutil
import signal
import socket
import subprocess
import sys
import tempfile
import time


CEILINGS = {
    "max_cold_p95_ns": 1_000_000_000,
    "max_input_p95_ns": 100_000_000,
    "max_idle_cpu_pct": 1.0,
    "max_live_cpu_pct": 5.0,
    "max_frame_dt_p95_ns": 16_700_000,
    "min_window_cycles": 100,
    "max_rss_bytes": 512 * 1024 * 1024,
    "full_soak_seconds": 7200,
}


def clean_env(rt_dir: str, home_dir: str) -> dict:
    env = os.environ.copy()
    for k in (
        "DISPLAY",
        "WAYLAND_DISPLAY",
        "DBUS_SESSION_BUS_ADDRESS",
        "AT_SPI_BUS_ADDRESS",
        "IBUS_ADDRESS",
        "WAYLAND_SOCKET",
    ):
        env.pop(k, None)
    env["XDG_RUNTIME_DIR"] = rt_dir
    env["HOME"] = home_dir
    env["XDG_CONFIG_HOME"] = os.path.join(home_dir, ".config")
    env["XDG_CACHE_HOME"] = os.path.join(home_dir, ".cache")
    env["XDG_DATA_HOME"] = os.path.join(home_dir, ".local/share")
    for d in (rt_dir, env["XDG_CONFIG_HOME"], env["XDG_CACHE_HOME"], env["XDG_DATA_HOME"]):
        os.makedirs(d, mode=0o700, exist_ok=True)
    return env


def kill_procs(procs: list) -> None:
    for p in reversed(procs):
        if p and p.poll() is None:
            try:
                os.killpg(os.getpgid(p.pid), signal.SIGTERM)
            except Exception:
                try:
                    p.terminate()
                except Exception:
                    pass
    time.sleep(0.25)
    for p in reversed(procs):
        if p and p.poll() is None:
            try:
                os.killpg(os.getpgid(p.pid), signal.SIGKILL)
            except Exception:
                try:
                    p.kill()
                except Exception:
                    pass


def start_weston(env: dict, rt_dir: str, sock_name: str, procs: list) -> None:
    log_path = os.path.join(rt_dir, "weston_gate.log")
    log_f = open(log_path, "w")
    p = subprocess.Popen(
        [
            "weston",
            "--backend=headless-backend.so",
            f"--socket={sock_name}",
            "--width=1280",
            "--height=720",
            "--idle-time=0",
        ],
        env=env,
        stdout=log_f,
        stderr=subprocess.STDOUT,
        start_new_session=True,
    )
    procs.append(p)
    sock_path = os.path.join(rt_dir, sock_name)
    deadline = time.time() + 10.0
    while time.time() < deadline:
        if p.poll() is not None:
            raise RuntimeError(f"weston exited early: {open(log_path).read()}")
        if os.path.exists(sock_path):
            env["WAYLAND_DISPLAY"] = sock_name
            return
        time.sleep(0.1)
    raise RuntimeError("weston socket timeout")


def start_xvfb(env: dict, rt_dir: str, procs: list) -> None:
    for dnum in range(96, 130):
        port = 6000 + dnum
        s = socket.socket()
        try:
            s.bind(("127.0.0.1", port))
            s.close()
        except OSError:
            s.close()
            continue
        log_path = os.path.join(rt_dir, f"xvfb_gate_{dnum}.log")
        log_f = open(log_path, "w")
        p = subprocess.Popen(
            ["Xvfb", f":{dnum}", "-screen", "0", "1280x720x24", "-ac", "-noreset"],
            env=env,
            stdout=log_f,
            stderr=subprocess.STDOUT,
            start_new_session=True,
        )
        time.sleep(0.35)
        if p.poll() is None:
            procs.append(p)
            env["DISPLAY"] = f":{dnum}"
            return
        p2 = subprocess.Popen(
            [
                "Xvfb",
                f":{dnum}",
                "-nolisten",
                "local",
                "-listen",
                "tcp",
                "-screen",
                "0",
                "1280x720x24",
                "-ac",
                "-noreset",
            ],
            env=env,
            stdout=log_f,
            stderr=subprocess.STDOUT,
            start_new_session=True,
        )
        time.sleep(0.35)
        if p2.poll() is None:
            procs.append(p2)
            env["DISPLAY"] = f"127.0.0.1:{dnum}"
            return
    raise RuntimeError("failed to start Xvfb")


def read_proc_mem(pid: int) -> tuple:
    """Returns (vm_rss_bytes, vm_hwm_bytes, vm_size_bytes) from /proc/<pid>/status."""
    rss = hwm = vsize = 0
    try:
        with open(f"/proc/{pid}/status", "r") as f:
            for ln in f:
                if ln.startswith("VmRSS:"):
                    rss = int(ln.split()[1]) * 1024
                elif ln.startswith("VmHWM:"):
                    hwm = int(ln.split()[1]) * 1024
                elif ln.startswith("VmSize:"):
                    vsize = int(ln.split()[1]) * 1024
    except Exception:
        pass
    return rss, hwm, vsize


def read_proc_cpu_ticks(pid: int) -> int:
    try:
        with open(f"/proc/{pid}/stat", "r") as f:
            raw = f.read()
        rparen = raw.rfind(")")
        parts = raw[rparen + 2 :].split()
        # utime (#14 -> index 11 after state), stime (#15 -> index 12 after state)
        return int(parts[11]) + int(parts[12])
    except Exception:
        return 0


def pct(values: list, q: int) -> int:
    if not values:
        return 0
    sv = sorted(values)
    idx = (len(sv) * q + 99) // 100
    idx = max(0, min(len(sv) - 1, idx - 1))
    return sv[idx]


def parse_kv(line: str) -> dict:
    out = {}
    for tok in line.split()[1:]:
        if "=" in tok:
            k, v = tok.split("=", 1)
            out[k] = v
    return out


def run_lane(backend: str, native_bin: str, out_dir: str, cycles: int, soak_seconds: int) -> dict:
    iso = tempfile.mkdtemp(prefix=f"vn-gt-{backend[:2]}-")
    env = clean_env(os.path.join(iso, "rt"), os.path.join(iso, "hm"))
    procs = []
    clk_tck = os.sysconf(os.sysconf_names["SC_CLK_TCK"])
    try:
        if backend == "wayland":
            start_weston(env, env["XDG_RUNTIME_DIR"], f"wl-{os.getpid()}", procs)
        elif backend == "x11":
            start_xvfb(env, env["XDG_RUNTIME_DIR"], procs)
        else:
            raise ValueError(f"unknown backend {backend}")

        e2 = env.copy()
        e2["VEIN_NATIVE_MODE"] = "gate_cycles"
        e2["VEIN_GATE_CYCLES"] = str(cycles)
        e2["VEIN_GATE_SOAK_SECS"] = str(soak_seconds)

        t0 = time.monotonic()
        p = subprocess.Popen(
            [native_bin],
            env=e2,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            start_new_session=True,
        )
        procs.append(p)

        peak_rss = 0
        peak_hwm = 0
        peak_vmsize = 0
        last_rss = 0
        last_vmsize = 0
        last_ticks = 0

        import selectors
        sel = selectors.DefaultSelector()
        sel.register(p.stdout, selectors.EVENT_READ)
        stdout_lines = []
        idle_ticks_start = None
        idle_wall_start = None
        idle_cpu_pct = 0.0
        eof = False
        while not eof:
            rss, hwm, vsize = read_proc_mem(p.pid)
            if rss > 0:
                last_rss = rss
                peak_rss = max(peak_rss, rss)
            if hwm > 0:
                peak_hwm = max(peak_hwm, hwm)
            if vsize > 0:
                last_vmsize = vsize
                peak_vmsize = max(peak_vmsize, vsize)
            ticks = read_proc_cpu_ticks(p.pid)
            if ticks > 0:
                last_ticks = ticks

            events = sel.select(timeout=0.1)
            for key, _ in events:
                ln = key.fileobj.readline()
                if ln == "":
                    eof = True
                else:
                    s_ln = ln.rstrip("\n")
                    stdout_lines.append(s_ln)
                    if s_ln.startswith("GATE_IDLE_BEGIN "):
                        idle_ticks_start = read_proc_cpu_ticks(p.pid)
                        idle_wall_start = time.monotonic()
                    elif s_ln.startswith("GATE_IDLE_END ") and idle_ticks_start is not None:
                        dt_idle = max(0.001, time.monotonic() - idle_wall_start)
                        dticks = max(0, read_proc_cpu_ticks(p.pid) - idle_ticks_start)
                        idle_cpu_pct = (dticks / float(clk_tck)) / dt_idle * 100.0

        rc = p.wait(timeout=15)
        stderr = p.stderr.read()
        elapsed = max(0.001, time.monotonic() - t0)
        avg_cpu_pct = (last_ticks / float(clk_tck)) / elapsed * 100.0

        cold_ns = []
        input_ns = []
        sync_dt_ns = []
        present_dt_ns = []
        summary = {}
        for ln in stdout_lines:
            if ln.startswith("GATE_CYCLE "):
                kv = parse_kv(ln)
                cold_ns.append(int(kv["cold_ns"]))
                input_ns.append(int(kv["input_ns"]))
            elif ln.startswith("GATE_SOAK_FRAME "):
                kv = parse_kv(ln)
                sync_dt_ns.append(int(kv["sync_dt_ns"]))
                present_dt_ns.append(int(kv["present_dt_ns"]))
            elif ln.startswith("GATE_SUMMARY "):
                summary = parse_kv(ln)

        if rc != 0 or not summary:
            raise RuntimeError(
                f"{backend} gate_cycles failed rc={rc} stderr={stderr!r} tail={stdout_lines[-10:]!r}"
            )

        peak_rss_final = max(peak_rss, peak_hwm, last_rss)
        report = {
            "backend": summary.get("backend", backend),
            "adapter": summary.get("adapter", ""),
            "is_llvmpipe": summary.get("is_llvmpipe", "true") == "true",
            "cycles": int(summary["cycles"]),
            "cycles_ok": int(summary["cycles_ok"]),
            "alloc": int(summary["alloc"]),
            "reclaim": int(summary["reclaim"]),
            "gpu_up": int(summary["gpu_up"]),
            "gpu_rel": int(summary["gpu_rel"]),
            "cold_p50_ns": pct(cold_ns, 50),
            "cold_p95_ns": pct(cold_ns, 95),
            "cold_max_ns": max(cold_ns) if cold_ns else 0,
            "input_p50_ns": pct(input_ns, 50),
            "input_p95_ns": pct(input_ns, 95),
            "input_max_ns": max(input_ns) if input_ns else 0,
            "soak_frames": len(sync_dt_ns),
            "sync_dt_p95_ns": pct(sync_dt_ns, 95),
            "present_dt_p95_ns": pct(present_dt_ns, 95),
            "peak_rss_bytes": peak_rss_final,
            "peak_vm_size_bytes": max(peak_vmsize, last_vmsize),
            "wall_seconds": round(elapsed, 3),
            "idle_cpu_pct": round(idle_cpu_pct, 2),
            "avg_cpu_pct": round(avg_cpu_pct, 2),
            "soak_seconds_requested": soak_seconds,
        }
        return report
    finally:
        kill_procs(procs)
        shutil.rmtree(iso, ignore_errors=True)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("native_bin")
    ap.add_argument("out_dir")
    ap.add_argument("--cycles", type=int, default=100)
    ap.add_argument("--soak-seconds", type=int, default=15)
    args = ap.parse_args()

    lanes = [
        run_lane("wayland", args.native_bin, args.out_dir, args.cycles, args.soak_seconds),
        run_lane("x11", args.native_bin, args.out_dir, args.cycles, args.soak_seconds),
    ]

    failed_reasons = []
    for r in lanes:
        if r["cycles_ok"] < CEILINGS["min_window_cycles"]:
            failed_reasons.append(f"{r['backend']}: cycles_ok={r['cycles_ok']} < 100")
        if r["alloc"] != r["reclaim"] or r["gpu_up"] != r["gpu_rel"]:
            failed_reasons.append(f"{r['backend']}: leak alloc={r['alloc']} reclaim={r['reclaim']} gpu={r['gpu_up']}/{r['gpu_rel']}")
        if r["cold_p95_ns"] > CEILINGS["max_cold_p95_ns"]:
            failed_reasons.append(f"{r['backend']}: cold_p95_ns={r['cold_p95_ns']} > 1s")
        if r["input_p95_ns"] > CEILINGS["max_input_p95_ns"]:
            failed_reasons.append(f"{r['backend']}: input_p95_ns={r['input_p95_ns']} > 100ms")
        if r["peak_rss_bytes"] > CEILINGS["max_rss_bytes"]:
            failed_reasons.append(f"{r['backend']}: peak_rss_bytes={r['peak_rss_bytes']} > 512 MiB")
        if r["idle_cpu_pct"] > CEILINGS["max_idle_cpu_pct"]:
            failed_reasons.append(f"{r['backend']}: idle_cpu_pct={r['idle_cpu_pct']}% > 1.0%")

    status = "FAIL" if failed_reasons else (
        "NON_HW_LLVMPYPE_PARTIAL_2H_SOAKED" if args.soak_seconds >= CEILINGS["full_soak_seconds"]
        else "NON_HW_LLVMPYPE_PARTIAL"
    )

    payload = {
        "workload": "Workload v1 (10240 records, seed=0x5EED0018, 64x64 texture, S3.1 ceilings)",
        "status": status,
        "physical_gpu_status": "BLOCKED (software Mesa llvmpipe only; bare-metal physical Linux Vulkan GPU unavailable)",
        "soak_2h_status": (
            "COMPLETE" if args.soak_seconds >= CEILINGS["full_soak_seconds"]
            else f"PENDING_2H_SOAK (ran {args.soak_seconds}s per lane; pass --soak-seconds 7200 for full 2h wall-clock soak)"
        ),
        "ceilings": CEILINGS,
        "lanes": lanes,
        "failures": failed_reasons,
    }

    report_path = os.path.join(args.out_dir, "linux_gate_report.json")
    with open(report_path, "w") as f:
        json.dump(payload, f, indent=2)

    print(f"LINUX_GATE_STATUS={status}")
    print(f"PHYSICAL_GPU_STATUS={payload['physical_gpu_status']}")
    print(f"SOAK_2H_STATUS={payload['soak_2h_status']}")
    for r in lanes:
        print(
            f"LANE={r['backend']} adapter={r['adapter']!r} llvmpipe={r['is_llvmpipe']} "
            f"cycles={r['cycles_ok']}/{r['cycles']} leaks={r['alloc'] - r['reclaim']}+{r['gpu_up'] - r['gpu_rel']} "
            f"cold_p95_ms={r['cold_p95_ns'] / 1e6:.2f} input_p95_ms={r['input_p95_ns'] / 1e6:.2f} "
            f"soak_frames={r['soak_frames']} sync_p95_ms={r['sync_dt_p95_ns'] / 1e6:.2f} "
            f"rss_mib={r['peak_rss_bytes'] / (1024 * 1024):.1f} vmsize_mib={r['peak_vm_size_bytes'] / (1024 * 1024):.1f} "
            f"idle_cpu_pct={r['idle_cpu_pct']} avg_cpu_pct={r['avg_cpu_pct']}"
        )
    if failed_reasons:
        print("FAILURES:", "; ".join(failed_reasons), file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
