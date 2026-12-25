#!/usr/bin/env python3
"""
Native Mac Metal & NSAccessibility Probe for #56 Framework Exam.

Executes the staged native #56 runner (and optional AppKit NSAccessibility
element verification client), verifies all #27 MTLDrawable receipt timestamps,
negative controls, bounded virtualization, CPU RSS, and Metal UMA footprint,
compares against predeclared #20 Mac ceilings, and explicitly reports BLOCKED
cross-OS / VoiceOver / TCC lanes.
"""

from __future__ import annotations

import argparse
import ctypes
import json
import os
import re
import selectors
import subprocess
import sys
import time
from pathlib import Path
from typing import Any


CEILINGS = {
    "cold_p95_ms": 1000.0,
    "input_p95_ms": 100.0,
    "max_rss_mib": 512.0,
    "max_realized_rows": 32,
    "max_hits": 128,
    "max_quads": 512,
    "max_runs": 128,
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
    if u in ("KB", "K"):
        return int(v * 1024)
    if u in ("MB", "M"):
        return int(v * 1024 * 1024)
    if u in ("GB", "G"):
        return int(v * 1024 * 1024 * 1024)
    return int(v)


def sample_footprint(pid: int) -> dict[str, Any] | None:
    try:
        res = subprocess.run(["footprint", str(pid)], capture_output=True, text=True, timeout=10)
    except Exception:
        return None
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


def run_a11y_client(client_path: str) -> dict[str, Any]:
    res = subprocess.run([client_path], capture_output=True, text=True, timeout=30)
    lines = res.stdout.splitlines()
    for ln in lines:
        print(ln)
    if res.stderr:
        print(res.stderr, file=sys.stderr)
    ok = res.returncode == 0 and any(ln.strip() == "NSACCESSIBILITY_EXAM_OK" for ln in lines)
    vo_kv: dict[str, str] = {}
    for ln in lines:
        if ln.startswith("VOICEOVER_TCC "):
            vo_kv = parse_kv(ln)
    tcc_trusted = vo_kv.get("ax_trusted", "0") == "1"
    vo_proc = subprocess.run(["pgrep", "-x", "VoiceOver"], capture_output=True, text=True, timeout=5)
    vo_running = vo_proc.returncode == 0
    print(f"VOICEOVER_PROCESS running={int(vo_running)}")
    vo_status = "LIVE" if (tcc_trusted and vo_running) else (
        f"BLOCKED (ax_trusted={int(tcc_trusted)}, voiceover_running={int(vo_running)}; "
        "no unauthorized TCC/VoiceOver daemon toggle)"
    )
    return {
        "exit_code": res.returncode,
        "ok": ok,
        "ax_trusted": tcc_trusted,
        "voiceover_running": vo_running,
        "voiceover_tcc_status": vo_status,
        "lines": lines,
    }


def run_native_exam(exe: str) -> dict[str, Any]:
    t0 = time.monotonic_ns()
    proc = subprocess.Popen(
        [exe],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        bufsize=1,
    )
    assert proc.stdout is not None
    lines: list[str] = []
    ri_last: dict[str, int] | None = None
    fp_sample: dict[str, Any] | None = None
    fp_taken = False

    sel = selectors.DefaultSelector()
    sel.register(proc.stdout, selectors.EVENT_READ)
    eof = False
    while not eof:
        events = sel.select(timeout=0.05)
        ri_cur = read_proc_rusage(proc.pid)
        if ri_cur is not None:
            ri_last = ri_cur
        for key, _ in events:
            line = key.fileobj.readline()
            if not line:
                eof = True
                break
            line_s = line.rstrip("\n")
            lines.append(line_s)
            print(line_s)
            if not fp_taken and line_s.startswith("PORTALS_5 "):
                fp_sample = sample_footprint(proc.pid)
                fp_taken = True

    sel.close()
    err_out = proc.stderr.read() if proc.stderr else ""
    if err_out:
        print(err_out, file=sys.stderr)
    _, status, rusage = os.wait4(proc.pid, 0)
    exit_code = os.waitstatus_to_exitcode(status)
    wall_ns = time.monotonic_ns() - t0
    return {
        "exit_code": exit_code,
        "lines": lines,
        "stderr": err_out,
        "wall_ns": wall_ns,
        "total_cpu_ns": int((rusage.ru_utime + rusage.ru_stime) * 1e9),
        "ru_maxrss_bytes": int(rusage.ru_maxrss),
        "rusage_last": ri_last,
        "footprint": fp_sample,
    }


def main() -> int:
    ap = argparse.ArgumentParser(description="Probe native Mac #56 framework exam runner")
    ap.add_argument("binary", help="Path to compiled vein_framework_exam_native binary")
    ap.add_argument("--a11y-client", type=str, default=None, help="Optional compiled NSAccessibility client")
    ap.add_argument("--json-out", type=str, default=None, help="Optional JSON telemetry output path")
    args = ap.parse_args()

    exe = str(Path(args.binary).resolve())
    if not Path(exe).exists():
        print(f"ERROR: binary not found: {exe}", file=sys.stderr)
        return 2

    a11y_res: dict[str, Any] | None = None
    if args.a11y_client:
        a11y_res = run_a11y_client(str(Path(args.a11y_client).resolve()))
        if not a11y_res["ok"]:
            print("FAIL: NSAccessibility element verification failed", file=sys.stderr)
            return 1

    run_res = run_native_exam(exe)
    if run_res["exit_code"] != 0:
        print(f"FAIL: native runner exited with code {run_res['exit_code']}", file=sys.stderr)
        return run_res["exit_code"] or 1

    full_log = "\n".join(run_res["lines"])
    required_markers = [
        "COLD_1 ",
        "NEGATIVES_2 ",
        "RESPONSIVE_3 ",
        "LIST_4 ",
        "PORTALS_5 ",
        "IME_A11Y_6 ",
        "ENV_RECOVER_7 ",
        "IDLE_8 ",
        "METRICS ",
        "FRAMEWORK_EXAM_NATIVE_OK",
    ]
    pos = 0
    for marker in required_markers:
        pos = full_log.find(marker, pos)
        if pos < 0:
            print(f"FAIL: missing or out-of-order marker: {marker}", file=sys.stderr)
            return 1
        pos += len(marker)

    stages: dict[str, dict[str, str]] = {}
    for ln in run_res["lines"]:
        tag = ln.split(" ", 1)[0] if ln else ""
        if tag in {
            "COLD_1", "NEGATIVES_2", "RESPONSIVE_3", "LIST_4",
            "PORTALS_5", "IME_A11Y_6", "ENV_RECOVER_7", "IDLE_8", "METRICS",
        }:
            stages[tag] = parse_kv(ln)

    pts = [int(x) for x in re.findall(r"presented_ns=(\d+)", full_log)]
    if len(pts) < 7 or any(t <= 0 for t in pts) or not all(pts[i] < pts[i + 1] for i in range(len(pts) - 1)):
        print(f"FAIL: non-monotonic or missing #27 presented_ns timestamps: {pts}", file=sys.stderr)
        return 1

    neg = stages["NEGATIVES_2"]
    for key in ("unconfirmed_rejected", "foreign_rejected", "dropped_rejected", "cyclic_rejected", "stale_rejected"):
        if neg.get(key) != "1":
            print(f"FAIL: negative control {key} did not trigger: {neg}", file=sys.stderr)
            return 1

    if stages["RESPONSIVE_3"].get("retired_rejected") != "1":
        print(f"FAIL: retired branch negative control failed: {stages['RESPONSIVE_3']}", file=sys.stderr)
        return 1
    if stages["IME_A11Y_6"].get("stale_edit_rejected") != "1" or stages["IME_A11Y_6"].get("stale_sem_rejected") != "1":
        print(f"FAIL: stale edit/semantic negative control failed: {stages['IME_A11Y_6']}", file=sys.stderr)
        return 1

    metrics = stages["METRICS"]
    cold_ns = int(stages["COLD_1"]["cold_ns"])
    input_p50_ns = int(metrics["input_p50_ns"])
    input_p95_ns = int(metrics["input_p95_ns"])
    peak_realized = int(metrics["peak_realized"])
    peak_hits = int(metrics["peak_hits"])
    peak_quads = int(metrics["peak_quads"])
    peak_runs = int(metrics["peak_runs"])
    leaked_leases = int(stages["ENV_RECOVER_7"]["leaked_leases"])
    idle_ticks = int(stages["IDLE_8"]["idle_ticks"])
    idle_submits = int(stages["IDLE_8"]["idle_submits_delta"])
    idle_encodes = int(stages["IDLE_8"]["idle_encodes_delta"])

    assert int(stages["LIST_4"]["count"]) == 100000
    assert peak_realized <= CEILINGS["max_realized_rows"]
    assert peak_hits <= CEILINGS["max_hits"]
    assert peak_quads <= CEILINGS["max_quads"]
    assert peak_runs <= CEILINGS["max_runs"]
    assert leaked_leases == 0
    assert idle_ticks == 60 and idle_submits == 0 and idle_encodes == 0

    cold_ms = cold_ns / 1e6
    input_p95_ms = input_p95_ns / 1e6
    peak_rss_mib = run_res["ru_maxrss_bytes"] / (1024.0 * 1024.0)
    assert 0.0 < cold_ms <= CEILINGS["cold_p95_ms"]
    assert 0.0 < input_p95_ms <= CEILINGS["input_p95_ms"]
    assert 0.0 < peak_rss_mib <= CEILINGS["max_rss_mib"]

    vo_status = a11y_res["voiceover_tcc_status"] if a11y_res else "BLOCKED (client not run)"
    fp = run_res["footprint"]
    uma_dirty = fp["uma_gpu_dirty_bytes"] if fp else None
    uma_clean = fp["uma_gpu_clean_bytes"] if fp else None
    uma_recl = fp["uma_gpu_reclaimable_bytes"] if fp else None
    phys_fp = fp["footprint_bytes"] if fp else (
        run_res["rusage_last"]["peak_phys_footprint_bytes"] if run_res["rusage_last"] else None
    )

    summary = {
        "platform": "macos-arm64",
        "ceilings": CEILINGS,
        "measurements": {
            "cold_ms": round(cold_ms, 3),
            "input_p50_ms": round(input_p50_ns / 1e6, 3),
            "input_p95_ms": round(input_p95_ms, 3),
            "peak_rss_bytes": run_res["ru_maxrss_bytes"],
            "peak_rss_mib": round(peak_rss_mib, 2),
            "phys_footprint_bytes": phys_fp,
            "uma_gpu_dirty_bytes": uma_dirty,
            "uma_gpu_clean_bytes": uma_clean,
            "uma_gpu_reclaimable_bytes": uma_recl,
            "uma_categories": fp["uma_categories"] if fp else {},
            "peak_realized": peak_realized,
            "peak_hits": peak_hits,
            "peak_quads": peak_quads,
            "peak_runs": peak_runs,
            "leaked_leases": leaked_leases,
            "presented_ns": pts,
            "wall_ms": round(run_res["wall_ns"] / 1e6, 2),
            "cpu_ms": round(run_res["total_cpu_ns"] / 1e6, 2),
        },
        "stages": stages,
        "a11y_client": a11y_res,
        "blocked_lanes": {
            "voiceover_tcc": vo_status,
            "windows_d3d12_14": "BLOCKED (#14: no physical Windows D3D12/UIA/NVDA host)",
            "linux_vulkan_15": "BLOCKED (#15: no physical Linux Vulkan Wayland/X11 + AT-SPI/Orca host)",
        },
    }

    if args.json_out:
        Path(args.json_out).write_text(json.dumps(summary, indent=2))

    print("\n=== #56 NATIVE MAC METAL PROBE SUMMARY ===")
    print(f"Cold Start             : {cold_ms:.2f} ms (ceiling <= {CEILINGS['cold_p95_ms']:.1f} ms)")
    print(f"Input-to-Visible p95   : {input_p95_ms:.2f} ms (ceiling <= {CEILINGS['input_p95_ms']:.1f} ms)")
    print(f"Peak Realized / Bounds : rows={peak_realized}/32 hits={peak_hits}/128 quads={peak_quads}/512 runs={peak_runs}/128")
    print(f"Peak Process RSS       : {peak_rss_mib:.2f} MiB (ceiling <= {CEILINGS['max_rss_mib']:.1f} MiB)")
    if uma_dirty is not None:
        print(f"Metal UMA (footprint)  : dirty={uma_dirty / (1024*1024):.2f} MiB clean={uma_clean / (1024*1024):.2f} MiB reclaimable={uma_recl / (1024*1024):.2f} MiB")
    print(f"#27 Receipts           : {len(pts)} strictly monotonic presented_ns > 0")
    print(f"VoiceOver / TCC Lane   : {vo_status}")
    print("Windows (#14) / Linux (#15): BLOCKED (external physical OS/GPU/AT hosts unavailable)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
