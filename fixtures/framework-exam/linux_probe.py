#!/usr/bin/env python3
"""
Bounded Linux #56 Native Responsive Framework Exam Probe.

Runs the compiled `vein_framework_exam_linux` binary across isolated lanes:
  1. Headless (`UI_WINDOW_HEADLESS_DAEMON` / `SurfaceMode.Headless`)
  2. Isolated Wayland (`weston --backend=headless-backend.so`, `DISPLAY=` unset)
  3. Isolated X11 (`Xvfb`, `WAYLAND_DISPLAY=` unset)
  4. Live IME (`fcitx5` + `ibus`) and AT-SPI2/`orca` under `dbus-run-session` on
     both isolated `weston` and `Xvfb`, driving the actual `#56` exam board.

Explicitly classifies Mesa `llvmpipe` (`type=3 CPU`, `vendor_id=0x10005`) as
`VulkanLavapipe` (software Vulkan) and keeps bare-metal physical Linux
`VulkanHardware` `BLOCKED`.
"""

from __future__ import annotations

import argparse
import atexit
import json
import os
import re
import shutil
import signal
import socket
import subprocess
import sys
import tempfile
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

_ACTIVE_PROCS: list[subprocess.Popen[Any]] = []


def _cleanup_all_procs() -> None:
    for p in reversed(_ACTIVE_PROCS):
        if p and p.poll() is None:
            try:
                os.killpg(os.getpgid(p.pid), signal.SIGTERM)
            except Exception:
                try:
                    p.terminate()
                except Exception:
                    pass
    time.sleep(0.2)
    for p in reversed(_ACTIVE_PROCS):
        if p and p.poll() is None:
            try:
                os.killpg(os.getpgid(p.pid), signal.SIGKILL)
            except Exception:
                try:
                    p.kill()
                except Exception:
                    pass
    _ACTIVE_PROCS.clear()


atexit.register(_cleanup_all_procs)


def clean_isolated_env(rt_dir: str, home_dir: str | None = None) -> dict[str, str]:
    env = os.environ.copy()
    for k in (
        "DISPLAY",
        "WAYLAND_DISPLAY",
        "WAYLAND_SOCKET",
        "DBUS_SESSION_BUS_ADDRESS",
        "AT_SPI_BUS_ADDRESS",
        "IBUS_ADDRESS",
    ):
        env.pop(k, None)
    env["XDG_RUNTIME_DIR"] = rt_dir
    env["LD_LIBRARY_PATH"] = "/usr/local/lib"
    os.makedirs(rt_dir, mode=0o700, exist_ok=True)
    if home_dir is not None:
        env["HOME"] = home_dir
        env["XDG_CONFIG_HOME"] = os.path.join(home_dir, ".config")
        env["XDG_CACHE_HOME"] = os.path.join(home_dir, ".cache")
        env["XDG_DATA_HOME"] = os.path.join(home_dir, ".local/share")
        for d in (home_dir, env["XDG_CONFIG_HOME"], env["XDG_CACHE_HOME"], env["XDG_DATA_HOME"]):
            os.makedirs(d, mode=0o700, exist_ok=True)
    return env


def kill_procs(procs: list[subprocess.Popen[Any]]) -> None:
    for p in reversed(procs):
        if p and p.poll() is None:
            try:
                os.killpg(os.getpgid(p.pid), signal.SIGTERM)
            except Exception:
                try:
                    p.terminate()
                except Exception:
                    pass
        if p in _ACTIVE_PROCS:
            _ACTIVE_PROCS.remove(p)
    time.sleep(0.25)
    for p in reversed(procs):
        if p and p.poll() is None:
            try:
                os.killpg(os.getpgid(p.pid), signal.SIGKILL)
            except Exception:
                try:
                    p.kill()
                except Exception:
                    pass


def start_dbus(env: dict[str, str], procs: list[subprocess.Popen[Any]]) -> str:
    p = subprocess.Popen(
        ["dbus-daemon", "--session", "--nofork", "--print-address=1"],
        env=env,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        start_new_session=True,
    )
    procs.append(p)
    _ACTIVE_PROCS.append(p)
    assert p.stdout is not None
    addr = p.stdout.readline().strip()
    assert addr.startswith("unix:"), f"bad dbus addr: {addr!r}"
    env["DBUS_SESSION_BUS_ADDRESS"] = addr
    return addr


