#!/usr/bin/env python3
import copy
import json
import os
from pathlib import Path
import tempfile
import textwrap
import socket
import struct
import threading
import unittest
from unittest.mock import patch
import linux_cycle_soak as gate

def stream(seconds=1):
    identity = "backend=LinuxBackendKind.X11 adapter=llvmpipe (LLVM 20.1.2, 256 bits) classification=LinuxVulkanClassification.SoftwareLavapipe adapter_type=3 vendor_id=65541 device_id=0 is_llvmpipe=true"
    return [
        f"GATE_CYCLE idx=0 cold_ns=50000 input_ns=20000 {identity}",
        "GATE_IDLE_BEGIN t_ns=1",
        "GATE_IDLE_END t_ns=2000000001 elapsed_ns=2000000000 quiet=true",
        f"GATE_SOAK_BEGIN t_ns=2000000011 {identity}",
        "GATE_SOAK_FRAME idx=0 sync_dt_ns=10001 present_dt_ns=10001 presented_ns=2000010012",
        f"GATE_SOAK_END t_ns={2000000011+seconds*1000000000} elapsed_ns={seconds*1000000000} frames=1 ok=true",
        f"GATE_SUMMARY {identity} cycles=1 cycles_ok=1 alloc=2 reclaim=2 gpu_up=2 gpu_rel=2 max_cold_ns=50000 max_input_ns=20000",
    ]

