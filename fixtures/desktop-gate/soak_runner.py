#!/usr/bin/env python3
"""
Desktop Resource & Latency Gate Runner (#20 Mac Lane)

Runs the frozen 10k-record Mac inspector & 100-NSWindow-cycle binary across:
  1. Benchmark trials (10 cold starts, 20 input-to-visible, 60-frame sync ping-pong,
     60-frame pipelined 60Hz Metal RING_COUNT=3)
  2. Idle disarm + pure-idle single-core CPU% probe
  3. Live 60Hz single-core CPU% + Metal UMA footprint probe
  4. 100 real NSWindow open/present/close cycles (zero leak verification)
  5. Configurable wall-clock soak (--soak-seconds N; default 15s, full 2h = 7200s)

Honesty guarantees:
  - Reports raw p50/p95/p99/max/jank and every passed/failed trial.
  - Reports both sequential synchronous #27 ping-pong and pipelined 60Hz Metal intervals.
  - Separates CPU physical/RSS, Blood heap, and GPU/Metal UMA memory.
  - Explicitly marks #20 PARTIAL unless --soak-seconds >= 7200, and marks
    Windows D3D12 (#3) and Linux Vulkan (#4) BLOCKED.
"""

from __future__ import annotations

import argparse
import ctypes
import json
import os
import re
import subprocess
import sys
import time
from pathlib import Path
from typing import Any


# Frozen #20 Mac Ceilings (frozen prior to tuning)
CEILINGS = {
    "cold_p95_ms": 1000.0,
    "input_p95_ms": 100.0,
    "idle_cpu_pct": 1.0,
    "live_cpu_pct": 5.0,
    "frame_interval_p95_ms": 16.7,
    "window_cycles": 100,
    "max_rss_mib": 512.0,
    "full_soak_seconds": 7200,
}


class MachTimebaseInfo(ctypes.Structure):
    _fields_ = [("numer", ctypes.c_uint32), ("denom", ctypes.c_uint32)]


class RusageInfoV4(ctypes.Structure):
    _fields_ = [("words", ctypes.c_uint64 * 37)]


_LIBSYSTEM = ctypes.CDLL("/usr/lib/libSystem.B.dylib")
_TIMEBASE = MachTimebaseInfo()
_LIBSYSTEM.mach_timebase_info(ctypes.byref(_TIMEBASE))


def mach_ticks_to_ns(ticks: int) -> int:
    return (ticks * _TIMEBASE.numer) // _TIMEBASE.denom


def read_proc_rusage(pid: int) -> dict[str, int] | None:
    ri = RusageInfoV4()
    rc = _LIBSYSTEM.proc_pid_rusage(ctypes.c_int(pid), ctypes.c_int(4), ctypes.byref(ri))
    if rc != 0:
        return None
    return {
        "user_ns": mach_ticks_to_ns(ri.words[2]),
        "sys_ns": mach_ticks_to_ns(ri.words[3]),
        "resident_bytes": int(ri.words[8]),
        "phys_footprint_bytes": int(ri.words[9]),
        "peak_phys_footprint_bytes": int(ri.words[30]),
    }


def _parse_size_to_bytes(val_str: str, unit: str) -> int:
    v = float(val_str)
    u = unit.upper()
    if u == "B":
        return int(v)
    if u == "KB" or u == "K":
        return int(v * 1024)
    if u == "MB" or u == "M":
        return int(v * 1024 * 1024)
    if u == "GB" or u == "G":
        return int(v * 1024 * 1024 * 1024)
    return int(v)


def sample_footprint(pid: int) -> dict[str, Any] | None:
    res = subprocess.run(["footprint", str(pid)], capture_output=True, text=True, timeout=10)
    if res.returncode != 0:
        return None
    out = res.stdout
    total_bytes = None
    m_tot = re.search(r"Footprint:\s+([0-9.]+)\s+(B|KB|MB|GB)", out)
    if m_tot:
        total_bytes = _parse_size_to_bytes(m_tot.group(1), m_tot.group(2))

    uma_dirty = 0
    uma_clean = 0
    uma_reclaim = 0
    uma_cats: dict[str, int] = {}
    for line in out.splitlines():
        m = re.match(
            r"^\s*([0-9.]+)\s+(B|KB|MB|GB)\s+([0-9.]+)\s+(B|KB|MB|GB)\s+([0-9.]+)\s+(B|KB|MB|GB)\s+\d+\s+(.+?)\s*$",
            line,
        )
        if not m:
            continue
        dirty = _parse_size_to_bytes(m.group(1), m.group(2))
        clean = _parse_size_to_bytes(m.group(3), m.group(4))
        recl = _parse_size_to_bytes(m.group(5), m.group(6))
        cat = m.group(7).strip()
        if any(tok in cat for tok in ("IOAccelerator", "IOSurface", "CoreAnimation", "Metal", "GFX")):
            uma_dirty += dirty
            uma_clean += clean
            uma_reclaim += recl
            uma_cats[cat] = uma_cats.get(cat, 0) + dirty + clean
    return {
        "footprint_bytes": total_bytes,
        "uma_gpu_dirty_bytes": uma_dirty,
        "uma_gpu_clean_bytes": uma_clean,
        "uma_gpu_reclaimable_bytes": uma_reclaim,
        "uma_categories": uma_cats,
    }