def start_weston(env: dict[str, str], rt_dir: str, sock_name: str, procs: list[subprocess.Popen[Any]]) -> subprocess.Popen[Any]:
    log_path = os.path.join(rt_dir, "weston.log")
    log_f = open(log_path, "w", encoding="utf-8")
    p = subprocess.Popen(
        [
            "weston",
            "--backend=headless-backend.so",
            f"--socket={sock_name}",
            "--width=1280",
            "--height=800",
            "--idle-time=0",
        ],
        env=env,
        stdout=log_f,
        stderr=subprocess.STDOUT,
        start_new_session=True,
    )
    procs.append(p)
    _ACTIVE_PROCS.append(p)
    sock_path = os.path.join(rt_dir, sock_name)
    deadline = time.monotonic() + 10.0
    while time.monotonic() < deadline:
        if p.poll() is not None:
            raise RuntimeError(f"weston exited early ({p.returncode}):\n{Path(log_path).read_text()}")
        if os.path.exists(sock_path):
            env["WAYLAND_DISPLAY"] = sock_name
            return p
        time.sleep(0.05)
    raise RuntimeError(f"weston socket {sock_path} timeout")


def pick_free_x11_display() -> int:
    for d in range(60, 125):
        if Path(f"/tmp/.X11-unix/X{d}").exists() or Path(f"/tmp/.X{d}-lock").exists():
            continue
        with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
            if s.connect_ex(("127.0.0.1", 6000 + d)) != 0:
                return d
    raise RuntimeError("no free Xvfb display slot in :60..:124")


def x11_unix_socket_usable() -> bool:
    p = Path("/tmp/.X11-unix")
    if not p.exists() or not os.access(p, os.W_OK):
        return False
    return (p.stat().st_mode & 0o1000) != 0


def start_xvfb(env: dict[str, str], rt_dir: str, procs: list[subprocess.Popen[Any]]) -> subprocess.Popen[Any]:
    dnum = pick_free_x11_display()
    disp = f":{dnum}"
    log_path = os.path.join(rt_dir, f"xvfb_{dnum}.log")
    log_f = open(log_path, "w", encoding="utf-8")
    use_unix = x11_unix_socket_usable()
    if use_unix:
        cmd = ["Xvfb", disp, "-screen", "0", "1280x800x24", "-ac", "-noreset", "-nolisten", "tcp"]
        client_disp = disp
    else:
        cmd = ["Xvfb", disp, "-screen", "0", "1280x800x24", "-ac", "-noreset", "-nolisten", "local", "-listen", "tcp"]
        client_disp = f"127.0.0.1{disp}"

    p = subprocess.Popen(cmd, env=env, stdout=log_f, stderr=subprocess.STDOUT, start_new_session=True)
    procs.append(p)
    _ACTIVE_PROCS.append(p)
    deadline = time.monotonic() + 10.0
    sock_path = Path(f"/tmp/.X11-unix/X{dnum}")
    while time.monotonic() < deadline:
        if p.poll() is not None:
            raise RuntimeError(f"Xvfb exited early ({p.returncode}):\n{Path(log_path).read_text()}")
        if use_unix:
            if sock_path.exists():
                env["DISPLAY"] = client_disp
                return p
        else:
            with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
                if s.connect_ex(("127.0.0.1", 6000 + dnum)) == 0:
                    env["DISPLAY"] = client_disp
                    return p
        time.sleep(0.05)
    raise RuntimeError(f"Xvfb listener for {client_disp} timeout")


def wait_dbus_name(env: dict[str, str], name: str, timeout_s: float = 8.0) -> None:
    deadline = time.monotonic() + timeout_s
    while time.monotonic() < deadline:
        try:
            r = subprocess.run(
                [
                    "dbus-send",
                    "--session",
                    "--dest=org.freedesktop.DBus",
                    "--type=method_call",
                    "--print-reply",
                    "/org/freedesktop/DBus",
                    "org.freedesktop.DBus.NameHasOwner",
                    f"string:{name}",
                ],
                env=env,
                capture_output=True,
                text=True,
                timeout=2.0,
            )
            if "boolean true" in r.stdout:
                return
        except Exception:
            pass
        time.sleep(0.1)
    raise RuntimeError(f"DBus name {name} not acquired within {timeout_s}s")


