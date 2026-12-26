#!/usr/bin/env python3
"""
Windows Native D3D12, IMM32 IME, COM UIA & NVDA Probe for #56 Framework Exam.

Executes the staged native #56 Windows runner (`framework_exam_win.exe`) and
COM UIA client (`win_exam_uia_client.exe`) inside interactive Session 1 via a
temporary one-shot `schtasks /IT` task (with guaranteed `nvda.exe -q` and
`schtasks /Delete /F` cleanup in `finally`), verifies `IDXGIAdapter1::GetDesc1`,
monotonic `#27` D3D12 receipts, negative controls, bounded virtualization,
Win32 RSS/Private memory, live NVDA out-of-process UIA actions, and PNG
screenshots against predeclared `#20` / `#56` ceilings.
"""

from __future__ import annotations

import argparse
import ctypes
from ctypes import wintypes
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import threading
import time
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


def is_session_zero() -> bool:
    if os.name != "nt":
        return False
    sess = ctypes.c_uint32(0)
    if ctypes.windll.kernel32.ProcessIdToSessionId(os.getpid(), ctypes.byref(sess)):
        return sess.value == 0
    return False


def parse_kv(line: str) -> dict[str, str]:
    out: dict[str, str] = {}
    for tok in line.strip().split()[1:]:
        if "=" in tok:
            k, v = tok.split("=", 1)
            out[k] = v
    return out


def parse_adapter(text: str) -> dict[str, Any]:
    m = re.search(
        r"WIN_ADAPTER_DESC lane=exam_win desc=(.+?) vendor=(\d+) device=(\d+) flags=(\d+) warp=(true|false) dgen=(\d+) lgen=(\d+) scgen=(\d+) removed=(\d+)",
        text,
    )
    if not m:
        raise AssertionError("Missing WIN_ADAPTER_DESC lane=exam_win line")
    return {
        "description": m.group(1),
        "vendor_id": f"0x{int(m.group(2)):04x}",
        "device_id": f"0x{int(m.group(3)):04x}",
        "flags": int(m.group(4)),
        "is_warp": m.group(5) == "true",
        "device_gen": int(m.group(6)),
        "layer_gen": int(m.group(7)),
        "swapchain_gen": int(m.group(8)),
        "device_removed_count": int(m.group(9)),
    }


def dispatch_session1_ps(ps_path: Path, log_path: Path, done_path: Path, nvda_exe: str, timeout_s: float = 120.0) -> str:
    if log_path.exists():
        log_path.unlink()
    if done_path.exists():
        done_path.unlink()
    task_name = f"VeinWinExam56_{os.getpid()}_{int(time.time())}"
    created = False
    try:
        tr = f'powershell.exe -NoProfile -ExecutionPolicy Bypass -File "{ps_path}"'
        r_create = subprocess.run(
            ["schtasks", "/Create", "/TN", task_name, "/TR", tr, "/SC", "ONCE", "/ST", "00:00", "/IT", "/F"],
            capture_output=True,
            text=True,
        )
        if r_create.returncode != 0:
            raise RuntimeError(f"schtasks /Create failed: {r_create.stdout}\n{r_create.stderr}")
        created = True
        r_run = subprocess.run(["schtasks", "/Run", "/TN", task_name], capture_output=True, text=True)
        if r_run.returncode != 0:
            raise RuntimeError(f"schtasks /Run failed: {r_run.stdout}\n{r_run.stderr}")

        deadline = time.monotonic() + timeout_s
        while time.monotonic() < deadline:
            if done_path.exists():
                for _ in range(10):
                    try:
                        return log_path.read_text(encoding="utf-8-sig", errors="replace")
                    except PermissionError:
                        time.sleep(0.05)
                return log_path.read_text(encoding="utf-8-sig", errors="replace")
            time.sleep(0.25)
        partial = "<no log>"
        if log_path.exists():
            try:
                partial = log_path.read_text(encoding="utf-8-sig", errors="replace")
            except PermissionError:
                partial = "<log locked>"
        raise TimeoutError(f"Session 1 task {task_name} timed out after {timeout_s}s; partial log:\n{partial}")
    finally:
        if created:
            subprocess.run(["schtasks", "/Delete", "/TN", task_name, "/F"], capture_output=True, text=True)
        subprocess.run(
            ["powershell", "-NoProfile", "-Command",
             f"try {{ Start-Process -FilePath '{nvda_exe}' -ArgumentList '-q' -Wait -ErrorAction SilentlyContinue }} catch {{}}; "
             "Get-Process -Name 'nvda*','framework_exam_win*' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue"],
            capture_output=True,
            text=True,
        )


