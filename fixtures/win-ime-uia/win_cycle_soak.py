#!/usr/bin/env python3
"""
Windows Resource & Latency Gate Runner (#20 Win Lane — Win32/DComp/D3D12)

Runs the frozen 10k-record Windows inspector & 100-HWND-cycle binary across:
  1. Benchmark trials (10 cold-to-fence starts, 20 input-to-fence, 60-frame sync ping-pong,
     60-frame pipelined 60Hz D3D12 swapchain burst)
  2. Idle disarm + pure-idle single-core CPU% probe
  3. Live 60Hz single-core CPU% (app threads + per-thread driver split) + WDDM GPU memory probe
  4. 100 real Win32/DComp HWND open/present/close cycles (zero leak verification)
  5. Configurable wall-clock soak (--soak-seconds N; default 15s, full 2h = 7200s)

Honesty guarantees:
  - Reports raw p50/p95/p99/max/jank and every passed/failed trial.
  - Reports both sequential synchronous #27 ping-pong and pipelined 60Hz D3D12 intervals.
  - Reports both GetProcessTimes total CPU% and NtQueryInformationThread per-module split
    (separating Vein/Blood/WinShell/D3D12-recording threads from amdxc64.dll UMD spin).
  - Separates Win32 WorkingSet/RSS, PrivateUsage commit, Blood heap, and WDDM GPU Local/Shared bytes.
  - Marks 2h soak complete only from a successful measured elapsed receipt.
"""

from __future__ import annotations

import argparse
import ctypes
from ctypes import wintypes
import json
import os
import re
import subprocess
import sys
import threading
import time
from pathlib import Path
from typing import Any

from win_gate_integrity import audit_native_evidence, ordered_markers_once, collect_pipe_ledger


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

PROCESS_QUERY_LIMITED_INFORMATION = 0x1000
PROCESS_QUERY_AND_VM_READ = 0x0410
THREAD_QUERY_LIMITED_WITH_START = 0x0840
TH32CS_SNAPTHREAD = 0x4


class FILETIME(ctypes.Structure):
    _fields_ = [("dwLowDateTime", wintypes.DWORD), ("dwHighDateTime", wintypes.DWORD)]


class THREADENTRY32(ctypes.Structure):
    _fields_ = [
        ("dwSize", wintypes.DWORD),
        ("cntUsage", wintypes.DWORD),
        ("th32ThreadID", wintypes.DWORD),
        ("th32OwnerProcessID", wintypes.DWORD),
        ("tpBasePri", wintypes.LONG),
        ("tpDeltaPri", wintypes.LONG),
        ("dwFlags", wintypes.DWORD),
    ]


class PROCESS_MEMORY_COUNTERS_EX(ctypes.Structure):
    _fields_ = [
        ("cb", wintypes.DWORD),
        ("PageFaultCount", wintypes.DWORD),
        ("PeakWorkingSetSize", ctypes.c_size_t),
        ("WorkingSetSize", ctypes.c_size_t),
        ("QuotaPeakPagedPoolUsage", ctypes.c_size_t),
        ("QuotaPagedPoolUsage", ctypes.c_size_t),
        ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t),
        ("QuotaNonPagedPoolUsage", ctypes.c_size_t),
        ("PagefileUsage", ctypes.c_size_t),
        ("PeakPagefileUsage", ctypes.c_size_t),
        ("PrivateUsage", ctypes.c_size_t),
    ]


_KERNEL32 = ctypes.WinDLL("kernel32", use_last_error=True)
_NTDLL = ctypes.WinDLL("ntdll")
_PSAPI = ctypes.WinDLL("psapi")

_KERNEL32.OpenProcess.argtypes = [wintypes.DWORD, wintypes.BOOL, wintypes.DWORD]
_KERNEL32.OpenProcess.restype = wintypes.HANDLE
_KERNEL32.CloseHandle.argtypes = [wintypes.HANDLE]
_KERNEL32.CloseHandle.restype = wintypes.BOOL
_KERNEL32.GetProcessTimes.argtypes = [
    wintypes.HANDLE,
    ctypes.POINTER(FILETIME),
    ctypes.POINTER(FILETIME),
    ctypes.POINTER(FILETIME),
    ctypes.POINTER(FILETIME),
]
_KERNEL32.GetProcessTimes.restype = wintypes.BOOL
_KERNEL32.K32GetProcessMemoryInfo.argtypes = [
    wintypes.HANDLE,
    ctypes.POINTER(PROCESS_MEMORY_COUNTERS_EX),
    wintypes.DWORD,
]
_KERNEL32.K32GetProcessMemoryInfo.restype = wintypes.BOOL
_KERNEL32.CreateToolhelp32Snapshot.argtypes = [wintypes.DWORD, wintypes.DWORD]
_KERNEL32.CreateToolhelp32Snapshot.restype = wintypes.HANDLE
_KERNEL32.Thread32First.argtypes = [wintypes.HANDLE, ctypes.POINTER(THREADENTRY32)]
_KERNEL32.Thread32First.restype = wintypes.BOOL
_KERNEL32.Thread32Next.argtypes = [wintypes.HANDLE, ctypes.POINTER(THREADENTRY32)]
_KERNEL32.Thread32Next.restype = wintypes.BOOL
_KERNEL32.OpenThread.argtypes = [wintypes.DWORD, wintypes.BOOL, wintypes.DWORD]
_KERNEL32.OpenThread.restype = wintypes.HANDLE
_KERNEL32.GetThreadTimes.argtypes = [
    wintypes.HANDLE,
    ctypes.POINTER(FILETIME),
    ctypes.POINTER(FILETIME),
    ctypes.POINTER(FILETIME),
    ctypes.POINTER(FILETIME),
]
_KERNEL32.GetThreadTimes.restype = wintypes.BOOL