def parse_kv(line: str) -> dict[str, str]:
    out: dict[str, str] = {}
    for tok in line.strip().split()[1:]:
        if "=" in tok:
            k, v = tok.split("=", 1)
            out[k] = v
    return out


def verify_soak_receipt(result: dict[str, Any], requested_seconds: int) -> tuple[bool, int]:
    """Require the native measured interval and retain it even after a failure."""
    lines = result["lines"]
    summaries = [parse_kv(line) for line in lines if line.startswith("SOAK_SUMMARY ")]
    if len(summaries) != 1:
        return False, 0
    summary = summaries[0]
    try:
        elapsed_ns = int(summary["elapsed_ns"])
        if elapsed_ns < 0:
            return False, 0
    except (KeyError, ValueError):
        return False, 0
    ready = [parse_kv(line) for line in lines if line.startswith("SOAK_READY ")]
    if len(ready) != 1 or lines.count("SOAK_OK") != 1:
        return False, elapsed_ns
    if next(i for i, line in enumerate(lines) if line.startswith("SOAK_READY ")) >= next(i for i, line in enumerate(lines) if line.startswith("SOAK_SUMMARY ")):
        return False, elapsed_ns
    try:
        complete = (
            requested_seconds > 0
            and result["exit_code"] == 0
            and lines[-1] == "SOAK_OK"
            and int(ready[0]["target_seconds"]) == requested_seconds
            and elapsed_ns >= requested_seconds * 1_000_000_000
            and result["wall_ns"] >= elapsed_ns
            and int(summary["frames"]) > 0
            and int(summary["leaked_leases"]) == 0
            and int(summary["leaked_gpu"]) == 0
        )
        return complete, elapsed_ns
    except (KeyError, ValueError):
        return False, elapsed_ns


def complete_frame_sample(summary: dict[str, str], expected_frames: int) -> bool:
    """The burst includes one warmup timestamp and one per planned frame."""
    try:
        return (
            expected_frames > 0 and int(summary["frames"]) == expected_frames
            and int(summary["receipts"]) == expected_frames + 1
            and int(summary["intervals"]) == expected_frames
        )
    except (KeyError, ValueError):
        return False