def parse_kv(line: str) -> dict[str, str]:
    out: dict[str, str] = {}
    for tok in line.strip().split()[1:]:
        if "=" in tok:
            k, v = tok.split("=", 1)
            out[k] = v
    return out


def verify_exam_lane(binary: Path, lane: str, out_dir: Path) -> dict[str, Any]:
    iso = tempfile.mkdtemp(prefix=f"vn-f4-{lane[:3]}-")
    env = clean_isolated_env(os.path.join(iso, "rt"), os.path.join(iso, "hm"))
    procs: list[subprocess.Popen[Any]] = []
    try:
        if lane in ("wayland", "x11"):
            start_dbus(env, procs)
            if lane == "wayland":
                start_weston(env, env["XDG_RUNTIME_DIR"], f"wl-f4-{os.getpid()}", procs)
            else:
                start_xvfb(env, env["XDG_RUNTIME_DIR"], procs)
            atspi = subprocess.Popen(
                ["/usr/libexec/at-spi-bus-launcher", "--launch-immediately", "--a11y=1"],
                env=env,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                start_new_session=True,
            )
            procs.append(atspi)
            _ACTIVE_PROCS.append(atspi)
            wait_dbus_name(env, "org.a11y.Bus", 8.0)

        env["VEIN_EXAM_MODE"] = "exam"
        env["VEIN_LINUX_EXAM_LANE"] = lane

        out_file = out_dir / f"exam_{lane}_stdout.txt"
        err_file = out_dir / f"exam_{lane}_stderr.txt"
        t0 = time.monotonic_ns()
        with out_file.open("w", encoding="utf-8") as fout, err_file.open("w", encoding="utf-8") as ferr:
            proc = subprocess.Popen([str(binary)], env=env, stdout=fout, stderr=ferr)
            deadline = time.monotonic() + 60.0
            status = 0
            rusage = None
            while True:
                pid, st, ru = os.wait4(proc.pid, os.WNOHANG)
                if pid == proc.pid:
                    status = st
                    rusage = ru
                    break
                if time.monotonic() >= deadline:
                    proc.kill()
                    _, status, rusage = os.wait4(proc.pid, 0)
                    raise TimeoutError(f"[{lane}] exam timed out after 60s")
                time.sleep(0.02)
        wall_ns = time.monotonic_ns() - t0
        rc = os.waitstatus_to_exitcode(status)
        assert rusage is not None
        rss_bytes = int(rusage.ru_maxrss) * 1024
        stdout_txt = out_file.read_text(encoding="utf-8")
        stderr_txt = err_file.read_text(encoding="utf-8")

        log_path = out_dir / f"exam_{lane}.txt"
        log_path.write_text(stdout_txt + ("\n--- STDERR ---\n" + stderr_txt if stderr_txt else ""), encoding="utf-8")
        if rc != 0:
            raise AssertionError(f"[{lane}] exam exited {rc}:\n{log_path.read_text()}")

        lines = stdout_txt.splitlines()
        for ln in lines:
            print(f"[{lane}] {ln}")

        required_markers = [
            "ADAPTER_INFO ",
            "COLD_1 ",
            "NEGATIVES_2 ",
            "RESPONSIVE_3 ",
            "LIST_4 ",
            "PORTALS_5 ",
            "IME_A11Y_6 ",
            "ENV_RECOVER_7 ",
            "IDLE_8 ",
            "METRICS ",
            "FRAMEWORK_EXAM_LINUX_OK",
        ]
        pos = 0
        for m in required_markers:
            idx = stdout_txt.find(m, pos)
            if idx < 0:
                raise AssertionError(f"[{lane}] missing or out-of-order marker: {m}")
            pos = idx + len(m)

        stages: dict[str, dict[str, str]] = {}
        adapter_line = ""
        for ln in lines:
            tag = ln.split(" ", 1)[0] if ln else ""
            if tag == "ADAPTER_INFO":
                adapter_line = ln
            if tag in {
                "ADAPTER_INFO",
                "COLD_1",
                "NEGATIVES_2",
                "RESPONSIVE_3",
                "LIST_4",
                "PORTALS_5",
                "IME_A11Y_6",
                "ENV_RECOVER_7",
                "IDLE_8",
                "METRICS",
            }:
                stages[tag] = parse_kv(ln)

        ad = stages["ADAPTER_INFO"]
        if ad.get("lane") != lane or ad.get("classification") != "SoftwareLavapipe":
            raise AssertionError(f"[{lane}] unexpected adapter classification: {adapter_line}")
        if int(ad.get("adapter_type", "0")) != 3 or int(ad.get("vendor_id", "0")) != 0x10005:
            raise AssertionError(f"[{lane}] expected CPU llvmpipe (type=3, vendor=0x10005): {adapter_line}")
        if "llvmpipe" not in adapter_line.lower():
            raise AssertionError(f"[{lane}] expected Mesa llvmpipe adapter name: {adapter_line}")
        if ad.get("vulkan_hardware") != "BLOCKED":
            raise AssertionError(f"[{lane}] expected vulkan_hardware=BLOCKED: {adapter_line}")

        pts = [int(x) for x in re.findall(r"presented_ns=(\d+)", stdout_txt)]
        if len(pts) < 7 or any(t <= 0 for t in pts) or not all(pts[i] < pts[i + 1] for i in range(len(pts) - 1)):
            raise AssertionError(f"[{lane}] non-monotonic or missing presented_ns: {pts}")

        neg = stages["NEGATIVES_2"]
        for key in ("unconfirmed_rejected", "foreign_rejected", "dropped_rejected", "cyclic_rejected", "stale_rejected"):
            if neg.get(key) != "1":
                raise AssertionError(f"[{lane}] negative control {key} failed: {neg}")

        if stages["RESPONSIVE_3"].get("retired_rejected") != "1":
            raise AssertionError(f"[{lane}] retired branch rejection failed: {stages['RESPONSIVE_3']}")
        if stages["IME_A11Y_6"].get("stale_edit_rejected") != "1" or stages["IME_A11Y_6"].get("stale_sem_rejected") != "1":
            raise AssertionError(f"[{lane}] stale edit/sem rejection failed: {stages['IME_A11Y_6']}")
        if lane in ("wayland", "x11"):
            if stages["IME_A11Y_6"].get("clipboard_ok") != "1":
                raise AssertionError(f"[{lane}] expected live compositor clipboard roundtrip: {stages['IME_A11Y_6']}")
            if stages["IME_A11Y_6"].get("announced") != "1" or int(stages["IME_A11Y_6"].get("a11y_syncs", "0")) < 2:
                raise AssertionError(f"[{lane}] expected live AT-SPI2 syncs & announce: {stages['IME_A11Y_6']}")
        else:
            if stages["IME_A11Y_6"].get("clipboard_ok") != "0" or stages["IME_A11Y_6"].get("announced") != "0":
                raise AssertionError(f"[{lane}] expected headless fail-closed clipboard/a11y: {stages['IME_A11Y_6']}")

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
        assert 0 < peak_realized <= CEILINGS["max_realized_rows"]
        assert 0 < peak_hits <= CEILINGS["max_hits"]
        assert 0 < peak_quads <= CEILINGS["max_quads"]
        assert 0 < peak_runs <= CEILINGS["max_runs"]
        assert leaked_leases == 0
        assert idle_ticks == 60 and idle_submits == 0 and idle_encodes == 0

        cold_ms = cold_ns / 1e6
        input_p95_ms = input_p95_ns / 1e6
        peak_rss_mib = rss_bytes / (1024.0 * 1024.0)
        assert 0.0 < cold_ms <= CEILINGS["cold_p95_ms"], f"[{lane}] cold_ms={cold_ms}"
        assert 0.0 < input_p95_ms <= CEILINGS["input_p95_ms"], f"[{lane}] input_p95_ms={input_p95_ms}"
        assert 0.0 < peak_rss_mib <= CEILINGS["max_rss_mib"], f"[{lane}] peak_rss_mib={peak_rss_mib}"

        return {
            "lane": lane,
            "backend": ad.get("backend"),
            "software_driver": "VulkanLavapipe",
            "adapter_name": adapter_line.split("name=", 1)[1].split(" vulkan_hardware=", 1)[0],
            "cold_ms": round(cold_ms, 3),
            "input_p50_ms": round(input_p50_ns / 1e6, 3),
            "input_p95_ms": round(input_p95_ms, 3),
            "peak_realized": peak_realized,
            "peak_hits": peak_hits,
            "peak_quads": peak_quads,
            "peak_runs": peak_runs,
            "leaked_leases": leaked_leases,
            "peak_rss_mib": round(peak_rss_mib, 2),
            "peak_rss_bytes": rss_bytes,
            "presented_ns": pts,
            "wall_ms": round(wall_ns / 1e6, 2),
            "stages": stages,
        }
    finally:
        kill_procs(procs)
        shutil.rmtree(iso, ignore_errors=True)


