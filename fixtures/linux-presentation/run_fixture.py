#!/usr/bin/env python3
"""Fixture-only Wayland presentation feedback. No real user display or GPU use."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import signal
import subprocess as sp
import tempfile
import time

SOURCE = Path(__file__).resolve().parent

def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def check_report(result, cpu_packet=False):
    modes = {m["mode"]: m for m in result["modes"]}
    expected = {"presented", "no-feedback", "destroy"}
    if cpu_packet:
        expected.add("cpu-packet")
    assert set(modes) == expected
    assert all(m["exit"] == 0 for m in modes.values())
    for name in ("presented", "cpu-packet") if cpu_packet else ("presented",):
        positive = modes[name]["rows"]
        assert len(positive) == 2
        assert positive[0]["feedback_id"] != positive[1]["feedback_id"]
        assert [r["serial"] for r in positive] == [1, 2]
        assert all(r["status"] == "DISPLAYED" and r["raw_presented"] == 1
                   and r["submitted"] and r["presented_ns"] >= r["commit_ns"] > 0
                   and r["clock_id"] in (time.CLOCK_MONOTONIC, time.CLOCK_MONOTONIC_RAW)
                   and r["buffer_released"] for r in positive)
        if name == "cpu-packet":
            assert all(r["cpu_packet_checked"] for r in positive)
    unknown, = modes["no-feedback"]["rows"]
    assert unknown["submitted"] and unknown["status"] == "UNKNOWN"
    assert unknown["presented_ns"] == unknown["raw_presented"] == unknown["raw_discarded"] == 0
    assert unknown["frame_called"] and unknown["buffer_released"]
    destroyed, = modes["destroy"]["rows"]
    assert destroyed["submitted"] and destroyed["status"] == "DROPPED"
    assert destroyed["raw_discarded"] == 1 and destroyed["raw_presented"] == destroyed["presented_ns"] == 0
    assert destroyed["invalidated"] and destroyed["buffer_released"]
    assert result["weston_exit"] == 0 and result["socket_removed"] and result["owned_process_group_gone"]

def stage_cpu_core(source, out):
    # Same pin and exact shared header as the separately qualified #148 lane.
    pin = "0d07ddcf89721ce27cff19f8a346029fc0f28937"
    tree = sp.check_output(["git", "-C", str(source), "rev-parse", pin+":pkg/ui"], text=True).strip()
    if tree != "7111e3714d6d4dee768ee731dde412490493e1c9":
        raise RuntimeError("pinned CPU UI tree mismatch")
    stage = out / "cpu-stage"
    if SOURCE.parents[1] in stage.parents:
        raise RuntimeError("CPU stage must be outside the repository")
    stage.mkdir()
    for name in ("pkg/ui/mac/ui_types.h", "pkg/ui/ui_clips.h"):
        p = stage / name
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_bytes(sp.check_output(["git", "-C", str(source), "show", pin+":"+name]))
    patch = SOURCE.parents[1] / "patches" / "blood-v0.0.22-win-cpu-tracer"
    patch_path = str(Path(str(patch)+".patch"))
    sp.run(["git", "apply", "--check", "--include=pkg/ui/ui_cpu_raster.h", patch_path], cwd=stage, check=True)
    sp.run(["git", "apply", "--include=pkg/ui/ui_cpu_raster.h", patch_path], cwd=stage, check=True)
    # Explicit filenames: the stem contains dots, not a file extension.
    manifest = Path(str(patch)+".after.sha256")
    expected = dict((rel, digest) for digest, rel in (line.split() for line in manifest.read_text().splitlines() if line.strip()))
    if sha(stage/"pkg/ui/ui_cpu_raster.h") != expected["pkg/ui/ui_cpu_raster.h"]:
        raise RuntimeError("staged CPU raster header hash mismatch")
    return stage/"pkg/ui"

def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--out", type=Path, required=True, help="new output directory; never overwrites")
    ap.add_argument("--build-only", action="store_true")
    ap.add_argument("--cpu-core-source", type=Path, help="existing pinned Blood Git source; opt-in actual CPU packet witness")
    ap.add_argument("--protocol-root", type=Path, default=Path("/usr/share/wayland-protocols/stable"))
    args = ap.parse_args()
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=False)
    cc = os.environ.get("CC", "cc")
    protocol = args.protocol_root.resolve()
    common = [cc, "-std=c11", "-Wall", "-Wextra", "-Werror"]
    cpu_flags, cpu_libs = [], []
    cpu_packet = args.cpu_core_source is not None
    cpu_headers = {}
    if cpu_packet:
        ui = stage_cpu_core(args.cpu_core_source.resolve(), out)
        cpu_flags = ["-DVEIN125_CPU_PACKET", "-I", str(ui)]
        cpu_libs = ["-lm"]
        sp.run(common + ["-O2", "-I", str(ui), str(SOURCE/"cpu_packet_test.c"), "-lm", "-o", str(out/"cpu_packet_test")], check=True)
        cpu_stdout = sp.check_output([str(out/"cpu_packet_test")], text=True, timeout=5)
        if cpu_stdout.strip() != "WAYLAND_CPU_PACKET_ORACLE_OK frames=2 pixels=1890 atomic_refusal=1":
            raise RuntimeError("CPU packet pure receipt mismatch")
        (out/"cpu_packet.stdout").write_text(cpu_stdout)
        cpu_headers = {name: sha(ui/name) for name in ("mac/ui_types.h", "ui_clips.h", "ui_cpu_raster.h")}
    sp.run(common + ["-pedantic", str(SOURCE / "receipt_test.c"), "-o", str(out / "receipt_test")], check=True)
    pure = sp.check_output([str(out / "receipt_test")], text=True, timeout=5)
    (out / "pure.stdout").write_text(pure)
    print(pure.rstrip())
    xmls = [protocol / "xdg-shell/xdg-shell.xml", protocol / "presentation-time/presentation-time.xml"]
    generated = []
    for xml in xmls:
        stem = xml.stem
        header = out / (stem + "-client-protocol.h")
        code = out / (stem + "-protocol.c")
        sp.run(["wayland-scanner", "client-header", str(xml), str(header)], check=True)
        sp.run(["wayland-scanner", "private-code", str(xml), str(code)], check=True)
        generated.append(str(code))
    flags = sp.check_output(["pkg-config", "--cflags", "--libs", "wayland-client"], text=True).split()
    binary = out / "presentation_fixture"
    sp.run(common + cpu_flags + ["-O2", "-I", str(out), str(SOURCE / "presentation_fixture.c")] +
           generated + flags + cpu_libs + ["-o", str(binary)], check=True)
    metadata = {"binary_sha256": sha(binary), "protocol_sha256": {p.name: sha(p) for p in xmls},
                "source_sha256": {p.name: sha(p) for p in (SOURCE/"receipt125.h",SOURCE/"receipt_test.c",SOURCE/"presentation_fixture.c")}}
    if cpu_packet:
        metadata["cpu_core_headers_sha256"] = cpu_headers
        metadata["source_sha256"].update({name: sha(SOURCE/name) for name in ("cpu_packet.h","cpu_packet_test.c")})
    (out / "build.json").write_text(json.dumps(metadata, indent=2) + "\n")
    if args.build_only:
        return
    runtime = Path(tempfile.mkdtemp(prefix="runtime-", dir=out))
    os.chmod(runtime, 0o700)
    env = os.environ.copy()
    for key in ("DISPLAY", "WAYLAND_DISPLAY", "WAYLAND_SOCKET", "XAUTHORITY", "XDG_SESSION_TYPE"):
        env.pop(key, None)
    env.update(XDG_RUNTIME_DIR=str(runtime),WAYLAND_DISPLAY="vein125-owned",XDG_SESSION_TYPE="wayland")
    weston = None
    result = {"environment": "WSL/Linux isolated Weston headless Pixman, not physical output", "modes": []}
    try:
        with (out / "weston.log").open("wb") as log:
            weston = sp.Popen(["weston","--backend=headless","--renderer=pixman","--shell=kiosk-shell.so",
                               "--no-config","--idle-time=0","--socket=vein125-owned","--width=640","--height=480",
                               "--scale=1"], env=env, stdout=log, stderr=log, start_new_session=True)
            for _ in range(100):
                if (runtime / "vein125-owned").is_socket():
                    break
                if weston.poll() is not None:
                    raise RuntimeError("owned Weston failed")
                time.sleep(.05)
            else:
                raise RuntimeError("owned Weston socket timeout")
            for mode in ("presented", "no-feedback", "destroy", "cpu-packet") if cpu_packet else ("presented", "no-feedback", "destroy"):
                cp = sp.run([str(binary), mode], env=env, capture_output=True, text=True, timeout=12)
                (out / (mode+".stdout")).write_text(cp.stdout)
                (out / (mode+".stderr")).write_text(cp.stderr)
                result["modes"].append({"mode": mode, "exit": cp.returncode,
                                        "rows": [json.loads(line) for line in cp.stdout.splitlines()]})
    finally:
        if weston is not None:
            if weston.poll() is None:
                os.killpg(weston.pid, signal.SIGTERM)
                try:
                    weston.wait(timeout=5)
                except sp.TimeoutExpired:
                    os.killpg(weston.pid, signal.SIGKILL)
                    weston.wait(timeout=5)
            result["weston_exit"] = weston.returncode
            result["socket_removed"] = not (runtime / "vein125-owned").exists()
            try:
                os.killpg(weston.pid, 0)
                result["owned_process_group_gone"] = False
            except ProcessLookupError:
                result["owned_process_group_gone"] = True
            except PermissionError:
                result["owned_process_group_gone"] = False
        (out / "native_report.json").write_text(json.dumps(result, indent=2)+"\n")
        print(json.dumps(result, indent=2))
    check_report(result,cpu_packet)

if __name__ == "__main__":
    main()
