"""Synthetic checks for the Mac #20 evidence boundary; no native windows."""
import contextlib
import io
import json
from pathlib import Path
import sys
import tempfile
import time
import unittest
from unittest.mock import patch

from soak_runner import complete_cycle_sample, complete_frame_sample, main, run_phase_with_probe, verify_soak_receipt, verified_live_sample, verified_zero_leaks, verified_idle_sample

NS = 1_000_000_000


def receipt(seconds=7200, elapsed_ns=7200 * NS):
    elapsed_s = elapsed_ns // NS
    ticks = [*range(0, elapsed_s, 2), elapsed_s]
    frames = 20 * len(ticks)
    lines = [f"SOAK_READY target_seconds={seconds}"]
    markers = [{"line_index": 0, "observed_ns": NS}]
    for i, tick in enumerate(ticks):
        markers.append({"line_index": len(lines), "observed_ns": (tick + 1) * NS})
        lines.append(f"SOAK_TICK tick={i} elapsed_s={tick} frames={(i + 1) * 20}")
    markers.append({"line_index": len(lines), "observed_ns": NS + elapsed_ns})
    lines.extend([f"SOAK_SUMMARY elapsed_ns={elapsed_ns} frames={frames} leaked_leases=0 leaked_gpu=0", "SOAK_OK"])
    return {"exit_code": 0, "wall_ns": elapsed_ns + NS * 2, "lines": lines, "soak_markers": markers, "cleanup_verified": True}


class SoakReceiptTests(unittest.TestCase):
    def test_measured_success(self):
        self.assertEqual(verify_soak_receipt(receipt(), 7200), (True, 7200 * NS))
        self.assertEqual(verify_soak_receipt(receipt(15, 15_200_000_000), 15), (True, 15_200_000_000))

    def test_requested_duration_is_not_observed_duration(self):
        self.assertEqual(verify_soak_receipt(receipt(elapsed_ns=15 * NS), 7200), (False, 15 * NS))

    def test_exit_or_teardown_failure(self):
        for result in (dict(receipt(), exit_code=1), dict(receipt(), lines=receipt()["lines"][:-1]), dict(receipt(), timed_out=True)):
            with self.subTest(exit=result["exit_code"]):
                self.assertEqual(verify_soak_receipt(result, 7200), (False, 7200 * NS))

    def test_failed_soak_retains_actual_elapsed(self):
        failed = receipt(15, 13_259_963_583)
        failed["exit_code"] = 1
        failed["lines"][-1] = "SOAK_FAIL"
        self.assertEqual(verify_soak_receipt(failed, 15), (False, 13_259_963_583))

    def test_missing_duplicate_or_malformed_summary(self):
        result = receipt(15, 15 * NS)
        for summary in ([], [result["lines"][-2]] * 2, ["SOAK_SUMMARY elapsed_ns=bad"],
                        ["SOAK_SUMMARY elapsed_ns=15000000000 frames=100"],
                        [result["lines"][-2] + " elapsed_ns=15000000000"]):
            with self.subTest(summary=summary):
                self.assertFalse(verify_soak_receipt(dict(result, lines=[*result["lines"][:-2], *summary, "SOAK_OK"]), 15)[0])

    def test_missing_or_inconsistent_witness(self):
        result = receipt(15, 15 * NS)
        for changed in (
            dict(result, wall_ns=100),
            dict(result, lines=["SOAK_READY target_seconds=16", *result["lines"][1:]]),
            dict(result, lines=[*result["lines"][:-2], result["lines"][-2].replace("leaked_gpu=0", "leaked_gpu=1"), "SOAK_OK"]),
            dict(result, soak_markers=[]),
        ):
            self.assertFalse(verify_soak_receipt(changed, 15)[0])

    def test_no_ticks_or_elapsed_only_cannot_qualify_two_hours(self):
        result = receipt()
        result["lines"] = [result["lines"][0], result["lines"][-2], "SOAK_OK"]
        result["soak_markers"] = [result["soak_markers"][0], {"line_index": 1, "observed_ns": 7201 * NS}]
        self.assertEqual(verify_soak_receipt(result, 7200), (False, 7200 * NS))

    def test_reject_sparse_native_ticks_even_with_host_wall(self):
        result = receipt()
        result["lines"] = ["SOAK_READY target_seconds=7200", "SOAK_TICK tick=0 elapsed_s=7200 frames=20", "SOAK_SUMMARY elapsed_ns=7200000000000 frames=20 leaked_leases=0 leaked_gpu=0", "SOAK_OK"]
        result["soak_markers"] = [{"line_index": i, "observed_ns": (1 if i == 0 else 7201) * NS} for i in range(3)]
        self.assertEqual(verify_soak_receipt(result, 7200), (False, 7200 * NS))

    def test_duplicate_missing_stale_or_inconsistent_tick_fails(self):
        for mutant in (
            "SOAK_TICK tick=0 elapsed_s=2 frames=40",  # duplicate index
            "SOAK_TICK tick=3 elapsed_s=2 frames=40",  # missing index
            "SOAK_TICK tick=1 elapsed_s=-1 frames=40", # backwards time
            "SOAK_TICK tick=1 elapsed_s=2 frames=20", # no frame progress
            "SOAK_TICK tick=1 elapsed_s=2 frames=41", # exceeds native batch
            "SOAK_TICK tick=1 elapsed_s=2 frames=40 frames=40", # duplicate key
        ):
            result = receipt(15, 15 * NS)
            result["lines"][2] = mutant
            with self.subTest(mutant=mutant):
                self.assertFalse(verify_soak_receipt(result, 15)[0])
        result = receipt(15, 15 * NS)
        result["lines"][-2] = result["lines"][-2].replace("frames=180", "frames=200")
        self.assertFalse(verify_soak_receipt(result, 15)[0])

    def test_continuous_but_sparse_batches_are_not_full_workload(self):
        result = receipt(15, 15 * NS)
        for i in range(1, len(result["lines"]) - 2):
            result["lines"][i] = result["lines"][i].replace(f"frames={i * 20}", f"frames={i}")
        result["lines"][-2] = result["lines"][-2].replace("frames=180", "frames=9")
        self.assertFalse(verify_soak_receipt(result, 15)[0])

    def test_stalled_host_or_delayed_log_dump_fails(self):
        result = receipt(15, 15 * NS)
        # Native timing is syntactically continuous but marker observation was
        # stalled and bunched into a single late dump.
        for marker in result["soak_markers"][1:]:
            marker["observed_ns"] = 16 * NS
        self.assertFalse(verify_soak_receipt(result, 15)[0])
        result = receipt(15, 15 * NS)
        result["soak_markers"][2]["line_index"] = result["soak_markers"][1]["line_index"]
        self.assertFalse(verify_soak_receipt(result, 15)[0])


