#!/usr/bin/env python3
"""Isolated Wayland (Weston headless) & X11 (Xvfb) #20 Workload v1 cycle & soak harness."""

import argparse
from collections import Counter, deque
import json
import re
import secrets
import selectors
import socket
import struct
import os
import shutil
import signal
import subprocess
import sys
import tempfile
import time


CEILINGS = {
    "max_cold_p95_ns": 1_000_000_000,
    "max_input_p95_ns": 100_000_000,
    "max_idle_cpu_pct": 1.0,
    "max_live_cpu_pct": 5.0,
    "max_frame_dt_p95_ns": 16_700_000,
    "min_window_cycles": 100,
    "max_rss_bytes": 512 * 1024 * 1024,
    "full_soak_seconds": 7200,
}


def clean_env(rt_dir: str, home_dir: str) -> dict:
    env = os.environ.copy()
    for k in (
        "DISPLAY",
        "WAYLAND_DISPLAY",
        "DBUS_SESSION_BUS_ADDRESS",
        "AT_SPI_BUS_ADDRESS",
        "IBUS_ADDRESS",
        "WAYLAND_SOCKET",
    ):
        env.pop(k, None)
    env["XDG_RUNTIME_DIR"] = rt_dir
    env["HOME"] = home_dir
    env["XDG_CONFIG_HOME"] = os.path.join(home_dir, ".config")
    env["XDG_CACHE_HOME"] = os.path.join(home_dir, ".cache")
    env["XDG_DATA_HOME"] = os.path.join(home_dir, ".local/share")
    for d in (rt_dir, env["XDG_CONFIG_HOME"], env["XDG_CACHE_HOME"], env["XDG_DATA_HOME"]):
        os.makedirs(d, mode=0o700, exist_ok=True)
    return env


def kill_procs(procs: list) -> None:
    for p in reversed(procs):
        if p and p.poll() is None:
            try:
                os.killpg(os.getpgid(p.pid), signal.SIGTERM)
            except Exception:
                try:
                    p.terminate()
                except Exception:
                    pass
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


def start_weston(env: dict, rt_dir: str, sock_name: str, procs: list) -> None:
    log_path = os.path.join(rt_dir, "weston_gate.log")
    log_f = open(log_path, "w")
    p = subprocess.Popen(
        [
            "weston",
            "--backend=headless-backend.so",
            f"--socket={sock_name}",
            "--width=1280",
            "--height=720",
            "--idle-time=0",
        ],
        env=env,
        stdout=log_f,
        stderr=subprocess.STDOUT,
        start_new_session=True,
    )
    procs.append(p)
    sock_path = os.path.join(rt_dir, sock_name)
    deadline = time.monotonic() + 10.0
    while time.monotonic() < deadline:
        if p.poll() is not None:
            raise RuntimeError(f"weston exited early: {open(log_path).read()}")
        if os.path.exists(sock_path):
            env["WAYLAND_DISPLAY"] = sock_name
            return
        time.sleep(0.1)
    raise RuntimeError("weston socket timeout")


def x11_setup(address: str, cookie: bytes) -> bool:
    """Only connect to our chosen local Unix socket, never a network listener."""
    auth_name = b"MIT-MAGIC-COOKIE-1" if cookie else b""
    pad = lambda data: data + b"\0" * ((-len(data)) % 4)
    header = struct.pack("<BBHHHHH", ord("l"), 0, 11, 0, len(auth_name), len(cookie), 0)
    try:
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as sock:
            sock.settimeout(0.5)
            sock.connect(address)
            sock.sendall(header + pad(auth_name) + pad(cookie))
            return sock.recv(1) == b"\x01"
    except OSError:
        return False