def run_phase_with_probe(
    exe: str,
    env_overrides: dict[str, str],
    ready_prefix: str | None = None,
    sample_footprint_after_s: float | None = None,
) -> dict[str, Any]:
    env = os.environ.copy()
    env.update(env_overrides)
    t_wall0 = time.monotonic_ns()
    proc = subprocess.Popen(
        [exe],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        bufsize=1,
        env=env,
    )
    assert proc.stdout is not None
    lines: list[str] = []
    ri_ready: dict[str, int] | None = None
    t_ready: int | None = None
    ri_last: dict[str, int] | None = None
    t_last: int | None = None
    fp_sample: dict[str, Any] | None = None

    import selectors

    sel = selectors.DefaultSelector()
    sel.register(proc.stdout, selectors.EVENT_READ)
    fp_taken = False
    eof = False

    while not eof:
        events = sel.select(timeout=0.15)
        now_ns = time.monotonic_ns()
        if ready_prefix is None or ri_ready is not None:
            ri_cur = read_proc_rusage(proc.pid)
            if ri_cur is not None:
                ri_last = ri_cur
                t_last = now_ns
                if ri_ready is None:
                    ri_ready = ri_cur
                    t_ready = now_ns
        if (
            not fp_taken
            and sample_footprint_after_s is not None
            and (t_ready is not None)
            and (now_ns - t_ready) >= int(sample_footprint_after_s * 1e9)
        ):
            fp_sample = sample_footprint(proc.pid)
            fp_taken = True

        for key, _ in events:
            line = key.fileobj.readline()
            if not line:
                eof = True
                break
            line_s = line.rstrip("\n")
            lines.append(line_s)
            if ready_prefix and line_s.startswith(ready_prefix) and ri_ready is None:
                ri_ready = read_proc_rusage(proc.pid)
                t_ready = time.monotonic_ns()
                ri_last = ri_ready
                t_last = t_ready

    sel.close()
    err_out = proc.stderr.read() if proc.stderr else ""
    _, status, rusage = os.wait4(proc.pid, 0)
    exit_code = os.waitstatus_to_exitcode(status)
    wall_ns = time.monotonic_ns() - t_wall0

    cpu_window_pct = None
    if ri_ready and ri_last and t_ready and t_last and t_last > t_ready:
        du = ri_last["user_ns"] - ri_ready["user_ns"]
        ds = ri_last["sys_ns"] - ri_ready["sys_ns"]
        cpu_window_pct = ((du + ds) / float(t_last - t_ready)) * 100.0

    total_cpu_ns = int((rusage.ru_utime + rusage.ru_stime) * 1e9)
    total_cpu_pct = (total_cpu_ns / float(wall_ns)) * 100.0 if wall_ns > 0 else 0.0
    maxrss_bytes = int(rusage.ru_maxrss)  # macOS ru_maxrss is in bytes

    return {
        "exit_code": exit_code,
        "lines": lines,
        "stderr": err_out,
        "wall_ns": wall_ns,
        "total_cpu_ns": total_cpu_ns,
        "total_cpu_pct": total_cpu_pct,
        "window_cpu_pct": cpu_window_pct,
        "ru_maxrss_bytes": maxrss_bytes,
        "rusage_last": ri_last,
        "footprint": fp_sample,
    }


