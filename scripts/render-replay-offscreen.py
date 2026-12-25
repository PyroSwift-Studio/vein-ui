#!/usr/bin/env python3
"""Bounded witness for the pinned render-replay executable, macOS RSS in bytes."""
import os
import resource
import subprocess
import sys
import time

if len(sys.argv) != 2 or sys.platform != "darwin":
    sys.exit("usage: render-replay-offscreen.py <built Mac render-replay fixture>")
start = time.monotonic()
try:
    outcome = subprocess.run([sys.argv[1]], env={**os.environ, "BLOOD_UI_METAL_TRACE": "2"}, timeout=20)
except subprocess.TimeoutExpired:
    sys.exit("FAIL offscreen timeout (20 s)")
elapsed = time.monotonic() - start
rss = resource.getrusage(resource.RUSAGE_CHILDREN).ru_maxrss
print(f"native_exit={outcome.returncode} elapsed_s={elapsed:.6f} peak_process_rss_bytes={rss}", flush=True)
if outcome.returncode:
    sys.exit(outcome.returncode)
if rss > 256 * 1024 * 1024:
    sys.exit("FAIL offscreen peak process RSS > 256 MiB")
