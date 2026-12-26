#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

echo "[1/7] Checking engine/*.blood portability (zero host references)..."
if grep -rnE 'ui\.Window|ui\.WindowHost|MacReceiptHost|vein_host_mac|blood_mac_|host_win|host_linux' engine/*.blood; then
  fail "Host-specific reference found in engine/*.blood"
fi
echo "OK: engine/*.blood has zero host references"

echo "[2/7] Checking native_composite_supported() contract..."
if ! grep -qE '^pub fn native_composite_supported\(\) -> bool \{ false \}$' engine/identity.blood; then
  fail "engine/identity.blood must keep native_composite_supported() returning false"
fi
echo "OK: native_composite_supported() == false"

echo "[3/7] Verifying immutable historical RC-21 manifest..."
PYTHONDONTWRITEBYTECODE=1 python3 scripts/check_rc21_manifest.py

echo "[4/7] Checking evidence/**/*.sha256 hygiene (no AppleDouble ._* entries, LF line endings)..."
if grep -rnE '( |\/)\._' evidence/ --include='*.sha256'; then
  fail "AppleDouble (._*) entry found in evidence/**/*.sha256"
fi
PYTHONDONTWRITEBYTECODE=1 python3 - <<'PY'
import glob, sys
from pathlib import Path
sys.path.insert(0, "scripts")
from check_rc21_manifest import RAW_MANIFEST, verify_raw_crlf

# Preserve this single byte-exact Windows evidence artifact and verify every
# listed raw file instead of normalizing its original CRLF receipt.
try:
    verify_raw_crlf(Path("."))
except (ValueError, OSError) as exc:
    print(f"FAIL: {exc}", file=sys.stderr)
    sys.exit(1)

crlf = []
for path in sorted(glob.glob("evidence/**/*.sha256", recursive=True)):
    if path == RAW_MANIFEST:
        continue
    with open(path, "rb") as f:
        if b"\r\n" in f.read():
            crlf.append(path)
if crlf:
    print("FAIL: CRLF line endings in sha256 manifests:", crlf, file=sys.stderr)
    sys.exit(1)
print("OK: evidence manifests use LF (one verified archival CRLF exception) and contain zero ._* entries")
PY

echo "[5/7] Checking for hardcoded personal user-home paths..."
if git grep -nI -E '(/Users/[A-Za-z0-9._-]+/|[A-Za-z]:[/\\]Users[/\\][A-Za-z0-9._-]+[/\\]|/home/[A-Za-z0-9._-]+/)' -- . ':!scripts/check-invariants.sh'; then
  fail "Hardcoded local user-home path found in tracked files"
fi
echo "OK: zero hardcoded local user-home paths"

echo "[6/7] Checking shell script syntax (bash -n)..."
for script in scripts/*.sh; do
  bash -n "$script"
done
echo "OK: all scripts/*.sh passed bash -n"

echo "[7/7] Checking Python helper syntax (ast.parse)..."
if command -v python3 >/dev/null 2>&1; then
  python3 - <<'PY'
import ast, glob
for path in sorted(glob.glob("scripts/*.py")):
    with open(path, "r", encoding="utf-8") as f:
        ast.parse(f.read(), filename=path)
print("OK: all scripts/*.py parsed cleanly")
PY
fi

echo "ALL_INVARIANTS_OK"