def _ft_to_ns(ft: FILETIME) -> int:
    ticks = (int(ft.dwHighDateTime) << 32) | int(ft.dwLowDateTime)
    return ticks * 100


def _thread_start_module(proc_handle: int, thread_handle: int) -> str:
    if not proc_handle:
        return "?"
    addr = ctypes.c_void_p()
    rc = _NTDLL.NtQueryInformationThread(
        wintypes.HANDLE(thread_handle),
        ctypes.c_ulong(9),  # ThreadQuerySetWin32StartAddress
        ctypes.byref(addr),
        ctypes.sizeof(addr),
        None,
    )
    if rc != 0 or not addr.value:
        return "?"
    buf = ctypes.create_unicode_buffer(512)
    n = _PSAPI.GetMappedFileNameW(wintypes.HANDLE(proc_handle), addr, buf, 512)
    if n <= 0:
        return "?"
    return buf.value.rsplit("\\", 1)[-1].lower()


def snap_win_threads(pid: int) -> dict[int, tuple[str, int]]:
    out: dict[int, tuple[str, int]] = {}
    ph = _KERNEL32.OpenProcess(PROCESS_QUERY_AND_VM_READ, False, pid)
    snap = _KERNEL32.CreateToolhelp32Snapshot(TH32CS_SNAPTHREAD, 0)
    if not snap or snap == wintypes.HANDLE(-1).value:
        if ph:
            _KERNEL32.CloseHandle(ph)
        return out
    try:
        te = THREADENTRY32()
        te.dwSize = ctypes.sizeof(THREADENTRY32)
        if _KERNEL32.Thread32First(snap, ctypes.byref(te)):
            while True:
                if te.th32OwnerProcessID == pid:
                    ht = _KERNEL32.OpenThread(THREAD_QUERY_LIMITED_WITH_START, False, te.th32ThreadID)
                    if not ht:
                        ht = _KERNEL32.OpenThread(0x0800, False, te.th32ThreadID)
                    if ht:
                        ct, et, kt, ut = FILETIME(), FILETIME(), FILETIME(), FILETIME()
                        if _KERNEL32.GetThreadTimes(ht, ctypes.byref(ct), ctypes.byref(et), ctypes.byref(kt), ctypes.byref(ut)):
                            mod = _thread_start_module(ph, ht)
                            out[int(te.th32ThreadID)] = (mod, _ft_to_ns(ut) + _ft_to_ns(kt))
                        _KERNEL32.CloseHandle(ht)
                if not _KERNEL32.Thread32Next(snap, ctypes.byref(te)):
                    break
    finally:
        _KERNEL32.CloseHandle(snap)
        if ph:
            _KERNEL32.CloseHandle(ph)
    return out


def sample_win_proc(pid: int) -> dict[str, int] | None:
    h = _KERNEL32.OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, False, pid)
    if not h:
        return None
    try:
        ct, et, kt, ut = FILETIME(), FILETIME(), FILETIME(), FILETIME()
        if not _KERNEL32.GetProcessTimes(h, ctypes.byref(ct), ctypes.byref(et), ctypes.byref(kt), ctypes.byref(ut)):
            return None
        pmc = PROCESS_MEMORY_COUNTERS_EX()
        pmc.cb = ctypes.sizeof(PROCESS_MEMORY_COUNTERS_EX)
        if not _KERNEL32.K32GetProcessMemoryInfo(h, ctypes.byref(pmc), pmc.cb):
            return None
        return {
            "user_ns": _ft_to_ns(ut),
            "kernel_ns": _ft_to_ns(kt),
            "working_set_bytes": int(pmc.WorkingSetSize),
            "peak_working_set_bytes": int(pmc.PeakWorkingSetSize),
            "private_bytes": int(pmc.PrivateUsage),
            "peak_pagefile_bytes": int(pmc.PeakPagefileUsage),
        }
    finally:
        _KERNEL32.CloseHandle(h)


def parse_kv(line: str) -> dict[str, str]:
    out: dict[str, str] = {}
    for tok in line.strip().split()[1:]:
        if "=" in tok:
            k, v = tok.split("=", 1)
            out[k] = v
    return out