def start_xvfb(env: dict, rt_dir: str, procs: list) -> None:
    """Use a private random Xauthority cookie and disable TCP. No insecure fallback."""
    if not shutil.which("xauth"):
        raise RuntimeError("X11 lane requires existing xauth")
    for dnum in range(96, 130):
        if os.path.exists(f"/tmp/.X{dnum}-lock"):
            continue
        log_path = os.path.join(rt_dir, f"xvfb_gate_{dnum}.log")
        auth_path = os.path.join(rt_dir, f"Xauthority-{dnum}")
        with open(auth_path, "xb"):
            pass
        os.chmod(auth_path, 0o600)
        # Cookie is not recorded in logs or passed in the evidence.
        cookie = secrets.token_bytes(16)
        subprocess.run(["xauth", "-f", auth_path, "source", "-"],
                       input=f"add :{dnum} . {cookie.hex()}\n".encode("ascii"),
                       env=env, check=True, capture_output=True, timeout=5)
        e2 = env | {"DISPLAY": f":{dnum}", "XAUTHORITY": auth_path}
        with open(log_path, "w") as log_f:
            p = subprocess.Popen(
                ["Xvfb", f":{dnum}", "-screen", "0", "1280x720x24", "-auth", auth_path,
                 "-nolisten", "tcp", "-noreset"],
                env=e2, stdout=log_f, stderr=subprocess.STDOUT, start_new_session=True,
            )
            procs.append(p)
            deadline = time.monotonic() + 3
            while p.poll() is None and time.monotonic() < deadline:
                name = f"/tmp/.X11-unix/X{dnum}"
                for address in (name, "\0" + name):
                    if x11_setup(address, cookie):
                        if x11_setup(address, b""):
                            raise RuntimeError("Xvfb accepted an unauthenticated local connection")
                        env.update({"DISPLAY": f":{dnum}", "XAUTHORITY": auth_path})
                        return
                time.sleep(0.1)
        kill_procs([p])
        p.wait(timeout=5)
    raise RuntimeError("Xvfb local socket unavailable; no unauthenticated or network-listening fallback")


def read_proc_mem(pid: int) -> tuple:
    """Returns (vm_rss_bytes, vm_hwm_bytes, vm_size_bytes) from /proc/<pid>/status."""
    rss = hwm = vsize = 0
    try:
        with open(f"/proc/{pid}/status", "r") as f:
            for ln in f:
                if ln.startswith("VmRSS:"):
                    rss = int(ln.split()[1]) * 1024
                elif ln.startswith("VmHWM:"):
                    hwm = int(ln.split()[1]) * 1024
                elif ln.startswith("VmSize:"):
                    vsize = int(ln.split()[1]) * 1024
    except Exception:
        pass
    return rss, hwm, vsize


def read_proc_cpu_ticks(pid: int) -> int | None:
    try:
        with open(f"/proc/{pid}/stat", "r") as f:
            raw = f.read()
        rparen = raw.rfind(")")
        parts = raw[rparen + 2 :].split()
        # utime (#14 -> index 11 after state), stime (#15 -> index 12 after state)
        return int(parts[11]) + int(parts[12])
    except (OSError, IndexError, ValueError):
        return None


def pct(values: list, q: int) -> int:
    if not values:
        return 0
    sv = sorted(values)
    idx = (len(sv) * q + 99) // 100
    idx = max(0, min(len(sv) - 1, idx - 1))
    return sv[idx]


# Keep bounded parser memory even for millions of unpaced software frames.
# Report a conservative 10 us quantized frame percentile alongside exact maximums.
FRAME_BIN_NS = 10_000
MAX_FRAME_DT_BIN = 600_000  # >= 6s intervals use exact maximum for the tail bin
MAX_FRAME_COUNT = 10_000_000
MAX_STDOUT_BYTES = 2 * 1024**3
MAX_STDERR_BYTES = 16 * 1024**2
MAX_STALL_SECONDS = 30


