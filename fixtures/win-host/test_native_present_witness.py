"""Compile and execute the exact platform-independent matcher from the pinned patch."""
from pathlib import Path
import subprocess
import tempfile
import unittest

PATCH = Path(__file__).resolve().parents[2] / "patches/blood-v0.0.22-win-present-witness.patch"

class WitnessTests(unittest.TestCase):
    def test_native_matcher(self):
        section = PATCH.read_text().split("+++ b/pkg/ui/win/present_witness.h\n", 1)[1].split("\ndiff --git ", 1)[0]
        header = "\n".join(line[1:] for line in section.splitlines() if line.startswith("+")) + "\n"
        with tempfile.TemporaryDirectory() as td:
            folder = Path(td)
            (folder / "present_witness.h").write_text(header)
            (folder / "test.c").write_text(r'''
#include "present_witness.h"
#include <assert.h>
int main(void) {
    UiWinWitness w = ui_win_witness_start(true, 7, 8, 100);
    assert(w.state == UI_WIN_WITNESS_PENDING);
    ui_win_witness_observe(&w, true, 7, 99, 120, true);  // stale previous ID
    assert(w.state == UI_WIN_WITNESS_PENDING);
    assert(!ui_win_witness_settled(w, 9, 9));  // GPU signaled, no display conclusion
    ui_win_witness_observe(&w, true, 8, 125, 130, true);
    assert(w.state == UI_WIN_WITNESS_EXACT && w.observed_ns == 125);
    assert(!ui_win_witness_settled(w, 8, 9));  // display known, GPU still owns resources
    assert(ui_win_witness_settled(w, 9, 9));
    assert(!ui_win_witness_settled(w, UINT64_MAX, 9));
    w = ui_win_witness_start(true, 7, 8, 100);
    ui_win_witness_observe(&w, true, 9, 125, 130, true);
    assert(w.state == UI_WIN_WITNESS_UNKNOWN && w.observed_ns == 0);
    ui_win_witness_observe(&w, true, 8, 125, 130, true);
    assert(w.state == UI_WIN_WITNESS_UNKNOWN);
    assert(!ui_win_witness_settled(w, 8, 9));
    assert(ui_win_witness_settled(w, 9, 9));
    w = ui_win_witness_start(true, 7, 8, 100);
    ui_win_witness_observe(&w, false, 8, 125, 130, true);
    assert(w.state == UI_WIN_WITNESS_UNKNOWN);
    w = ui_win_witness_start(true, 7, 8, 100);
    ui_win_witness_observe(&w, true, 7, 100, 1000000100, true);
    assert(w.state == UI_WIN_WITNESS_UNKNOWN);
    w = ui_win_witness_start(true, 7, 8, 100);
    ui_win_witness_observe(&w, true, 8, 99, 130, true);
    assert(w.state == UI_WIN_WITNESS_UNKNOWN);
    w = ui_win_witness_start(true, 7, 8, 100);
    ui_win_witness_observe(&w, true, 8, 131, 130, true);
    assert(w.state == UI_WIN_WITNESS_UNKNOWN);
    w = ui_win_witness_start(true, 7, 8, 100);
    ui_win_witness_observe(&w, true, 8, 125, 130, false);
    assert(w.state == UI_WIN_WITNESS_UNKNOWN);
    assert(ui_win_witness_start(false, 7, 8, 100).state == UI_WIN_WITNESS_UNKNOWN);
    assert(ui_win_witness_start(true, 7, 7, 100).state == UI_WIN_WITNESS_UNKNOWN);
    assert(ui_win_witness_start(true, UINT32_MAX, 0, 100).state == UI_WIN_WITNESS_UNKNOWN);
    assert(ui_win_witness_start(true, 7, 8, 0).state == UI_WIN_WITNESS_UNKNOWN);
    return 0;
}
''')
            subprocess.run(["cc", "-std=c11", "-Wall", "-Wextra", "-Werror", str(folder/"test.c"), "-o", str(folder/"test")], check=True)
            subprocess.run([str(folder/"test")], check=True)

if __name__ == "__main__":
    unittest.main()