class FrameSampleTests(unittest.TestCase):
    def test_requires_every_planned_frame_plus_warmup(self):
        self.assertTrue(complete_frame_sample({"frames": "60", "receipts": "61", "intervals": "60"}, 60))
        self.assertFalse(complete_frame_sample({"frames": "180", "receipts": "107", "intervals": "106"}, 180))
        self.assertFalse(complete_frame_sample({"frames": "60", "receipts": "61", "intervals": "59"}, 60))
        self.assertFalse(complete_frame_sample({"frames": "60", "receipts": "bad", "intervals": "60"}, 60))
        self.assertFalse(complete_frame_sample({}, 60))

    def test_live_requires_actual_duration_and_cadence(self):
        summary = {"frames": "180", "receipts": "181", "intervals": "180", "wall_ns": "3000000000", "dt_p95_ns": "16666667"}
        self.assertTrue(verified_live_sample(summary, 180))
        for key, bad in (("wall_ns", "100"), ("dt_p95_ns", "33000000"), ("dt_p95_ns", "0")):
            self.assertFalse(verified_live_sample({**summary, key: bad}, 180))
        self.assertFalse(verified_live_sample({k:v for k,v in summary.items() if k != "wall_ns"}, 180))

    def test_idle_requires_actual_window_duration_and_native_quiet(self):
        lines = ["IDLE_READY submits0=1 encodes0=1 native_link=1 needs_disarm=0",
                 "IDLE_WINDOW_END wall_ns=4000000000",
                 "IDLE_DONE wall_ns=4000000000 submits_delta=0 encodes_delta=0 disarmed=1 leaked_leases=0 leaked_gpu=0",
                 "IDLE_NATIVE before=1 after=1 needs_before=0 needs_after=0 delivered_ticks=0 quiet=1"]
        good = dict(lines=lines, exit_code=0, cleanup_verified=True, wall_ns=6 * NS,
                    idle_markers=[{"line_index": i, "observed_ns": t} for i,t in enumerate((NS, 5*NS, 5*NS+100_000_000))],
                    cpu_window={"start_ns": NS+50_000_000, "end_ns": 5*NS-100_000_000, "duration_ns": 3_850_000_000},
                    window_cpu_pct=0.2, total_cpu_pct=0.1)
        self.assertTrue(verified_idle_sample(good, 4))
        for mutant in (
            {**good, "window_cpu_pct": None}, {**good, "window_cpu_pct": -1},
            {**good, "window_cpu_pct": float("nan")}, {**good, "wall_ns": 2 * NS},
            {**good, "lines": [lines[0], lines[1], lines[2].replace("4000000000", "300"), lines[3]]},
            {**good, "lines": [lines[0], lines[1], lines[2].replace("submits_delta=0", "submits_delta=1"), lines[3]]},
            {**good, "lines": [lines[0], lines[1], lines[2]+" submits_delta=0", lines[3]]},
            {**good, "lines": [lines[0], lines[1], lines[2].replace(" leaked_gpu=0", ""), lines[3]]},
            {**good, "lines": [lines[0], lines[1], lines[2], lines[3].replace("delivered_ticks=0", "delivered_ticks=1")]},
            {**good, "idle_markers": []}, {**good, "cpu_window": None},
            {**good, "lines": [lines[0]+" submits0=2", *lines[1:]]},
            {**good, "cpu_window": {"start_ns": 2*NS, "end_ns": 5*NS, "duration_ns": 3*NS}},
            {**good, "cpu_window": {"start_ns": NS, "end_ns": 4*NS, "duration_ns": 3*NS}},
            {**good, "cpu_window": {"start_ns": NS, "end_ns": 5*NS+1, "duration_ns": 4*NS+1}},
            {**good, "cpu_window": {"start_ns": NS, "end_ns": 5*NS, "duration_ns": 1}},
            {**good, "idle_markers": [{"line_index": i, "observed_ns": NS} for i in range(3)]},
            {**good, "lines": [lines[0], lines[1].replace("4000000000", "3999999999"), *lines[2:]]},
            {**good, "lines": lines[1:]},
        ):
            self.assertFalse(verified_idle_sample(mutant, 4), mutant)

    def test_missing_leak_counters_are_not_zero(self):
        good = {"leaked_leases":"0", "leaked_gpu":"0"}
        self.assertTrue(verified_zero_leaks(good, good))
        self.assertFalse(verified_zero_leaks(good, {"leaked_leases":"0"}))
        self.assertFalse(verified_zero_leaks(good, {**good, "leaked_gpu":"-1"}))


