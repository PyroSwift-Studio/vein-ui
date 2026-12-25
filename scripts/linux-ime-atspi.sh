#!/bin/bash
# Bounded Linux IME (#11) & AT-SPI2/Orca (#15) qualification gate against Blood v0.0.22 on Ubuntu 24.04.
# Uses disposable build/ staging (never modifies ~/vein-pin/source in place), avoids WSLg wayland-0/:0
# hangs via isolated dbus-run-session + headless weston + Xvfb + clean child teardown.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
if [[ $# != 1 ]]; then echo "usage: $0 <Blood-v0.0.22-directory>" >&2; exit 2; fi
pin=$(cd "$1" && pwd)
[[ $(uname -s) == Linux && $(uname -m) == x86_64 ]] || { echo 'BLOCKED: linux-ime-atspi requires x86_64 Linux' >&2; exit 2; }

archive=blood-0.0.22-linux-x86_64.tar.gz
release=f2189452575967f00d754e8a9c67dc6a915f9d8e8110b65514dcf52547e20b7b
source=0d07ddcf89721ce27cff19f8a346029fc0f28937
ui_tree=7111e3714d6d4dee768ee731dde412490493e1c9

if command -v shasum >/dev/null 2>&1; then
    sha256_of() { shasum -a 256 "$1" | cut -d ' ' -f1; }
    sha256_list() { shasum -a 256 "$@"; }
    sha256_check() { shasum -a 256 -c "$1"; }
else
    sha256_of() { sha256sum "$1" | cut -d ' ' -f1; }
    sha256_list() { sha256sum "$@"; }
    sha256_check() { sha256sum -c "$1"; }
fi

[[ $(sha256_of "$pin/$archive") == "$release" ]]
grep -Fxq "$release  $archive" "$pin/SHA256SUMS.txt"
[[ $(git -C "$pin/source" rev-parse HEAD) == "$source" ]]
[[ $(git -C "$pin/source" rev-parse "$source:pkg/ui") == "$ui_tree" ]]

# Portability guard: engine/*.blood must stay 100% host-agnostic.
if grep -rnE 'ui\.Window|ui\.WindowHost|MacReceiptHost|LinuxHost|vein_host_mac|vein_host_linux|blood_mac_|blood_linux_' "$repo/engine/"*.blood; then
    echo "FAIL: engine/*.blood must remain 100% portable without Window/Mac/Linux host references" >&2
    exit 1
fi

mkdir -p "$repo/build"
out=$(mktemp -d "$repo/build/linux-ime-atspi.XXXXXX")
mkdir -p "$out/ws" "$out/rt"
chmod 700 "$out/rt"
printf 'Evidence directory: %s\n' "$out"

blood=${BLOOD_BIN:-"$pin/tc/blood"}
export BLOOD_CC=${BLOOD_CC:-/usr/local/bin/clang-23}
export BLOOD_STD_STORE=${BLOOD_STD_STORE:-"$pin/tc/std-store"}
export LD_LIBRARY_PATH=${LD_LIBRARY_PATH:-/usr/local/lib}
export BLOOD_OBJ_CACHE="$out/obj-cache"
export BLOOD_PKG_CACHE="$out/pkg-cache"
export BLOOD_NO_VERDICT_CACHE=1
export BLOOD_TEST_TIMEOUT_MS=${BLOOD_TEST_TIMEOUT_MS:-240000}

{
    echo "archive_sha256=$release source=$source ui_tree=$ui_tree"
    sha256_list "$blood" "$BLOOD_STD_STORE/sysroot.k2"
    "$blood" --version
    "$BLOOD_CC" --version | head -n 2
    weston --version
    fcitx5 --version | head -n 1
    ibus version
    orca --version
} | tee "$out/pin.txt"

git -C "$pin/source" archive "$source" pkg/ui pkg/abi pkg/verify | tar -xf - -C "$out/ws"
"$repo/scripts/stage-constraint-flow.sh" "$out/ws" | tee "$out/constraint-flow-patch.txt"
"$repo/scripts/stage-overlay-anchors.sh" "$out/ws" | tee "$out/overlay-anchors-patch.txt"
"$repo/scripts/stage-planned-grid.sh" "$out/ws" | tee "$out/planned-grid-patch.txt"
"$repo/scripts/stage-composite-semantics.sh" "$out/ws" | tee "$out/composite-semantics-patch.txt"
"$repo/scripts/stage-environment.sh" "$out/ws" | tee "$out/environment-patch.txt"
"$repo/scripts/stage-linux-host.sh" "$out/ws" | tee "$out/linux-host-patch.txt"
"$repo/scripts/stage-linux-ime-atspi.sh" "$out/ws" | tee "$out/linux-ime-atspi-patch.txt"

mkdir -p "$out/ws/fixtures"
cp -R "$repo/engine" "$out/ws/engine"
cp -R "$repo/host_linux" "$out/ws/host_linux"
cp -R "$repo/fixtures/linux-ime-atspi" "$out/ws/fixtures/linux-ime-atspi"
cp "$out/ws/fixtures/linux-ime-atspi/native_main.blood.txt" "$out/ws/fixtures/linux-ime-atspi/native_main.blood"
cat > "$out/ws/workspace.blood" <<'WORKSPACE'
Workspace { members: ["pkg/ui", "pkg/ui/authority", "pkg/ui/doc", "pkg/ui/handoff", "pkg/ui/render_plan", "pkg/ui/tokens", "pkg/abi", "pkg/verify", "engine", "host_linux", "fixtures/linux-ime-atspi"] }
WORKSPACE

cd "$out/ws"
cflags=$(pkg-config --cflags freetype2 harfbuzz fontconfig wayland-client xkbcommon xcb xcb-randr dbus-1)
for cfile in shell_linux.c wgpu_linux.c text_linux.c a11y_linux.c smoke_linux.c protocols_linux.c; do
    "$BLOOD_CC" -std=c23 -Wall -Wextra -Wshadow -Werror -fsyntax-only -Ipkg/ui -Ipkg/ui/linux -Ipkg/ui/linux/third_party -I/usr/local/include/webgpu $cflags "pkg/ui/linux/$cfile"
done

env -u WAYLAND_DISPLAY -u DISPLAY -u DBUS_SESSION_BUS_ADDRESS XDG_RUNTIME_DIR="$out/rt" \
    "$blood" --db "$out/db" test pkg/ui/window_host_tests.blood | tee "$out/window_host_tests.txt"
env -u WAYLAND_DISPLAY -u DISPLAY -u DBUS_SESSION_BUS_ADDRESS XDG_RUNTIME_DIR="$out/rt" \
    "$blood" --db "$out/db" test pkg/ui/linux_shell_tests.blood | tee "$out/linux_shell_tests.txt"
env -u WAYLAND_DISPLAY -u DISPLAY -u DBUS_SESSION_BUS_ADDRESS XDG_RUNTIME_DIR="$out/rt" \
    "$blood" --db "$out/db" test fixtures/linux-ime-atspi/ime_atspi_tests.blood | tee "$out/ime_atspi_tests.txt"

"$blood" --db "$out/db" build vein_linux_ime_atspi.main -o "$out/linux_ime_atspi_native" | tee "$out/native_build.txt"

nm -D -C "$out/linux_ime_atspi_native" 2>/dev/null | grep -E 'dbus_bus_get|zwp_text_input' || true
grep -q "zwp_text_input_manager_v3_interface" "$out/ws/pkg/ui/linux/wayland_linux.c"
grep -q "zwp_text_input_v3_set_cursor_rectangle" "$out/ws/pkg/ui/linux/wayland_linux.c"

cleanup_children() {
    local kids
    kids=$(jobs -pr 2>/dev/null || true)
    if [[ -n "$kids" ]]; then
        kill $kids 2>/dev/null || true
    fi
}
trap cleanup_children EXIT

echo "=== Running isolated Wayland/X11 live IME (fcitx5 + ibus) & AT-SPI2/Orca probes ==="
python3 - "$out" "$out/linux_ime_atspi_native" <<'PY' | tee "$out/live_probes.txt"
import os
import shutil
import signal
import socket
import subprocess
import sys
import tempfile
import time

out_dir = sys.argv[1]
native_bin = sys.argv[2]

def clean_env(rt_dir, home_dir):
    env = os.environ.copy()
    for k in ("DISPLAY", "WAYLAND_DISPLAY", "DBUS_SESSION_BUS_ADDRESS", "AT_SPI_BUS_ADDRESS", "IBUS_ADDRESS", "WAYLAND_SOCKET"):
        env.pop(k, None)
    env["XDG_RUNTIME_DIR"] = rt_dir
    env["HOME"] = home_dir
    env["XDG_CONFIG_HOME"] = os.path.join(home_dir, ".config")
    env["XDG_CACHE_HOME"] = os.path.join(home_dir, ".cache")
    env["XDG_DATA_HOME"] = os.path.join(home_dir, ".local/share")
    for d in (rt_dir, env["XDG_CONFIG_HOME"], env["XDG_CACHE_HOME"], env["XDG_DATA_HOME"]):
        os.makedirs(d, mode=0o700, exist_ok=True)
    return env

def kill_procs(procs):
    for p in reversed(procs):
        if p and p.poll() is None:
            try:
                os.killpg(os.getpgid(p.pid), signal.SIGTERM)
            except Exception:
                try:
                    p.terminate()
                except Exception:
                    pass
    time.sleep(0.3)
    for p in reversed(procs):
        if p and p.poll() is None:
            try:
                os.killpg(os.getpgid(p.pid), signal.SIGKILL)
            except Exception:
                try:
                    p.kill()
                except Exception:
                    pass

def start_dbus(env, procs):
    p = subprocess.Popen(
        ["dbus-daemon", "--session", "--nofork", "--print-address=1"],
        env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
        start_new_session=True,
    )
    procs.append(p)
    addr = p.stdout.readline().strip()
    assert addr.startswith("unix:"), f"bad dbus addr: {addr}"
    env["DBUS_SESSION_BUS_ADDRESS"] = addr
    return addr

def start_weston(env, rt_dir, sock_name, procs):
    log_f = open(os.path.join(rt_dir, "weston.log"), "w")
    p = subprocess.Popen(
        ["weston", "--backend=headless-backend.so", f"--socket={sock_name}", "--width=1280", "--height=720", "--idle-time=0"],
        env=env, stdout=log_f, stderr=subprocess.STDOUT, start_new_session=True,
    )
    procs.append(p)
    sock_path = os.path.join(rt_dir, sock_name)
    deadline = time.time() + 10.0
    while time.time() < deadline:
        if p.poll() is not None:
            raise RuntimeError(f"weston exited early: {open(log_f.name).read()}")
        if os.path.exists(sock_path):
            env["WAYLAND_DISPLAY"] = sock_name
            return
        time.sleep(0.1)
    raise RuntimeError("weston socket timeout")

def start_xvfb(env, rt_dir, procs):
    for dnum in range(60, 95):
        port = 6000 + dnum
        s = socket.socket()
        try:
            s.bind(("127.0.0.1", port))
            s.close()
        except OSError:
            s.close()
            continue
        log_f = open(os.path.join(rt_dir, f"xvfb_{dnum}.log"), "w")
        # Try unix socket first, fall back to TCP listener if /tmp/.X11-unix isn't sticky-writable.
        cmd = ["Xvfb", f":{dnum}", "-screen", "0", "1280x720x24", "-ac", "-noreset"]
        p = subprocess.Popen(cmd, env=env, stdout=log_f, stderr=subprocess.STDOUT, start_new_session=True)
        time.sleep(0.4)
        if p.poll() is None:
            procs.append(p)
            env["DISPLAY"] = f":{dnum}"
            return
        cmd_tcp = ["Xvfb", f":{dnum}", "-nolisten", "local", "-listen", "tcp", "-screen", "0", "1280x720x24", "-ac", "-noreset"]
        p2 = subprocess.Popen(cmd_tcp, env=env, stdout=log_f, stderr=subprocess.STDOUT, start_new_session=True)
        time.sleep(0.4)
        if p2.poll() is None:
            procs.append(p2)
            env["DISPLAY"] = f"127.0.0.1:{dnum}"
            return
    raise RuntimeError("failed to launch Xvfb")

def wait_dbus_name(env, name, timeout_s=8.0):
    import dbus
    deadline = time.time() + timeout_s
    while time.time() < deadline:
        try:
            r = subprocess.run(
                ["dbus-send", "--session", "--dest=org.freedesktop.DBus", "--type=method_call", "--print-reply",
                 "/org/freedesktop/DBus", "org.freedesktop.DBus.NameHasOwner", f"string:{name}"],
                env=env, capture_output=True, text=True, timeout=2.0
            )
            if "boolean true" in r.stdout:
                return True
        except Exception:
            pass
        time.sleep(0.15)
    raise RuntimeError(f"DBus name {name} not acquired")

# 1. Wayland + Fcitx5 live probe + clipboard
def run_fcitx5_lane(backend):
    iso = tempfile.mkdtemp(prefix=f"vn-fc-{backend[:2]}-")
    env = clean_env(os.path.join(iso, "rt"), os.path.join(iso, "hm"))
    procs = []
    try:
        start_dbus(env, procs)
        if backend == "wayland":
            start_weston(env, env["XDG_RUNTIME_DIR"], f"wl-{os.getpid()}", procs)
        else:
            start_xvfb(env, env["XDG_RUNTIME_DIR"], procs)
        fc = subprocess.Popen(["fcitx5", "-D", "--keep"], env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
        procs.append(fc)
        wait_dbus_name(env, "org.fcitx.Fcitx5", 8.0)
        e2 = env.copy()
        e2["VEIN_NATIVE_MODE"] = "ime_fcitx5"
        res = subprocess.run([native_bin], env=e2, capture_output=True, text=True, timeout=30)
        print(f"[FCITX5:{backend}] rc={res.returncode} out={res.stdout.strip()}")
        if res.returncode != 0:
            raise RuntimeError(f"fcitx5 probe failed on {backend}: {res.stdout} {res.stderr}")
        assert "Fcitx5" in res.stdout and "value=⽇" in res.stdout
    finally:
        kill_procs(procs)
        shutil.rmtree(iso, ignore_errors=True)

# 2. Wayland & X11 + IBus live probe
def run_ibus_lane(backend):
    iso = tempfile.mkdtemp(prefix=f"vn-ib-{backend[:2]}-")
    env = clean_env(os.path.join(iso, "rt"), os.path.join(iso, "hm"))
    procs = []
    try:
        start_dbus(env, procs)
        if backend == "wayland":
            start_weston(env, env["XDG_RUNTIME_DIR"], f"wl-{os.getpid()}", procs)
        else:
            start_xvfb(env, env["XDG_RUNTIME_DIR"], procs)
        ib = subprocess.Popen(["ibus-daemon", "-x", "-r"], env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
        procs.append(ib)
        deadline = time.time() + 8.0
        addr = ""
        while time.time() < deadline:
            r = subprocess.run(["ibus", "address"], env=env, capture_output=True, text=True, timeout=2.0)
            if r.returncode == 0 and "unix:" in r.stdout:
                addr = r.stdout.strip()
                break
            time.sleep(0.15)
        assert addr, "ibus address did not come up"
        e2 = env.copy()
        e2["VEIN_NATIVE_MODE"] = "ime_ibus"
        e2["VEIN_IME_DAEMON"] = "ibus"
        e2["IBUS_ADDRESS"] = addr
        res = subprocess.run([native_bin], env=e2, capture_output=True, text=True, timeout=30)
        print(f"[IBUS:{backend}] rc={res.returncode} out={res.stdout.strip()}")
        if res.returncode != 0:
            raise RuntimeError(f"ibus probe failed on {backend}: {res.stdout} {res.stderr}")
        assert "IBus" in res.stdout and "eng_ok=true" in res.stdout and "value=á" in res.stdout
    finally:
        kill_procs(procs)
        shutil.rmtree(iso, ignore_errors=True)

# 3. Live AT-SPI2 + Atspi inspector + Orca -l + stale-node D-Bus negative control
def run_atspi_lane(backend):
    iso = tempfile.mkdtemp(prefix=f"vn-ax-{backend[:2]}-")
    env = clean_env(os.path.join(iso, "rt"), os.path.join(iso, "hm"))
    procs = []
    try:
        start_dbus(env, procs)
        if backend == "wayland":
            start_weston(env, env["XDG_RUNTIME_DIR"], f"wl-{os.getpid()}", procs)
        else:
            start_xvfb(env, env["XDG_RUNTIME_DIR"], procs)
        atspi = subprocess.Popen(
            ["/usr/libexec/at-spi-bus-launcher", "--launch-immediately", "--a11y=1"],
            env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True,
        )
        procs.append(atspi)
        wait_dbus_name(env, "org.a11y.Bus", 8.0)
        r_addr = subprocess.run(
            ["dbus-send", "--session", "--dest=org.a11y.Bus", "--type=method_call", "--print-reply",
             "/org/a11y/bus", "org.a11y.Bus.GetAddress"],
            env=env, capture_output=True, text=True, timeout=3.0,
        )
        assert r_addr.returncode == 0
        atspi_addr = [ln for ln in r_addr.stdout.splitlines() if "string " in ln][-1].split('"')[1]
        env["AT_SPI_BUS_ADDRESS"] = atspi_addr

        e2 = env.copy()
        e2["VEIN_NATIVE_MODE"] = "atspi_server"
        srv = subprocess.Popen([native_bin], env=e2, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, start_new_session=True)
        procs.append(srv)

        ready_line = ""
        deadline = time.time() + 10.0
        while time.time() < deadline:
            ln = srv.stdout.readline()
            if ln:
                ready_line = ln.strip()
                if "ATSPI_READY" in ready_line:
                    break
            elif srv.poll() is not None:
                raise RuntimeError(f"atspi_server exited early: {srv.stderr.read()}")
        print(f"[ATSPI:{backend}] {ready_line}")
        assert "bus_status=2" in ready_line and "synced=true" in ready_line

        # Live Orca -l app listing
        orca_res = subprocess.run(["orca", "-l"], env=env, capture_output=True, text=True, timeout=10)
        print(f"[ORCA:{backend}] rc={orca_res.returncode} apps={orca_res.stdout.strip()!r}")
        assert orca_res.returncode == 0 and "Vein Linux ATSPI Live" in orca_res.stdout

        # In-env Python AT-SPI2 + DBus action/state/stale-node inspection
        inspect_code = """
import os, dbus, time, gi
gi.require_version('Atspi', '2.0')
from gi.repository import Atspi

Atspi.init()
desk = Atspi.get_desktop(0)
app = None
for _ in range(30):
    for i in range(desk.get_child_count()):
        c = desk.get_child_at_index(i)
        if c and 'Vein Linux ATSPI Live' in (c.get_name() or ''):
            app = c
            break
    if app:
        break
    time.sleep(0.1)
assert app is not None, "Vein app missing from Atspi desktop"

def walk(acc):
    out = [acc]
    for i in range(acc.get_child_count()):
        ch = acc.get_child_at_index(i)
        if ch:
            out.extend(walk(ch))
    return out

nodes = walk(app)
by_name = {n.get_name(): n for n in nodes if n.get_name()}
assert "Terms" in by_name and "Volume" in by_name and "Apply" in by_name and "Locked" in by_name and "Live ATSPI Banner" in by_name and "Details" in by_name
terms = by_name["Terms"]
assert terms.get_role_name() == "check box"
st_t = terms.get_state_set()
assert st_t.contains(Atspi.StateType.CHECKABLE) and st_t.contains(Atspi.StateType.INDETERMINATE)
vol = by_name["Volume"]
assert vol.get_role_name() == "slider"
vi = vol.get_value_iface()
assert vi is not None and abs(vi.get_current_value() - 4.0) < 0.01
locked = by_name["Locked"]
assert not locked.get_state_set().contains(Atspi.StateType.ENABLED)

bus = dbus.bus.BusConnection(os.environ["AT_SPI_BUS_ADDRESS"])
# Find Vein's unique bus name from Registry desktop children
reg = bus.get_object("org.a11y.atspi.Registry", "/org/a11y/atspi/accessible/root", introspect=False)
children = reg.GetChildren(dbus_interface="org.a11y.atspi.Accessible")
vein_ref = None
for bname, opath in children:
    try:
        nm = bus.get_object(bname, opath, introspect=False).Get("org.a11y.atspi.Accessible", "Name", dbus_interface="org.freedesktop.DBus.Properties")
        if "Vein Linux ATSPI Live" in str(nm):
            vein_ref = (str(bname), str(opath))
            break
    except Exception:
        pass
assert vein_ref is not None, f"vein_ref not found in {children}"
items = bus.get_object(vein_ref[0], "/org/a11y/atspi/cache", introspect=False).GetItems(dbus_interface="org.a11y.atspi.Cache")
banner_path = None
vol_path = None
apply_path = None
for item in items:
    ref, _app, _par, _ch, _ifs, nm, role, _desc, _st = item
    if str(nm) == "Live ATSPI Banner":
        banner_path = str(ref[1])
    elif str(nm) == "Volume":
        vol_path = str(ref[1])
    elif str(nm) == "Apply":
        apply_path = str(ref[1])
assert banner_path and vol_path and apply_path

# Increment Volume via AT-SPI Action.DoAction(1) -> 4 -> 6
act_vol = bus.get_object(vein_ref[0], vol_path, introspect=False)
assert bool(act_vol.DoAction(1, dbus_interface="org.a11y.atspi.Action"))
time.sleep(0.3)
cur_vol = float(bus.get_object(vein_ref[0], vol_path, introspect=False).Get("org.a11y.atspi.Value", "CurrentValue", dbus_interface="org.freedesktop.DBus.Properties"))
assert abs(cur_vol - 6.0) < 0.01, f"expected Volume 6.0 after DoAction(increment), got {cur_vol}"

# Press Apply via AT-SPI Action.DoAction(0) -> removes Live ATSPI Banner & checks Terms
act_apply = bus.get_object(vein_ref[0], apply_path, introspect=False)
assert bool(act_apply.DoAction(0, dbus_interface="org.a11y.atspi.Action"))
time.sleep(0.3)

# Verify negative stale-node rejection: calling old banner_path now fails UnknownObject!
stale_failed = False
try:
    bus.get_object(vein_ref[0], banner_path, introspect=False).Get("org.a11y.atspi.Accessible", "Name", dbus_interface="org.freedesktop.DBus.Properties")
except dbus.DBusException as ex:
    stale_failed = "UnknownObject" in ex.get_dbus_name()
assert stale_failed, f"old banner path {banner_path} did not reject as UnknownObject!"
print(f"ATSPI_PY_OK items={len(items)} vol_after={cur_vol} stale_banner_rejected=True")
"""
        ir = subprocess.run(["python3", "-c", inspect_code], env=env, capture_output=True, text=True, timeout=15)
        print(f"[ATSPI_INSPECT:{backend}] rc={ir.returncode} out={ir.stdout.strip()} err={ir.stderr.strip()}")
        assert ir.returncode == 0 and "ATSPI_PY_OK" in ir.stdout
    finally:
        kill_procs(procs)
        shutil.rmtree(iso, ignore_errors=True)

run_fcitx5_lane("wayland")
run_fcitx5_lane("x11")
run_ibus_lane("wayland")
run_ibus_lane("x11")
run_atspi_lane("wayland")
run_atspi_lane("x11")
print("ALL_LIVE_IME_ATSPI_PROBES_OK")
PY

(
    cd "$repo"
    sha256_list \
        host_linux/ime_clipboard.blood host_linux/a11y_bridge.blood \
        fixtures/linux-ime-atspi/package.blood fixtures/linux-ime-atspi/ime_atspi_tests.blood \
        fixtures/linux-ime-atspi/native_main.blood.txt \
        patches/blood-v0.0.22-linux-ime-atspi.patch
) | tee "$out/sources.sha256"
(cd "$repo" && sha256_check "$out/sources.sha256")
