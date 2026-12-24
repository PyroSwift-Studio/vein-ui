#!/usr/bin/env python3
"""Verify owned-window lifecycle, actual native-event routing and renderer readback.

Run the same executable the user launches. A timeout kills only the child created here.
"""
import hashlib
import json
import os
from pathlib import Path
import re
import struct
import subprocess
import sys
import time


def check(condition, message):
    if not condition:
        raise SystemExit(f"FAIL/BLOCKED: {message}")


binary, output = map(lambda x: Path(x).resolve(), sys.argv[1:])
check(not (output / "native.log").exists(), "refusing to overwrite a previous trial")
start_ns = time.clock_gettime_ns(time.CLOCK_MONOTONIC_RAW)
with (output / "native.log").open("x") as log:
    proc = subprocess.Popen([binary], cwd=output, stdout=log, stderr=subprocess.STDOUT,
                            env={**os.environ, "VEIN_TRACER_PROBE": "1", "BLOOD_UI_METAL_TRACE": "2"})
    try:
        result = proc.wait(timeout=20)
    except subprocess.TimeoutExpired:
        proc.kill()
        proc.wait()
        result = -1
end_ns = time.clock_gettime_ns(time.CLOCK_MONOTONIC_RAW)
trace = (output / "native.log").read_text()
(output / "process.json").write_text(json.dumps({"exit": result, "start_mono_ns": start_ns, "end_mono_ns": end_ns}, indent=2) + "\n")
print(trace, end="")
check(result == 0, f"native entrypoint exited {result}; preserve native.log and process.json")
# A receipt is stage-ordered, not just arbitrary substrings elsewhere in the trace.
markers = ["commit=0 semantic=OFF, button", "native_window=visible key=1 windowserver_own_onscreen=1",
           "sample=startup", "native_hit=UiMetalView application_active=1 owned_events=3", "native_event=mouse_move_down_up", "commit=1 semantic=ON, button",
           "native_event=space_down_up", "commit=2 semantic=OFF, button", "sample=idle_begin", "sample=idle_end", "native_event=perform_close", "closed stage=3"]
position = 0
for marker in markers:
    position = trace.find(marker, position)
    check(position >= 0, f"missing or out-of-order marker {marker}")
    position += len(marker)
check("layer=CAMetalLayer metal_device=Apple" in trace, "expected Apple hardware Metal layer")
metal = re.findall(r"ui metal trace: .*?offscreen=(\d+) n=(\d+) drops=(\d+)", trace)
check(metal and all(off == "0" and drop == "0" for off, _, drop in metal), "native onscreen trace absent or dropped")
commits = re.findall(r"commit=(\d+) semantic=.*?submit_calls=(\d+) idle_turns=(\d+)", trace)
check(len(commits) == 3 and [int(x[0]) for x in commits] == [0, 1, 2], "commit stages not exact")
check(all(int(commits[i][1]) > int(commits[i - 1][1]) for i in [1, 2]), "missing native commit/submission")
closed = re.search(r"closed stage=3 submit_calls=(\d+) idle_turns=(\d+)", trace)
check(closed and sum(int(n) for _, n, _ in metal) == int(closed[1]), "onscreen trace count != submit calls")

samples = {}
for name, mono, cpu, rss, footprint, peak, submits, idle, key in re.findall(r"sample=(\S+) mono_ns=(\d+) cpu_us=(\d+) rss_bytes=(\d+) footprint_bytes=(\d+) peak_rss_bytes=(\d+) submit_calls=(\d+) idle_turns=(\d+) key=(\d+)", trace):
    samples[name] = dict(zip(("mono_ns", "cpu_us", "rss_bytes", "footprint_bytes", "peak_rss_bytes", "submit_calls", "idle_turns", "key"), map(int, (mono, cpu, rss, footprint, peak, submits, idle, key))))
check(set(samples) == {"startup", "idle_begin", "idle_end"}, "missing memory/CPU samples")
begin, end = samples["idle_begin"], samples["idle_end"]
check(start_ns <= samples["startup"]["mono_ns"] <= begin["mono_ns"] < end["mono_ns"] <= end_ns, "clock or sample order invalid")
interval_ns = end["mono_ns"] - begin["mono_ns"]
check(interval_ns >= 2_500_000_000 and end["cpu_us"] >= begin["cpu_us"], "invalid idle sample interval")
check(end["submit_calls"] == begin["submit_calls"] and end["idle_turns"] > begin["idle_turns"], "new native submission during idle sample")

images = {}
for name in ["off-initial", "on", "off-final"]:
    data = (output / f"tracer-{name}.png").read_bytes()
    check(data[:8] == b"\x89PNG\r\n\x1a\n" and len(data) >= 24, f"invalid PNG {name}")
    width, height = struct.unpack(">II", data[16:24])
    check(width > 0 and height > 0, f"invalid renderer readback size {name}")
    images[name] = {"sha256": hashlib.sha256(data).hexdigest(), "width": width, "height": height}
check(images["off-initial"]["sha256"] == images["off-final"]["sha256"] != images["on"]["sha256"],
      "renderer readback should change then return to the original")
metrics = {"startup_ms_to_owned_onscreen_witness_after_first_readback": (samples["startup"]["mono_ns"] - start_ns) / 1e6,
           "idle_duration_ms": interval_ns / 1e6,
           "idle_percent_single_core": (end["cpu_us"] - begin["cpu_us"]) * 100000 / interval_ns,
           "samples": samples, "renderer_readback": images, "onscreen_submits": int(closed[1])}
(output / "metrics.json").write_text(json.dumps(metrics, indent=2) + "\n")
print(json.dumps(metrics, indent=2))
print("PASS: owned AppKit window, Apple Metal onscreen submission, native AppKit input, renderer readback, close")
