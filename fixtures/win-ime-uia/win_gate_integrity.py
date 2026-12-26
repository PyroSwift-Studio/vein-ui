"""Evidence-only checks for the Windows native resource gate.

An exact DXGI statistics receipt is not physical scanout qualification.
This module is pure so absence/shortfall cases can be tested without a GPU.
"""
from __future__ import annotations

from math import isfinite

NOMINAL_PERIOD_NS = 16_666_667


def ordered_markers_once(lines: list[str], *markers: str) -> bool:
    positions = []
    for marker in markers:
        matches = [i for i, line in enumerate(lines) if line.split(" ", 1)[0] == marker]
        if len(matches) != 1:
            return False
        positions.append(matches[0])
    return positions == sorted(positions)


def _counter(row: dict, key: str) -> int | None:
    value = row.get(key)
    if isinstance(value, bool) or not isinstance(value, (str, int)):
        return None
    try:
        result = int(value)
    except ValueError:
        return None
    return result if result >= 0 else None


def _count_at_least(row: dict, key: str, minimum: int) -> bool:
    value = _counter(row, key)
    return value is not None and value >= minimum


def _timing(row: dict, key: str, ceiling_ns: int) -> bool:
    value = _counter(row, key)
    return value is not None and 0 < value <= ceiling_ns


def _cpu(phase: dict, key: str, ceiling: float) -> bool:
    value = phase.get(key)
    return (
        phase.get("window_cpu_measured") is True
        and isinstance(value, (int, float))
        and not isinstance(value, bool)
        and isfinite(value)
        and 0 <= value <= ceiling
    )