def main() -> int:
    ap = argparse.ArgumentParser(description="Vein UI Mac #20 Desktop Gate & Soak Runner")
    ap.add_argument("binary", help="Path to compiled vein_desktop_gate binary")
    ap.add_argument("--soak-seconds", type=int, default=15, help="Soak duration in seconds (default: 15; full 2h = 7200)")
    ap.add_argument("--idle-seconds", type=int, default=4, help="Pure-idle CPU probe duration in seconds (default: 4)")
    ap.add_argument("--live-seconds", type=int, default=3, help="Pure-live 60Hz CPU probe duration in seconds (default: 3)")
    ap.add_argument("--skip-cycles", action="store_true", help="Skip 100-window-cycle stress phase")
    ap.add_argument("--json-out", type=str, default=None, help="Optional JSON report path")
    args = ap.parse_args()

    if args.soak_seconds <= 0:
        ap.error("--soak-seconds must be positive")

    exe = str(Path(args.binary).resolve())
    if not Path(exe).exists():
        print(f"ERROR: binary not found: {exe}", file=sys.stderr)
        return 2

    report: dict[str, Any] = {
        "platform": "macos-arm64",
        "ceilings": CEILINGS,
        "soak_seconds_requested": args.soak_seconds,
        "soak_status": "NOT_RUN",
        "cross_os_status": {
            "windows_d3d12": "BLOCKED (#3/#10/#14: no physical host)",
            "linux_vulkan": "BLOCKED (#4/#11/#15: no physical host)",
            "web_ios_android": "DEFERRED_POST_RC_OPTIONAL (#22-#24)",
        },
        "phases": {},
    }

    all_passed = True

    # 1. Benchmark Phase (Cold 10x, Input-to-visible 20x, Sync 60f, Pipelined 60f)
    print("=== [1/5] Benchmark Phase (Cold Start 10x, Input-to-Visible 20x, Sync & Pipelined 60Hz) ===")
    bench_res = run_phase_with_probe(exe, {"VEIN_GATE_MODE": "bench"}, sample_footprint_after_s=1.0)
    for ln in bench_res["lines"]:
        print(ln)
    if bench_res["stderr"]:
        print(bench_res["stderr"], file=sys.stderr)
    if bench_res["exit_code"] != 0:
        all_passed = False

    cold_trials = [parse_kv(l) for l in bench_res["lines"] if l.startswith("COLD_TRIAL ")]
    input_trials = [parse_kv(l) for l in bench_res["lines"] if l.startswith("INPUT_TRIAL ")]
    cold_sum = next((parse_kv(l) for l in bench_res["lines"] if l.startswith("COLD_SUMMARY ")), {})
    input_sum = next((parse_kv(l) for l in bench_res["lines"] if l.startswith("INPUT_SUMMARY ")), {})
    sync_burst = next((parse_kv(l) for l in bench_res["lines"] if l.startswith("SYNC_BURST ")), {})
    pipe_burst = next((parse_kv(l) for l in bench_res["lines"] if l.startswith("PIPE_BURST ")), {})
    bench_mem = next((parse_kv(l) for l in bench_res["lines"] if l.startswith("BENCH_MEM ")), {})

    report["phases"]["bench"] = {
        "exit_code": bench_res["exit_code"],
        "cold_trials": cold_trials,
        "cold_summary": cold_sum,
        "input_trials": input_trials,
        "input_summary": input_sum,
        "sync_burst": sync_burst,
        "pipe_burst": pipe_burst,
        "bench_mem": bench_mem,
        "ru_maxrss_bytes": bench_res["ru_maxrss_bytes"],
        "rusage_last": bench_res["rusage_last"],
        "footprint": bench_res["footprint"],
    }

    # 2. Idle Phase (Pure idle single-core CPU%)
    print(f"\n=== [2/5] Idle Disarm & CPU% Probe ({args.idle_seconds}s) ===")
    idle_res = run_phase_with_probe(
        exe,
        {"VEIN_GATE_MODE": "idle", "VEIN_GATE_IDLE_SECONDS": str(args.idle_seconds)},
        ready_prefix="IDLE_READY",
        sample_footprint_after_s=max(0.5, args.idle_seconds * 0.5),
    )
    for ln in idle_res["lines"]:
        print(ln)
    if idle_res["exit_code"] != 0:
        all_passed = False
    idle_done = next((parse_kv(l) for l in idle_res["lines"] if l.startswith("IDLE_DONE ")), {})
    idle_cpu = idle_res["window_cpu_pct"] if idle_res["window_cpu_pct"] is not None else idle_res["total_cpu_pct"]
    print(f"IDLE_CPU_TELEMETRY idle_single_core_pct={idle_cpu:.3f}% ceiling={CEILINGS['idle_cpu_pct']}% footprint={idle_res['footprint']}")
    report["phases"]["idle"] = {
        "exit_code": idle_res["exit_code"],
        "idle_done": idle_done,
        "idle_cpu_pct": idle_cpu,
        "ru_maxrss_bytes": idle_res["ru_maxrss_bytes"],
        "rusage_last": idle_res["rusage_last"],
        "footprint": idle_res["footprint"],
    }

    # 3. Live 60Hz Phase (Pure live single-core CPU% + Metal UMA)
    print(f"\n=== [3/5] Live 60Hz CPU% & Metal UMA Probe ({args.live_seconds}s) ===")
    live_res = run_phase_with_probe(
        exe,
        {"VEIN_GATE_MODE": "live", "VEIN_GATE_LIVE_SECONDS": str(args.live_seconds)},
        ready_prefix="LIVE_READY",
        sample_footprint_after_s=max(0.5, args.live_seconds * 0.5),
    )
    for ln in live_res["lines"]:
        print(ln)
    if live_res["exit_code"] != 0:
        all_passed = False
    live_done = next((parse_kv(l) for l in live_res["lines"] if l.startswith("LIVE_DONE ")), {})
    live_cpu = live_res["window_cpu_pct"] if live_res["window_cpu_pct"] is not None else live_res["total_cpu_pct"]
    print(f"LIVE_CPU_TELEMETRY live_single_core_pct={live_cpu:.3f}% ceiling={CEILINGS['live_cpu_pct']}% footprint={live_res['footprint']}")
    report["phases"]["live"] = {
        "exit_code": live_res["exit_code"],
        "live_done": live_done,
        "live_cpu_pct": live_cpu,
        "ru_maxrss_bytes": live_res["ru_maxrss_bytes"],
        "rusage_last": live_res["rusage_last"],
        "footprint": live_res["footprint"],
    }

    # 4. 100 Real NSWindow Open/Close Cycles
    cycles_sum: dict[str, str] = {}
    if not args.skip_cycles:
        print("\n=== [4/5] 100 Real NSWindow Open/Present/Close Cycles ===")
        cyc_res = run_phase_with_probe(exe, {"VEIN_GATE_MODE": "cycles"}, sample_footprint_after_s=3.0)
        for ln in cyc_res["lines"]:
            print(ln)
        if cyc_res["exit_code"] != 0:
            all_passed = False
        cycles_sum = next((parse_kv(l) for l in cyc_res["lines"] if l.startswith("CYCLES_SUMMARY ")), {})
        report["phases"]["cycles"] = {
            "exit_code": cyc_res["exit_code"],
            "samples": [parse_kv(l) for l in cyc_res["lines"] if l.startswith("CYCLE_SAMPLE ")],
            "summary": cycles_sum,
            "ru_maxrss_bytes": cyc_res["ru_maxrss_bytes"],
            "footprint": cyc_res["footprint"],
        }

    # 5. Wall-Clock Soak Phase
    print(f"\n=== [5/5] Wall-Clock Soak Phase ({args.soak_seconds}s; full 2h = 7200s) ===")
    soak_res = run_phase_with_probe(
        exe,
        {"VEIN_GATE_MODE": "soak", "VEIN_GATE_SOAK_SECONDS": str(args.soak_seconds)},
        ready_prefix="SOAK_READY",
        sample_footprint_after_s=max(1.0, min(5.0, args.soak_seconds * 0.5)),
    )
    for ln in soak_res["lines"]:
        print(ln)
    if soak_res["exit_code"] != 0:
        all_passed = False
    soak_ok, observed_soak_ns = verify_soak_receipt(soak_res, args.soak_seconds)
    full_soak_complete = soak_ok and args.soak_seconds >= CEILINGS["full_soak_seconds"] and observed_soak_ns >= CEILINGS["full_soak_seconds"] * 1_000_000_000
    if not soak_ok:
        all_passed = False
    report["soak_status"] = (
        "FAILED_OR_INCOMPLETE_SOAK" if not soak_ok else
        "COMPLETE_2H_SOAK" if full_soak_complete else
        "PARTIAL_PENDING_2H_SOAK"
    )
    soak_ticks = [parse_kv(l) for l in soak_res["lines"] if l.startswith("SOAK_TICK ")]
    soak_sum = next((parse_kv(l) for l in soak_res["lines"] if l.startswith("SOAK_SUMMARY ")), {})
    report["phases"]["soak"] = {
        "exit_code": soak_res["exit_code"],
        "observed_elapsed_ns": observed_soak_ns,
        "process_wall_ns": soak_res["wall_ns"],
        "receipt_verified": soak_ok,
        "ticks": soak_ticks,
        "summary": soak_sum,
        "ru_maxrss_bytes": soak_res["ru_maxrss_bytes"],
        "rusage_last": soak_res["rusage_last"],
        "footprint": soak_res["footprint"],
    }

    # Evaluate against predeclared ceilings honestly
    cold_p95_ms = int(cold_sum.get("p95_ns", "0")) / 1e6
    input_p95_ms = int(input_sum.get("p95_ns", "0")) / 1e6
    sync_p95_ms = int(sync_burst.get("dt_p95_ns", "0")) / 1e6
    pipe_p95_ms = int(pipe_burst.get("dt_p95_ns", "0")) / 1e6
    peak_rss_bytes = max(
        bench_res["ru_maxrss_bytes"],
        idle_res["ru_maxrss_bytes"],
        live_res["ru_maxrss_bytes"],
        soak_res["ru_maxrss_bytes"],
        report["phases"].get("cycles", {}).get("ru_maxrss_bytes", 0),
    )
    peak_rss_mib = peak_rss_bytes / (1024 * 1024)
    cycles_completed = int(cycles_sum.get("completed", "0")) if not args.skip_cycles else 0
    leaked_leases = int(cycles_sum.get("leaked_leases", "0")) + int(soak_sum.get("leaked_leases", "0")) + int(bench_mem.get("leaked_leases", "0"))
    leaked_gpu = int(cycles_sum.get("leaked_gpu", "0")) + int(soak_sum.get("leaked_gpu", "0")) + int(bench_mem.get("leaked_gpu", "0"))

    verdict = {
        "cold_p95_pass": 0 < cold_p95_ms <= CEILINGS["cold_p95_ms"],
        "input_p95_pass": 0 < input_p95_ms <= CEILINGS["input_p95_ms"],
        "idle_cpu_pass": idle_cpu <= CEILINGS["idle_cpu_pct"],
        "live_frame_sample_complete": complete_frame_sample(live_done, args.live_seconds * 60),
        "live_cpu_pass": live_cpu <= CEILINGS["live_cpu_pct"] and complete_frame_sample(live_done, args.live_seconds * 60),
        "sync_pingpong_60hz_target_pass": 0 < sync_p95_ms <= CEILINGS["frame_interval_p95_ms"] and sync_burst.get("frames") == "60" and sync_burst.get("failed") == "0",
        "pipelined_frame_sample_complete": complete_frame_sample(pipe_burst, 60),
        "pipelined_60hz_target_pass": 0 < pipe_p95_ms <= CEILINGS["frame_interval_p95_ms"] and complete_frame_sample(pipe_burst, 60),
        "cycles_100_pass": True if args.skip_cycles else (cycles_completed == 100),
        "rss_pass": 0 < peak_rss_mib <= CEILINGS["max_rss_mib"],
        "zero_leaks_pass": (leaked_leases == 0 and leaked_gpu == 0),
        "soak_receipt_pass": soak_ok,
        "full_2h_soak_complete": full_soak_complete,
    }
    report["verdict"] = verdict

    print("\n=== #20 MAC DESKTOP GATE SUMMARY ===")
    print(f"Cold Start p95         : {cold_p95_ms:.2f} ms (ceiling <= {CEILINGS['cold_p95_ms']:.1f} ms) -> {'PASS' if verdict['cold_p95_pass'] else 'FAIL'}")
    print(f"Input-to-Visible p95   : {input_p95_ms:.2f} ms (ceiling <= {CEILINGS['input_p95_ms']:.1f} ms) -> {'PASS' if verdict['input_p95_pass'] else 'FAIL'}")
    print(f"Idle Single-Core CPU   : {idle_cpu:.3f}% (ceiling <= {CEILINGS['idle_cpu_pct']:.1f}%) -> {'PASS' if verdict['idle_cpu_pass'] else 'FAIL'}")
    print(f"Live 60Hz CPU          : {live_cpu:.3f}% (ceiling <= {CEILINGS['live_cpu_pct']:.1f}%) -> {'PASS' if verdict['live_cpu_pass'] else 'FAIL'}")
    print(f"Live Frame Sample       : {live_done.get('receipts', '?')} receipts including warmup for {args.live_seconds * 60} planned frames -> {'COMPLETE' if verdict['live_frame_sample_complete'] else 'INCOMPLETE'}")
    print(f"Pipelined Frame Sample  : {pipe_burst.get('receipts', '?')} receipts including warmup for 60 planned frames -> {'COMPLETE' if verdict['pipelined_frame_sample_complete'] else 'INCOMPLETE'}")
    print(f"Sync Ping-Pong dt p95  : {sync_p95_ms:.2f} ms (target <= {CEILINGS['frame_interval_p95_ms']:.1f} ms) -> {'PASS' if verdict['sync_pingpong_60hz_target_pass'] else 'EXCEEDS_TARGET_SYNC_PINGPONG'}")
    print(f"Pipelined 60Hz dt p95  : {pipe_p95_ms:.2f} ms (target <= {CEILINGS['frame_interval_p95_ms']:.1f} ms) -> {'PASS' if verdict['pipelined_60hz_target_pass'] else 'FAIL'}")
    if not args.skip_cycles:
        print(f"100 NSWindow Cycles    : {cycles_completed}/100 (leaked_leases={leaked_leases}, leaked_gpu={leaked_gpu}) -> {'PASS' if verdict['cycles_100_pass'] and verdict['zero_leaks_pass'] else 'FAIL'}")
    print(f"Peak Process RSS       : {peak_rss_mib:.2f} MiB (ceiling <= {CEILINGS['max_rss_mib']:.1f} MiB) -> {'PASS' if verdict['rss_pass'] else 'FAIL'}")
    print(f"Soak Status            : {report['soak_status']} (observed {observed_soak_ns / 1e9:.3f}s, requested {args.soak_seconds}s / 7200s)")
    print("Cross-OS Status        : Windows D3D12 (#3/#10/#14) BLOCKED; Linux Vulkan (#4/#11/#15) BLOCKED")

    if args.json_out:
        Path(args.json_out).write_text(json.dumps(report, indent=2))
        print(f"JSON telemetry written : {args.json_out}")

    core_ok = (
        all_passed
        and verdict["cold_p95_pass"]
        and verdict["input_p95_pass"]
        and verdict["idle_cpu_pass"]
        and verdict["live_cpu_pass"]
        and (verdict["pipelined_60hz_target_pass"] or verdict["sync_pingpong_60hz_target_pass"])
        and verdict["cycles_100_pass"]
        and verdict["rss_pass"]
        and verdict["zero_leaks_pass"]
    )
    return 0 if core_ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