IDENTITY_FIELDS = {"backend", "adapter", "classification", "adapter_type", "vendor_id", "device_id", "is_llvmpipe"}
RECEIPT_FIELDS = {
    "GATE_CYCLE": {"idx", "cold_ns", "input_ns"} | IDENTITY_FIELDS,
    "GATE_IDLE_BEGIN": {"t_ns"},
    "GATE_IDLE_END": {"t_ns", "elapsed_ns", "quiet"},
    "GATE_SOAK_BEGIN": {"t_ns"} | IDENTITY_FIELDS,
    "GATE_SOAK_FRAME": {"idx", "sync_dt_ns", "present_dt_ns", "presented_ns"},
    "GATE_SOAK_END": {"t_ns", "elapsed_ns", "frames", "ok"},
    "GATE_SUMMARY": {"cycles", "cycles_ok", "alloc", "reclaim", "gpu_up", "gpu_rel",
                     "max_cold_ns", "max_input_ns"} | IDENTITY_FIELDS,
}


def parse_kv(line: str, expected: set[str]) -> dict:
    tail = line.partition(" ")[2]
    out, end = {}, 0
    for match in re.finditer(r"(?:^| +)([^\s=]+)=(.*?)(?= +[^\s=]+=|$)", tail):
        key, value = match.groups()
        if match.start() != end or key in out or key not in expected or not value or value != value.strip():
            raise ValueError("malformed, duplicate or unexpected receipt key")
        out[key] = value
        end = match.end()
    if end != len(tail) or set(out) != expected:
        raise ValueError("malformed or missing receipt key")
    return out


def nat(kv: dict, key: str, maximum: int = 2**64 - 1) -> int:
    value = kv[key]
    if not re.fullmatch(r"0|[1-9][0-9]{0,19}", value):
        raise ValueError(f"invalid unsigned receipt number {key}")
    number = int(value)
    if number > maximum:
        raise ValueError(f"out-of-range receipt number {key}")
    return number


def histogram_p95(hist: Counter, count: int, maximum: int) -> int:
    if count <= 0:
        raise ValueError("no frame observations")
    target = (count * 95 + 99) // 100
    running = 0
    for bucket, n in sorted(hist.items()):
        running += n
        if running >= target:
            return maximum if bucket == MAX_FRAME_DT_BIN else bucket * FRAME_BIN_NS
    raise ValueError("incomplete histogram")