def run_fcitx5_exam_lane(binary: Path, backend: str) -> dict[str, Any]:
    iso = tempfile.mkdtemp(prefix=f"vn-f4-fc-{backend[:2]}-")
    env = clean_isolated_env(os.path.join(iso, "rt"), os.path.join(iso, "hm"))
    procs: list[subprocess.Popen[Any]] = []
    try:
        start_dbus(env, procs)
        if backend == "wayland":
            start_weston(env, env["XDG_RUNTIME_DIR"], f"wl-fc-{os.getpid()}", procs)
        else:
            start_xvfb(env, env["XDG_RUNTIME_DIR"], procs)
        fc = subprocess.Popen(
            ["fcitx5", "-D", "--keep"],
            env=env,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            start_new_session=True,
        )
        procs.append(fc)
        _ACTIVE_PROCS.append(fc)
        wait_dbus_name(env, "org.fcitx.Fcitx5", 8.0)

        e2 = env.copy()
        e2["VEIN_EXAM_MODE"] = "ime_fcitx5"
        e2["VEIN_LINUX_EXAM_LANE"] = backend
        res = subprocess.run([str(binary)], env=e2, capture_output=True, text=True, timeout=30)
        print(f"[FCITX5:{backend}] rc={res.returncode} out={res.stdout.strip()}")
        if res.returncode != 0:
            raise RuntimeError(f"fcitx5 #56 probe failed on {backend}: {res.stdout}\n{res.stderr}")
        if "FCITX5_EXAM_OK" not in res.stdout or "value=⽇" not in res.stdout:
            raise AssertionError(f"fcitx5 #56 probe missing expected commit: {res.stdout}")
        return {"backend": backend, "daemon": "fcitx5", "output": res.stdout.strip()}
    finally:
        kill_procs(procs)
        shutil.rmtree(iso, ignore_errors=True)