class CycleSampleTests(unittest.TestCase):
    def test_skipped_mandatory_phase_is_not_passed(self):
        self.assertFalse(complete_cycle_sample(None))
        self.assertFalse(complete_cycle_sample({"exit_code": 0, "lines": []}))

    def test_skip_cycles_keeps_otherwise_green_main_nonzero(self):
        def phase(lines, **overrides):
            return dict({"exit_code": 0, "native_exit_code": 0, "failure_reason": None,
                         "timed_out": False, "cleanup_verified": True, "signal_errors": [],
                         "lines": lines, "stderr": "", "wall_ns": 17 * NS,
                         "soak_markers": [], "window_cpu_pct": 0.2,
                         "total_cpu_pct": 0.2, "ru_maxrss_bytes": 1024,
                         "rusage_last": None, "footprint": None}, **overrides)
        bench = phase(["COLD_SUMMARY p95_ns=100000000", "INPUT_SUMMARY p95_ns=10000000", "SYNC_BURST frames=60 failed=0 dt_p95_ns=16666667", "PIPE_BURST frames=60 receipts=61 intervals=60 dt_p95_ns=16666667", "BENCH_MEM leaked_leases=0 leaked_gpu=0"])
        idle = phase(["IDLE_DONE wall_ns=4000000000 submits_delta=0 encodes_delta=0 disarmed=1", "IDLE_NATIVE before=1 after=1 needs_before=0 needs_after=0 delivered_ticks=0 quiet=1"])
        live = phase(["LIVE_DONE frames=180 receipts=181 intervals=180"])
        soak = phase([])
        soak.update(receipt(15, 15 * NS))
        with tempfile.TemporaryDirectory() as td:
            report = Path(td) / "report.json"
            with patch("soak_runner.run_phase_with_probe", side_effect=[bench, idle, live, soak]), patch.object(sys, "argv", ["soak_runner", sys.executable, "--skip-cycles", "--json-out", str(report)]), contextlib.redirect_stdout(io.StringIO()):
                self.assertEqual(main(), 1)
            result = json.loads(report.read_text())
            self.assertEqual(result["phases"]["cycles"]["status"], "SKIPPED")
            self.assertFalse(result["verdict"]["cycles_100_pass"])
            self.assertTrue(result["verdict"]["soak_receipt_pass"])
            self.assertTrue(result["phases"]["idle"]["native_idle_pass"])

    def test_requires_full_success_and_terminal_receipt(self):
        good = {"exit_code": 0, "cleanup_verified": True, "lines": ["CYCLES_SUMMARY completed=100 target=100 failed=0 leaked_leases=0 leaked_gpu=0", "CYCLES_100_OK"]}
        self.assertTrue(complete_cycle_sample(good))
        self.assertFalse(complete_cycle_sample(dict(good, exit_code=1)))
        self.assertFalse(complete_cycle_sample(dict(good, lines=[good["lines"][0].replace("completed=100", "completed=97"), "CYCLES_100_OK"])))