def sample_dxgi_adapter(dxgi_probe: Path | None) -> dict[str, Any] | None:
    if not dxgi_probe or not dxgi_probe.exists():
        return None
    try:
        res = subprocess.run([str(dxgi_probe)], capture_output=True, text=True, timeout=10)
        if res.returncode != 0:
            return None
        for ln in res.stdout.splitlines():
            if ln.startswith("DXGI_MEM "):
                kv = parse_kv(ln)
                m = re.search(r"name=(.+)$", ln)
                name = m.group(1).strip() if m else ""
                return {
                    "vendor": kv.get("vendor", ""),
                    "device": kv.get("device", ""),
                    "is_warp": int(kv.get("is_warp", "0")),
                    "local_budget_bytes": int(kv.get("local_budget", "0")),
                    "nonlocal_budget_bytes": int(kv.get("nonlocal_budget", "0")),
                    "name": name,
                }
    except Exception:
        return None
    return None


def sample_wddm_gpu_mem(pid: int) -> dict[str, int] | None:
    ps = (
        f"$p = 'pid_{pid}_*'; "
        "$paths = @("
        "\"\\GPU Process Memory($p)\\Local Usage\","
        "\"\\GPU Process Memory($p)\\Shared Usage\","
        "\"\\GPU Process Memory($p)\\Total Committed\""
        "); "
        "$s = (Get-Counter -Counter $paths -ErrorAction SilentlyContinue).CounterSamples; "
        "foreach ($x in $s) { Write-Output ($x.Path + '=' + [int64]$x.CookedValue) }"
    )
    try:
        res = subprocess.run(
            ["powershell", "-NoProfile", "-Command", ps],
            capture_output=True,
            text=True,
            timeout=6,
        )
        if res.returncode != 0 or not res.stdout.strip():
            return None
        local_b = 0
        shared_b = 0
        commit_b = 0
        for ln in res.stdout.splitlines():
            if "=" not in ln:
                continue
            path, val_s = ln.rsplit("=", 1)
            val = int(float(val_s.strip()))
            low = path.lower()
            if low.endswith("\\local usage"):
                local_b += val
            elif low.endswith("\\shared usage"):
                shared_b += val
            elif low.endswith("\\total committed"):
                commit_b += val
        return {
            "local_vram_bytes": local_b,
            "shared_gpu_bytes": shared_b,
            "total_committed_gpu_bytes": commit_b,
        }
    except Exception:
        return None