def main() -> int:
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    if hasattr(sys.stderr, "reconfigure"):
        sys.stderr.reconfigure(encoding="utf-8", errors="replace")
    ap = argparse.ArgumentParser(description="Probe native Windows #56 framework exam runner")
    ap.add_argument("binary", help="Path to compiled framework_exam_win.exe")
    ap.add_argument("--uia-client", required=True, help="Path to compiled win_exam_uia_client.exe")
    ap.add_argument("--nvda-exe", default=r"C:\Program Files\NVDA\nvda.exe", help="Path to nvda.exe")
    ap.add_argument("--out-dir", required=True, help="Evidence output directory")
    ap.add_argument("--json-out", default="", help="Optional JSON telemetry output path")
    args = ap.parse_args()

    exe = Path(args.binary).resolve()
    uia_exe = Path(args.uia_client).resolve()
    nvda_exe = Path(args.nvda_exe)
    out = Path(args.out_dir).resolve()
    out.mkdir(parents=True, exist_ok=True)

    if not exe.exists():
        print(f"ERROR: binary not found: {exe}", file=sys.stderr)
        return 2
    if not uia_exe.exists():
        print(f"ERROR: UIA client not found: {uia_exe}", file=sys.stderr)
        return 2
    if not nvda_exe.exists():
        print(f"ERROR: nvda.exe not found: {nvda_exe}", file=sys.stderr)
        return 2

    s1_log = out / "session1_exam56.log"
    s1_done = out / "session1_exam56.done"
    nvda_log = out / "nvda.log"
    shot_proof = out / "win_exam_proof.png"
    shot_nvda = out / "win_exam_nvda.png"
    py_runner = out / "run_exam56_s1.py"
    s1_ps = out / "session1_exam56.ps1"

    # Helper executed inside Session 1: samples WorkingSet/PrivateUsage while running proof, then NVDA live attach.
    py_runner_body = r'''
import ctypes
from ctypes import wintypes
import json
import os
from pathlib import Path
import subprocess
import sys
import time

PROCESS_QUERY_LIMITED_INFORMATION = 0x1000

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

k32 = ctypes.WinDLL("kernel32", use_last_error=True)
k32.OpenProcess.argtypes = [wintypes.DWORD, wintypes.BOOL, wintypes.DWORD]
k32.OpenProcess.restype = wintypes.HANDLE
k32.CloseHandle.argtypes = [wintypes.HANDLE]
k32.CloseHandle.restype = wintypes.BOOL
k32.K32GetProcessMemoryInfo.argtypes = [wintypes.HANDLE, ctypes.POINTER(PROCESS_MEMORY_COUNTERS_EX), wintypes.DWORD]
k32.K32GetProcessMemoryInfo.restype = wintypes.BOOL

def sample_mem(pid: int):
    h = k32.OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, False, pid)
    if not h:
        return None
    try:
        pmc = PROCESS_MEMORY_COUNTERS_EX()
        pmc.cb = ctypes.sizeof(PROCESS_MEMORY_COUNTERS_EX)
        if not k32.K32GetProcessMemoryInfo(h, ctypes.byref(pmc), pmc.cb):
            return None
        return int(pmc.PeakWorkingSetSize), int(pmc.PrivateUsage)
    finally:
        k32.CloseHandle(h)

mode = sys.argv[1]
exe = sys.argv[2]
if mode == "proof":
    mem_json = Path(sys.argv[3])
    t0 = time.monotonic_ns()
    p = subprocess.Popen([exe], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, bufsize=1)
    peak_ws = 0
    peak_priv = 0
    while p.poll() is None:
        m = sample_mem(p.pid)
        if m:
            peak_ws = max(peak_ws, m[0])
            peak_priv = max(peak_priv, m[1])
        time.sleep(0.02)
    m = sample_mem(p.pid)
    if m:
        peak_ws = max(peak_ws, m[0])
        peak_priv = max(peak_priv, m[1])
    out, err = p.communicate(timeout=10)
    wall_ns = time.monotonic_ns() - t0
    if out:
        print(out.rstrip(), flush=True)
    if err:
        print(err.rstrip(), file=sys.stderr, flush=True)
    mem_json.write_text(json.dumps({
        "peak_working_set_bytes": peak_ws,
        "peak_private_bytes": peak_priv,
        "wall_ns": wall_ns,
    }), encoding="utf-8")
    print(f"PROOF_MEM peak_ws={peak_ws} peak_priv={peak_priv} wall_ns={wall_ns}", flush=True)
    print(f"PROOF_EXIT={p.returncode}", flush=True)
    sys.exit(p.returncode or 0)
elif mode == "attach":
    uia_exe = sys.argv[3]
    env = dict(os.environ)
    env["VEIN_WIN_EXAM_MODE"] = "nvda"
    nat = subprocess.Popen([exe], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, env=env)
    pr = subprocess.run([uia_exe, "--attach-live"], capture_output=True, text=True, timeout=30)
    if pr.stdout.strip():
        print(pr.stdout.strip(), flush=True)
    if pr.stderr.strip():
        print(pr.stderr.strip(), file=sys.stderr, flush=True)
    print(f"UIA_OUTPROC_EXIT={pr.returncode}", flush=True)
    out, err = nat.communicate(timeout=30)
    if out.strip():
        print(out.strip(), flush=True)
    if err.strip():
        print(err.strip(), file=sys.stderr, flush=True)
    print(f"NVDA_NATIVE_EXIT={nat.returncode}", flush=True)
    sys.exit(0 if (pr.returncode == 0 and nat.returncode == 0) else 1)
'''
    py_runner.write_text(py_runner_body, encoding="utf-8")
    mem_json = out / "proof_mem.json"

    s1_ps_body = f"""$ErrorActionPreference = 'Continue'
$log = '{s1_log}'
$doneFile = '{s1_done}'
$nvdaLog = '{nvda_log}'
$nvdaExe = '{nvda_exe}'
$uiaExe = '{uia_exe}'
$examExe = '{exe}'
$pyRunner = '{py_runner}'
$memJson = '{mem_json}'
$shotProof = '{shot_proof}'
$shotNvda = '{shot_nvda}'
$utf8NoBom = New-Object System.Text.UTF8Encoding $false

function Write-SharedLog([string]$msg, [bool]$append) {{
    $mode = if ($append) {{ [System.IO.FileMode]::Append }} else {{ [System.IO.FileMode]::Create }}
    for ($attempt = 0; $attempt -lt 10; $attempt++) {{
        try {{
            $fs = [System.IO.File]::Open($log, $mode, [System.IO.FileAccess]::Write, [System.IO.FileShare]::ReadWrite)
            try {{
                $sw = New-Object System.IO.StreamWriter($fs, $utf8NoBom)
                try {{
                    $sw.WriteLine($msg)
                    $sw.Flush()
                }} finally {{
                    $sw.Dispose()
                }}
            }} finally {{
                $fs.Dispose()
            }}
            return
        }} catch [System.IO.IOException] {{
            if ($attempt -eq 9) {{ throw }}
            Start-Sleep -Milliseconds 20
        }}
    }}
}}
function Log([string]$msg) {{ Write-SharedLog $msg $true }}

if (Test-Path $doneFile) {{ Remove-Item -Force $doneFile }}
Write-SharedLog '=== SESSION1_EXAM56_START ===' $false

try {{
    Log '=== WIN_UIA_EXAM_CLIENT ==='
    & $uiaExe 2>&1 | ForEach-Object {{ Log $_.ToString() }}
    Log "UIA_CLIENT_EXIT=$LASTEXITCODE"

    Log '=== WIN_EXAM_NATIVE_PROOF ==='
    $env:VEIN_WIN_EXAM_MODE = 'proof'
    $env:VEIN_WIN_EXAM_SCREENSHOT = $shotProof
    $env:BLOOD_UI_FORCE_WARP = ''
    & python $pyRunner proof $examExe $memJson 2>&1 | ForEach-Object {{ Log $_.ToString() }}

    Log '=== NVDA_LIVE_SESSION1 ==='
    if (Test-Path $nvdaLog) {{ Remove-Item -Force $nvdaLog }}
    Start-Process -FilePath $nvdaExe -ArgumentList @('--minimal', '--log-level=10', "--log-file=$nvdaLog")
    $nvdaUp = $false
    for ($i = 0; $i -lt 40; $i++) {{
        Start-Sleep -Milliseconds 300
        if (Test-Path $nvdaLog) {{
            $nTxt = Get-Content $nvdaLog -Raw -ErrorAction SilentlyContinue
            if ($nTxt -and ($nTxt.Contains('postNvdaStartup') -or $nTxt.Contains('IUIAutomation'))) {{
                $nvdaUp = $true
                break
            }}
        }}
    }}
    Start-Sleep -Milliseconds 500
    Log "NVDA_LOG_STARTED=$nvdaUp"

    & $uiaExe '--check-clients' 2>&1 | ForEach-Object {{ Log $_.ToString() }}
    Log "NVDA_CLIENTS_EXIT=$LASTEXITCODE"

    $env:VEIN_WIN_EXAM_NVDA_SCREENSHOT = $shotNvda
    & python $pyRunner attach $examExe $uiaExe 2>&1 | ForEach-Object {{ Log $_.ToString() }}
    Log "NVDA_PAIR_EXIT=$LASTEXITCODE"
}} finally {{
    try {{
        Start-Process -FilePath $nvdaExe -ArgumentList '-q' -Wait -ErrorAction SilentlyContinue
    }} catch {{}}
    Start-Sleep -Milliseconds 600
    Get-Process -Name 'nvda*' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    Get-Process -Name 'framework_exam_win*' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    Log '=== SESSION1_DONE ==='
    [System.IO.File]::WriteAllText($doneFile, 'DONE', $utf8NoBom)
}}
"""
    s1_ps.write_text(s1_ps_body, encoding="utf-8", newline="\n")

    if is_session_zero():
        print("Detected Session 0; dispatching Session 1 #56 Windows exam via temporary schtasks /IT...", flush=True)
        full_log = dispatch_session1_ps(s1_ps, s1_log, s1_done, str(nvda_exe), timeout_s=120.0)
    else:
        subprocess.run(["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(s1_ps)], check=False)
        full_log = s1_log.read_text(encoding="utf-8-sig", errors="replace")

    print("=== Session 1 Log ===", flush=True)
    print(full_log, flush=True)

    for req in (
        "UIA_CLIENT_EXIT=0",
        "WIN_UIA_EXAM_OK",
        "PROOF_EXIT=0",
        "NVDA_LOG_STARTED=True",
        "UIA_CLIENTS_LISTENING=1",
        "UIA_OUTPROC_EXIT=0",
        "NVDA_NATIVE_EXIT=0",
        "NVDA_PAIR_EXIT=0",
        "WIN_EXAM_NVDA_DONE",
    ):
        if req not in full_log:
            raise AssertionError(f"Session 1 verification missing required marker: {req}")

    proof_sec = full_log.split("=== WIN_EXAM_NATIVE_PROOF ===")[1].split("=== NVDA_LIVE_SESSION1 ===")[0]
    required_markers = [
        "WIN_ADAPTER_DESC lane=exam_win ",
        "COLD_1 ",
        "NEGATIVES_2 ",
        "RESPONSIVE_3 ",
        "LIST_4 ",
        "PORTALS_5 ",
        "IME_A11Y_6 ",
        "ENV_RECOVER_7 ",
        "IDLE_8 ",
        "METRICS ",
        "FRAMEWORK_EXAM_WIN_OK",
    ]
    pos = 0
    for marker in required_markers:
        pos = proof_sec.find(marker, pos)
        if pos < 0:
            raise AssertionError(f"Missing or out-of-order #56 marker: {marker}")
        pos += len(marker)

    adapter = parse_adapter(proof_sec)
    if adapter["is_warp"] or (adapter["flags"] & 2) != 0:
        raise AssertionError(f"Expected physical hardware D3D12 adapter, got software/WARP: {adapter}")

    stages: dict[str, dict[str, str]] = {}
    for ln in proof_sec.splitlines():
        tag = ln.split(" ", 1)[0] if ln else ""
        if tag in {
            "COLD_1", "NEGATIVES_2", "RESPONSIVE_3", "LIST_4",
            "PORTALS_5", "IME_A11Y_6", "ENV_RECOVER_7", "IDLE_8", "METRICS", "PROOF_MEM",
        }:
            stages[tag] = parse_kv(ln)

    pts = [int(x) for x in re.findall(r"presented_ns=(\d+)", proof_sec)]
    if len(pts) < 7 or any(t <= 0 for t in pts) or not all(pts[i] < pts[i + 1] for i in range(len(pts) - 1)):
        raise AssertionError(f"Non-monotonic or missing #27 presented_ns timestamps: {pts}")

    neg = stages["NEGATIVES_2"]
    for key in ("unconfirmed_rejected", "foreign_rejected", "dropped_rejected", "cyclic_rejected", "stale_rejected"):
        if neg.get(key) != "1":
            raise AssertionError(f"Negative control {key} did not trigger: {neg}")

    if stages["RESPONSIVE_3"].get("retired_rejected") != "1":
        raise AssertionError(f"Retired branch negative control failed: {stages['RESPONSIVE_3']}")
    if stages["IME_A11Y_6"].get("stale_edit_rejected") != "1" or stages["IME_A11Y_6"].get("stale_sem_rejected") != "1":
        raise AssertionError(f"Stale edit/semantic negative control failed: {stages['IME_A11Y_6']}")

    metrics = stages["METRICS"]
    cold_ns = int(stages["COLD_1"]["cold_ns"])
    input_p50_ns = int(metrics["input_p50_ns"])
    input_p95_ns = int(metrics["input_p95_ns"])
    peak_realized = int(metrics["peak_realized"])
    peak_hits = int(metrics["peak_hits"])
    peak_quads = int(metrics["peak_quads"])
    peak_runs = int(metrics["peak_runs"])
    leaked_leases = int(stages["ENV_RECOVER_7"]["leaked_leases"])
    leaked_gpu = int(stages["ENV_RECOVER_7"]["leaked_gpu"])
    idle_ticks = int(stages["IDLE_8"]["idle_ticks"])
    idle_submits = int(stages["IDLE_8"]["idle_submits_delta"])
    idle_encodes = int(stages["IDLE_8"]["idle_encodes_delta"])

    assert int(stages["LIST_4"]["count"]) == 100000
    assert peak_realized <= CEILINGS["max_realized_rows"]
    assert peak_hits <= CEILINGS["max_hits"]
    assert peak_quads <= CEILINGS["max_quads"]
    assert peak_runs <= CEILINGS["max_runs"]
    assert leaked_leases == 0 and leaked_gpu == 0
    assert idle_ticks == 60 and idle_submits == 0 and idle_encodes == 0

    mem_info = json.loads(mem_json.read_text(encoding="utf-8"))
    peak_ws_bytes = int(mem_info["peak_working_set_bytes"])
    peak_priv_bytes = int(mem_info["peak_private_bytes"])
    peak_rss_mib = peak_ws_bytes / (1024.0 * 1024.0)
    cold_ms = cold_ns / 1e6
    input_p95_ms = input_p95_ns / 1e6
    assert 0.0 < cold_ms <= CEILINGS["cold_p95_ms"]
    assert 0.0 < input_p95_ms <= CEILINGS["input_p95_ms"]
    assert 0.0 < peak_rss_mib <= CEILINGS["max_rss_mib"]

    for shot in (shot_proof, shot_nvda):
        if not shot.exists() or shot.read_bytes()[:8] != b"\x89PNG\r\n\x1a\n":
            raise AssertionError(f"Missing or invalid PNG screenshot: {shot}")

    if not nvda_log.exists():
        raise AssertionError(f"Missing NVDA log at {nvda_log}")

    summary = {
        "platform": "windows-x86_64-d3d12",
        "adapter": adapter,
        "ceilings": CEILINGS,
        "measurements": {
            "cold_ms": round(cold_ms, 3),
            "input_p50_ms": round(input_p50_ns / 1e6, 3),
            "input_p95_ms": round(input_p95_ms, 3),
            "peak_working_set_bytes": peak_ws_bytes,
            "peak_working_set_mib": round(peak_rss_mib, 2),
            "peak_private_bytes": peak_priv_bytes,
            "peak_private_mib": round(peak_priv_bytes / (1024.0 * 1024.0), 2),
            "peak_realized": peak_realized,
            "peak_hits": peak_hits,
            "peak_quads": peak_quads,
            "peak_runs": peak_runs,
            "leaked_leases": leaked_leases,
            "leaked_gpu": leaked_gpu,
            "presented_ns": pts,
            "wall_ms": round(int(mem_info["wall_ns"]) / 1e6, 2),
        },
        "stages": stages,
        "nvda_live": {
            "uia_clients_listening": True,
            "outproc_uia_attach": True,
            "nvda_log_bytes": nvda_log.stat().st_size,
        },
    }

    if args.json_out:
        with open(args.json_out, "w", encoding="utf-8", newline="\n") as jf:
            jf.write(json.dumps(summary, indent=2) + "\n")

    print("\n=== #56 NATIVE WINDOWS D3D12 PROBE SUMMARY ===", flush=True)
    print(f"D3D12 Adapter          : {adapter['description']} ({adapter['vendor_id']}:{adapter['device_id']})", flush=True)
    print(f"Cold Start             : {cold_ms:.2f} ms (ceiling <= {CEILINGS['cold_p95_ms']:.1f} ms)", flush=True)
    print(f"Input-to-Visible p95   : {input_p95_ms:.2f} ms (ceiling <= {CEILINGS['input_p95_ms']:.1f} ms)", flush=True)
    print(f"Peak Realized / Bounds : rows={peak_realized}/32 hits={peak_hits}/128 quads={peak_quads}/512 runs={peak_runs}/128", flush=True)
    print(f"Peak WorkingSet (RSS)  : {peak_rss_mib:.2f} MiB (Private={peak_priv_bytes / (1024*1024):.2f} MiB, ceiling <= {CEILINGS['max_rss_mib']:.1f} MiB)", flush=True)
    print(f"#27 Receipts           : {len(pts)} strictly monotonic presented_ns > 0", flush=True)
    print("COM UIA + NVDA Live    : PASS (UIA_CLIENTS_LISTENING=1, UIA_OUTPROC_EXAM, WIN_UIA_EXAM_OK)", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