def _trials(phase: dict, prefix: str, count: int) -> bool:
    summary = phase.get(prefix + "_summary", {})
    trials = phase.get(prefix + "_trials", [])
    timings = sorted(_counter(trial, "ns") or 0 for trial in trials)
    p95 = timings[(count * 95 + 99) // 100 - 1] if len(timings) == count else None
    return (
        p95 is not None and _counter(summary, "p95_ns") == p95
        and len(trials) == count
        and {_counter(trial, "idx") for trial in trials} == set(range(count))
        and all(_counter(trial, "ok") == 1 and _count_at_least(trial, "ns", 1) for trial in trials)
        and _counter(summary, "trials") == count
        and _counter(summary, "passed") == count
        and _counter(summary, "failed") == 0
    )


def _continuous_soak(phase: dict, elapsed_ns: int, final_frames: int) -> bool:
    ticks = phase.get("ticks", [])
    wall = phase.get("process_wall_s")
    if (
        not ticks or not isinstance(wall, (int, float)) or isinstance(wall, bool)
        or not isfinite(wall) or wall <= 0 or wall * 1_000_000_000 < elapsed_ns
    ):
        return False
    prior_elapsed, prior_frames = 0, 0
    for index, tick in enumerate(ticks):
        elapsed, frames = _counter(tick, "elapsed_s"), _counter(tick, "frames")
        if (
            _counter(tick, "tick") != index or elapsed is None or frames is None
            or elapsed < prior_elapsed or elapsed - prior_elapsed > 5
            or frames <= prior_frames
        ):
            return False
        prior_elapsed, prior_frames = elapsed, frames
    return prior_frames == final_frames and abs(prior_elapsed - elapsed_ns // 1_000_000_000) <= 1

def collect_pipe_ledger(lines: list[str]) -> dict:
    """Preserve each exact native submit and terminal record, never synthesize rows."""
    expected = {
        "PIPE_LEDGER": {"host", "device", "layer", "window", "submitted", "terminal"},
        "PIPE_SUBMIT": {"serial", "revision"},
        "PIPE_TERMINAL": {"host", "device", "layer", "window", "serial", "revision", "status", "flags", "presented_ns"},
    }
    rows: dict[str, list[dict]] = {key: [] for key in expected}
    invalid = False
    for line in lines:
        parts = line.split()
        if not parts or parts[0] not in expected:
            continue
        marker = parts[0]
        fields = {}
        for token in parts[1:]:
            key, sep, value = token.partition("=")
            if not sep or key in fields:
                invalid = True
                continue
            fields[key] = value
        if set(fields) != expected[marker]:
            invalid = True
        rows[marker].append(fields)
    return {
        "invalid": invalid,
        "headers": rows["PIPE_LEDGER"],
        "submitted": rows["PIPE_SUBMIT"],
        "terminal": rows["PIPE_TERMINAL"],
    }


def verify_pipe_ledger(ledger: dict, frames: int, summary: dict) -> bool:
    """A complete exact warmup plus N witnessed presentations in submit order.

    Terminal arrival may reorder, but the displayed timestamps must increase by
    submitted serial. Injected/non-atomic/fence-only records never qualify.
    """
    if frames <= 0 or ledger.get("invalid") is not False:
        return False
    headers, submitted, terminal = (ledger.get(k, []) for k in ("headers", "submitted", "terminal"))
    n = frames + 1
    if len(headers) != 1 or len(submitted) != n or len(terminal) != n:
        return False
    h = headers[0]
    identity = tuple(_counter(h, k) for k in ("host", "device", "layer", "window"))
    if any(not v for v in identity) or identity[-1] != 1 or _counter(h, "submitted") != n or _counter(h, "terminal") != n:
        return False
    keys = [(_counter(row, "serial"), _counter(row, "revision")) for row in submitted]
    if any(not serial or not rev for serial, rev in keys):
        return False
    if any(b[0] != a[0] + 1 or b[1] != a[1] + 1 for a, b in zip(keys, keys[1:])):
        return False
    by_key = {}
    for row in terminal:
        key = (_counter(row, "serial"), _counter(row, "revision"))
        pt = _counter(row, "presented_ns")
        if (tuple(_counter(row, k) for k in ("host", "device", "layer", "window")) != identity
                or key in by_key or _counter(row, "status") != 1 or _counter(row, "flags") != 1 or not pt):
            return False
        by_key[key] = pt
    if set(by_key) != set(keys):
        return False
    times = [by_key[key] for key in keys]
    intervals = [b - a for a, b in zip(times, times[1:])]
    if any(dt <= 0 for dt in intervals):
        return False
    # The first timestamp is warmup; the requested frames themselves span
    # N-1 intervals. Allow one further period for endpoint phase/drain, but
    # never accept a compressed or wrong-unit ledger against a long wall.
    wall_ns = _counter(summary, "wall_ns")
    tolerance = 2 * NOMINAL_PERIOD_NS
    span_ns = times[-1] - times[0]
    active_span_ns = times[-1] - times[1]
    if (wall_ns is None or wall_ns <= 0
            or active_span_ns < max(0, frames * NOMINAL_PERIOD_NS - tolerance)
            or active_span_ns < max(0, wall_ns - tolerance)
            or span_ns < max(1, wall_ns - tolerance)
            or span_ns > wall_ns + tolerance):
        return False
    p95 = sorted(intervals)[(frames * 95 + 99) // 100 - 1]
    return (_counter(summary, "frames") == frames and _counter(summary, "receipts") == n
            and _counter(summary, "intervals") == frames and _counter(summary, "dt_p95_ns") == p95)


def audit_native_evidence(report: dict, ceilings: dict) -> dict:
    """Fail closed on absent records, skipped work and requested-only durations."""
    phases = report["phases"]
    bench = phases.get("bench", {})
    idle = phases.get("idle", {})
    live = phases.get("live", {})
    cycles = phases.get("cycles", {})
    soak = phases.get("soak", {})
    idle_done = idle.get("idle_done", {})
    live_done = live.get("live_done", {})
    cycle_sum = cycles.get("summary", {})
    soak_sum = soak.get("summary", {})
    sync = bench.get("sync_burst", {})
    requested_soak = _counter(report, "soak_seconds_requested")
    elapsed_ns = _counter(soak_sum, "elapsed_ns")
    requested_idle = _counter(report, "idle_seconds_requested")
    requested_live = _counter(report, "live_seconds_requested")

    markers_ok = all(
        phase.get("exit_code") == 0 and phase.get("completion_marker") is True
        for phase in (bench, idle, live, cycles, soak)
    )
    zero_leaks_complete = all(
        _counter(row, name) == 0
        for row in (bench.get("bench_mem", {}), idle_done, cycle_sum, soak_sum)
        for name in ("leaked_leases", "leaked_gpu")
    )
    soak_requested_met = (
        requested_soak is not None
        and requested_soak > 0
        and elapsed_ns is not None
        and elapsed_ns >= requested_soak * 1_000_000_000
        and soak.get("exit_code") == 0
        and soak.get("completion_marker") is True
        and _count_at_least(soak_sum, "frames", 1)
        and _continuous_soak(soak, elapsed_ns, _counter(soak_sum, "frames"))
        and _counter(soak_sum, "leaked_leases") == 0
        and _counter(soak_sum, "leaked_gpu") == 0
    )
    full_soak_complete = bool(
        soak_requested_met and requested_soak >= ceilings["full_soak_seconds"]
        and elapsed_ns >= ceilings["full_soak_seconds"] * 1_000_000_000
    )
    idle_completed = (
        requested_idle is not None and requested_idle > 0
        and _count_at_least(idle_done, "wall_ns", requested_idle * 1_000_000_000)
        and _counter(idle_done, "submits_delta") == 0
        and _counter(idle_done, "encodes_delta") == 0
        and _counter(idle_done, "disarmed") == 1
    )
    target_frames = requested_live * 60 if requested_live is not None else 0
    # The native diagnostic list includes one warmup receipt plus an exact
    # number of requested frames. Wall time must cover the requested duration
    # minus at most one nominal 60 Hz frame; a count is not a duration receipt.
    live_floor_ns = max(1, requested_live * 1_000_000_000 - 16_666_667) if requested_live else 1
    live_completed = (
        target_frames > 0 and _counter(live_done, "frames") == target_frames
        and _counter(live_done, "receipts") == target_frames + 1
        and _counter(live_done, "intervals") == target_frames
        and _count_at_least(live_done, "wall_ns", live_floor_ns)
    )
    live_receipt_ledger_verified = verify_pipe_ledger(live.get("pipe_ledger", {}), target_frames, live_done)
    bench_receipt_ledger_verified = verify_pipe_ledger(bench.get("pipe_ledger", {}), 60, bench.get("pipe_burst", {}))
    bench_pipe_cadence_pass = _timing(bench.get("pipe_burst", {}), "dt_p95_ns", int(ceilings["frame_interval_p95_ms"] * 1_000_000))
    cycles_completed = (
        _counter(cycle_sum, "completed") == ceilings["window_cycles"]
        and _counter(cycle_sum, "target") == ceilings["window_cycles"]
        and _counter(cycle_sum, "failed") == 0
    )
    retained_cadence_pass = (
        _counter(sync, "frames") == 60
        and _counter(sync, "failed") == 0
        and _timing(sync, "dt_p95_ns", int(ceilings["frame_interval_p95_ms"] * 1_000_000))
    )
    idle_cpu_pass = _cpu(idle, "idle_cpu_pct", ceilings["idle_cpu_pct"])
    live_total_cpu_pass = _cpu(live, "live_total_cpu_pct", ceilings["live_cpu_pct"])
    process_cpu_pass = idle_cpu_pass and live_total_cpu_pass
    live_fence_cadence_pass = _timing(
        live_done, "dt_p95_ns", int(ceilings["frame_interval_p95_ms"] * 1_000_000)
    )
    evidence_complete = (
        markers_ok and zero_leaks_complete and soak_requested_met and idle_completed
        and live_completed and cycles_completed
        and _trials(bench, "cold", 10) and _trials(bench, "input", 20)
    )
    # Exact DXGI frame statistics are now distinct from fence retirement.
    # This report still cannot establish physical scanout or formal #20.
    return {
        "native_evidence_complete": evidence_complete,
        "zero_leaks_pass": zero_leaks_complete,
        "cycles_100_pass": cycles_completed,
        "full_2h_soak_complete": full_soak_complete,
        "soak_requested_met": soak_requested_met,
        "soak_elapsed_ns": elapsed_ns,
        "soak_status": (
            "COMPLETE_2H_SOAK" if full_soak_complete else
            "PARTIAL_PENDING_2H_SOAK" if soak_requested_met else
            "INCOMPLETE_SOAK"
        ),
        "idle_cpu_pass": idle_cpu_pass,
        "live_total_cpu_pass": live_total_cpu_pass,
        "strict_process_cpu_pass": process_cpu_pass,
        "live_elapsed_floor_ns": live_floor_ns,
        "live_receipt_ledger_verified": live_receipt_ledger_verified,
        "bench_receipt_ledger_verified": bench_receipt_ledger_verified,
        "diagnostic_metrics_pass": (
            evidence_complete and process_cpu_pass and retained_cadence_pass
            and live_fence_cadence_pass
        ),
        "strict_scoped_evidence_pass": (
            evidence_complete and process_cpu_pass and retained_cadence_pass
            and live_fence_cadence_pass and live_receipt_ledger_verified and bench_receipt_ledger_verified
            and bench_pipe_cadence_pass
        ),
        "retained_fence_cadence_pass": retained_cadence_pass,
        "live_fence_cadence_pass": live_fence_cadence_pass,
        "physical_display_witness": "BLOCKED_PHYSICAL_SCANOUT_NOT_ESTABLISHED",
        "formal_qualification_pass": False,
    }