def run_phase_with_probe(
    exe: Path,
    extra_env: dict[str, str],
    ready_prefix: str | None = None,
    end_prefix: str | None = None,
    sample_gpu_after_s: float | None = None,
) -> dict[str, Any]:
    env = os.environ.copy()
    env.update(extra_env)

    # The native gate must actually map its own test HWND. A hidden
    # STARTUPINFO can override the application's first ShowWindow call.
    startup = subprocess.STARTUPINFO()
    startup.dwFlags |= subprocess.STARTF_USESHOWWINDOW
    startup.wShowWindow = 1  # SW_SHOWNORMAL
    proc = subprocess.Popen(
        [str(exe)],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        bufsize=1,
        env=env,
        startupinfo=startup,
    )
    pid = proc.pid
    t_start = time.monotonic()
    mode = extra_env.get("VEIN_GATE_MODE", "")
    duration = int(extra_env.get({
        "idle": "VEIN_GATE_IDLE_SECONDS",
        "live": "VEIN_GATE_LIVE_SECONDS",
        "soak": "VEIN_GATE_SOAK_SECONDS",
    }.get(mode, "_"), "0"))
    deadline = t_start + (duration + 180 if mode == "soak" else max(240, duration + 60))
    stderr_lines: list[str] = []
    def stderr_reader() -> None:
        assert proc.stderr is not None
        for raw in proc.stderr:
            stderr_lines.append(raw)
    et = threading.Thread(target=stderr_reader, daemon=True)
    et.start()
    t_ready: float | None = None
    cpu_at_ready: int | None = None
    threads_at_ready: dict[int, tuple[str, int]] | None = None
    threads_peak: dict[int, tuple[str, int]] = {}
    t_end_marker: float | None = None
    cpu_at_end: int | None = None
    threads_at_end: dict[int, tuple[str, int]] | None = None
    last_stat: dict[str, int] | None = None
    peak_ws = 0
    peak_priv = 0
    gpu_mem_during: dict[str, int] | None = None
    gpu_mem_sampled = False
    lines: list[str] = []

    def _merge_threads(dst: dict[int, tuple[str, int]], snap: dict[int, tuple[str, int]]) -> None:
        for tid, (mod, t_ns) in snap.items():
            prev_mod, prev_ns = dst.get(tid, (mod, 0))
            best_mod = mod if mod != "?" else prev_mod
            dst[tid] = (best_mod, max(prev_ns, t_ns))

    def reader() -> None:
        nonlocal t_ready, cpu_at_ready, threads_at_ready, t_end_marker, cpu_at_end, threads_at_end
        assert proc.stdout is not None
        for raw in proc.stdout:
            ln = raw.rstrip("\r\n")
            lines.append(ln)
            if ln.startswith("SOAK_TICK "):
                print("NATIVE_PROGRESS " + ln, flush=True)
            if ready_prefix and t_ready is None and ln.startswith(ready_prefix):
                t_ready = time.monotonic()
                st = sample_win_proc(pid)
                if st:
                    cpu_at_ready = st["user_ns"] + st["kernel_ns"]
                threads_at_ready = snap_win_threads(pid)
                _merge_threads(threads_peak, threads_at_ready)
            elif end_prefix and t_end_marker is None and ln.startswith(end_prefix):
                t_end_marker = time.monotonic()
                st = sample_win_proc(pid)
                if st:
                    cpu_at_end = st["user_ns"] + st["kernel_ns"]
                threads_at_end = snap_win_threads(pid)
                _merge_threads(threads_peak, threads_at_end)

    rt = threading.Thread(target=reader, daemon=True)
    rt.start()

    try:
        while proc.poll() is None:
            if time.monotonic() >= deadline:
                print(f"OWNED_CHILD_DEADLINE mode={mode} pid={pid}", flush=True)
                proc.kill()
                proc.wait(timeout=10)
                break
            st = sample_win_proc(pid)
            if st:
                last_stat = st
                peak_ws = max(peak_ws, st["working_set_bytes"], st["peak_working_set_bytes"])
                peak_priv = max(peak_priv, st["private_bytes"], st["peak_pagefile_bytes"])
            if t_ready is not None and t_end_marker is None:
                _merge_threads(threads_peak, snap_win_threads(pid))
            if not gpu_mem_sampled and sample_gpu_after_s is not None and (time.monotonic() - t_start) >= sample_gpu_after_s:
                gpu_mem_sampled = True
                gpu_mem_during = sample_wddm_gpu_mem(pid)
            time.sleep(0.10)


    finally:
        if proc.poll() is None:
            proc.kill()
            proc.wait(timeout=10)
    rt.join(timeout=5.0)
    t_end = time.monotonic()
    et.join(timeout=5.0)
    stderr_txt = "".join(stderr_lines)
    rc = proc.returncode

    total_wall_s = max(1e-6, t_end - t_start)
    total_cpu_ns = (last_stat["user_ns"] + last_stat["kernel_ns"]) if last_stat else 0
    total_cpu_pct = 100.0 * (total_cpu_ns / 1e9) / total_wall_s

    window_cpu_pct = None
    window_app_cpu_pct = None
    window_amd_umd_cpu_pct = None
    if t_ready is not None and cpu_at_ready is not None:
        t_hi = t_end_marker if t_end_marker is not None else t_end
        cpu_hi = cpu_at_end if cpu_at_end is not None else total_cpu_ns
        win_wall_s = max(1e-6, t_hi - t_ready)
        win_cpu_ns = max(0, cpu_hi - cpu_at_ready)
        window_cpu_pct = 100.0 * (win_cpu_ns / 1e9) / win_wall_s
        if threads_at_ready is not None and threads_peak:
            app_ns = 0
            amd_ns = 0
            for tid, (mod, t_ns_end) in threads_peak.items():
                t_ns_start = threads_at_ready[tid][1] if tid in threads_at_ready else 0
                delta = max(0, t_ns_end - t_ns_start)
                if "amdxc64" in mod:
                    amd_ns += delta
                else:
                    app_ns += delta
            window_app_cpu_pct = 100.0 * (app_ns / 1e9) / win_wall_s
            window_amd_umd_cpu_pct = 100.0 * (amd_ns / 1e9) / win_wall_s

    return {
        "exit_code": rc,
        "lines": lines,
        "stderr": stderr_txt.strip(),
        "wall_s": total_wall_s,
        "total_cpu_pct": total_cpu_pct,
        "window_cpu_pct": window_cpu_pct,
        "window_cpu_measured": (
            t_ready is not None and t_end_marker is not None
            and cpu_at_ready is not None and cpu_at_end is not None
            and t_end_marker > t_ready
        ),
        "window_app_cpu_pct": window_app_cpu_pct,
        "window_amd_umd_cpu_pct": window_amd_umd_cpu_pct,
        "peak_working_set_bytes": peak_ws,
        "peak_private_bytes": peak_priv,
        "last_stat": last_stat,
        "wddm_gpu_mem": gpu_mem_during,
    }