class Transcript:
    """Fail closed on missing, duplicated, early or corrupted native phase receipts."""
    def __init__(self, cycles: int, soak_seconds: int, backend: str):
        self.cycles, self.soak_seconds = cycles, soak_seconds
        self.expected_backend = {"wayland": "LinuxBackendKind.Wayland", "x11": "LinuxBackendKind.X11"}[backend]
        self.identity = None
        self.cold_ns, self.input_ns = [], []
        self.sync_hist, self.present_hist = Counter(), Counter()
        self.frames = self.sync_max = self.present_max = 0
        self.idle_start_ns = self.idle_end_ns = self.idle_elapsed_ns = None
        self.soak_start_ns = self.soak_elapsed_ns = None
        self.prev_present_ns = None
        self.summary = None

    def check_identity(self, kv: dict):
        identity = dict((key, kv[key]) for key in IDENTITY_FIELDS)
        if identity["backend"] != self.expected_backend:
            raise ValueError("actual backend contradicts requested lane")
        if (identity["classification"] != "LinuxVulkanClassification.SoftwareLavapipe" or identity["is_llvmpipe"] != "true"
                or nat(identity, "adapter_type", 2**32-1) != 3
                or nat(identity, "vendor_id", 2**32-1) != 0x10005
                or not any(name in identity["adapter"].lower() for name in ("llvmpipe", "lavapipe"))):
            raise ValueError("contradictory or non-software adapter identity")
        nat(identity, "device_id", 2**32-1)
        if self.identity is None:
            self.identity = identity
        elif identity != self.identity:
            raise ValueError("adapter identity changed across cycle/soak receipts")

    def line(self, line: str) -> str | None:
        kind = line.split(" ", 1)[0]
        if kind not in {"GATE_CYCLE", "GATE_IDLE_BEGIN", "GATE_IDLE_END",
                        "GATE_SOAK_BEGIN", "GATE_SOAK_FRAME", "GATE_SOAK_END", "GATE_SUMMARY"}:
            return None
        if self.summary is not None:
            raise ValueError(f"receipt after summary: {kind}")
        kv = parse_kv(line, RECEIPT_FIELDS[kind])
        if kind in {"GATE_CYCLE", "GATE_SOAK_BEGIN", "GATE_SUMMARY"}:
            self.check_identity(kv)
        if kind == "GATE_CYCLE":
            if self.idle_start_ns is not None or nat(kv, "idx") != len(self.cold_ns) or len(self.cold_ns) >= self.cycles:
                raise ValueError("missing, duplicate, excess or late cycle receipt")
            cold, inp = nat(kv, "cold_ns"), nat(kv, "input_ns")
            if cold <= 0 or inp <= 0:
                raise ValueError("nonpositive cycle timing")
            self.cold_ns.append(cold)
            self.input_ns.append(inp)
        elif kind == "GATE_IDLE_BEGIN":
            if len(self.cold_ns) != self.cycles or self.idle_start_ns is not None:
                raise ValueError("unexpected idle begin")
            self.idle_start_ns = nat(kv, "t_ns")
            if self.idle_start_ns <= 0:
                raise ValueError("invalid idle start time")
        elif kind == "GATE_IDLE_END":
            if self.idle_start_ns is None or self.idle_elapsed_ns is not None:
                raise ValueError("unexpected idle end")
            self.idle_elapsed_ns = nat(kv, "elapsed_ns")
            self.idle_end_ns = nat(kv, "t_ns")
            if (kv["quiet"] != "true" or self.idle_elapsed_ns != self.idle_end_ns - self.idle_start_ns
                    or self.idle_elapsed_ns < 2_000_000_000):
                raise ValueError("idle was not quiet or duration shorter than 2s/incoherent")
        elif kind == "GATE_SOAK_BEGIN":
            if self.idle_elapsed_ns is None or self.soak_start_ns is not None:
                raise ValueError("unexpected soak begin")
            self.soak_start_ns = nat(kv, "t_ns")
            if self.soak_start_ns < self.idle_end_ns:
                raise ValueError("nonmonotonic idle/soak phase boundary")
        elif kind == "GATE_SOAK_FRAME":
            if self.soak_start_ns is None or self.soak_elapsed_ns is not None or nat(kv, "idx") != self.frames or self.frames >= MAX_FRAME_COUNT:
                raise ValueError("missing, duplicate, excess or out-of-phase soak frame")
            sync, present = nat(kv, "sync_dt_ns"), nat(kv, "present_dt_ns")
            if sync <= 0 or present <= 0:
                raise ValueError("nonpositive frame timing")
            presented = nat(kv, "presented_ns")
            if presented < self.soak_start_ns or (self.prev_present_ns is not None
                    and (presented <= self.prev_present_ns or present != presented - self.prev_present_ns)):
                raise ValueError("invalid native presented timestamp or delta")
            if self.prev_present_ns is None and present != sync:
                raise ValueError("invalid first presented interval")
            self.prev_present_ns = presented
            self.frames += 1
            for v, h in [(sync, self.sync_hist), (present, self.present_hist)]:
                h[min(MAX_FRAME_DT_BIN, (v + FRAME_BIN_NS - 1) // FRAME_BIN_NS)] += 1
            self.sync_max = max(self.sync_max, sync)
            self.present_max = max(self.present_max, present)
        elif kind == "GATE_SOAK_END":
            if self.soak_start_ns is None or self.soak_elapsed_ns is not None:
                raise ValueError("unexpected soak end")
            self.soak_elapsed_ns = nat(kv, "elapsed_ns")
            end_ns = nat(kv, "t_ns")
            if (kv["ok"] != "true" or self.frames <= 0 or nat(kv, "frames") != self.frames
                    or self.prev_present_ns > end_ns
                    or self.soak_elapsed_ns != end_ns - self.soak_start_ns
                    or self.soak_elapsed_ns < self.soak_seconds * 1_000_000_000):
                raise ValueError("soak failed, ended early, or lacked exact frame count")
        elif kind == "GATE_SUMMARY":
            if len(self.cold_ns) != self.cycles or nat(kv, "cycles") != self.cycles:
                raise ValueError("incomplete cycle receipts")
            for key in ("cycles_ok", "alloc", "reclaim", "gpu_up", "gpu_rel", "max_cold_ns", "max_input_ns"):
                nat(kv, key)
            if nat(kv, "cycles_ok") > self.cycles or nat(kv, "alloc") < self.cycles + 1 or nat(kv, "gpu_up") < self.cycles + 1:
                raise ValueError("summary contradicts cycle/soak resource witnesses")
            if nat(kv, "max_cold_ns") != max(self.cold_ns) or nat(kv, "max_input_ns") != max(self.input_ns):
                raise ValueError("summary contradicts observed cycle timings")
            if self.soak_seconds and self.soak_elapsed_ns is None:
                raise ValueError("missing verified soak end")
            self.summary = kv
        return kind

    def finish(self):
        if not self.summary:
            raise ValueError("missing native summary")


def run_lane(backend: str, native_bin: str, out_dir: str, cycles: int, soak_seconds: int) -> dict:
    iso = tempfile.mkdtemp(prefix=f"vn-gt-{backend[:2]}-")
    env = clean_env(os.path.join(iso, "rt"), os.path.join(iso, "hm"))
    procs = []
    clk_tck = os.sysconf(os.sysconf_names["SC_CLK_TCK"])
    try:
        if backend == "wayland":
            start_weston(env, env["XDG_RUNTIME_DIR"], f"wl-{os.getpid()}", procs)
        elif backend == "x11":
            start_xvfb(env, env["XDG_RUNTIME_DIR"], procs)
        else:
            raise ValueError(f"unknown backend {backend}")

        e2 = env | {"VEIN_NATIVE_MODE": "gate_cycles", "VEIN_GATE_CYCLES": str(cycles),
                    "VEIN_GATE_SOAK_SECS": str(soak_seconds)}
        t0 = time.monotonic()
        p = subprocess.Popen([native_bin], env=e2, stdout=subprocess.PIPE,
                             stderr=subprocess.PIPE, start_new_session=True)
        procs.append(p)
        transcript = Transcript(cycles, soak_seconds, backend)
        peak_rss = peak_hwm = peak_vmsize = last_ticks = 0
        idle_ticks_start = idle_wall_start = idle_cpu_pct = None
        soak_ticks_start = soak_wall_start = soak_wall = soak_cpu_pct = None
        sample_at = last_progress = t0
        deadline = t0 + soak_seconds + cycles * 10 + 90
        tail = deque(maxlen=10)
        buf = b""
        counts = {"stdout": 0, "stderr": 0}
        limits = {"stdout": MAX_STDOUT_BYTES, "stderr": MAX_STDERR_BYTES}
        next_csv = t0
        with selectors.DefaultSelector() as sel, \
             open(os.path.join(out_dir, f"{backend}.stdout.log"), "wb") as stdout_log, \
             open(os.path.join(out_dir, f"{backend}.stderr.log"), "wb") as stderr_log, \
             open(os.path.join(out_dir, f"{backend}.resources.csv"), "w", buffering=1) as samples:
            samples.write("elapsed_s,rss_bytes,hwm_bytes,vmsize_bytes,cpu_ticks\n")
            logs = {"stdout": stdout_log, "stderr": stderr_log}
            for name, pipe in (("stdout", p.stdout), ("stderr", p.stderr)):
                os.set_blocking(pipe.fileno(), False)
                sel.register(pipe, selectors.EVENT_READ, name)
            while sel.get_map():
                now = time.monotonic()
                if now >= deadline or now - last_progress > MAX_STALL_SECONDS:
                    raise RuntimeError(f"{backend} deadline/stall; tail={list(tail)!r}")
                if now >= sample_at:
                    rss, hwm, vsize = read_proc_mem(p.pid)
                    peak_rss = max(peak_rss, rss)
                    peak_hwm = max(peak_hwm, hwm)
                    peak_vmsize = max(peak_vmsize, vsize)
                    ticks = read_proc_cpu_ticks(p.pid)
                    if ticks is not None:
                        last_ticks = ticks
                    if now >= next_csv:
                        samples.write(f"{now-t0:.3f},{rss},{hwm},{vsize},{ticks}\n")
                        next_csv = now + 2
                    sample_at = now + 0.1
                for key, _ in sel.select(timeout=0.1):
                    name = key.data
                    try:
                        chunk = os.read(key.fileobj.fileno(), 65536)
                    except BlockingIOError:
                        continue
                    if not chunk:
                        sel.unregister(key.fileobj)
                        continue
                    counts[name] += len(chunk)
                    if counts[name] > limits[name]:
                        raise RuntimeError(f"{backend} {name} evidence budget exceeded")
                    logs[name].write(chunk)
                    if name != "stdout":
                        continue
                    buf += chunk
                    lines = buf.split(b"\n")
                    buf = lines.pop()
                    if len(buf) > 8192:
                        raise RuntimeError("oversized partial native receipt")
                    for raw in lines:
                        if len(raw) > 8192:
                            raise RuntimeError("oversized native receipt")
                        line = raw.decode("utf-8", errors="strict")
                        tail.append(line)
                        phase = transcript.line(line)
                        if phase:
                            last_progress = time.monotonic()
                        if phase == "GATE_IDLE_BEGIN":
                            idle_ticks_start = read_proc_cpu_ticks(p.pid)
                            idle_wall_start = last_progress
                        elif phase == "GATE_IDLE_END":
                            stop = read_proc_cpu_ticks(p.pid)
                            if idle_ticks_start is None or stop is None or stop < idle_ticks_start:
                                raise RuntimeError("unavailable idle CPU witness")
                            observed = last_progress - idle_wall_start
                            if observed < 1.9:
                                raise RuntimeError("idle timing witness shorter than 1.9s")
                            idle_cpu_pct = (stop - idle_ticks_start) / clk_tck / observed * 100
                        elif phase == "GATE_SOAK_BEGIN":
                            soak_ticks_start = read_proc_cpu_ticks(p.pid)
                            soak_wall_start = last_progress
                        elif phase == "GATE_SOAK_END":
                            soak_wall = last_progress - soak_wall_start
                            stop = read_proc_cpu_ticks(p.pid)
                            if (soak_ticks_start is None or stop is None or stop < soak_ticks_start
                                    or soak_wall < max(0.5, soak_seconds - 0.5)):
                                raise RuntimeError("unavailable or short external soak witness")
                            soak_cpu_pct = (stop - soak_ticks_start) / clk_tck / soak_wall * 100
        rc = p.wait(timeout=15)
        elapsed = time.monotonic() - t0
        if rc != 0 or buf:
            raise RuntimeError(f"{backend} failed rc={rc}, partial_line={bool(buf)} tail={list(tail)!r}")
        transcript.finish()
        summary = transcript.summary
        if soak_seconds and (soak_wall is None or idle_cpu_pct is None):
            raise RuntimeError("missing external phase witness")
        if peak_rss <= 0:
            raise RuntimeError("missing process RSS witness")
        return {
            "backend": summary["backend"],
            "adapter": summary["adapter"],
            "classification": summary["classification"],
            "adapter_type": nat(summary, "adapter_type", 2**32-1),
            "vendor_id": nat(summary, "vendor_id", 2**32-1),
            "device_id": nat(summary, "device_id", 2**32-1),
            "is_llvmpipe": summary["is_llvmpipe"] == "true",
            "cycles": int(summary["cycles"]),
            "cycles_ok": int(summary["cycles_ok"]),
            "alloc": int(summary["alloc"]),
            "reclaim": int(summary["reclaim"]),
            "gpu_up": int(summary["gpu_up"]),
            "gpu_rel": int(summary["gpu_rel"]),
            "cold_p50_ns": pct(transcript.cold_ns, 50),
            "cold_p95_ns": pct(transcript.cold_ns, 95),
            "cold_max_ns": max(transcript.cold_ns),
            "input_p50_ns": pct(transcript.input_ns, 50),
            "input_p95_ns": pct(transcript.input_ns, 95),
            "input_max_ns": max(transcript.input_ns),
            "soak_frames": transcript.frames,
            "sync_dt_p95_ns": histogram_p95(transcript.sync_hist, transcript.frames, transcript.sync_max) if transcript.frames else 0,
            "present_dt_p95_ns": histogram_p95(transcript.present_hist, transcript.frames, transcript.present_max) if transcript.frames else 0,
            "frame_quantization_ns": FRAME_BIN_NS,
            "sync_dt_max_ns": transcript.sync_max,
            "present_dt_max_ns": transcript.present_max,
            "peak_rss_bytes": max(peak_rss, peak_hwm),
            "peak_vm_size_bytes": peak_vmsize,
            "wall_seconds": round(elapsed, 3),
            "idle_cpu_pct": round(idle_cpu_pct, 2) if idle_cpu_pct is not None else None,
            "avg_cpu_pct": round(last_ticks / clk_tck / elapsed * 100, 2),
            "soak_cpu_pct": round(soak_cpu_pct, 2) if soak_cpu_pct is not None else None,
            "soak_seconds_requested": soak_seconds,
            "soak_native_ns": transcript.soak_elapsed_ns,
            "soak_wall_seconds": round(soak_wall, 3) if soak_wall is not None else None,
        }
    finally:
        kill_procs(procs)
        for p in reversed(procs):
            p.wait(timeout=5)
        shutil.rmtree(iso, ignore_errors=True)


def main() -> int:
    def interrupt(signum, _frame):
        raise KeyboardInterrupt(f"gate interrupted by signal {signum}")
    signal.signal(signal.SIGTERM, interrupt)
    signal.signal(signal.SIGINT, interrupt)
    ap = argparse.ArgumentParser()
    ap.add_argument("native_bin")
    ap.add_argument("out_dir")
    ap.add_argument("--cycles", type=int, default=100)
    ap.add_argument("--soak-seconds", type=int, default=15)
    ap.add_argument("--lane", choices=["wayland", "x11", "both"], default="both")
    args = ap.parse_args()
    if not (0 < args.cycles <= 1000 and 1 <= args.soak_seconds <= 7200):
        ap.error("cycles must be 1..1000 and soak 1..7200 seconds")
    os.makedirs(args.out_dir, exist_ok=True)
    selected = ["wayland", "x11"] if args.lane == "both" else [args.lane]
    lanes = []
    failed_reasons = []
    for backend in selected:
        try:
            lanes.append(run_lane(backend, args.native_bin, args.out_dir, args.cycles, args.soak_seconds))
        except Exception as exc:
            # Preserve partial/failed receipts and continue the independent lane.
            failed_reasons.append(f"{backend}: {exc}")
    for r in lanes:
        if r["cycles_ok"] < CEILINGS["min_window_cycles"]:
            failed_reasons.append(f"{r['backend']}: cycles_ok={r['cycles_ok']} < 100")
        if r["alloc"] != r["reclaim"] or r["gpu_up"] != r["gpu_rel"]:
            failed_reasons.append(f"{r['backend']}: leak alloc={r['alloc']} reclaim={r['reclaim']} gpu={r['gpu_up']}/{r['gpu_rel']}")
        if r["cold_p95_ns"] > CEILINGS["max_cold_p95_ns"]:
            failed_reasons.append(f"{r['backend']}: cold_p95_ns={r['cold_p95_ns']} > 1s")
        if r["input_p95_ns"] > CEILINGS["max_input_p95_ns"]:
            failed_reasons.append(f"{r['backend']}: input_p95_ns={r['input_p95_ns']} > 100ms")
        if r["peak_rss_bytes"] > CEILINGS["max_rss_bytes"]:
            failed_reasons.append(f"{r['backend']}: peak_rss_bytes={r['peak_rss_bytes']} > 512 MiB")
        if r["idle_cpu_pct"] is None or r["idle_cpu_pct"] > CEILINGS["max_idle_cpu_pct"]:
            failed_reasons.append(f"{r['backend']}: idle_cpu_pct={r['idle_cpu_pct']}% > 1.0%")

    if any(not r["is_llvmpipe"] for r in lanes):
        failed_reasons.append("software-lane harness cannot qualify an unverified non-llvmpipe adapter")
    full_observed = len(lanes) == len(selected) and all(
        r["soak_native_ns"] >= CEILINGS["full_soak_seconds"] * 1_000_000_000
        and r["soak_wall_seconds"] >= CEILINGS["full_soak_seconds"] - 0.5
        for r in lanes
    )
    status = "FAIL" if failed_reasons else (
        "NON_HW_LLVMPYPE_PARTIAL_2H_SOAKED" if full_observed
        else "NON_HW_LLVMPYPE_PARTIAL"
    )

    payload = {
        "workload": "Workload v1 (10240 records, seed=0x5EED0018, 64x64 texture, S3.1 ceilings)",
        "status": status,
        "physical_gpu_status": "BLOCKED (this harness qualifies software lanes only; no bare-metal hardware claim)",
        "selected_lanes": selected,
        "soak_2h_status": (
            "COMPLETE_FOR_SELECTED_SOFTWARE_LANES" if full_observed and not failed_reasons
            else "PENDING_OR_FAILED_2H_SOAK (actual native phase and external wall receipts required)"
        ),
        "ceilings": CEILINGS,
        "lanes": lanes,
        "failures": failed_reasons,
    }

    report_path = os.path.join(args.out_dir, "linux_gate_report.json")
    with open(report_path, "w") as f:
        json.dump(payload, f, indent=2)

    print(f"LINUX_GATE_STATUS={status}")
    print(f"PHYSICAL_GPU_STATUS={payload['physical_gpu_status']}")
    print(f"SOAK_2H_STATUS={payload['soak_2h_status']}")
    for r in lanes:
        print(
            f"LANE={r['backend']} adapter={r['adapter']!r} llvmpipe={r['is_llvmpipe']} "
            f"cycles={r['cycles_ok']}/{r['cycles']} leaks={r['alloc'] - r['reclaim']}+{r['gpu_up'] - r['gpu_rel']} "
            f"cold_p95_ms={r['cold_p95_ns'] / 1e6:.2f} input_p95_ms={r['input_p95_ns'] / 1e6:.2f} "
            f"soak_frames={r['soak_frames']} sync_p95_ms={r['sync_dt_p95_ns'] / 1e6:.2f} "
            f"rss_mib={r['peak_rss_bytes'] / (1024 * 1024):.1f} vmsize_mib={r['peak_vm_size_bytes'] / (1024 * 1024):.1f} "
            f"idle_cpu_pct={r['idle_cpu_pct']} avg_cpu_pct={r['avg_cpu_pct']}"
        )
    if failed_reasons:
        print("FAILURES:", "; ".join(failed_reasons), file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
