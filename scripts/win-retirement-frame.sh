#!/usr/bin/env bash
# Portable one-flight admission checks; no native SDK, window or GPU.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
shell_source="${1:-}"
if [[ -n "$shell_source" ]]; then shell_source="$(cd "$(dirname "$shell_source")" && pwd)/$(basename "$shell_source")"; fi
work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
patch="$root/patches/blood-v0.0.22-win-present-witness"
cd "$work"
git apply --include=pkg/ui/win/retirement_owner.h --include=pkg/ui/win/retirement_frame.h "$patch.patch"
for file in retirement_owner.h retirement_frame.h; do
    expected="$(awk -v f="pkg/ui/win/$file" '$2==f {print $1}' "$patch.after.sha256")"
    if command -v sha256sum >/dev/null 2>&1; then actual="$(sha256sum "pkg/ui/win/$file" | awk '{print $1}')"
    else actual="$(shasum -a 256 "pkg/ui/win/$file" | awk '{print $1}')"; fi
    [[ -n "$expected" && "$actual" == "$expected" ]]
done
"${CC:-cc}" -std=c11 -O2 -Wall -Wextra -Wshadow -Werror -I pkg/ui/win "$root/fixtures/win-host/retirement_frame_test.c" -o "$work/test"
"$work/test"

# Optional exact staged shell check (source-only, no Windows SDK).
if [[ -n "$shell_source" ]]; then
    python3 - "$shell_source" "$root/patches/blood-v0.0.22-win-input-authority.after.sha256" <<'PY_CHECK'
import hashlib, pathlib, re, sys
source = pathlib.Path(sys.argv[1]).read_bytes()
manifest = pathlib.Path(sys.argv[2]).read_text()
expected = next(line.split()[0] for line in manifest.splitlines() if line.split()[1] == "pkg/ui/win/shell_win.c")
assert hashlib.sha256(source).hexdigest() == expected
body = source.decode().split("uint64_t blood_ui_close(uint64_t host) {", 1)[1].split("\n}\n", 1)[0]
guard = re.search(r"if \(s->retirement_shell\) \{\s*SetLastError\(ERROR_ACCESS_DENIED\);\s*return UI_CLOSE_WRONG_THREAD;\s*\}", body)
assert guard and guard.start() < body.index("ui_host_table_close(")
assert body.count("ui_host_table_close(") == 1
print("STOCK_CLOSE_STRICT_HANDLE_REFUSED_BEFORE_TABLE_CONSUMPTION_OK")
PY_CHECK
fi
