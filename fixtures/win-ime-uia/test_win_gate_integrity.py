"""Offline positive/negative acceptance evidence tests; no Windows device needed."""
import unittest

from win_gate_integrity import audit_native_evidence, ordered_markers_once


CEILINGS = {
    "idle_cpu_pct": 1.0,
    "live_cpu_pct": 5.0,
    "frame_interval_p95_ms": 16.7,
    "window_cycles": 100,
    "full_soak_seconds": 7200,
}


def good_report(seconds=60):
    leak = {"leaked_leases": "0", "leaked_gpu": "0"}
    complete = {"exit_code": 0, "completion_marker": True}
    bench = {
        **complete,
        "bench_mem": dict(leak),
        "sync_burst": {"frames": "60", "failed": "0", "dt_p95_ns": "16000000"},
        "pipe_burst": {"frames": "60", "dt_p95_ns": "16000000"},
    }
    for prefix, count in (("cold", 10), ("input", 20)):
        bench[prefix + "_trials"] = [{"idx": str(i), "ns": "1000", "ok": "1"} for i in range(count)]
        bench[prefix + "_summary"] = {"trials": str(count), "passed": str(count), "failed": "0"}
    ticks = [
        {"tick": str(i), "elapsed_s": str(i + 1), "frames": str(60 * (i + 1))}
        for i in range(seconds)
    ]
    return {
        "idle_seconds_requested": 20, "live_seconds_requested": 15,
        "soak_seconds_requested": seconds,
        "phases": {
            "bench": bench,
            "idle": {
                **complete, "window_cpu_measured": True, "idle_cpu_pct": 0.0,
                "idle_done": {
                    **leak, "wall_ns": "20000000000", "submits_delta": "0",
                    "encodes_delta": "0", "disarmed": "1",
                },
            },
            "live": {
                **complete, "window_cpu_measured": True, "live_total_cpu_pct": 4.0,
                "live_app_cpu_pct": 0.0,
                "live_done": {
                    "frames": "900", "receipts": "901", "intervals": "900",
                    "wall_ns": "15000000000", "dt_p95_ns": "16000000",
                },
            },
            "cycles": {
                **complete,
                "summary": {**leak, "target": "100", "completed": "100", "failed": "0"},
            },
            "soak": {
                **complete, "process_wall_s": seconds + 0.5, "ticks": ticks,
                "summary": {**leak, "elapsed_ns": str(seconds * 1_000_000_000), "frames": str(seconds * 60)},
            },
        },
    }