def run_ibus_exam_lane(binary: Path, backend: str) -> dict[str, Any]:
    iso = tempfile.mkdtemp(prefix=f"vn-f4-ib-{backend[:2]}-")
    env = clean_isolated_env(os.path.join(iso, "rt"), os.path.join(iso, "hm"))
    procs: list[subprocess.Popen[Any]] = []
    try:
        start_dbus(env, procs)
        if backend == "wayland":
            start_weston(env, env["XDG_RUNTIME_DIR"], f"wl-ib-{os.getpid()}", procs)
        else:
            start_xvfb(env, env["XDG_RUNTIME_DIR"], procs)
        ib = subprocess.Popen(
            ["ibus-daemon", "-x", "-r"],
            env=env,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            start_new_session=True,
        )
        procs.append(ib)
        _ACTIVE_PROCS.append(ib)
        deadline = time.monotonic() + 8.0
        addr = ""
        while time.monotonic() < deadline:
            r = subprocess.run(["ibus", "address"], env=env, capture_output=True, text=True, timeout=2.0)
            if r.returncode == 0 and "unix:" in r.stdout:
                addr = r.stdout.strip()
                break
            time.sleep(0.1)
        assert addr, "ibus address did not come up"
        e2 = env.copy()
        e2["VEIN_EXAM_MODE"] = "ime_ibus"
        e2["VEIN_LINUX_EXAM_LANE"] = backend
        e2["VEIN_IME_DAEMON"] = "ibus"
        e2["IBUS_ADDRESS"] = addr
        res = subprocess.run([str(binary)], env=e2, capture_output=True, text=True, timeout=30)
        print(f"[IBUS:{backend}] rc={res.returncode} out={res.stdout.strip()}")
        if res.returncode != 0:
            raise RuntimeError(f"ibus #56 probe failed on {backend}: {res.stdout}\n{res.stderr}")
        if "IBUS_EXAM_OK" not in res.stdout or "eng_ok=true" not in res.stdout or "value=á" not in res.stdout:
            raise AssertionError(f"ibus #56 probe missing expected commit: {res.stdout}")
        return {"backend": backend, "daemon": "ibus", "output": res.stdout.strip()}
    finally:
        kill_procs(procs)
        shutil.rmtree(iso, ignore_errors=True)


