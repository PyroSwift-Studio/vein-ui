#!/usr/bin/env python3
"""Windows host E1 verification probe (#3, #12 Win, #17 Win).

Verifies headless D3D12 + Session 1 live Win32/DirectComposition execution across
both physical AMD Radeon RX 6900 XT and WARP (BLOOD_UI_FORCE_WARP=1), logging
IDXGIAdapter1::GetDesc1 metadata for both adapters and managing temporary
one-shot `schtasks /IT` Session 1 dispatch with guaranteed `schtasks /Delete /F`
cleanup in `finally`.
"""
from __future__ import annotations

import argparse
import ctypes
import os
from pathlib import Path
import re
import subprocess
import sys
import time


def is_session_zero() -> bool:
    if os.name != "nt":
        return False
    pid = os.getpid()
    sess = ctypes.c_uint32(0)
    if ctypes.windll.kernel32.ProcessIdToSessionId(pid, ctypes.byref(sess)):
        return sess.value == 0
    return False


def run_checked(cmd: list[str], env: dict[str, str] | None = None, cwd: str | None = None) -> str:
    p = subprocess.run(cmd, env=env, cwd=cwd, capture_output=True, text=True)
    if p.returncode != 0:
        raise RuntimeError(f"command failed ({p.returncode}): {' '.join(cmd)}\nSTDOUT:\n{p.stdout}\nSTDERR:\n{p.stderr}")
    return p.stdout


