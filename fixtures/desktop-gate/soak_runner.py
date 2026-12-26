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
  - Requires continuous native/host receipt evidence for full 7200s, and marks
    Windows D3D12 (#3) and Linux Vulkan (#4) BLOCKED.
"""

from __future__ import annotations

import argparse
import ctypes
import json
import math
import os
import re
import selectors
import signal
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


# The native stress loop emits one receipt for each <=20-frame active batch,
# followed by a short idle settle. Five seconds is a conservative continuity
# witness bound (not a changed frame-latency ceiling).
SOAK_MAX_GAP_S = 5
SOAK_MAX_GAP_NS = SOAK_MAX_GAP_S * 1_000_000_000
PHASE_TIMEOUT_S = 120
READY_TIMEOUT_S = 30
MAX_CAPTURE_BYTES = 64 * 1024 * 1024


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


def sample_footprint(pid: int, timeout_s: float = 1.0) -> dict[str, Any] | None:
    # Optional UMA detail must not block receipt/diagnostic drainage or extend a
    # phase's deadline. The child remains unreaped while it is sampled.
    try:
        res = subprocess.run(["footprint", str(pid)], capture_output=True, text=True, timeout=timeout_s)
    except (subprocess.TimeoutExpired, OSError):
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


def verified_idle_native(lines: list[str]) -> tuple[bool, dict[str, str]]:
    witnesses = [line for line in lines if line.startswith("IDLE_NATIVE ")]
    native = unique_kv(witnesses[0]) if len(witnesses) == 1 else None
    return native == {
        "before": "1", "after": "1", "needs_before": "0", "needs_after": "0",
        "delivered_ticks": "0", "quiet": "1",
    }, native or {}


def verified_idle_sample(result: dict, requested_seconds: int) -> bool:
    """Require native idle duration and counters plus the measured CPU window."""
    lines = result["lines"]
    ready = [i for i, line in enumerate(lines) if line.startswith("IDLE_READY ")]
    done = [i for i, line in enumerate(lines) if line.startswith("IDLE_DONE ")]
    native = [i for i, line in enumerate(lines) if line.startswith("IDLE_NATIVE ")]
    end = [i for i, line in enumerate(lines) if line.startswith("IDLE_WINDOW_END ")]
    if not (requested_seconds > 0 and len(ready) == len(end) == len(done) == len(native) == 1
            and ready[0] < end[0] < done[0] < native[0]):
        return False
    ready_receipt = unique_kv(lines[ready[0]]) or {}
    if (set(ready_receipt) != {"submits0", "encodes0", "native_link", "needs_disarm"}
            or ready_receipt["native_link"] != "1" or ready_receipt["needs_disarm"] != "0"):
        return False
    try:
        if int(ready_receipt["submits0"]) < 0 or int(ready_receipt["encodes0"]) < 0:
            return False
    except ValueError:
        return False
    receipt = unique_kv(lines[done[0]]) or {}
    cpu = result.get("window_cpu_pct")
    host_wall = result.get("wall_ns")
    try:
        native_wall = int(receipt["wall_ns"])
    except (KeyError, ValueError):
        return False
    marker_rows = result.get("idle_markers", [])
    if not isinstance(marker_rows, list) or len(marker_rows) != 3:
        return False
    offsets = []
    for row, index in zip(marker_rows, (ready[0], end[0], done[0])):
        if not isinstance(row, dict) or set(row) != {"line_index", "observed_ns"} or row["line_index"] != index:
            return False
        offsets.append(row["observed_ns"])
    sample = result.get("cpu_window", {})
    if not isinstance(sample, dict) or set(sample) != {"start_ns", "end_ns", "duration_ns"}:
        return False
    a, b, duration = sample["start_ns"], sample["end_ns"], sample["duration_ns"]
    if not all(type(v) is int and v >= 0 for v in (*offsets, a, b, duration)):
        return False
    ready_ns, end_ns, done_ns = offsets
    tolerance = 500_000_000  # 150ms sampling cadence + 50ms select/poll jitter
    end_receipt = unique_kv(lines[end[0]])
    if not (end_receipt == {"wall_ns": str(native_wall)}
            and ready_ns <= a < b <= end_ns <= done_ns
            and duration == b - a
            and duration >= requested_seconds * 1_000_000_000 - tolerance
            and a - ready_ns <= tolerance and end_ns - b <= tolerance
            and abs((end_ns - ready_ns) - native_wall) <= tolerance):
        return False
    return (
        result.get("exit_code") == 0 and result.get("cleanup_verified") is True
        and native_wall >= requested_seconds * 1_000_000_000
        and isinstance(host_wall, int) and not isinstance(host_wall, bool) and host_wall >= max(native_wall, done_ns)
        and all(receipt.get(key) == "0" for key in ("submits_delta", "encodes_delta", "leaked_leases", "leaked_gpu"))
        and receipt.get("disarmed") == "1" and verified_idle_native(lines)[0]
        and isinstance(cpu, (int, float)) and not isinstance(cpu, bool)
        and math.isfinite(cpu) and 0 <= cpu <= CEILINGS["idle_cpu_pct"]
    )


def unique_kv(line: str) -> dict[str, str] | None:
    """Reject malformed or duplicate receipt keys instead of taking the last."""
    out: dict[str, str] = {}
    for token in line.split()[1:]:
        key, sep, value = token.partition("=")
        if not sep or not key or not value or key in out:
            return None
        out[key] = value
    return out


def verify_soak_receipt(result: dict[str, Any], requested_seconds: int) -> tuple[bool, int]:
    """Require continuous, correlated native/host evidence, even on a long run."""
    lines = result["lines"]
    summaries = [i for i, line in enumerate(lines) if line.startswith("SOAK_SUMMARY ")]
    if len(summaries) != 1:
        return False, 0
    summary_index = summaries[0]
    summary = unique_kv(lines[summary_index])
    try:
        if summary is None:
            return False, 0
        elapsed_ns = int(summary["elapsed_ns"])
        if elapsed_ns < 0:
            return False, 0
    except (KeyError, ValueError):
        return False, 0
    ready = [i for i, line in enumerate(lines) if line.startswith("SOAK_READY ")]
    ticks = [i for i, line in enumerate(lines) if line.startswith("SOAK_TICK ")]
    if len(ready) != 1 or not ticks or lines.count("SOAK_OK") != 1 or "SOAK_FAIL" in lines:
        return False, elapsed_ns
    ready_index = ready[0]
    if not ready_index < ticks[0] <= ticks[-1] < summary_index < len(lines) - 1:
        return False, elapsed_ns
    marker_indices = [ready_index, *ticks, summary_index]
    # The parent records monotonic arrival for every indexed native marker.
    # A delayed log dump or a forged sparse elapsed counter is not a soak.
    markers = result.get("soak_markers", [])
    if not isinstance(markers, list) or len(markers) != len(marker_indices):
        return False, elapsed_ns
    try:
        ready_fields = unique_kv(lines[ready_index])
        if ready_fields is None:
            return False, elapsed_ns
        observed = [m["observed_ns"] for m in markers]
        if [m["line_index"] for m in markers] != marker_indices:
            return False, elapsed_ns
        if any(type(t) is not int or not 0 <= t <= result["wall_ns"] for t in observed):
            return False, elapsed_ns
        if any(not 0 <= b - a <= SOAK_MAX_GAP_NS for a, b in zip(observed, observed[1:])):
            return False, elapsed_ns
        previous_elapsed = 0
        previous_frames = 0
        for index, line_index in enumerate(ticks):
            tick = unique_kv(lines[line_index])
            if tick is None:
                return False, elapsed_ns
            elapsed_s = int(tick["elapsed_s"])
            frames = int(tick["frames"])
            if (
                int(tick["tick"]) != index
                or not 0 <= elapsed_s - previous_elapsed <= SOAK_MAX_GAP_S
                or not 0 < frames - previous_frames <= 20
                or (index < len(ticks) - 1 and frames - previous_frames != 20)
                or elapsed_s * 1_000_000_000 > elapsed_ns
                or abs(observed[index + 1] - observed[0] - elapsed_s * 1_000_000_000) > SOAK_MAX_GAP_NS
            ):
                return False, elapsed_ns
            previous_elapsed, previous_frames = elapsed_s, frames
        complete = (
            requested_seconds > 0
            and result["exit_code"] == 0
            and not result.get("failure_reason")
            and not result.get("timed_out")
            and result.get("cleanup_verified") is True
            and lines[-1] == "SOAK_OK"
            and int(ready_fields["target_seconds"]) == requested_seconds
            and elapsed_ns >= requested_seconds * 1_000_000_000
            and result["wall_ns"] >= elapsed_ns
            and abs(observed[-1] - observed[0] - elapsed_ns) <= SOAK_MAX_GAP_NS
            and 0 <= elapsed_ns - previous_elapsed * 1_000_000_000 <= SOAK_MAX_GAP_NS
            and int(summary["frames"]) == previous_frames
            and int(summary["leaked_leases"]) == 0
            and int(summary["leaked_gpu"]) == 0
        )
        return complete, elapsed_ns
    except (KeyError, TypeError, ValueError):
        return False, elapsed_ns


def complete_cycle_sample(result: dict[str, Any] | None) -> bool:
    """A deliberately skipped or incomplete mandatory window cycle run is not green."""
    if result is None or result["exit_code"] != 0 or result.get("failure_reason") or result.get("timed_out") or result.get("cleanup_verified") is not True:
        return False
    lines = result["lines"]
    summaries = [unique_kv(line) for line in lines if line.startswith("CYCLES_SUMMARY ")]
    if len(summaries) != 1 or summaries[0] is None or lines.count("CYCLES_100_OK") != 1 or lines[-1] != "CYCLES_100_OK":
        return False
    try:
        totals = summaries[0]
        return (
            int(totals["target"]) == CEILINGS["window_cycles"]
            and int(totals["completed"]) == CEILINGS["window_cycles"]
            and int(totals["failed"]) == 0
            and int(totals["leaked_leases"]) == 0
            and int(totals["leaked_gpu"]) == 0
        )
    except (KeyError, ValueError):
        return False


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


def verified_live_sample(summary: dict[str, str], expected_frames: int) -> bool:
    """Counts alone cannot pass a 60 Hz duration/cadence measurement."""
    try:
        floor_ns = max(1, expected_frames * 1_000_000_000 // 60 - 16_666_667)
        return (complete_frame_sample(summary, expected_frames)
                and int(summary["wall_ns"]) >= floor_ns
                and 0 < int(summary["dt_p95_ns"]) <= int(CEILINGS["frame_interval_p95_ms"] * 1_000_000))
    except (KeyError, TypeError, ValueError):
        return False


def verified_zero_leaks(*summaries: dict[str, str]) -> bool:
    """Missing counters are unknown, never an implicit successful zero."""
    try:
        return bool(summaries) and all(int(row[key]) == 0 for row in summaries for key in ("leaked_leases", "leaked_gpu"))
    except (KeyError, TypeError, ValueError):
        return False


def run_phase_with_probe(
    exe: str,
    env_overrides: dict[str, str],
    ready_prefix: str | None = None,
    sample_footprint_after_s: float | None = None,
    timeout_s: float = PHASE_TIMEOUT_S,
    ready_timeout_s: float = READY_TIMEOUT_S,
    progress_timeout_s: float | None = None,
    max_capture_bytes: int = MAX_CAPTURE_BYTES,
) -> dict[str, Any]:
    """Drain both streams without blocking, with bounded fixture-owned teardown."""
    env = os.environ.copy()
    env.update(env_overrides)
    t_wall0 = time.monotonic_ns()
    deadline_ns = t_wall0 + int(timeout_s * 1e9)
    ready_deadline_ns = t_wall0 + int(ready_timeout_s * 1e9)
    proc = subprocess.Popen(
        [exe], stdout=subprocess.PIPE, stderr=subprocess.PIPE,
        bufsize=0, env=env, start_new_session=True,
    )
    assert proc.stdout is not None and proc.stderr is not None
    lines: list[str] = []
    stderr_chunks: list[bytes] = []
    stdout_buffer = bytearray()
    soak_markers: list[dict[str, int]] = []
    idle_markers: list[dict[str, int]] = []
    idle_window_ended = False
    captured_bytes = 0
    next_cpu_probe_ns = t_wall0
    next_soak_tick = 0
    previous_soak_frames = 0
    previous_soak_elapsed = 0
    ri_ready: dict[str, int] | None = None
    t_ready: int | None = None
    ri_last: dict[str, int] | None = None
    t_last: int | None = None
    fp_sample: dict[str, Any] | None = None
    fp_taken = False
    ready_seen_ns: int | None = None
    last_progress_ns: int | None = None
    soak_summary_seen = False
    failure_reason: str | None = None
    shutdown_deadline_ns: int | None = None
    kill_sent = False
    signal_errors: list[int] = []
    status: int | None = None
    rusage = None

    sel = selectors.DefaultSelector()
    for pipe, name in ((proc.stdout, "stdout"), (proc.stderr, "stderr")):
        os.set_blocking(pipe.fileno(), False)
        sel.register(pipe, selectors.EVENT_READ, name)

    def signal_fixture(sig: int) -> None:
        # The process started its own session; only its disposable process group
        # can receive this signal. Keep the initial child unreaped until drainage
        # ends so the group identity cannot be reused.
        try:
            os.killpg(proc.pid, sig)
        except ProcessLookupError:
            pass
        except PermissionError as err:
            # The sandbox may reject signaling an already-dead process group.
            # Keep the receipt; reap/verify the specific child independently.
            signal_errors.append(err.errno or 0)

    def note_line(raw: bytes, observed_ns: int) -> None:
        nonlocal ri_ready, t_ready, ri_last, t_last, ready_seen_ns, last_progress_ns, soak_summary_seen
        nonlocal next_soak_tick, previous_soak_frames, previous_soak_elapsed, failure_reason
        nonlocal idle_window_ended
        line = raw.decode("utf-8", errors="replace").rstrip("\r")
        index = len(lines)
        lines.append(line)
        if line.startswith(("SOAK_READY ", "SOAK_TICK ", "SOAK_SUMMARY ")):
            soak_markers.append({"line_index": index, "observed_ns": observed_ns - t_wall0})
        if ready_prefix == "IDLE_READY" and line.split(" ", 1)[0] in ("IDLE_READY", "IDLE_WINDOW_END", "IDLE_DONE"):
            idle_markers.append({"line_index": index, "observed_ns": observed_ns - t_wall0})
            if line.split(" ", 1)[0] != "IDLE_READY":
                idle_window_ended = True
        if ready_prefix and line.split(" ", 1)[0] == ready_prefix and ready_seen_ns is None:
            ready_seen_ns = observed_ns
            last_progress_ns = observed_ns
            ri_ready = read_proc_rusage(proc.pid)
            t_ready = time.monotonic_ns() if ri_ready is not None else None
            ri_last = ri_ready
            t_last = t_ready
        if line.startswith("SOAK_TICK ") and progress_timeout_s is not None:
            tick = unique_kv(line)
            try:
                if tick is None or ready_seen_ns is None or soak_summary_seen:
                    raise ValueError("invalid tick order")
                frames, elapsed_s = int(tick["frames"]), int(tick["elapsed_s"])
                delta = frames - previous_soak_frames
                if (int(tick["tick"]) != next_soak_tick or not 0 <= delta <= 20
                    or not 0 <= elapsed_s - previous_soak_elapsed <= SOAK_MAX_GAP_S):
                    raise ValueError("nonprogress tick")
                next_soak_tick += 1
                previous_soak_frames, previous_soak_elapsed = frames, elapsed_s
                # Native may emit a partial/zero final batch when it fails.
                # Retain that summary; only complete active batches refresh
                # the watchdog, never a repeated stream of sparse receipts.
                if delta == 20:
                    last_progress_ns = observed_ns
            except (KeyError, ValueError):
                failure_reason = failure_reason or "invalid_soak_progress"
        if line.startswith("SOAK_SUMMARY "):
            soak_summary_seen = True

    def read_events(events: list[Any]) -> None:
        nonlocal captured_bytes, failure_reason
        for key, _ in events:
            try:
                data = os.read(key.fd, 65536)
            except BlockingIOError:
                continue
            observed_ns = time.monotonic_ns()
            if not data:
                sel.unregister(key.fileobj)
                if key.data == "stdout" and stdout_buffer:
                    note_line(bytes(stdout_buffer), observed_ns)
                    stdout_buffer.clear()
                key.fileobj.close()
                continue
            room = max(0, max_capture_bytes - captured_bytes)
            if len(data) > room:
                failure_reason = failure_reason or "capture_limit"
                data = data[:room]
            captured_bytes += len(data)
            if key.data == "stderr":
                stderr_chunks.append(data)
            else:
                chunks = data.split(b"\n")
                stdout_buffer.extend(chunks[0])
                if len(chunks) > 1:
                    note_line(bytes(stdout_buffer), observed_ns)
                    stdout_buffer[:] = chunks[-1]
                    for raw in chunks[1:-1]:
                        note_line(raw, observed_ns)

    try:
        while True:
            now_ns = time.monotonic_ns()
            if failure_reason is None:
                if now_ns >= deadline_ns:
                    failure_reason = "phase_timeout"
                elif ready_prefix and ready_seen_ns is None and now_ns >= ready_deadline_ns:
                    failure_reason = "ready_timeout"
                elif progress_timeout_s is not None and last_progress_ns is not None and not soak_summary_seen and now_ns - last_progress_ns > int(progress_timeout_s * 1e9):
                    failure_reason = "progress_timeout"
            if failure_reason is not None:
                if shutdown_deadline_ns is None:
                    signal_fixture(signal.SIGTERM)
                    shutdown_deadline_ns = now_ns + 1_000_000_000
                elif now_ns >= shutdown_deadline_ns:
                    if not kill_sent:
                        signal_fixture(signal.SIGKILL)
                        kill_sent = True
                        shutdown_deadline_ns = now_ns + 2_000_000_000
                    else:
                        # A stuck process is still a failed gate, never an
                        # unbounded blocking wait. Explicitly report cleanup.
                        break

            # Wait only after both pipes close; descendants cannot hold a pipe
            # open forever past the phase deadline. wait4 is non-blocking here.
            if not sel.get_map():
                waited, child_status, child_rusage = os.wait4(proc.pid, os.WNOHANG)
                if waited == proc.pid:
                    status, rusage = child_status, child_rusage
                    break
                time.sleep(0.01)
            else:
                # Tight deadlines also bound the no-output/partial-line case.
                read_events(sel.select(timeout=0.05))
            now_ns = time.monotonic_ns()
            if failure_reason is None:
                if not idle_window_ended and (ready_prefix is None or ready_seen_ns is not None) and now_ns >= next_cpu_probe_ns:
                    next_cpu_probe_ns = now_ns + 150_000_000
                    ri_cur = read_proc_rusage(proc.pid)
                    if ri_cur is not None:
                        ri_last, t_last = ri_cur, time.monotonic_ns()
                        if ri_ready is None:
                            ri_ready, t_ready = ri_cur, t_last
                if (not fp_taken and sample_footprint_after_s is not None and t_ready is not None
                    and now_ns - t_ready >= int(sample_footprint_after_s * 1e9)):
                    remaining = (deadline_ns - now_ns) / 1e9
                    fp_taken = True
                    if remaining > 0.05:
                        fp_sample = sample_footprint(proc.pid, min(1.0, remaining))
    except OSError as err:
        failure_reason = failure_reason or f"runner_oserror:{err.errno}"
    finally:
        streams_drained = not sel.get_map()
        if status is None:
            signal_fixture(signal.SIGKILL)
            for pipe in (proc.stdout, proc.stderr):
                if not pipe.closed:
                    pipe.close()
            # Reap a killed child when possible, but do not block a stuck kernel
            # operation past this bounded cleanup interval.
            cleanup_deadline = time.monotonic() + 2.0
            while time.monotonic() < cleanup_deadline:
                waited, child_status, child_rusage = os.wait4(proc.pid, os.WNOHANG)
                if waited == proc.pid:
                    status, rusage = child_status, child_rusage
                    break
                time.sleep(0.01)
        sel.close()
    native_exit_code = os.waitstatus_to_exitcode(status) if status is not None else None
    proc.returncode = native_exit_code
    cleanup_verified = status is not None and streams_drained
    if not cleanup_verified:
        failure_reason = failure_reason or "cleanup_failed"
    if ready_prefix and ready_seen_ns is None:
        failure_reason = failure_reason or "missing_ready"
    timed_out = failure_reason in {"phase_timeout", "ready_timeout", "progress_timeout"}
    exit_code = (124 if timed_out else 125) if failure_reason else native_exit_code
    wall_ns = time.monotonic_ns() - t_wall0
    cpu_window_pct = None
    if ri_ready and ri_last and t_ready is not None and t_last is not None and t_last > t_ready:
        du = ri_last["user_ns"] - ri_ready["user_ns"]
        ds = ri_last["sys_ns"] - ri_ready["sys_ns"]
        cpu_window_pct = ((du + ds) / float(t_last - t_ready)) * 100.0
    total_cpu_ns = int((rusage.ru_utime + rusage.ru_stime) * 1e9) if rusage is not None else 0
    total_cpu_pct = (total_cpu_ns / float(wall_ns)) * 100.0 if wall_ns > 0 else 0.0
    maxrss_bytes = int(rusage.ru_maxrss) if rusage is not None else 0
    return {
        "exit_code": exit_code, "native_exit_code": native_exit_code,
        "failure_reason": failure_reason, "timed_out": timed_out,
        "cleanup_verified": cleanup_verified, "signal_errors": signal_errors,
        "lines": lines, "stderr": b"".join(stderr_chunks).decode("utf-8", errors="replace"),
        "soak_markers": soak_markers, "wall_ns": wall_ns,
        "idle_markers": idle_markers,
        "cpu_window": {"start_ns": t_ready - t_wall0, "end_ns": t_last - t_wall0, "duration_ns": t_last - t_ready} if cpu_window_pct is not None else None,
        "total_cpu_ns": total_cpu_ns, "total_cpu_pct": total_cpu_pct,
        "window_cpu_pct": cpu_window_pct, "ru_maxrss_bytes": maxrss_bytes,
        "rusage_last": ri_last, "footprint": fp_sample,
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

    if min(args.soak_seconds, args.idle_seconds, args.live_seconds) <= 0:
        ap.error("soak, idle and live durations must be positive")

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
    if bench_res["failure_reason"]:
        print(f"PHASE_FAILED reason={bench_res['failure_reason']} cleanup={bench_res['cleanup_verified']}", file=sys.stderr)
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
        "native_exit_code": bench_res["native_exit_code"],
        "failure_reason": bench_res["failure_reason"],
        "timed_out": bench_res["timed_out"],
        "cleanup_verified": bench_res["cleanup_verified"],
        "signal_errors": bench_res["signal_errors"],
        "stderr": bench_res["stderr"],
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
        timeout_s=args.idle_seconds + READY_TIMEOUT_S + 10,
    )
    for ln in idle_res["lines"]:
        print(ln)
    if idle_res["failure_reason"]:
        print(f"PHASE_FAILED reason={idle_res['failure_reason']} cleanup={idle_res['cleanup_verified']}", file=sys.stderr)
    if idle_res["exit_code"] != 0:
        all_passed = False
    idle_done = next((parse_kv(l) for l in idle_res["lines"] if l.startswith("IDLE_DONE ")), {})
    native_idle_pass, native_idle = verified_idle_native(idle_res["lines"])
    if not native_idle_pass:
        all_passed = False
    idle_cpu = idle_res["window_cpu_pct"]
    idle_cpu_label = f"{idle_cpu:.3f}%" if idle_cpu is not None else "UNMEASURED"
    idle_sample_pass = verified_idle_sample(idle_res, args.idle_seconds)
    print(f"IDLE_CPU_TELEMETRY idle_single_core_pct={idle_cpu_label} total_diagnostic_pct={idle_res['total_cpu_pct']:.3f}% ceiling={CEILINGS['idle_cpu_pct']}% footprint={idle_res['footprint']}")
    report["phases"]["idle"] = {
        "exit_code": idle_res["exit_code"],
        "native_exit_code": idle_res["native_exit_code"],
        "failure_reason": idle_res["failure_reason"],
        "timed_out": idle_res["timed_out"],
        "cleanup_verified": idle_res["cleanup_verified"],
        "signal_errors": idle_res["signal_errors"],
        "stderr": idle_res["stderr"],
        "idle_done": idle_done,
        "native_idle": native_idle,
        "native_idle_pass": native_idle_pass,
        "idle_cpu_pct": idle_cpu,
        "window_cpu_measured": idle_cpu is not None,
        "total_cpu_pct_diagnostic": idle_res["total_cpu_pct"],
        "process_wall_ns": idle_res["wall_ns"],
        "idle_markers": idle_res.get("idle_markers", []),
        "cpu_window": idle_res.get("cpu_window"),
        "idle_sample_pass": idle_sample_pass,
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
        timeout_s=args.live_seconds + READY_TIMEOUT_S + 10,
    )
    for ln in live_res["lines"]:
        print(ln)
    if live_res["failure_reason"]:
        print(f"PHASE_FAILED reason={live_res['failure_reason']} cleanup={live_res['cleanup_verified']}", file=sys.stderr)
    if live_res["exit_code"] != 0:
        all_passed = False
    live_done = next((parse_kv(l) for l in live_res["lines"] if l.startswith("LIVE_DONE ")), {})
    live_cpu = live_res["window_cpu_pct"] if live_res["window_cpu_pct"] is not None else live_res["total_cpu_pct"]
    print(f"LIVE_CPU_TELEMETRY live_single_core_pct={live_cpu:.3f}% ceiling={CEILINGS['live_cpu_pct']}% footprint={live_res['footprint']}")
    report["phases"]["live"] = {
        "exit_code": live_res["exit_code"],
        "native_exit_code": live_res["native_exit_code"],
        "failure_reason": live_res["failure_reason"],
        "timed_out": live_res["timed_out"],
        "cleanup_verified": live_res["cleanup_verified"],
        "signal_errors": live_res["signal_errors"],
        "stderr": live_res["stderr"],
        "live_done": live_done,
        "live_cpu_pct": live_cpu,
        "ru_maxrss_bytes": live_res["ru_maxrss_bytes"],
        "rusage_last": live_res["rusage_last"],
        "footprint": live_res["footprint"],
    }

    # 4. 100 Real NSWindow Open/Close Cycles
    cycles_sum: dict[str, str] = {}
    cyc_res = None
    if not args.skip_cycles:
        print("\n=== [4/5] 100 Real NSWindow Open/Present/Close Cycles ===")
        cyc_res = run_phase_with_probe(exe, {"VEIN_GATE_MODE": "cycles"}, sample_footprint_after_s=3.0)
        for ln in cyc_res["lines"]:
            print(ln)
        if cyc_res["failure_reason"]:
            print(f"PHASE_FAILED reason={cyc_res['failure_reason']} cleanup={cyc_res['cleanup_verified']}", file=sys.stderr)
        if cyc_res["exit_code"] != 0:
            all_passed = False
        cycles_sum = next((parse_kv(l) for l in cyc_res["lines"] if l.startswith("CYCLES_SUMMARY ")), {})
        report["phases"]["cycles"] = {
            "exit_code": cyc_res["exit_code"],
            "native_exit_code": cyc_res["native_exit_code"],
            "failure_reason": cyc_res["failure_reason"],
            "timed_out": cyc_res["timed_out"],
            "cleanup_verified": cyc_res["cleanup_verified"],
            "signal_errors": cyc_res["signal_errors"],
            "stderr": cyc_res["stderr"],
            "samples": [parse_kv(l) for l in cyc_res["lines"] if l.startswith("CYCLE_SAMPLE ")],
            "summary": cycles_sum,
            "ru_maxrss_bytes": cyc_res["ru_maxrss_bytes"],
            "footprint": cyc_res["footprint"],
        }
    else:
        report["phases"]["cycles"] = {"status": "SKIPPED", "exit_code": None}

    # 5. Wall-Clock Soak Phase
    print(f"\n=== [5/5] Wall-Clock Soak Phase ({args.soak_seconds}s; full 2h = 7200s) ===")
    soak_res = run_phase_with_probe(
        exe,
        {"VEIN_GATE_MODE": "soak", "VEIN_GATE_SOAK_SECONDS": str(args.soak_seconds)},
        ready_prefix="SOAK_READY",
        sample_footprint_after_s=max(1.0, min(5.0, args.soak_seconds * 0.5)),
        timeout_s=args.soak_seconds + READY_TIMEOUT_S + 10,
        progress_timeout_s=SOAK_MAX_GAP_S,
    )
    for ln in soak_res["lines"]:
        print(ln)
    if soak_res["failure_reason"]:
        print(f"PHASE_FAILED reason={soak_res['failure_reason']} cleanup={soak_res['cleanup_verified']}", file=sys.stderr)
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
        "native_exit_code": soak_res["native_exit_code"],
        "failure_reason": soak_res["failure_reason"],
        "timed_out": soak_res["timed_out"],
        "cleanup_verified": soak_res["cleanup_verified"],
        "signal_errors": soak_res["signal_errors"],
        "stderr": soak_res["stderr"],
        "observed_elapsed_ns": observed_soak_ns,
        "process_wall_ns": soak_res["wall_ns"],
        "receipt_verified": soak_ok,
        "soak_markers": soak_res["soak_markers"],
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
        "idle_cpu_pass": idle_sample_pass,
        "live_frame_sample_complete": complete_frame_sample(live_done, args.live_seconds * 60),
        "live_cpu_pass": live_res["window_cpu_pct"] is not None and 0 <= live_cpu <= CEILINGS["live_cpu_pct"] and verified_live_sample(live_done, args.live_seconds * 60),
        "live_cadence_duration_pass": verified_live_sample(live_done, args.live_seconds * 60),
        "sync_pingpong_60hz_target_pass": 0 < sync_p95_ms <= CEILINGS["frame_interval_p95_ms"] and sync_burst.get("frames") == "60" and sync_burst.get("failed") == "0",
        "pipelined_frame_sample_complete": complete_frame_sample(pipe_burst, 60),
        "pipelined_60hz_target_pass": 0 < pipe_p95_ms <= CEILINGS["frame_interval_p95_ms"] and complete_frame_sample(pipe_burst, 60),
        "cycles_100_pass": complete_cycle_sample(cyc_res),
        "rss_pass": 0 < peak_rss_mib <= CEILINGS["max_rss_mib"],
        "zero_leaks_pass": verified_zero_leaks(bench_mem, idle_done, cycles_sum, soak_sum),
        "soak_receipt_pass": soak_ok,
        "full_2h_soak_complete": full_soak_complete,
    }
    report["verdict"] = verdict

    print("\n=== #20 MAC DESKTOP GATE SUMMARY ===")
    print(f"Cold Start p95         : {cold_p95_ms:.2f} ms (ceiling <= {CEILINGS['cold_p95_ms']:.1f} ms) -> {'PASS' if verdict['cold_p95_pass'] else 'FAIL'}")
    print(f"Input-to-Visible p95   : {input_p95_ms:.2f} ms (ceiling <= {CEILINGS['input_p95_ms']:.1f} ms) -> {'PASS' if verdict['input_p95_pass'] else 'FAIL'}")
    print(f"Idle Single-Core CPU   : {idle_cpu_label} (ceiling <= {CEILINGS['idle_cpu_pct']:.1f}%) -> {'PASS' if verdict['idle_cpu_pass'] else 'FAIL'}")
    print(f"Live 60Hz CPU          : {live_cpu:.3f}% (ceiling <= {CEILINGS['live_cpu_pct']:.1f}%) -> {'PASS' if verdict['live_cpu_pass'] else 'FAIL'}")
    print(f"Live Frame Sample       : {live_done.get('receipts', '?')} receipts including warmup for {args.live_seconds * 60} planned frames -> {'COMPLETE' if verdict['live_frame_sample_complete'] else 'INCOMPLETE'}")
    print(f"Pipelined Frame Sample  : {pipe_burst.get('receipts', '?')} receipts including warmup for 60 planned frames -> {'COMPLETE' if verdict['pipelined_frame_sample_complete'] else 'INCOMPLETE'}")
    print(f"Sync Ping-Pong dt p95  : {sync_p95_ms:.2f} ms (target <= {CEILINGS['frame_interval_p95_ms']:.1f} ms) -> {'PASS' if verdict['sync_pingpong_60hz_target_pass'] else 'EXCEEDS_TARGET_SYNC_PINGPONG'}")
    print(f"Pipelined 60Hz dt p95  : {pipe_p95_ms:.2f} ms (target <= {CEILINGS['frame_interval_p95_ms']:.1f} ms) -> {'PASS' if verdict['pipelined_60hz_target_pass'] else 'FAIL'}")
    if not args.skip_cycles:
        print(f"100 NSWindow Cycles    : {cycles_completed}/100 (leaked_leases={leaked_leases}, leaked_gpu={leaked_gpu}) -> {'PASS' if verdict['cycles_100_pass'] and verdict['zero_leaks_pass'] else 'FAIL'}")
    if args.skip_cycles:
        print("100 NSWindow Cycles    : SKIPPED (mandatory evidence not passed)")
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