class GateEvidenceTests(unittest.TestCase):
    def test_native_markers_must_be_exact_unique_and_ordered(self):
        markers = ("SOAK_READY", "SOAK_SUMMARY", "SOAK_OK")
        self.assertTrue(ordered_markers_once(
            ["SOAK_READY target=60", "SOAK_TICK tick=0", "SOAK_SUMMARY elapsed_ns=60", "SOAK_OK"],
            *markers,
        ))
        for lines in (
            ["SOAK_READY", "SOAK_OK"],
            ["SOAK_SUMMARY", "SOAK_READY", "SOAK_OK"],
            ["SOAK_READY", "SOAK_SUMMARY", "SOAK_SUMMARY", "SOAK_OK"],
            ["SOAK_READY", "SOAK_SUMMARY", "SOAK_OK_EXTRA"],
        ):
            self.assertFalse(ordered_markers_once(lines, *markers))
    def test_short_actual_receipt_is_not_full_or_physical(self):
        result = audit_native_evidence(good_report(), CEILINGS)
        self.assertTrue(result["native_evidence_complete"])
        self.assertEqual(result["soak_status"], "PARTIAL_PENDING_2H_SOAK")
        self.assertFalse(result["full_2h_soak_complete"])
        self.assertTrue(result["diagnostic_metrics_pass"])
        self.assertFalse(result["live_receipt_ledger_verified"])
        self.assertFalse(result["strict_scoped_evidence_pass"])
        self.assertFalse(result["formal_qualification_pass"])

    def test_actual_full_receipt_only_marks_soak(self):
        result = audit_native_evidence(good_report(7200), CEILINGS)
        self.assertTrue(result["full_2h_soak_complete"])
        self.assertTrue(result["native_evidence_complete"])
        self.assertEqual(result["soak_status"], "COMPLETE_2H_SOAK")
        self.assertEqual(result["physical_display_witness"], "BLOCKED_NO_DXGI_PRESENT_WITNESS")
        self.assertTrue(result["diagnostic_metrics_pass"])
        self.assertFalse(result["live_receipt_ledger_verified"])
        self.assertFalse(result["strict_scoped_evidence_pass"])
        self.assertFalse(result["formal_qualification_pass"])

    def test_requested_2h_but_short_execution_fails(self):
        r = good_report(15)
        r["soak_seconds_requested"] = 7200
        result = audit_native_evidence(r, CEILINGS)
        self.assertFalse(result["native_evidence_complete"])
        self.assertFalse(result["full_2h_soak_complete"])
        self.assertEqual(result["soak_status"], "INCOMPLETE_SOAK")

    def test_missing_or_failed_soak_markers_fail(self):
        for key, value in (("completion_marker", False), ("exit_code", 1)):
            r = good_report(7200)
            r["phases"]["soak"][key] = value
            result = audit_native_evidence(r, CEILINGS)
            self.assertFalse(result["native_evidence_complete"])
            self.assertFalse(result["full_2h_soak_complete"])

    def test_absent_leak_counter_not_default_zero(self):
        r = good_report()
        del r["phases"]["idle"]["idle_done"]["leaked_gpu"]
        result = audit_native_evidence(r, CEILINGS)
        self.assertFalse(result["zero_leaks_pass"])
        self.assertFalse(result["native_evidence_complete"])

    def test_driver_cpu_is_included_and_missing_timestamps_fail(self):
        r = good_report()
        r["phases"]["live"]["live_total_cpu_pct"] = 6.982
        self.assertFalse(audit_native_evidence(r, CEILINGS)["strict_process_cpu_pass"])
        self.assertFalse(audit_native_evidence(r, CEILINGS)["strict_scoped_evidence_pass"])
        r["phases"]["live"]["live_total_cpu_pct"] = 0
        r["phases"]["idle"]["window_cpu_measured"] = False
        self.assertFalse(audit_native_evidence(r, CEILINGS)["strict_process_cpu_pass"])
        self.assertFalse(audit_native_evidence(r, CEILINGS)["strict_scoped_evidence_pass"])

    def test_pipeline_cannot_substitute_for_retained_timing(self):
        r = good_report()
        r["phases"]["bench"]["sync_burst"]["dt_p95_ns"] = "32378500"
        self.assertFalse(audit_native_evidence(r, CEILINGS)["retained_fence_cadence_pass"])

    def test_synthetic_frame_cadence_live_shortfall_fails(self):
        r = good_report()
        r["phases"]["live"]["live_done"]["dt_p95_ns"] = "62413300"
        self.assertFalse(audit_native_evidence(r, CEILINGS)["live_fence_cadence_pass"])

    def test_live_ledger_counts_and_actual_elapsed_floor(self):
        for key, bad_value in (
            ("receipts", "902"), ("receipts", "900"), ("intervals", "901"),
            ("intervals", "899"), ("wall_ns", "1"),
            ("wall_ns", "14983333332"),
        ):
            r = good_report()
            r["phases"]["live"]["live_done"][key] = bad_value
            result = audit_native_evidence(r, CEILINGS)
            self.assertFalse(result["native_evidence_complete"], key)
            self.assertFalse(result["strict_scoped_evidence_pass"], key)
    def test_skip_cycles_and_missing_trials_fail(self):
        r = good_report()
        del r["phases"]["cycles"]
        result = audit_native_evidence(r, CEILINGS)
        self.assertFalse(result["cycles_100_pass"])
        self.assertFalse(result["native_evidence_complete"])
        r = good_report()
        r["phases"]["bench"]["cold_trials"].pop()
        self.assertFalse(audit_native_evidence(r, CEILINGS)["native_evidence_complete"])

    def test_sparse_duplicate_nonmonotonic_or_short_process_wall_fail(self):
        for defect in ("sparse", "duplicate", "nonmonotonic", "wall"):
            r = good_report(60)
            soak = r["phases"]["soak"]
            if defect == "sparse":
                soak["ticks"][20]["elapsed_s"] = "29"
            elif defect == "duplicate":
                soak["ticks"][20]["tick"] = "19"
            elif defect == "nonmonotonic":
                soak["ticks"][20]["frames"] = "100"
            else:
                soak["process_wall_s"] = 0.1
            result = audit_native_evidence(r, CEILINGS)
            self.assertFalse(result["soak_requested_met"], defect)
            self.assertFalse(result["native_evidence_complete"], defect)


if __name__ == "__main__":
    unittest.main()