def run_atspi_exam_lane(binary: Path, backend: str) -> dict[str, Any]:
    iso = tempfile.mkdtemp(prefix=f"vn-f4-ax-{backend[:2]}-")
    env = clean_isolated_env(os.path.join(iso, "rt"), os.path.join(iso, "hm"))
    procs: list[subprocess.Popen[Any]] = []
    try:
        start_dbus(env, procs)
        if backend == "wayland":
            start_weston(env, env["XDG_RUNTIME_DIR"], f"wl-ax-{os.getpid()}", procs)
        else:
            start_xvfb(env, env["XDG_RUNTIME_DIR"], procs)
        atspi = subprocess.Popen(
            ["/usr/libexec/at-spi-bus-launcher", "--launch-immediately", "--a11y=1"],
            env=env,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            start_new_session=True,
        )
        procs.append(atspi)
        _ACTIVE_PROCS.append(atspi)
        wait_dbus_name(env, "org.a11y.Bus", 8.0)

        r_addr = subprocess.run(
            [
                "dbus-send",
                "--session",
                "--dest=org.a11y.Bus",
                "--type=method_call",
                "--print-reply",
                "/org/a11y/bus",
                "org.a11y.Bus.GetAddress",
            ],
            env=env,
            capture_output=True,
            text=True,
            timeout=3.0,
        )
        assert r_addr.returncode == 0
        atspi_addr = [ln for ln in r_addr.stdout.splitlines() if "string " in ln][-1].split('"')[1]
        env["AT_SPI_BUS_ADDRESS"] = atspi_addr

        e2 = env.copy()
        e2["VEIN_EXAM_MODE"] = "atspi_server"
        e2["VEIN_LINUX_EXAM_LANE"] = backend
        srv = subprocess.Popen(
            [str(binary)],
            env=e2,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            start_new_session=True,
        )
        procs.append(srv)
        _ACTIVE_PROCS.append(srv)

        ready_line = ""
        deadline = time.monotonic() + 10.0
        assert srv.stdout is not None
        while time.monotonic() < deadline:
            ln = srv.stdout.readline()
            if ln:
                ready_line = ln.strip()
                if "ATSPI_EXAM_READY" in ready_line:
                    break
            elif srv.poll() is not None:
                raise RuntimeError(f"atspi_server exited early: {srv.stderr.read() if srv.stderr else ''}")
        print(f"[ATSPI:{backend}] {ready_line}")
        assert "bus_status=2" in ready_line and "synced=true" in ready_line

        orca_res = subprocess.run(["orca", "-l"], env=env, capture_output=True, text=True, timeout=10)
        print(f"[ORCA:{backend}] rc={orca_res.returncode} apps={orca_res.stdout.strip()!r}")
        assert orca_res.returncode == 0 and "Vein #56 Framework Exam (Linux ATSPI)" in orca_res.stdout

        inspect_code = r"""
import os, dbus, time, gi
gi.require_version('Atspi', '2.0')
from gi.repository import Atspi

Atspi.init()
desk = Atspi.get_desktop(0)
app = None
for _ in range(30):
    for i in range(desk.get_child_count()):
        c = desk.get_child_at_index(i)
        if c and 'Vein #56 Framework Exam (Linux ATSPI)' in (c.get_name() or ''):
            app = c
            break
    if app:
        break
    time.sleep(0.1)
assert app is not None, "Vein #56 app missing from Atspi desktop"

def walk(acc):
    out = [acc]
    for i in range(acc.get_child_count()):
        ch = acc.get_child_at_index(i)
        if ch:
            out.extend(walk(ch))
    return out

nodes = walk(app)
by_name = {n.get_name(): n for n in nodes if n.get_name()}
for req in ("Query", "Threshold", "Set threshold", "Options", "First", "Unavailable", "Second"):
    assert req in by_name, f"missing #56 modal/nested node {req!r} in {sorted(by_name.keys())}"

# Modal isolation: background controls/alerts are excluded while modal is active.
assert "Records ready" not in by_name and "Refresh" not in by_name, f"modal failed to isolate background: {sorted(by_name.keys())}"

listboxes = [n for n in nodes if n.get_role_name() == "list"]
assert len(listboxes) == 1, f"expected 1 AT-SPI2 ListBox, got {len(listboxes)}"
assert listboxes[0].get_child_count() == 3

assert by_name["Set threshold"].get_role_name() == "alert"
assert by_name["Query"].get_role_name() == "text"
assert by_name["Threshold"].get_role_name() == "slider"
assert by_name["First"].get_role_name() == "list item"
assert not by_name["Unavailable"].get_state_set().contains(Atspi.StateType.ENABLED)
assert by_name["Second"].get_state_set().contains(Atspi.StateType.SELECTED)

bus = dbus.bus.BusConnection(os.environ["AT_SPI_BUS_ADDRESS"])
reg = bus.get_object("org.a11y.atspi.Registry", "/org/a11y/atspi/accessible/root", introspect=False)
children = reg.GetChildren(dbus_interface="org.a11y.atspi.Accessible")
vein_ref = None
for bname, opath in children:
    try:
        nm = bus.get_object(bname, opath, introspect=False).Get("org.a11y.atspi.Accessible", "Name", dbus_interface="org.freedesktop.DBus.Properties")
        if "Vein #56 Framework Exam (Linux ATSPI)" in str(nm):
            vein_ref = (str(bname), str(opath))
            break
    except Exception:
        pass
assert vein_ref is not None

items = bus.get_object(vein_ref[0], "/org/a11y/atspi/cache", introspect=False).GetItems(dbus_interface="org.a11y.atspi.Cache")
paths = {}
for item in items:
    ref, _app, _par, _ch, _ifs, nm, _role, _desc, _st = item
    paths[str(nm)] = str(ref[1])

range_path = paths["Threshold"]
second_path = paths["Second"]
unavail_path = paths["Unavailable"]

# Disabled option rejects DoAction(0)
act_unavail = bus.get_object(vein_ref[0], unavail_path, introspect=False)
assert not bool(act_unavail.DoAction(0, dbus_interface="org.a11y.atspi.Action"))

# Increment Threshold via AT-SPI Action.DoAction(1) -> 8 -> 10 (clamped at max=10, step=3)
act_range = bus.get_object(vein_ref[0], range_path, introspect=False)
assert bool(act_range.DoAction(1, dbus_interface="org.a11y.atspi.Action"))
time.sleep(0.3)
cur_val = float(bus.get_object(vein_ref[0], range_path, introspect=False).Get("org.a11y.atspi.Value", "CurrentValue", dbus_interface="org.freedesktop.DBus.Properties"))
assert abs(cur_val - 10.0) < 0.01, f"expected Threshold 10.0 after increment, got {cur_val}"

# Press Second option via AT-SPI Action.DoAction(0) -> server collapses nested + modal, retiring Second!
act_second = bus.get_object(vein_ref[0], second_path, introspect=False)
assert bool(act_second.DoAction(0, dbus_interface="org.a11y.atspi.Action"))
time.sleep(0.3)

# Stale-node negative control: Second option is now retired -> UnknownObject!
stale_failed = False
try:
    bus.get_object(vein_ref[0], second_path, introspect=False).Get("org.a11y.atspi.Accessible", "Name", dbus_interface="org.freedesktop.DBus.Properties")
except dbus.DBusException as ex:
    stale_failed = "UnknownObject" in ex.get_dbus_name()
assert stale_failed, f"retired option {second_path} did not reject with UnknownObject"

# Background Alert & Refresh are restored on AT-SPI2 once modal closes.
items_after = bus.get_object(vein_ref[0], "/org/a11y/atspi/cache", introspect=False).GetItems(dbus_interface="org.a11y.atspi.Cache")
after_names = {str(it[5]): int(it[6]) for it in items_after}
assert "Records ready" in after_names and "Refresh" in after_names, f"expected restored board nodes, got {sorted(after_names.keys())}"
print(f"ATSPI_EXAM_PY_OK items={len(items)} items_after={len(items_after)} threshold_after={cur_val} stale_option_rejected=True")
"""
        ir = subprocess.run(["python3", "-c", inspect_code], env=env, capture_output=True, text=True, timeout=20)
        print(f"[ATSPI_INSPECT:{backend}] rc={ir.returncode} out={ir.stdout.strip()} err={ir.stderr.strip()}")
        if ir.returncode != 0 or "ATSPI_EXAM_PY_OK" not in ir.stdout:
            raise AssertionError(f"AT-SPI2 #56 inspection failed on {backend}: {ir.stdout}\n{ir.stderr}")

        return {
            "backend": backend,
            "orca_apps": orca_res.stdout.strip(),
            "inspect": ir.stdout.strip(),
        }
    finally:
        kill_procs(procs)
        shutil.rmtree(iso, ignore_errors=True)


