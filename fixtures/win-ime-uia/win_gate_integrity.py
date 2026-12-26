"""Evidence-only checks for the Windows native resource gate.

D3D12 fence poll receipts are NOT a physically displayed frame witness.
This module is pure so absence/shortfall cases can be tested without a GPU.
"""
from __future__ import annotations

from math import isfinite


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
    return (
        len(trials) == count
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
    # Counts alone do not prove an exact ledger. The pinned diagnostic uses
    # same-device terminal receipts to decrement in-flight count, without
    # matching each submitted serial/stamp/layer. Until a native exact ledger
    # exists, retain its measurements for diagnosis but never score it green.
    live_receipt_ledger_verified = False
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
    # Even a green scoped fence/CPU run cannot establish physical display
    # timing: the pinned host marks DISPLAYED when its D3D12 fence is ready.
    # Do not claim the formal #20 qualification from this harness.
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
        "diagnostic_metrics_pass": (
            evidence_complete and process_cpu_pass and retained_cadence_pass
            and live_fence_cadence_pass
        ),
        "strict_scoped_evidence_pass": (
            evidence_complete and process_cpu_pass and retained_cadence_pass
            and live_fence_cadence_pass and live_receipt_ledger_verified
        ),
        "retained_fence_cadence_pass": retained_cadence_pass,
        "live_fence_cadence_pass": live_fence_cadence_pass,
        "physical_display_witness": "BLOCKED_NO_DXGI_PRESENT_WITNESS",
        "formal_qualification_pass": False,
    }