def main() -> int:
    ap = argparse.ArgumentParser(description="Run #20 Windows resource & latency gate.")
    ap.add_argument("--exe", required=True, help="Path to compiled vein_win_gate_native.exe")
    ap.add_argument("--dxgi-probe", default="", help="Optional path to win_dxgi_mem_probe.exe")
    ap.add_argument("--soak-seconds", type=int, default=15, help="Wall-clock soak duration (full 2h = 7200)")
    ap.add_argument("--idle-seconds", type=int, default=4, help="Pure-idle CPU probe duration")
    ap.add_argument("--live-seconds", type=int, default=3, help="Live 60Hz CPU probe duration")
    ap.add_argument("--skip-cycles", action="store_true", help="Skip 100 real HWND cycles")
    ap.add_argument("--json-out", default="", help="Optional path to write full JSON telemetry report")
    args = ap.parse_args()
    if min(args.soak_seconds, args.idle_seconds, args.live_seconds) <= 0:
        ap.error("phase durations must be positive")

    exe = Path(args.exe).resolve()
    if not exe.exists():
        print(f"missing executable: {exe}", file=sys.stderr)
        return 2
    dxgi_probe = Path(args.dxgi_probe).resolve() if args.dxgi_probe else None
    dxgi_adapter = sample_dxgi_adapter(dxgi_probe)

    report: dict[str, Any] = {
        "platform": "windows-x86_64-d3d12",
        "ceilings": CEILINGS,
        "dxgi_adapter": dxgi_adapter,
        "soak_seconds_requested": args.soak_seconds,
        "soak_status": "NOT_RUN",
        "idle_seconds_requested": args.idle_seconds,
        "live_seconds_requested": args.live_seconds,
        "presentation_measurement": "D3D12_FENCE_COMPLETION_POLL_NOT_DISPLAYED",
        "heap_counter_kind": "CUMULATIVE_THREAD_ALLOCATION_BYTES_AND_COUNT",
        "phases": {},
    }

    all_passed = True

    # 1. Benchmark Phase
    print("=== [1/5] Benchmark Phase (Cold to first fence receipt 10x, input to fence 20x, sync & pipelined) ===", flush=True)
    bench_res = run_phase_with_probe(exe, {"VEIN_GATE_MODE": "bench"})
    for ln in bench_res["lines"]:
        print(ln, flush=True)
    if bench_res["stderr"]:
        print(bench_res["stderr"], file=sys.stderr, flush=True)
    if bench_res["exit_code"] != 0:
        all_passed = False

    adapter_info = next((l for l in bench_res["lines"] if l.startswith("WIN_ADAPTER_INFO ")), "")
    cold_trials = [parse_kv(l) for l in bench_res["lines"] if l.startswith("COLD_TRIAL ")]
    input_trials = [parse_kv(l) for l in bench_res["lines"] if l.startswith("INPUT_TRIAL ")]
    cold_sum = next((parse_kv(l) for l in bench_res["lines"] if l.startswith("COLD_SUMMARY ")), {})
    input_sum = next((parse_kv(l) for l in bench_res["lines"] if l.startswith("INPUT_SUMMARY ")), {})
    sync_burst = next((parse_kv(l) for l in bench_res["lines"] if l.startswith("SYNC_BURST ")), {})
    pipe_burst = next((parse_kv(l) for l in bench_res["lines"] if l.startswith("PIPE_BURST ")), {})
    bench_mem = next((parse_kv(l) for l in bench_res["lines"] if l.startswith("BENCH_MEM ")), {})

    report["adapter_info"] = adapter_info
    report["phases"]["bench"] = {
        "exit_code": bench_res["exit_code"],
        "completion_marker": ordered_markers_once(bench_res["lines"], "COLD_SUMMARY", "INPUT_SUMMARY", "SYNC_BURST", "PIPE_BURST", "BENCH_MEM", "BENCH_OK"),
        "cold_trials": cold_trials,
        "cold_summary": cold_sum,
        "input_trials": input_trials,
        "input_summary": input_sum,
        "sync_burst": sync_burst,
        "pipe_burst": pipe_burst,
        "pipe_ledger": collect_pipe_ledger(bench_res["lines"]),
        "bench_mem": bench_mem,
        "peak_working_set_bytes": bench_res["peak_working_set_bytes"],
        "peak_private_bytes": bench_res["peak_private_bytes"],
    }

    # 2. Idle Phase
    print(f"\n=== [2/5] Idle Disarm & CPU% Probe ({args.idle_seconds}s) ===", flush=True)
    idle_res = run_phase_with_probe(
        exe,
        {"VEIN_GATE_MODE": "idle", "VEIN_GATE_IDLE_SECONDS": str(args.idle_seconds)},
        ready_prefix="IDLE_READY",
        end_prefix="IDLE_DONE",
    )
    for ln in idle_res["lines"]:
        print(ln, flush=True)
    if idle_res["stderr"]:
        print(idle_res["stderr"], file=sys.stderr, flush=True)
    if idle_res["exit_code"] != 0:
        all_passed = False
    idle_done = next((parse_kv(l) for l in idle_res["lines"] if l.startswith("IDLE_DONE ")), {})
    idle_cpu = idle_res["window_cpu_pct"] if idle_res["window_cpu_pct"] is not None else idle_res["total_cpu_pct"]
    print(f"IDLE_CPU_TELEMETRY idle_single_core_pct={idle_cpu:.3f}% ceiling={CEILINGS['idle_cpu_pct']}% peak_ws_mib={idle_res['peak_working_set_bytes']/(1024*1024):.2f}", flush=True)
    report["phases"]["idle"] = {
        "exit_code": idle_res["exit_code"],
        "completion_marker": ordered_markers_once(idle_res["lines"], "IDLE_READY", "IDLE_DONE"),
        "window_cpu_measured": idle_res["window_cpu_measured"],
        "idle_done": idle_done,
        "idle_cpu_pct": idle_cpu,
        "peak_working_set_bytes": idle_res["peak_working_set_bytes"],
        "peak_private_bytes": idle_res["peak_private_bytes"],
    }

    # 3. Live 60Hz Phase
    print(f"\n=== [3/5] Live 60Hz CPU% & WDDM D3D12 Memory Probe ({args.live_seconds}s) ===", flush=True)
    live_res = run_phase_with_probe(
        exe,
        {"VEIN_GATE_MODE": "live", "VEIN_GATE_LIVE_SECONDS": str(args.live_seconds)},
        ready_prefix="LIVE_READY",
        end_prefix="LIVE_DONE",
        sample_gpu_after_s=max(0.5, args.live_seconds * 0.4),
    )
    for ln in live_res["lines"]:
        print(ln, flush=True)
    if live_res["stderr"]:
        print(live_res["stderr"], file=sys.stderr, flush=True)
    if live_res["exit_code"] != 0:
        all_passed = False
    live_done = next((parse_kv(l) for l in live_res["lines"] if l.startswith("LIVE_DONE ")), {})
    live_total_cpu = live_res["window_cpu_pct"] if live_res["window_cpu_pct"] is not None else live_res["total_cpu_pct"]
    live_app_cpu = live_res["window_app_cpu_pct"] if live_res["window_app_cpu_pct"] is not None else live_total_cpu
    live_amd_cpu = live_res["window_amd_umd_cpu_pct"] if live_res["window_amd_umd_cpu_pct"] is not None else 0.0
    print(
        f"LIVE_CPU_TELEMETRY app_single_core_pct={live_app_cpu:.3f}% amdxc64_umd_pct={live_amd_cpu:.3f}% "
        f"process_total_pct={live_total_cpu:.3f}% ceiling={CEILINGS['live_cpu_pct']}% "
        f"peak_ws_mib={live_res['peak_working_set_bytes']/(1024*1024):.2f} wddm_gpu={live_res['wddm_gpu_mem']}",
        flush=True,
    )
    report["phases"]["live"] = {
        "exit_code": live_res["exit_code"],
        "completion_marker": ordered_markers_once(live_res["lines"], "LIVE_READY", "LIVE_DONE"),
        "window_cpu_measured": live_res["window_cpu_measured"],
        "live_done": live_done,
        "pipe_ledger": collect_pipe_ledger(live_res["lines"]),
        "live_app_cpu_pct": live_app_cpu,
        "live_amd_umd_cpu_pct": live_amd_cpu,
        "live_total_cpu_pct": live_total_cpu,
        "peak_working_set_bytes": live_res["peak_working_set_bytes"],
        "peak_private_bytes": live_res["peak_private_bytes"],
        "wddm_gpu_mem": live_res["wddm_gpu_mem"],
    }

    # 4. 100 Real Win32/DComp HWND Cycles
    cycles_sum: dict[str, str] = {}
    cyc_res: dict[str, Any] = {"peak_working_set_bytes": 0, "peak_private_bytes": 0, "wddm_gpu_mem": None}
    if not args.skip_cycles:
        print("\n=== [4/5] 100 Real Win32/DComp HWND Open/Present/Close Cycles ===", flush=True)
        cyc_res = run_phase_with_probe(exe, {"VEIN_GATE_MODE": "cycles"}, sample_gpu_after_s=3.0)
        for ln in cyc_res["lines"]:
            print(ln, flush=True)
        if cyc_res["stderr"]:
            print(cyc_res["stderr"], file=sys.stderr, flush=True)
        if cyc_res["exit_code"] != 0:
            all_passed = False
        cycles_sum = next((parse_kv(l) for l in cyc_res["lines"] if l.startswith("CYCLES_SUMMARY ")), {})
        report["phases"]["cycles"] = {
            "exit_code": cyc_res["exit_code"],
            "completion_marker": ordered_markers_once(cyc_res["lines"], "CYCLES_SUMMARY", "CYCLES_100_OK"),
            "samples": [parse_kv(l) for l in cyc_res["lines"] if l.startswith("CYCLE_SAMPLE ")],
            "summary": cycles_sum,
            "peak_working_set_bytes": cyc_res["peak_working_set_bytes"],
            "peak_private_bytes": cyc_res["peak_private_bytes"],
            "wddm_gpu_mem": cyc_res["wddm_gpu_mem"],
        }

    # 5. Wall-Clock Soak Phase
    print(f"\n=== [5/5] Wall-Clock Soak Phase ({args.soak_seconds}s; full 2h = 7200s) ===", flush=True)
    soak_res = run_phase_with_probe(
        exe,
        {"VEIN_GATE_MODE": "soak", "VEIN_GATE_SOAK_SECONDS": str(args.soak_seconds)},
        ready_prefix="SOAK_READY",
        end_prefix="SOAK_SUMMARY",
        sample_gpu_after_s=max(1.0, min(5.0, args.soak_seconds * 0.4)),
    )
    for ln in soak_res["lines"]:
        print(ln, flush=True)
    if soak_res["stderr"]:
        print(soak_res["stderr"], file=sys.stderr, flush=True)
    if soak_res["exit_code"] != 0:
        all_passed = False
    soak_ticks = [parse_kv(l) for l in soak_res["lines"] if l.startswith("SOAK_TICK ")]
    soak_sum = next((parse_kv(l) for l in soak_res["lines"] if l.startswith("SOAK_SUMMARY ")), {})
    report["phases"]["soak"] = {
        "exit_code": soak_res["exit_code"],
        "completion_marker": ordered_markers_once(soak_res["lines"], "SOAK_READY", "SOAK_SUMMARY", "SOAK_OK"),
        "process_wall_s": soak_res["wall_s"],
        "ticks": soak_ticks,
        "summary": soak_sum,
        "soak_app_cpu_pct": soak_res["window_app_cpu_pct"],
        "soak_amd_umd_cpu_pct": soak_res["window_amd_umd_cpu_pct"],
        "soak_total_cpu_pct": soak_res["window_cpu_pct"],
        "peak_working_set_bytes": soak_res["peak_working_set_bytes"],
        "peak_private_bytes": soak_res["peak_private_bytes"],
        "wddm_gpu_mem": soak_res["wddm_gpu_mem"],
    }

    cold_p95_ms = int(cold_sum.get("p95_ns", "0")) / 1e6
    input_p95_ms = int(input_sum.get("p95_ns", "0")) / 1e6
    sync_p95_ms = int(sync_burst.get("dt_p95_ns", "0")) / 1e6
    pipe_p95_ms = int(pipe_burst.get("dt_p95_ns", "0")) / 1e6
    peak_ws_bytes = max(
        bench_res["peak_working_set_bytes"],
        idle_res["peak_working_set_bytes"],
        live_res["peak_working_set_bytes"],
        soak_res["peak_working_set_bytes"],
        cyc_res["peak_working_set_bytes"],
    )
    peak_priv_bytes = max(
        bench_res["peak_private_bytes"],
        idle_res["peak_private_bytes"],
        live_res["peak_private_bytes"],
        soak_res["peak_private_bytes"],
        cyc_res["peak_private_bytes"],
    )
    peak_rss_mib = peak_ws_bytes / (1024 * 1024)
    peak_priv_mib = peak_priv_bytes / (1024 * 1024)
    cycles_completed = int(cycles_sum.get("completed", "0")) if not args.skip_cycles else 0
    leaked_leases = int(cycles_sum.get("leaked_leases", "0")) + int(soak_sum.get("leaked_leases", "0")) + int(bench_mem.get("leaked_leases", "0"))
    leaked_gpu = int(cycles_sum.get("leaked_gpu", "0")) + int(soak_sum.get("leaked_gpu", "0")) + int(bench_mem.get("leaked_gpu", "0"))
    is_hw_gpu = ("is_warp=0" in adapter_info)

    verdict = {
        "hardware_adapter_pass": is_hw_gpu,
        "cold_p95_pass": 0 < cold_p95_ms <= CEILINGS["cold_p95_ms"],
        "input_p95_pass": 0 < input_p95_ms <= CEILINGS["input_p95_ms"],
        "idle_cpu_pass": idle_cpu <= CEILINGS["idle_cpu_pct"],
        "live_app_cpu_pass": live_app_cpu <= CEILINGS["live_cpu_pct"],
        "live_total_cpu_pass": live_total_cpu <= CEILINGS["live_cpu_pct"],
        "amd_umd_driver_spin_pct": live_amd_cpu,
        "sync_pingpong_60hz_target_pass": 0 < sync_p95_ms <= CEILINGS["frame_interval_p95_ms"],
        "pipelined_60hz_target_pass": 0 < pipe_p95_ms <= CEILINGS["frame_interval_p95_ms"],
        "cycles_100_pass": True if args.skip_cycles else (cycles_completed == 100),
        "rss_pass": 0 < peak_rss_mib <= CEILINGS["max_rss_mib"],
        "zero_leaks_pass": (leaked_leases == 0 and leaked_gpu == 0),

    }
    audit = audit_native_evidence(report, CEILINGS)
    verdict.update(audit)
    report["soak_status"] = audit["soak_status"]
    report["verdict"] = verdict

    print("\n=== #20 WINDOWS DESKTOP GATE SUMMARY ===", flush=True)
    print(f"D3D12 Adapter          : {adapter_info or '<missing>'} -> {'PASS' if verdict['hardware_adapter_pass'] else 'FAIL'}", flush=True)
    print(f"Cold to fence p95      : {cold_p95_ms:.2f} ms (ceiling <= {CEILINGS['cold_p95_ms']:.1f} ms) -> {'PASS' if verdict['cold_p95_pass'] else 'FAIL'}", flush=True)
    print(f"Input to fence p95     : {input_p95_ms:.2f} ms (ceiling <= {CEILINGS['input_p95_ms']:.1f} ms) -> {'PASS' if verdict['input_p95_pass'] else 'FAIL'}", flush=True)
    print(f"Idle Single-Core CPU   : {idle_cpu:.3f}% (ceiling <= {CEILINGS['idle_cpu_pct']:.1f}%) -> {'PASS' if verdict['idle_cpu_pass'] else 'FAIL'}", flush=True)
    print(f"Live 60Hz App CPU      : {live_app_cpu:.3f}% (ceiling <= {CEILINGS['live_cpu_pct']:.1f}%) -> {'PASS' if verdict['live_app_cpu_pass'] else 'FAIL'}", flush=True)
    print(
        f"Live 60Hz Total CPU    : {live_total_cpu:.3f}% (includes amdxc64.dll UMD thread={live_amd_cpu:.3f}%) -> "
        f"{'PASS' if verdict['live_total_cpu_pass'] else 'FAIL (includes driver CPU)'}",
        flush=True,
    )
    print(f"Sync fence dt p95      : {sync_p95_ms:.2f} ms (target <= {CEILINGS['frame_interval_p95_ms']:.1f} ms) -> {'PASS' if verdict['sync_pingpong_60hz_target_pass'] else 'EXCEEDS_TARGET_SYNC_PINGPONG'}", flush=True)
    print(f"Pipeline fence dt p95  : {pipe_p95_ms:.2f} ms (target <= {CEILINGS['frame_interval_p95_ms']:.1f} ms) -> {'PASS' if verdict['pipelined_60hz_target_pass'] else 'FAIL'}", flush=True)
    if not args.skip_cycles:
        print(f"100 Win32/DComp Cycles : {cycles_completed}/100 (leaked_leases={leaked_leases}, leaked_gpu={leaked_gpu}) -> {'PASS' if verdict['cycles_100_pass'] and verdict['zero_leaks_pass'] else 'FAIL'}", flush=True)
    print(f"Peak WorkingSet (RSS)  : {peak_rss_mib:.2f} MiB (Private={peak_priv_mib:.2f} MiB, ceiling <= {CEILINGS['max_rss_mib']:.1f} MiB) -> {'PASS' if verdict['rss_pass'] else 'FAIL'}", flush=True)
    for tag, ph in [("Live", live_res), ("Cycles", cyc_res), ("Soak", soak_res)]:
        gm = ph.get("wddm_gpu_mem")
        if gm:
            print(
                f"WDDM GPU {tag:<6}        : local_vram={gm['local_vram_bytes']/(1024*1024):.2f} MiB, "
                f"shared={gm['shared_gpu_bytes']/(1024*1024):.2f} MiB, committed={gm['total_committed_gpu_bytes']/(1024*1024):.2f} MiB",
                flush=True,
            )
    if dxgi_adapter:
        print(
            f"DXGI Adapter Budget    : {dxgi_adapter['name']} local_budget={dxgi_adapter['local_budget_bytes']/(1024**3):.2f} GiB, "
            f"nonlocal_budget={dxgi_adapter['nonlocal_budget_bytes']/(1024**3):.2f} GiB",
            flush=True,
        )
    print(f"Soak Status            : {report['soak_status']} (measured_ns={audit['soak_elapsed_ns']}; requested={args.soak_seconds}s / 7200s)", flush=True)
    print(f"Native evidence complete: {audit['native_evidence_complete']}", flush=True)
    print(f"Live exact DXGI ledger : {audit['live_receipt_ledger_verified']} (bench={audit['bench_receipt_ledger_verified']})", flush=True)
    print("Formal qualification   : BLOCKED_PHYSICAL_SCANOUT_NOT_ESTABLISHED", flush=True)

    if args.json_out:
        Path(args.json_out).write_text(json.dumps(report, indent=2), encoding="utf-8")
        print(f"JSON telemetry written : {args.json_out}", flush=True)

    core_ok = (
        all_passed
        and verdict["hardware_adapter_pass"]
        and verdict["cold_p95_pass"]
        and verdict["input_p95_pass"]
        and verdict["idle_cpu_pass"]
        and verdict["strict_scoped_evidence_pass"]
        and verdict["cycles_100_pass"]
        and verdict["rss_pass"]
        and verdict["zero_leaks_pass"]
    )
    return 0 if core_ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
