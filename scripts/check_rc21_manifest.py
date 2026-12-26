"""Verify archived RC-21 evidence against its original immutable Git tree."""
from hashlib import sha256
from pathlib import Path, PurePosixPath
import re
import subprocess
import sys

REVISION = "1564d5ba2ba5c077f35b819400da6ab93cb2e49c"
MANIFEST = "evidence/rc-21-matrix/manifest.sha256"
RAW_MANIFEST = "evidence/gate20-readiness-win-20261226/raw.sha256"
RAW_MANIFEST_SHA256 = "99822475222fd1610bf5adeecfdb3c931c0306af2b600a3fc87286ea91d14d6e"


def git(repo, *args):
    return subprocess.check_output(
        ["git", "--no-replace-objects", "-C", str(repo), *args],
        stderr=subprocess.DEVNULL,
    )


def historical_blob(repo, revision, name):
    entry = git(repo, "ls-tree", revision, "--", name)
    if not entry.startswith((b"100644 blob ", b"100755 blob ")):
        raise ValueError(f"missing or non-regular historical blob: {name}")
    return git(repo, "cat-file", "blob", f"{revision}:{name}")


def regular_bytes(repo, name):
    path = repo
    for part in PurePosixPath(name).parts:
        path = path / part
        if path.is_symlink():
            raise ValueError(f"linked archived evidence: {name}")
    if not path.is_file():
        raise ValueError(f"missing or non-regular archived evidence: {name}")
    return path.read_bytes()


def verify(repo, revision=REVISION):
    # No revision discovery or implicit network; a shallow clone may omit the
    # historical object. The caller must deliberately fetch it in that case.
    try:
        git(repo, "cat-file", "-e", f"{revision}^{{commit}}")
    except subprocess.CalledProcessError as exc:
        raise ValueError(
            f"historical RC-21 revision unavailable; git fetch --depth=1 origin {revision}"
        ) from exc

    manifest = historical_blob(repo, revision, MANIFEST)
    if manifest != regular_bytes(repo, MANIFEST):
        raise ValueError("historical RC-21 manifest changed")
    seen = set()
    for line in manifest.decode("ascii").splitlines():
        match = re.fullmatch(r"([0-9a-f]{64})  ([A-Za-z0-9._/-]+)", line)
        if not match:
            raise ValueError("invalid historical manifest entry")
        expected, name = match.groups()
        parts = name.split("/")
        if parts[0] not in {"docs", "patches", "evidence"} or any(
            part in {"", ".", ".."} for part in parts
        ) or name in seen:
            raise ValueError(f"invalid or duplicate historical path: {name}")
        seen.add(name)
        original = historical_blob(repo, revision, name)
        if sha256(original).hexdigest() != expected:
            raise ValueError(f"historical checksum mismatch: {name}")
        # Retained receipts and logs are immutable. Live docs and patches can
        # evolve; their current native staging/release gates are independent.
        if parts[0] == "evidence" and sha256(regular_bytes(repo, name)).hexdigest() != expected:
            raise ValueError(f"archived evidence changed: {name}")
    if not seen:
        raise ValueError("empty historical manifest")
    return len(seen)


def verify_raw_crlf(repo):
    """The original raw Windows manifest is archival bytes, not normalized text."""
    manifest = regular_bytes(repo, RAW_MANIFEST)
    if sha256(manifest).hexdigest() != RAW_MANIFEST_SHA256:
        raise ValueError("raw Windows archival manifest changed")
    directory = PurePosixPath(RAW_MANIFEST).parent
    for line in manifest.decode("ascii").splitlines():
        expected, name = line.split("  ", 1)  # Exact pinned manifest contains three basenames.
        if sha256(regular_bytes(repo, str(directory / name))).hexdigest() != expected:
            raise ValueError(f"raw Windows archived evidence changed: {name}")
    return True


if __name__ == "__main__":
    try:
        count = verify(Path(__file__).resolve().parent.parent)
    except (ValueError, OSError, subprocess.CalledProcessError) as exc:
        print(f"FAIL: {exc}", file=sys.stderr)
        raise SystemExit(1)
    print(f"OK: {count} historical RC-21 entries verified at {REVISION}; archived evidence unchanged")
