"""Offline regression test for historical RC-21 evidence admission."""
from hashlib import sha256
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

from check_rc21_manifest import MANIFEST, RAW_MANIFEST, verify, verify_raw_crlf


class HistoricalManifestTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.repo = Path(self.temp.name) / "repo"
        self.repo.mkdir()
        self.git("init", "-q")
        self.git("config", "user.name", "Fixture")
        self.git("config", "user.email", "fixture@example.invalid")
        self.git("config", "commit.gpgsign", "false")
        files = {
            "docs/compatibility-matrix.md": b"historic docs\n",
            "patches/host.patch": b"historic patch\n",
            "evidence/report.txt": b"historic evidence\n",
        }
        for name, data in files.items():
            self.write(name, data)
        self.write(MANIFEST, "".join(
            f"{sha256(data).hexdigest()}  {name}\n" for name, data in files.items()
        ).encode())
        self.git("add", ".")
        self.git("commit", "-qm", "historic snapshot")
        self.pin = self.git("rev-parse", "HEAD").strip()

    def git(self, *args):
        return subprocess.check_output(["git", "-C", str(self.repo), *args], text=True)

    def write(self, name, data):
        path = self.repo / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)

    def test_current_docs_and_patches_can_evolve(self):
        self.write("docs/compatibility-matrix.md", b"new docs\n")
        self.write("patches/host.patch", b"new patch\n")
        self.assertEqual(verify(self.repo, self.pin), 3)

    def test_modified_manifest_is_refused(self):
        self.write(MANIFEST, b"\n")
        with self.assertRaisesRegex(ValueError, "manifest changed"):
            verify(self.repo, self.pin)

    def test_modified_archived_evidence_is_refused(self):
        self.write("evidence/report.txt", b"rewritten evidence")
        with self.assertRaisesRegex(ValueError, "archived evidence changed"):
            verify(self.repo, self.pin)

    def test_linked_archived_evidence_is_refused(self):
        (self.repo / "evidence/report.txt").unlink()
        (self.repo / "evidence/report.txt").symlink_to("../docs/compatibility-matrix.md")
        with self.assertRaisesRegex(ValueError, "linked"):
            verify(self.repo, self.pin)

    def test_shallow_missing_history_fails_closed(self):
        self.write("docs/compatibility-matrix.md", b"new docs\n")
        self.git("add", ".")
        self.git("commit", "-qm", "later")
        shallow = Path(self.temp.name) / "shallow"
        subprocess.run(["git", "clone", "--quiet", "--depth=1", self.repo.as_uri(), str(shallow)],
                       check=True)
        with self.assertRaisesRegex(ValueError, "fetch --depth=1 origin"):
            verify(shallow, self.pin)

    def test_corrupt_historical_blob_is_refused(self):
        self.write(MANIFEST, (
            "0" * 64 + "  docs/compatibility-matrix.md\n"
        ).encode())
        self.git("add", MANIFEST)
        self.git("commit", "-qm", "invalid manifest")
        invalid = self.git("rev-parse", "HEAD").strip()
        with self.assertRaisesRegex(ValueError, "historical checksum mismatch"):
            verify(self.repo, invalid)


    def test_exact_raw_archive_is_required(self):
        data = b"raw log\r\n"
        raw_name = "live-native.stdout"
        raw_path = str(Path(RAW_MANIFEST).parent / raw_name)
        manifest = f"{sha256(data).hexdigest()}  {raw_name}\r\n".encode()
        self.write(raw_path, data)
        self.write(RAW_MANIFEST, manifest)
        with patch("check_rc21_manifest.RAW_MANIFEST_SHA256", sha256(manifest).hexdigest()):
            self.assertTrue(verify_raw_crlf(self.repo))
            self.write(raw_path, b"altered log")
            with self.assertRaisesRegex(ValueError, "archived evidence changed"):
                verify_raw_crlf(self.repo)
            self.write(raw_path, data)
            self.write(RAW_MANIFEST, manifest.replace(b"\r\n", b"\n"))
            with self.assertRaisesRegex(ValueError, "archival manifest changed"):
                verify_raw_crlf(self.repo)


if __name__ == "__main__":
    unittest.main()
