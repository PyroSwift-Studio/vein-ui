#!/usr/bin/env python3
"""Run only the built, owned synthetic gauge fixture and emit a bounded receipt.

One Python process per trial: RUSAGE_CHILDREN is the single reaped child, not
a process census. Reject unknown output rather than publish raw text.
"""
import hashlib
import json
from pathlib import Path
import re
import resource
import subprocess
import sys
import time

GAUGES = (
    (1024, 256, 32, 0, 0, 0, 3, 0, 1, 3, 0, 0),
    (0, 256, 32, 1024, 0, 0, 2, 1, 1, 3, 0, 0),
    (0, 256, 32, 0, 0, 0, 2, 0, 0, 3, 1, 0),
    (0, 256, 32, 0, 0, 0, 2, 0, 0, 3, 1, 0),
    (0, 0, 0, 0, 0, 0, 0, 0, 0, 3, 3, 1),
)
KEYS = ("active_image", "active_external", "active_canvas", "retired_image",
        "retired_external", "retired_canvas", "active", "retired", "flights",
        "allocated", "reclaimed", "balanced")
TRIAL = re.compile(r"TRIAL enabled=([01]) cycles=100000 elapsed_ns=([0-9]{1,20}) "
                   r"cumulative_heap_bytes=([0-9]{1,20}) allocations=([0-9]{1,20})")
MAX_U64 = (1 << 64) - 1

def digest(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()

def parse(stderr, enabled):
    lines = stderr.decode("ascii", errors="strict").splitlines()
    expected = [
        f"GAUGE owner=1 phase={i} pool_window_bound=1 " + " ".join(f"{k}={v}" for k, v in zip(KEYS, values))
        for i, values in enumerate(GAUGES, 1)
    ] if enabled else []
    if len(lines) != len(expected) + 1 or lines[:-1] != expected:
        raise ValueError("unexpected checkpoint")
    match = TRIAL.fullmatch(lines[-1])
    if not match:
        raise ValueError("unexpected trial")
    mode, ns, alloc_bytes, allocations = map(int, match.groups())
    if mode != enabled or not 0 < ns <= MAX_U64 or any(
        n > MAX_U64 for n in (alloc_bytes, allocations)
    ):
        raise ValueError("invalid trial")
    return {
        "checkpoints": [
            {"owner_ordinal": 1, "phase": i, "pool_window_bound": True, **dict(zip(KEYS, values))}
            for i, values in enumerate(GAUGES, 1)
        ] if enabled else [],
        "elapsed_ns": ns,
        "cumulative_heap_bytes": alloc_bytes,
        "heap_allocations": allocations,
    }

def main():
    binary, mode, source, manifest = sys.argv[1:]
    enabled = int(mode)
    if enabled not in (0, 1) or not re.fullmatch(r"[0-9a-f]{40}", source):
        return 2
    receipt = {
        "schema": 1,
        "source_commit": source,
        "sources_manifest_sha256": digest(manifest),
        "artifact_sha256": digest(binary),
        "backend": "portable_logical_fixture",
        "enabled": enabled,
        "cycles": 100000,
        "phase_codes": {"1": "live", "2": "idle", "3": "hidden", "4": "restored", "5": "closed"},
        "width_pixels": None, "height_pixels": None, "dpi_scale": None,
        "cadence_hz": None,  # no actual window, renderer, or clock-paced frames
        "retained_scene_bytes": None, "text_layout_bytes": None, "glyph_atlas_bytes": None,
        "backing_target_bytes": None, "software_buffer_bytes": None,
        "gpu_allocation_bytes": None, "gpu_resident_bytes": None, "uma": None,
        "physical_footprint_bytes": None, "private_bytes": None,
    }
    start = time.monotonic_ns()
    try:
        run = subprocess.run([str(Path(binary).resolve()), mode], capture_output=True,
                             stdin=subprocess.DEVNULL, timeout=20,
                             env={"PATH": "/usr/bin:/bin", "LC_ALL": "C"}, check=False)
        receipt["exit_code"] = run.returncode
        receipt["unexpected_stdout_bytes"] = len(run.stdout)
        if run.returncode != 0 or run.stdout:
            raise ValueError("fixture failure")
        receipt.update(parse(run.stderr, enabled))
        receipt["status"] = "PASS"
    except (OSError, ValueError, subprocess.TimeoutExpired):
        receipt["status"] = "FAIL"
    finally:
        receipt["observation_interval_ns"] = time.monotonic_ns() - start
        # This helper starts exactly one child. Include all its threads in total CPU.
        usage = resource.getrusage(resource.RUSAGE_CHILDREN)
        receipt["process_cpu_ns"] = round((usage.ru_utime + usage.ru_stime) * 1e9)
        receipt["peak_rss_bytes"] = ((usage.ru_maxrss if sys.platform == "darwin" else usage.ru_maxrss * 1024)
                                     if usage.ru_maxrss > 0 else None)
        receipt["artifact_sha256_after"] = digest(binary)
        if receipt["artifact_sha256_after"] != receipt["artifact_sha256"]:
            receipt["status"] = "FAIL"
    print(json.dumps(receipt, sort_keys=True))
    return 0 if receipt["status"] == "PASS" else 1

if __name__ == "__main__":
    sys.exit(main())