class TranscriptTests(unittest.TestCase):
    def parse(self, lines, seconds=1):
        t = gate.Transcript(1, seconds, "x11")
        for line in lines:
            t.line(line)
        t.finish()
        return t

    def test_valid_and_conservative_percentile(self):
        t = self.parse(stream())
        self.assertEqual(t.frames, 1)
        self.assertEqual(t.summary["adapter"], "llvmpipe (LLVM 20.1.2, 256 bits)")
        self.assertEqual(gate.histogram_p95(t.sync_hist, t.frames, t.sync_max), 20000)

    def test_requested_2h_does_not_prove_elapsed(self):
        with self.assertRaisesRegex(ValueError, "ended early"):
            self.parse(stream(), 7200)

    def test_missing_phase_rejected(self):
        for index in (1, 2, 3, 4, 5, 6):
            lines = stream()
            del lines[index]
            with self.subTest(index=index), self.assertRaises(ValueError):
                self.parse(lines)

    def test_missing_cycle_rejected(self):
        with self.assertRaises(ValueError):
            self.parse(stream()[1:])

    def test_non_quiet_idle_rejected(self):
        lines = stream()
        lines[2] = lines[2].replace("quiet=true", "quiet=false")
        with self.assertRaisesRegex(ValueError, "not quiet"):
            self.parse(lines)

    def test_duplicate_frame_rejected(self):
        lines = stream()
        lines.insert(5, lines[4])
        with self.assertRaisesRegex(ValueError, "duplicate"):
            self.parse(lines)

    def test_native_failure_rejected_even_balanced(self):
        lines = stream()
        lines[5] = lines[5].replace("ok=true", "ok=false")
        with self.assertRaisesRegex(ValueError, "soak failed"):
            self.parse(lines)

    def test_false_frame_count_rejected(self):
        lines = stream()
        lines[5] = lines[5].replace("frames=1", "frames=2")
        with self.assertRaises(ValueError):
            self.parse(lines)

    def test_nonpositive_timing_rejected(self):
        lines = stream()
        lines[4] = lines[4].replace("sync_dt_ns=10001", "sync_dt_ns=0")
        with self.assertRaises(ValueError):
            self.parse(lines)

    def test_duplicate_summary_rejected(self):
        lines = stream()
        with self.assertRaises(ValueError):
            self.parse(lines + [lines[-1]])

    def test_fallback_backend_in_any_phase_rejected(self):
        for index in (0, 3, 6):
            lines = stream()
            lines[index] = lines[index].replace("backend=LinuxBackendKind.X11", "backend=LinuxBackendKind.Headless")
            with self.subTest(index=index), self.assertRaisesRegex(ValueError, "contradicts requested lane"):
                self.parse(lines)

    def test_all_receipts_for_other_backend_rejected(self):
        lines = [line.replace("backend=LinuxBackendKind.X11", "backend=LinuxBackendKind.Wayland") for line in stream()]
        with self.assertRaisesRegex(ValueError, "contradicts requested lane"):
            self.parse(lines)

    def test_changed_adapter_rejected(self):
        lines = stream()
        lines[3] = lines[3].replace("device_id=0", "device_id=1")
        with self.assertRaisesRegex(ValueError, "identity changed"):
            self.parse(lines)

    def test_contradictory_gpu_class_rejected(self):
        for left, right in [("classification=LinuxVulkanClassification.SoftwareLavapipe", "classification=LinuxVulkanClassification.HardwareGpu"),
                            ("vendor_id=65541", "vendor_id=4098"), ("adapter_type=3", "adapter_type=2"),
                            ("is_llvmpipe=true", "is_llvmpipe=false")]:
            lines = stream()
            lines[0] = lines[0].replace(left, right)
            with self.subTest(right=right), self.assertRaisesRegex(ValueError, "contradictory"):
                self.parse(lines)

    def test_duplicate_or_unexpected_receipt_key_rejected(self):
        for suffix in (" backend=LinuxBackendKind.X11", " classification=LinuxVulkanClassification.SoftwareLavapipe", " unknown=1", " x1=1"):
            lines = stream()
            lines[0] += suffix
            with self.subTest(suffix=suffix), self.assertRaisesRegex(ValueError, "duplicate or unexpected"):
                self.parse(lines)

    def test_invalid_native_frame_timestamp_rejected(self):
        for replacement in ("0", "-1", "2000000000", "18446744073709551616"):
            lines = stream()
            lines[4] = lines[4].replace("presented_ns=2000010012", f"presented_ns={replacement}")
            with self.subTest(replacement=replacement), self.assertRaises(ValueError):
                self.parse(lines)

    def test_nonmonotonic_frame_or_wrong_delta_rejected(self):
        for p_ns, dt in (("2000010012", "1"), ("2000010013", "2")):
            lines = stream()
            lines.insert(5, f"GATE_SOAK_FRAME idx=1 sync_dt_ns=1 present_dt_ns={dt} presented_ns={p_ns}")
            lines[6] = lines[6].replace("frames=1", "frames=2")
            with self.subTest(p_ns=p_ns), self.assertRaisesRegex(ValueError, "invalid native presented"):
                self.parse(lines)

    def test_summary_wrong_timings_rejected(self):
        lines = stream()
        lines[6] = lines[6].replace("max_cold_ns=50000", "max_cold_ns=1")
        with self.assertRaisesRegex(ValueError, "contradicts"):
            self.parse(lines)

    def test_incoherent_timestamp_rejected(self):
        lines = stream()
        lines[5] = lines[5].replace("t_ns=3000000011", "t_ns=3000000012")
        with self.assertRaises(ValueError):
            self.parse(lines)