class PhaseRunnerTests(unittest.TestCase):
    def run_script(self, body, **kwargs):
        with tempfile.TemporaryDirectory() as td:
            script = Path(td) / "fixture"
            script.write_text(f"#!{sys.executable}\n" + body)
            script.chmod(0o700)
            return run_phase_with_probe(str(script), {}, **kwargs)

    def test_idle_sampling_stops_at_pre_teardown_window_end(self):
        with patch("soak_runner.read_proc_rusage", return_value={"user_ns": 1, "sys_ns": 1}):
            result = self.run_script(
                "import time\nprint('IDLE_READY submits0=1', flush=True)\ntime.sleep(0.7)\n"
                "print('IDLE_WINDOW_END wall_ns=700000000', flush=True)\ntime.sleep(0.5)\n"
                "print('IDLE_DONE wall_ns=700000000', flush=True)\ntime.sleep(0.3)\n",
                ready_prefix="IDLE_READY", timeout_s=3)
        self.assertEqual(result["exit_code"], 0)
        self.assertEqual(len(result["idle_markers"]), 3)
        ready, end, done = [m["observed_ns"] for m in result["idle_markers"]]
        cpu = result["cpu_window"]
        self.assertLessEqual(ready, cpu["start_ns"])
        self.assertLessEqual(cpu["end_ns"], end)
        self.assertGreater(done - cpu["end_ns"], 400_000_000)
        self.assertGreater(cpu["duration_ns"], 400_000_000)

    def test_dual_stream_drain_and_partial_stdout_line(self):
        result = self.run_script("import os\nos.write(1,b'partial')\nos.write(2,b'x'*262144)\nos.write(1,b'-line\\nlast')\n", timeout_s=2)
        self.assertEqual(result["exit_code"], 0)
        self.assertEqual(result["lines"], ["partial-line", "last"])
        self.assertEqual(len(result["stderr"]), 262144)
        self.assertTrue(result["cleanup_verified"])

    def test_timeout_does_not_wait_for_partial_line_or_closed_streams(self):
        for first in ("os.write(1,b'partial')", "os.close(1); os.close(2)"):
            before = time.monotonic()
            result = self.run_script(f"import os,time\n{first}\ntime.sleep(30)\n", timeout_s=0.2)
            self.assertEqual(result["exit_code"], 124)
            self.assertEqual(result["failure_reason"], "phase_timeout")
            self.assertTrue(result["cleanup_verified"])
            self.assertLess(time.monotonic() - before, 5)
        # The partial line is preserved if the child didn't close first.
        result = self.run_script("import os,time\nos.write(1,b'partial')\ntime.sleep(30)\n", timeout_s=0.3)
        self.assertIn("partial", result["lines"])

    def test_ready_deadline_and_stalled_progress_abort(self):
        result = self.run_script("import time\ntime.sleep(30)\n", ready_prefix="SOAK_READY", ready_timeout_s=0.2, timeout_s=2)
        self.assertEqual(result["failure_reason"], "ready_timeout")
        self.assertTrue(result["cleanup_verified"])
        result = self.run_script("import os,time\nos.write(1,b'SOAK_READY target_seconds=15\\nSOAK_TICK tick=0 elapsed_s=0 frames=20\\n')\ntime.sleep(30)\n", ready_prefix="SOAK_READY", progress_timeout_s=0.2, timeout_s=2)
        self.assertEqual(result["failure_reason"], "progress_timeout")
        self.assertEqual([m["line_index"] for m in result["soak_markers"]], [0, 1])
        self.assertTrue(result["cleanup_verified"])

    def test_duplicate_tick_aborts_early_even_if_output_continues(self):
        result = self.run_script("import os,time\nos.write(1,b'SOAK_READY target_seconds=15\\nSOAK_TICK tick=0 elapsed_s=0 frames=20\\nSOAK_TICK tick=0 elapsed_s=0 frames=20\\n')\ntime.sleep(30)\n", ready_prefix="SOAK_READY", progress_timeout_s=0.3, timeout_s=2)
        self.assertEqual(result["failure_reason"], "invalid_soak_progress")
        self.assertTrue(result["cleanup_verified"])
        self.assertEqual(len(result["soak_markers"]), 3)

    def test_partial_failed_tick_preserves_native_summary(self):
        result = self.run_script("import os\nos.write(1,b'SOAK_READY target_seconds=15\\nSOAK_TICK tick=0 elapsed_s=0 frames=20\\nSOAK_TICK tick=1 elapsed_s=0 frames=20\\nSOAK_SUMMARY elapsed_ns=100000000 frames=20 leaked_leases=0 leaked_gpu=0\\nSOAK_FAIL\\n')\nraise SystemExit(1)\n", ready_prefix="SOAK_READY", progress_timeout_s=0.3, timeout_s=2)
        self.assertEqual(result["native_exit_code"], 1)
        self.assertIsNone(result["failure_reason"])
        self.assertEqual(verify_soak_receipt(result, 15), (False, 100_000_000))

    def test_missing_ready_normal_exit_is_not_green(self):
        result = self.run_script("print('ordinary output')\n", ready_prefix="SOAK_READY", timeout_s=2)
        self.assertEqual(result["failure_reason"], "missing_ready")
        self.assertEqual(result["native_exit_code"], 0)
        self.assertNotEqual(result["exit_code"], 0)

    def test_ignoring_term_still_has_bounded_kill_and_reap(self):
        result = self.run_script("import os,signal,time\nsignal.signal(signal.SIGTERM,signal.SIG_IGN)\nos.write(1,b'owned-ready\\n')\ntime.sleep(30)\n", timeout_s=0.5)
        self.assertEqual(result["failure_reason"], "phase_timeout")
        self.assertEqual(result["native_exit_code"], -9)
        self.assertTrue(result["cleanup_verified"])

    def test_capture_limit_and_owned_teardown(self):
        result = self.run_script("import os,time\nos.write(2,b'x'*65536)\ntime.sleep(30)\n", timeout_s=2, max_capture_bytes=8192)
        self.assertEqual(result["failure_reason"], "capture_limit")
        self.assertEqual(result["exit_code"], 125)
        self.assertEqual(len(result["stderr"]), 8192)
        self.assertTrue(result["cleanup_verified"])




class NativeIdleWitnessTests(unittest.TestCase):
    def test_requires_exact_native_state_not_engine_disarm(self):
        from soak_runner import verified_idle_native
        good = "IDLE_NATIVE before=1 after=1 needs_before=0 needs_after=0 delivered_ticks=0 quiet=1"
        self.assertTrue(verified_idle_native([good])[0])
        for lines in [
            [], [good, good], [good + " after=1"],
            [good.replace("after=1", "after=5")],
            [good.replace("needs_before=0", "needs_before=1")],
            [good.replace("delivered_ticks=0", "delivered_ticks=1")],
        ]:
            self.assertFalse(verified_idle_native(lines)[0])


if __name__ == "__main__":
    unittest.main()