def main() -> int:
    if sys.platform != "linux":
        print("BLOCKED: linux_probe.py requires x86_64 Linux", file=sys.stderr)
        return 2

    ap = argparse.ArgumentParser(description="Probe Linux #56 framework exam runner")
    ap.add_argument("binary", help="Path to compiled vein_framework_exam_linux binary")
    ap.add_argument("out_dir", help="Output directory for logs and telemetry")
    ap.add_argument("--json-out", type=str, default=None, help="Optional JSON telemetry output path")
    args = ap.parse_args()

    binary = Path(args.binary).resolve()
    out_dir = Path(args.out_dir).resolve()
    out_dir.mkdir(parents=True, exist_ok=True)
    if not binary.exists():
        print(f"ERROR: binary not found: {binary}", file=sys.stderr)
        return 2

    headless = verify_exam_lane(binary, "headless", out_dir)
    wayland = verify_exam_lane(binary, "wayland", out_dir)
    x11 = verify_exam_lane(binary, "x11", out_dir)

    fcitx_wl = run_fcitx5_exam_lane(binary, "wayland")
    fcitx_x11 = run_fcitx5_exam_lane(binary, "x11")
    ibus_wl = run_ibus_exam_lane(binary, "wayland")
    ibus_x11 = run_ibus_exam_lane(binary, "x11")
    atspi_wl = run_atspi_exam_lane(binary, "wayland")
    atspi_x11 = run_atspi_exam_lane(binary, "x11")

    summary = {
        "schema": 1,
        "platform": "linux-x86_64",
        "software_driver": "VulkanLavapipe",
        "ceilings": CEILINGS,
        "exam_lanes": {
            "headless": headless,
            "wayland": wayland,
            "x11": x11,
        },
        "live_ime_atspi": {
            "fcitx5_wayland": fcitx_wl,
            "fcitx5_x11": fcitx_x11,
            "ibus_wayland": ibus_wl,
            "ibus_x11": ibus_x11,
            "atspi_orca_wayland": atspi_wl,
            "atspi_orca_x11": atspi_x11,
        },
        "blocked_lanes": {
            "vulkan_hardware": "BLOCKED (#4/#56: bare-metal physical Linux Vulkan GPU hardware unavailable; Mesa llvmpipe software VulkanLavapipe only)",
            "ws_session_1_disc": "Avoided WSLg wayland-0/:0 hang via isolated headless Weston + Xvfb + dbus-run-session",
        },
    }

    if args.json_out:
        Path(args.json_out).write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")

    print("\n=== #56 NATIVE LINUX QUALIFICATION SUMMARY (VulkanLavapipe) ===")
    for r in (headless, wayland, x11):
        print(
            f"Lane {r['lane']:8s}: cold={r['cold_ms']:.2f}ms input_p95={r['input_p95_ms']:.2f}ms "
            f"rows={r['peak_realized']}/32 hits={r['peak_hits']}/128 quads={r['peak_quads']}/512 "
            f"runs={r['peak_runs']}/128 rss={r['peak_rss_mib']:.2f}MiB leaks={r['leaked_leases']}"
        )
    print("Live IME + AT-SPI2/Orca: fcitx5 (Wayland+X11), ibus (Wayland+X11), AT-SPI2/orca (Wayland+X11) PASS")
    print("Bare-metal Physical VulkanHardware: BLOCKED (Mesa llvmpipe software VulkanLavapipe only)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