def dispatch_session1_batch(bat_path: Path, log_path: Path, sentinel: str, timeout_s: float = 45.0) -> str:
    if log_path.exists():
        log_path.unlink()
    task_name = f"VeinWinHost_{os.getpid()}_{int(time.time())}"
    created = False
    try:
        r_create = subprocess.run(
            ["schtasks", "/Create", "/TN", task_name, "/TR", str(bat_path), "/SC", "ONCE", "/ST", "00:00", "/IT", "/F"],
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
            if log_path.exists():
                txt = log_path.read_text(encoding="utf-8", errors="replace")
                if sentinel in txt:
                    return txt
            time.sleep(0.25)
        partial = log_path.read_text(encoding="utf-8", errors="replace") if log_path.exists() else "<no log>"
        raise TimeoutError(f"Session 1 batch {task_name} timed out after {timeout_s}s; partial log:\n{partial}")
    finally:
        if created:
            subprocess.run(["schtasks", "/Delete", "/TN", task_name, "/F"], capture_output=True, text=True)


def verify_native_log(label: str, log: str, expected_warp: bool) -> dict[str, object]:
    markers = [
        "WIN_ADAPTER_DESC mode=windowed ",
        "PRESENTED_1 ",
        "RESIZED_2 ",
        "INPUT_PARITY_3 ",
        "RECOVERY_4 ",
        "WIN_HOST_NATIVE_OK",
    ]
    pos = 0
    for m in markers:
        pos = log.find(m, pos)
        if pos < 0:
            raise SystemExit(f"[{label}] missing or out-of-order marker {m!r} in:\n{log}")
        pos += len(m)

    m_ad = re.search(
        r"WIN_ADAPTER_DESC mode=windowed desc=(.+?) vendor=(\d+) device=(\d+) flags=(\d+) warp=(true|false)",
        log,
    )
    if not m_ad:
        raise SystemExit(f"[{label}] missing WIN_ADAPTER_DESC line")
    desc, vid, did, flags, warp_s = m_ad.group(1), int(m_ad.group(2)), int(m_ad.group(3)), int(m_ad.group(4)), m_ad.group(5)
    got_warp = warp_s == "true"
    if got_warp != expected_warp:
        raise SystemExit(f"[{label}] expected warp={expected_warp}, got warp={got_warp} (desc={desc!r})")
    if not expected_warp and (flags & 2) != 0:
        raise SystemExit(f"[{label}] expected hardware adapter, got software flags={flags} (desc={desc!r})")
    if expected_warp and vid != 0x1414:
        raise SystemExit(f"[{label}] expected Microsoft WARP VendorId=0x1414, got 0x{vid:04x}")

    t1 = int(re.search(r"PRESENTED_1 .*presented_ns=(\d+)", log).group(1))
    t2 = int(re.search(r"RESIZED_2 .*presented_ns=(\d+)", log).group(1))
    t3 = int(re.search(r"INPUT_PARITY_3 .*presented_ns=(\d+)", log).group(1))
    t4 = int(re.search(r"RECOVERY_4 .*pt4=(\d+) pt5=(\d+)", log).group(1))
    t5 = int(re.search(r"RECOVERY_4 .*pt4=(\d+) pt5=(\d+)", log).group(2))
    times = [t1, t2, t3, t4, t5]
    if any(t <= 0 for t in times) or not (times[0] < times[1] < times[2] < times[3] < times[4]):
        raise SystemExit(f"[{label}] non-monotonic presented_ns sequence: {times}")

    pw1 = int(re.search(r"PRESENTED_1 .*pixel_w=(\d+)", log).group(1))
    pw2 = int(re.search(r"RESIZED_2 .*pixel_w=(\d+)", log).group(1))
    if pw2 <= pw1:
        raise SystemExit(f"[{label}] expected pixel_w growth on resize: {pw1} -> {pw2}")

    m_rec = re.search(r"RECOVERY_4 .*alloc=(\d+) reclaimed=(\d+) gpu_up=(\d+) gpu_rel=(\d+) warm_alloc=(\d+)", log)
    alloc, recl, g_up, g_rel, warm = (int(m_rec.group(i)) for i in range(1, 6))
    if alloc != recl or g_up != g_rel or warm != 0:
        raise SystemExit(f"[{label}] resource leak or warm alloc: alloc={alloc} recl={recl} gpu_up={g_up} gpu_rel={g_rel} warm={warm}")

    return {
        "label": label,
        "description": desc,
        "vendor_id": f"0x{vid:04x}",
        "device_id": f"0x{did:04x}",
        "flags": flags,
        "is_warp": got_warp,
        "presented_ns": times,
        "pixel_w": f"{pw1}->{pw2}",
        "alloc": alloc,
        "gpu_uploads": g_up,
    }


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--out-dir", required=True)
    ap.add_argument("--smoke-win", required=True)
    ap.add_argument("--smoke-uia", required=True)
    ap.add_argument("--smoke-shell", required=True)
    ap.add_argument("--native-exe", required=True)
    args = ap.parse_args()

    out = Path(args.out_dir)
    out.mkdir(parents=True, exist_ok=True)

    # 1. Headless C smoke binaries
    uia_out = run_checked([args.smoke_uia], cwd=str(out))
    (out / "smoke_uia_win.txt").write_text(uia_out, encoding="utf-8")
    print(uia_out.strip())

    sw_out = run_checked([args.smoke_win, "--headless-render", str(out / "smoke_win.png"), "--both", "--debug", "--frames", "60"], cwd=str(out))
    (out / "smoke_win.txt").write_text(sw_out, encoding="utf-8")
    print(sw_out.strip())

    # 2. Headless Vein consumer (HW + WARP)
    for tag, warp in [("headless_hw", False), ("headless_warp", True)]:
        env = dict(os.environ)
        env["VEIN_WIN_HEADLESS"] = "1"
        if warp:
            env["BLOOD_UI_FORCE_WARP"] = "1"
        else:
            env.pop("BLOOD_UI_FORCE_WARP", None)
        h_out = run_checked([args.native_exe], env=env, cwd=str(out))
        (out / f"{tag}.txt").write_text(h_out, encoding="utf-8")
        if "WIN_HEADLESS_OK" not in h_out:
            raise SystemExit(f"[{tag}] missing WIN_HEADLESS_OK:\n{h_out}")
        print(f"[{tag}] {h_out.strip()}")

    # 3. Interactive Session 1 Win32/DComp tests (smoke_shell_win + vein_win_host_native on HW & WARP)
    s1_log = out / "session1_probe.log"
    s1_bat = out / "session1_probe.cmd"
    shot_hw = out / "vein_win_hw.png"
    shot_warp = out / "vein_win_warp.png"

    bat_body = f"""@echo off
setlocal
echo === SMOKE_SHELL_HW === > "{s1_log}"
"{args.smoke_shell}" >> "{s1_log}" 2>&1
echo SMOKE_SHELL_HW_EXIT=%errorlevel% >> "{s1_log}"

echo === VEIN_NATIVE_HW === >> "{s1_log}"
set "VEIN_WIN_SCREENSHOT={shot_hw}"
set "BLOOD_UI_FORCE_WARP="
"{args.native_exe}" >> "{s1_log}" 2>&1
echo VEIN_NATIVE_HW_EXIT=%errorlevel% >> "{s1_log}"

echo === SMOKE_SHELL_WARP === >> "{s1_log}"
set "BLOOD_UI_FORCE_WARP=1"
"{args.smoke_shell}" >> "{s1_log}" 2>&1
echo SMOKE_SHELL_WARP_EXIT=%errorlevel% >> "{s1_log}"

echo === VEIN_NATIVE_WARP === >> "{s1_log}"
set "VEIN_WIN_SCREENSHOT={shot_warp}"
"{args.native_exe}" >> "{s1_log}" 2>&1
echo VEIN_NATIVE_WARP_EXIT=%errorlevel% >> "{s1_log}"
echo === SESSION1_DONE === >> "{s1_log}"
"""
    s1_bat.write_text(bat_body, encoding="utf-8")

    if is_session_zero():
        print("Detected Session 0; dispatching interactive Session 1 checks via temporary schtasks /IT...")
        full_log = dispatch_session1_batch(s1_bat, s1_log, "=== SESSION1_DONE ===", timeout_s=60.0)
    else:
        run_checked(["cmd.exe", "/c", str(s1_bat)], cwd=str(out))
        full_log = s1_log.read_text(encoding="utf-8", errors="replace")

    print("=== Session 1 Log ===")
    print(full_log)

    for key in ["SMOKE_SHELL_HW_EXIT=0", "VEIN_NATIVE_HW_EXIT=0", "SMOKE_SHELL_WARP_EXIT=0", "VEIN_NATIVE_WARP_EXIT=0"]:
        if key not in full_log:
            raise SystemExit(f"Session 1 check failed: missing {key}")

    if "smoke_shell_win[win32_dcomp]:" not in full_log or "handles_delta=0 d3d12_errs=0 -> ok" not in full_log:
        raise SystemExit("smoke_shell_win[win32_dcomp] did not report handles_delta=0 d3d12_errs=0 -> ok")

    hw_sec = full_log.split("=== VEIN_NATIVE_HW ===")[1].split("VEIN_NATIVE_HW_EXIT=")[0]
    warp_sec = full_log.split("=== VEIN_NATIVE_WARP ===")[1].split("VEIN_NATIVE_WARP_EXIT=")[0]
    hw_info = verify_native_log("HW", hw_sec, expected_warp=False)
    warp_info = verify_native_log("WARP", warp_sec, expected_warp=True)

    for p in [shot_hw, shot_warp]:
        if not p.exists() or p.read_bytes()[:8] != b"\x89PNG\r\n\x1a\n":
            raise SystemExit(f"Missing or invalid PNG screenshot: {p}")

    print("VERIFIED HW Adapter:", hw_info)
    print("VERIFIED WARP Adapter:", warp_info)
    return 0


if __name__ == "__main__":
    sys.exit(main())