class X11HandshakeTests(unittest.TestCase):
    def test_owned_unix_socket_cookie_and_no_cookie(self):
        with tempfile.TemporaryDirectory() as td:
            path = str(Path(td, "owned-Xserver"))
            cookie = bytes(range(16))
            errors = []
            with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as server:
                server.bind(path)
                server.listen(2)
                server.settimeout(2)
                def receive_exact(conn, n):
                    data = b""
                    while len(data) < n:
                        chunk = conn.recv(n - len(data))
                        if not chunk:
                            raise EOFError("short X11 setup")
                        data += chunk
                    return data
                def reply():
                    try:
                        for expected in (cookie, b""):
                            conn, _ = server.accept()
                            with conn:
                                conn.settimeout(1)
                                order, unused, major, minor, nlen, dlen, pad = struct.unpack("<BBHHHHH", receive_exact(conn, 12))
                                assert (order, major, minor) == (ord("l"), 11, 0)
                                name = receive_exact(conn, (nlen+3)//4*4)[:nlen] if nlen else b""
                                data = receive_exact(conn, (dlen+3)//4*4)[:dlen] if dlen else b""
                                assert name == (b"MIT-MAGIC-COOKIE-1" if expected else b"")
                                assert data == expected
                                conn.sendall(b"\x01" if expected else b"\x00")
                    except BaseException as exc:
                        errors.append(exc)
                worker = threading.Thread(target=reply, daemon=True)
                worker.start()
                self.assertTrue(gate.x11_setup(path, cookie))
                self.assertFalse(gate.x11_setup(path, b""))
                worker.join(3)
                self.assertFalse(worker.is_alive())
                self.assertFalse(errors)


class ProcessTests(unittest.TestCase):
    def bin(self, folder, script):
        target = Path(folder, "owned-child")
        target.write_text("#!/usr/bin/env python3\n"+textwrap.dedent(script))
        target.chmod(0o700)
        return str(target)

    def test_drains_stderr_and_keeps_actual_receipts(self):
        with tempfile.TemporaryDirectory() as td:
            child = self.bin(td, """
                import sys, os, time
                def log(s): print(s,flush=True)
                identity = "backend=LinuxBackendKind.Wayland adapter=llvmpipe (LLVM 20.1.2) classification=LinuxVulkanClassification.SoftwareLavapipe adapter_type=3 vendor_id=65541 device_id=0 is_llvmpipe=true"
                log(f"GATE_CYCLE idx=0 cold_ns=50000 input_ns=20000 {identity}")
                os.write(2, b"x" * 150000)
                a=time.monotonic_ns(); log(f"GATE_IDLE_BEGIN t_ns={a}")
                time.sleep(2.05)
                b=time.monotonic_ns(); log(f"GATE_IDLE_END t_ns={b} elapsed_ns={b-a} quiet=true")
                c=time.monotonic_ns(); log(f"GATE_SOAK_BEGIN t_ns={c} {identity}")
                log(f"GATE_SOAK_FRAME idx=0 sync_dt_ns=10001 present_dt_ns=10001 presented_ns={c+10001}")
                time.sleep(1.05)
                d=time.monotonic_ns(); log(f"GATE_SOAK_END t_ns={d} elapsed_ns={d-c} frames=1 ok=true")
                log(f"GATE_SUMMARY {identity} cycles=1 cycles_ok=1 alloc=2 reclaim=2 gpu_up=2 gpu_rel=2 max_cold_ns=50000 max_input_ns=20000")
            """)
            with patch.object(gate, "start_weston"):
                r = gate.run_lane("wayland", child, td, 1, 1)
            self.assertGreaterEqual(r["soak_native_ns"], 1_000_000_000)
            self.assertGreaterEqual(r["soak_wall_seconds"], 0.9)
            self.assertEqual(Path(td, "wayland.stderr.log").stat().st_size, 150000)
            self.assertIn("GATE_SOAK_END", Path(td, "wayland.stdout.log").read_text())
            self.assertIn("rss_bytes", Path(td, "wayland.resources.csv").read_text())

    def test_stalled_child_is_reaped(self):
        with tempfile.TemporaryDirectory() as td:
            child = self.bin(td, """
                import os, time
                print(f"OWNED_PID={os.getpid()}",flush=True)
                time.sleep(60)
            """)
            with patch.object(gate, "start_weston"), patch.object(gate, "MAX_STALL_SECONDS", 0.3):
                with self.assertRaisesRegex(RuntimeError, "deadline/stall"):
                    gate.run_lane("wayland", child, td, 1, 1)
            pid = int(Path(td, "wayland.stdout.log").read_text().strip().split("=")[1])
            self.assertFalse(Path(f"/proc/{pid}").exists())

if __name__ == "__main__":
    unittest.main()
