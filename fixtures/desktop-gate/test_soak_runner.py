"""Regression tests for the Mac #20 soak evidence boundary."""
import unittest

from soak_runner import complete_frame_sample, verify_soak_receipt


def receipt(seconds=7200, elapsed_ns=7_200_000_000_000):
    return {
        "exit_code": 0,
        "wall_ns": elapsed_ns + 1_000_000_000,
        "lines": [
            f"SOAK_READY target_seconds={seconds}",
            f"SOAK_SUMMARY elapsed_ns={elapsed_ns} frames=100 leaked_leases=0 leaked_gpu=0",
            "SOAK_OK",
        ],
    }


class SoakReceiptTests(unittest.TestCase):
    def test_measured_success(self):
        self.assertEqual(verify_soak_receipt(receipt(), 7200), (True, 7_200_000_000_000))
        self.assertEqual(verify_soak_receipt(receipt(15, 15_200_000_000), 15), (True, 15_200_000_000))

    def test_requested_duration_is_not_observed_duration(self):
        self.assertEqual(verify_soak_receipt(receipt(elapsed_ns=15_000_000_000), 7200), (False, 15_000_000_000))

    def test_exit_or_teardown_failure(self):
        for result in (dict(receipt(), exit_code=1), dict(receipt(), lines=receipt()["lines"][:-1])):
            with self.subTest(result=result):
                self.assertEqual(verify_soak_receipt(result, 7200), (False, 7_200_000_000_000))

    def test_failed_soak_retains_actual_elapsed(self):
        failed = receipt(15, 13_259_963_583)
        failed["exit_code"] = 1
        failed["lines"][-1] = "SOAK_FAIL"
        self.assertEqual(verify_soak_receipt(failed, 15), (False, 13_259_963_583))

    def test_missing_duplicate_or_malformed_summary(self):
        result = receipt()
        for summary in ([], [result["lines"][1]] * 2, ["SOAK_SUMMARY elapsed_ns=bad"], ["SOAK_SUMMARY elapsed_ns=7200000000000 frames=100"]):
            with self.subTest(summary=summary):
                self.assertFalse(verify_soak_receipt(dict(result, lines=[result["lines"][0], *summary, "SOAK_OK"]), 7200)[0])

    def test_missing_or_inconsistent_witness(self):
        result = receipt()
        for changed in (
            dict(result, wall_ns=100),
            dict(result, lines=["SOAK_READY target_seconds=15", *result["lines"][1:]]),
            dict(result, lines=[result["lines"][0], result["lines"][1].replace("frames=100", "frames=0"), "SOAK_OK"]),
            dict(result, lines=[result["lines"][0], result["lines"][1].replace("leaked_gpu=0", "leaked_gpu=1"), "SOAK_OK"]),
        ):
            with self.subTest(changed=changed):
                self.assertFalse(verify_soak_receipt(changed, 7200)[0])


class FrameSampleTests(unittest.TestCase):
    def test_requires_every_planned_frame_plus_warmup(self):
        self.assertTrue(complete_frame_sample({"frames": "60", "receipts": "61", "intervals": "60"}, 60))
        # Real baseline partial sample: a short p95 from only displayed receipts is not proof of full rate.
        self.assertFalse(complete_frame_sample({"frames": "180", "receipts": "107", "intervals": "106"}, 180))
        self.assertFalse(complete_frame_sample({"frames": "60", "receipts": "61", "intervals": "59"}, 60))
        self.assertFalse(complete_frame_sample({"frames": "60", "receipts": "bad", "intervals": "60"}, 60))
        self.assertFalse(complete_frame_sample({}, 60))


if __name__ == "__main__":
    unittest.main()
