import unittest
from verify_dxgi_present_probe import audit

def transcript():
    lines = ["PROBE remote=0 software=0 vendor=4098 device=1 qpc_freq=1000000",
             "BASE hr=887a000b id=0 refresh=0 sync_refresh=0 qpc=0"]
    for serial in range(1, 5):
        q = serial * 100
        lines += [
            f"SUBMIT epoch=1 serial={serial} before_hr=00000000 before={serial-1} present_hr=00000000 after_hr=00000000 after={serial} qpc={q}",
            f"FENCE epoch=1 serial={serial} qpc={q+1}",
            f"STAT epoch=1 serial={serial} hr=00000000 id={serial} refresh={serial} sync_refresh={serial} qpc={q+2} observed={q+3}",
            f"END epoch=1 serial={serial}",
        ]
    return lines + ["PROBE_END"]

class ProbeTests(unittest.TestCase):
    def test_exact_matches_not_physical(self):
        result = audit(transcript())
        self.assertFalse(result["physical_qualification"])
        self.assertEqual([r["classification"] for r in result["frames"]], ["EXACT_STATS_MATCH"] * 4)

    def test_fence_not_stats(self):
        for defect in ("id=0", "id=2", "qpc=99", "qpc=105", "refresh=0", "hr=887a000b"):
            key = defect.split("=")[0]
            old = {"id":"id=1", "qpc":"qpc=102", "refresh":"refresh=1", "hr":"hr=00000000"}[key]
            lines = transcript()
            lines[4] = lines[4].replace(old, defect, 1)
            self.assertEqual(audit(lines)["frames"][0]["classification"], "UNKNOWN", defect)

    def test_disjoint_then_match_stays_unknown(self):
        lines = transcript()
        lines.insert(4, lines[4].replace("hr=00000000", "hr=887a000b"))
        self.assertEqual(audit(lines)["frames"][0]["classification"], "UNKNOWN")

    def test_present_status_or_invalid_count(self):
        for defect in ("present_hr=087a0001", "after=2", "before=4294967295"):
            lines = transcript()
            key = defect.split("=")[0]
            lines[2] = lines[2].replace({"present_hr":"present_hr=00000000", "after":"after=1", "before":"before=0"}[key], defect)
            self.assertEqual(audit(lines)["frames"][0]["classification"], "UNKNOWN")

    def test_remote_software_are_diagnostic_only(self):
        for flag in ("remote", "software"):
            lines = transcript()
            lines[0] = lines[0].replace(f"{flag}=0", f"{flag}=1")
            self.assertEqual(audit(lines)["frames"][0]["classification"], "REMOTE_OR_SOFTWARE_DIAGNOSTIC_EXACT_STATS_MATCH")

    def test_reject_foreign_missing_duplicate(self):
        for mode in ("foreign", "missing", "duplicate", "key"):
            lines = transcript()
            if mode == "foreign":
                lines[4] = lines[4].replace("serial=1", "serial=2")
            elif mode == "missing":
                del lines[4]
            elif mode == "duplicate":
                lines.insert(4, lines[4])
            else:
                lines[4] += " id=1"
            with self.assertRaises(ValueError, msg=mode):
                audit(lines)

if __name__ == "__main__":
    unittest.main()
