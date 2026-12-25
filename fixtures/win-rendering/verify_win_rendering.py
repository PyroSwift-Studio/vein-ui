#!/usr/bin/env python3
"""Independent verifier, CPU reference oracle, and Session 1 runner for #40, #41, and #43 on Windows."""
from __future__ import annotations

import argparse
import ctypes
import hashlib
import json
import os
from pathlib import Path
import re
import struct
import subprocess
import sys
import time
import zlib

PARITY_W = 160
PARITY_H = 120
ASSETS_W = 320
ASSETS_H = 240
LSB_TOLERANCE = 2
WEBP_MIXED_LSB_TOLERANCE = 4
MAX_PREP_P95_NS = 50_000_000
MAX_CACHE_BYTES = 524_288
CLEAR_BGRA = (24, 22, 22, 255)  # d3d12_win.c clears offscreen RT to RGB(22, 22, 24) sRGB


def is_session_zero() -> bool:
    if os.name != "nt":
        return False
    sess = ctypes.c_uint32(0)
    if ctypes.windll.kernel32.ProcessIdToSessionId(os.getpid(), ctypes.byref(sess)):
        return sess.value == 0
    return False


def srgb_to_linear(u: int) -> float:
    x = u / 255.0
    return x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4


def linear_to_srgb(x: float) -> int:
    x = max(0.0, min(1.0, x))
    s = 12.92 * x if x <= 0.0031308 else 1.055 * (x ** (1.0 / 2.4)) - 0.055
    return int(round(s * 255.0))


def encode_png_rgba(width: int, height: int, rgba: bytes) -> bytes:
    assert len(rgba) == width * height * 4
    stride = width * 4
    raw = bytearray()
    for y in range(height):
        raw.append(0)
        raw.extend(rgba[y * stride : (y + 1) * stride])

    def chunk(tag: bytes, payload: bytes) -> bytes:
        crc = zlib.crc32(tag + payload) & 0xFFFFFFFF
        return struct.pack(">I", len(payload)) + tag + payload + struct.pack(">I", crc)

    ihdr = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
    idat = zlib.compress(bytes(raw), level=6)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", idat) + chunk(b"IEND", b"")


def bgra_to_rgba(bgra: bytes) -> bytes:
    out = bytearray(len(bgra))
    out[0::4] = bgra[2::4]
    out[1::4] = bgra[1::4]
    out[2::4] = bgra[0::4]
    out[3::4] = bgra[3::4]
    return bytes(out)


def verify_cross_fixture_hashes(repo: Path) -> dict[str, str]:
    consumer_txt = (repo / "fixtures/win-rendering/d3d12_assets_tests.blood").read_text(encoding="utf-8")

    def sha_hex(b: bytes) -> str:
        return hashlib.sha256(b).hexdigest()

    def extract_u8_array(txt: str, anchor: str) -> bytes:
        part = txt.split(anchor, 1)[1].split("]", 1)[0]
        return bytes(int(x) for x in re.findall(r"(\d+)u8", part))

    png_file = (repo / "fixtures/static-assets/fixture.png").read_bytes()
    png_cons = extract_u8_array(consumer_txt, "pub fn static_png_bytes() -> Vec<u8> {")
    assert png_file == png_cons, "static PNG mismatch vs fixtures/static-assets/fixture.png"

    gif_orig = extract_u8_array((repo / "fixtures/gif-assets/fixture.blood").read_text(encoding="utf-8"), "fn gif() -> Vec<u8> { [")
    gif_cons = extract_u8_array(consumer_txt, "pub fn gif_bytes() -> Vec<u8> {")
    assert gif_orig == gif_cons, "GIF mismatch vs fixtures/gif-assets/fixture.blood"

    apng_orig = extract_u8_array((repo / "fixtures/apng-assets/fixture.blood").read_text(encoding="utf-8"), "fn apng() -> Vec<u8> { [")
    apng_cons = extract_u8_array(consumer_txt, "pub fn apng_bytes() -> Vec<u8> {")
    assert apng_orig == apng_cons, "APNG mismatch vs fixtures/apng-assets/fixture.blood"

    webp_orig = extract_u8_array((repo / "fixtures/webp-assets/fixture.blood").read_text(encoding="utf-8"), "fn mixed() -> Vec<u8> { [")
    webp_cons = extract_u8_array(consumer_txt, "pub fn webp_mixed_bytes() -> Vec<u8> {")
    assert webp_orig == webp_cons, "WebP mismatch vs fixtures/webp-assets/fixture.blood"

    static_svg = b"<svg xmlns='http://www.w3.org/2000/svg' width='2' height='2'><rect x='0' y='0' width='1' height='2' fill='#ff0000'/><rect x='1' y='1' width='1' height='1' fill='#0000ff'/></svg>"
    async_svg = ("<svg width='256' height='256'>" + "".join(f"<rect x='{i*16}' y='0' width='16' height='256' fill='#ff0000'/>" for i in range(16)) + "</svg>").encode()
    motion_svg = b"<svg width='8' height='8'><rect id='1' x='1' y='1' width='2' height='2' fill='#ff0000'/></svg>"

    hashes = {
        "static_png": sha_hex(png_cons),
        "static_svg": sha_hex(static_svg),
        "async_svg": sha_hex(async_svg),
        "gif": sha_hex(gif_cons),
        "apng": sha_hex(apng_cons),
        "webp_mixed": sha_hex(webp_cons),
        "motion_svg": sha_hex(motion_svg),
    }
    for k, digest in hashes.items():
        if digest not in consumer_txt:
            raise AssertionError(f"Pinned digest for {k} ({digest}) missing from d3d12_assets_tests.blood")
    return hashes


def run_checked(cmd: list[str], env: dict[str, str] | None = None, cwd: str | None = None, timeout: float = 90.0) -> str:
    p = subprocess.run(cmd, env=env, cwd=cwd, capture_output=True, text=True, timeout=timeout)
    if p.returncode != 0:
        raise RuntimeError(f"command failed ({p.returncode}): {' '.join(cmd)}\nSTDOUT:\n{p.stdout}\nSTDERR:\n{p.stderr}")
    return p.stdout


def dispatch_session1_batch(bat_path: Path, log_path: Path, sentinel: str, timeout_s: float = 90.0) -> str:
    if log_path.exists():
        log_path.unlink()
    task_name = f"VeinWinRender_{os.getpid()}_{int(time.time())}"
    created = False
    try:
        r_create = subprocess.run(
            ["schtasks", "/Create", "/TN", task_name, "/TR", str(bat_path), "/SC", "ONCE", "/ST", "00:00", "/IT", "/F"],
            capture_output=True,
            text=True,
        )
        if r_create.returncode != 0:
            raise RuntimeError(f"schtasks /Create failed: {r_create.stdout}\n{r_create.stderr}")
        created = True
        r_run = subprocess.run(["schtasks", "/Run", "/TN", task_name], capture_output=True, text=True)
        if r_run.returncode != 0:
            raise RuntimeError(f"schtasks /Run failed: {r_run.stdout}\n{r_run.stderr}")

        deadline = time.monotonic() + timeout_s
        while time.monotonic() < deadline:
            if log_path.exists():
                txt = log_path.read_text(encoding="utf-8", errors="replace")
                if sentinel in txt:
                    return txt
            time.sleep(0.25)
        partial = log_path.read_text(encoding="utf-8", errors="replace") if log_path.exists() else "<no log>"
        raise TimeoutError(f"Session 1 batch {task_name} timed out after {timeout_s}s; partial log:\n{partial}")
    finally:
        if created:
            subprocess.run(["schtasks", "/Delete", "/TN", task_name, "/F"], capture_output=True, text=True)


def blit_straight_rgba_over_clear(buf: bytearray, width: int, rx: int, ry: int, rw: int, rh: int, rgba: bytes) -> None:
    assert len(rgba) == rw * rh * 4
    cb, cg, cr, ca = CLEAR_BGRA
    lb_c, lg_c, lr_c = srgb_to_linear(cb), srgb_to_linear(cg), srgb_to_linear(cr)
    for py in range(rh):
        for px in range(rw):
            si = (py * rw + px) * 4
            sr, sg, sb, sa = rgba[si], rgba[si + 1], rgba[si + 2], rgba[si + 3]
            di = ((ry + py) * width + (rx + px)) * 4
            if sa == 0:
                buf[di], buf[di + 1], buf[di + 2], buf[di + 3] = cb, cg, cr, ca
            elif sa == 255:
                buf[di], buf[di + 1], buf[di + 2], buf[di + 3] = sb, sg, sr, 255
            else:
                a = sa / 255.0
                inv = 1.0 - a
                buf[di] = linear_to_srgb(srgb_to_linear(sb) * a + lb_c * inv)
                buf[di + 1] = linear_to_srgb(srgb_to_linear(sg) * a + lg_c * inv)
                buf[di + 2] = linear_to_srgb(srgb_to_linear(sr) * a + lr_c * inv)
                buf[di + 3] = 255


def fill_bgra_clear(width: int, height: int) -> bytearray:
    buf = bytearray(width * height * 4)
    cb, cg, cr, ca = CLEAR_BGRA
    buf[0::4] = bytes([cb]) * (width * height)
    buf[1::4] = bytes([cg]) * (width * height)
    buf[2::4] = bytes([cr]) * (width * height)
    buf[3::4] = bytes([ca]) * (width * height)
    return buf


def max_region_err(bgra: bytes, oracle: bytes, width: int, height: int, x0: int, y0: int, x1: int, y1: int) -> tuple[int, int]:
    x0 = max(0, x0)
    y0 = max(0, y0)
    x1 = min(width, x1)
    y1 = min(height, y1)
    max_err = 0
    checked = 0
    for y in range(y0, y1):
        for x in range(x0, x1):
            i = (y * width + x) * 4
            for c in range(4):
                err = abs(bgra[i + c] - oracle[i + c])
                if err > max_err:
                    max_err = err
            checked += 1
    return max_err, checked


def verify_parity_oracle(bgra: bytes, bundle: dict, svg_rgba: bytes, png_rgba: bytes, tag: str) -> tuple[dict, bytes]:
    geom_by_name = {g["name"]: g for g in bundle["geometry_resource_snapshot"]["geometry"]}
    buf = fill_bgra_clear(PARITY_W, PARITY_H)

    svg_r = geom_by_name["svg_asset"]["rect"]
    png_r = geom_by_name["png_asset"]["rect"]
    blit_straight_rgba_over_clear(buf, PARITY_W, int(svg_r["x"]), int(svg_r["y"]), int(svg_r["w"]), int(svg_r["h"]), svg_rgba)
    blit_straight_rgba_over_clear(buf, PARITY_W, int(png_r["x"]), int(png_r["y"]), int(png_r["w"]), int(png_r["h"]), png_rgba)

    sw_r = geom_by_name["swatch"]["rect"]
    for y in range(int(sw_r["y"]), int(sw_r["y"] + sw_r["h"])):
        for x in range(int(sw_r["x"]), int(sw_r["x"] + sw_r["w"])):
            i = (y * PARITY_W + x) * 4
            buf[i], buf[i + 1], buf[i + 2], buf[i + 3] = 255, 128, 0, 255

    oracle = bytes(buf)

    svg_err, svg_px = max_region_err(
        bgra, oracle, PARITY_W, PARITY_H, int(svg_r["x"]) + 1, int(svg_r["y"]) + 1, int(svg_r["x"] + svg_r["w"]) - 1, int(svg_r["y"] + svg_r["h"]) - 1
    )
    png_err, png_px = 0, 0
    for qx, qy in ((0, 0), (8, 0), (0, 8), (8, 8)):
        e, p = max_region_err(
            bgra, oracle, PARITY_W, PARITY_H,
            int(png_r["x"]) + qx + 1, int(png_r["y"]) + qy + 1,
            int(png_r["x"]) + qx + 7, int(png_r["y"]) + qy + 7,
        )
        png_err = max(png_err, e)
        png_px += p
    sw_err, sw_px = max_region_err(
        bgra, oracle, PARITY_W, PARITY_H, int(sw_r["x"]) + 1, int(sw_r["y"]) + 1, int(sw_r["x"] + sw_r["w"]) - 1, int(sw_r["y"] + sw_r["h"]) - 1
    )
    margin_err, margin_px = max_region_err(bgra, oracle, PARITY_W, PARITY_H, 0, 108, PARITY_W, PARITY_H)

    t_rect = geom_by_name["title"]["rect"]
    bright_title = 0
    for y in range(int(t_rect["y"]), int(t_rect["y"] + t_rect["h"])):
        for x in range(int(t_rect["x"]), int(t_rect["x"] + t_rect["w"])):
            i = (y * PARITY_W + x) * 4
            if bgra[i] > 200 and bgra[i + 1] > 200 and bgra[i + 2] > 200 and bgra[i + 3] == 255:
                bright_title += 1

    def count_opaque(rect: dict) -> int:
        cnt = 0
        for y in range(int(rect["y"]) + 2, int(rect["y"] + rect["h"]) - 2):
            for x in range(int(rect["x"]) + 2, int(rect["x"] + rect["w"]) - 2):
                i = (y * PARITY_W + x) * 4
                if bgra[i + 3] == 255:
                    cnt += 1
        return cnt

    run_op = count_opaque(geom_by_name["run"]["rect"])
    field_op = count_opaque(geom_by_name["field"]["rect"])

    if svg_err > LSB_TOLERANCE or svg_px == 0:
        raise AssertionError(f"[{tag}] svg_asset mismatch: max_err={svg_err}")
    if png_err > LSB_TOLERANCE or png_px == 0:
        raise AssertionError(f"[{tag}] png_asset mismatch: max_err={png_err}")
    if sw_err > LSB_TOLERANCE or sw_px == 0:
        raise AssertionError(f"[{tag}] swatch mismatch: max_err={sw_err}")
    if margin_err > LSB_TOLERANCE or margin_px == 0:
        raise AssertionError(f"[{tag}] clear margin mismatch: max_err={margin_err}")
    if bright_title == 0 or run_op == 0 or field_op == 0:
        raise AssertionError(f"[{tag}] missing title/control pixels: title={bright_title} run={run_op} field={field_op}")

    return {
        "svg_max_err": svg_err,
        "png_max_err": png_err,
        "swatch_max_err": sw_err,
        "margin_max_err": margin_err,
        "bright_title_px": bright_title,
        "run_opaque_px": run_op,
        "field_opaque_px": field_op,
    }, oracle


def verify_assets_offscreen(dpr: int, meta: dict, bgra: bytes, out_dir: Path) -> dict:
    assert meta["physical_display"] is False
    assert meta["display_receipt_promoted"] is False
    width = ASSETS_W * dpr
    height = ASSETS_H * dpr
    assert len(bgra) == width * height * 4

    buf = fill_bgra_clear(width, height)
    for asset in meta["assets"]:
        rgba = bytes.fromhex(asset["cpu_rgba_hex"])
        rx = int(round(asset["rect"]["x"] * dpr))
        ry = int(round(asset["rect"]["y"] * dpr))
        rw = int(round(asset["rect"]["w"] * dpr))
        rh = int(round(asset["rect"]["h"] * dpr))
        blit_straight_rgba_over_clear(buf, width, rx, ry, rw, rh, rgba)
    oracle = bytes(buf)

    asset_results = {}
    for asset in meta["assets"]:
        name = asset["name"]
        tol = WEBP_MIXED_LSB_TOLERANCE if name == "webp_asset" else LSB_TOLERANCE
        rx = int(round(asset["rect"]["x"] * dpr))
        ry = int(round(asset["rect"]["y"] * dpr))
        rw = int(round(asset["rect"]["w"] * dpr))
        rh = int(round(asset["rect"]["h"] * dpr))
        err, px = max_region_err(bgra, oracle, width, height, rx + dpr, ry + dpr, rx + rw - dpr, ry + rh - dpr)
        if px == 0 or err > tol:
            raise AssertionError(f"D3D12 offscreen {dpr}x mismatch for {name}: err={err} > tol={tol}")
        asset_results[name] = {"checked_pixels": px, "max_abs_err": err, "tolerance_lsb": tol, "pass": True}

    margin_err, margin_px = max_region_err(bgra, oracle, width, height, 0, 180 * dpr, width, height)
    if margin_px == 0 or margin_err > LSB_TOLERANCE:
        raise AssertionError(f"D3D12 offscreen {dpr}x margin bleed: err={margin_err}")

    (out_dir / f"win_assets_offscreen_{dpr}x.png").write_bytes(encode_png_rgba(width, height, bgra_to_rgba(bgra)))
    (out_dir / f"win_assets_cpu_oracle_{dpr}x.png").write_bytes(encode_png_rgba(width, height, bgra_to_rgba(oracle)))
    return {
        "dpr": dpr,
        "physical_display": False,
        "display_receipt_promoted": False,
        "assets": asset_results,
        "margin_max_err": margin_err,
    }


def parse_kv(stdout: str, prefix: str) -> dict[str, str]:
    kv = {}
    for line in stdout.splitlines():
        if line.startswith(prefix) and "=" in line:
            k, v = line.split("=", 1)
            kv[k] = v
    return kv


def parse_adapter(line_prefix: str, text: str) -> dict:
    m = re.search(
        rf"WIN_ADAPTER_DESC lane={re.escape(line_prefix)} desc=(.+?) vendor=(\d+) device=(\d+) flags=(\d+) warp=(true|false) dgen=(\d+) lgen=(\d+) scgen=(\d+) removed=(\d+)",
        text,
    )
    if not m:
        raise AssertionError(f"Missing WIN_ADAPTER_DESC for lane={line_prefix}")
    return {
        "description": m.group(1),
        "vendor_id": f"0x{int(m.group(2)):04x}",
        "device_id": f"0x{int(m.group(3)):04x}",
        "flags": int(m.group(4)),
        "is_warp": m.group(5) == "true",
        "device_gen": int(m.group(6)),
        "layer_gen": int(m.group(7)),
        "swapchain_gen": int(m.group(8)),
        "device_removed_count": int(m.group(9)),
    }


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--repo", required=True)
    ap.add_argument("--out-dir", required=True)
    ap.add_argument("--specimen-exe", required=True)
    ap.add_argument("--native-exe", required=True)
    args = ap.parse_args()

    repo = Path(args.repo)
    out = Path(args.out_dir)
    out.mkdir(parents=True, exist_ok=True)

    source_hashes = verify_cross_fixture_hashes(repo)

    # 1. #40 Win DirectWrite grayscale vs ClearType specimen (HW + WARP)
    spec_out = run_checked([args.specimen_exe, str(out)], cwd=str(out))
    (out / "win_text_specimen.log").write_text(spec_out, encoding="utf-8")
    for req in ("DWRITE_CLEARTYPE_SPECIMEN ", "TEXT_SPECIMEN_BACKEND_OK backend=HW", "TEXT_SPECIMEN_BACKEND_OK backend=WARP", "WIN_TEXT_SPECIMEN_OK"):
        if req not in spec_out:
            raise AssertionError(f"#40 specimen missing marker {req!r}")
    if "gray_fringe=1" in spec_out or "fresh_equal=0" in spec_out:
        raise AssertionError("#40 specimen reported fringe or non-determinism")
    print(spec_out.splitlines()[0], flush=True)
    print("VERIFIED #40 Win text specimen (HW + WARP grayscale & DirectWrite ClearType 3x1 check)", flush=True)

    # 2. #41 Win HW vs WARP offscreen parity & 2-run determinism vs #19 replay + CPU oracle
    parity_artifacts: dict[str, dict] = {}
    parity_bgra: dict[str, bytes] = {}
    for lane, force_warp in [("hw", False), ("warp", True)]:
        runs = []
        for rix in (1, 2):
            env = dict(os.environ)
            env["VEIN_WIN_RENDER_MODE"] = "parity_offscreen"
            if force_warp:
                env["BLOOD_UI_FORCE_WARP"] = "1"
            else:
                env.pop("BLOOD_UI_FORCE_WARP", None)
            stdout = run_checked([args.native_exe], env=env, cwd=str(out))
            (out / f"parity_{lane}_run{rix}.log").write_text(stdout, encoding="utf-8")
            if "WIN_PARITY_OFFSCREEN_OK" not in stdout:
                raise AssertionError(f"Missing WIN_PARITY_OFFSCREEN_OK ({lane} run {rix})")
            kv = parse_kv(stdout, "WIN_PARITY_")
            runs.append((stdout, kv))

        assert runs[0][1]["WIN_PARITY_BUNDLE_JSON"] == runs[1][1]["WIN_PARITY_BUNDLE_JSON"], f"{lane} bundle non-deterministic"
        assert runs[0][1]["WIN_PARITY_BGRA_HEX"] == runs[1][1]["WIN_PARITY_BGRA_HEX"], f"{lane} BGRA non-deterministic"

        kv0 = runs[0][1]
        bundle = json.loads(kv0["WIN_PARITY_BUNDLE_JSON"])
        svg_rgba = bytes.fromhex(kv0["WIN_PARITY_SVG_RGBA_HEX"])
        png_rgba = bytes.fromhex(kv0["WIN_PARITY_PNG_RGBA_HEX"])
        bgra = bytes.fromhex(kv0["WIN_PARITY_BGRA_HEX"])
        ad = parse_adapter("parity_offscreen", runs[0][0])
        assert ad["is_warp"] == force_warp
        if not force_warp:
            assert (ad["flags"] & 2) == 0, f"Expected HW adapter, got software flags={ad['flags']}"
        else:
            assert ad["vendor_id"] == "0x1414", f"Expected Microsoft WARP 0x1414, got {ad['vendor_id']}"

        oracle_diff, oracle_bgra = verify_parity_oracle(bgra, bundle, svg_rgba, png_rgba, lane)
        (out / f"parity_{lane}_offscreen.png").write_bytes(encode_png_rgba(PARITY_W, PARITY_H, bgra_to_rgba(bgra)))
        (out / "parity_cpu_oracle.png").write_bytes(encode_png_rgba(PARITY_W, PARITY_H, bgra_to_rgba(oracle_bgra)))
        parity_bgra[lane] = bgra
        parity_artifacts[lane] = {"adapter": ad, "oracle_diff": oracle_diff}

    hw_vs_warp_max_err = max(abs(a - b) for a, b in zip(parity_bgra["hw"], parity_bgra["warp"]))
    if hw_vs_warp_max_err > LSB_TOLERANCE:
        raise AssertionError(f"HW vs WARP full-framebuffer parity exceeded {LSB_TOLERANCE} LSB: max_err={hw_vs_warp_max_err}")
    print(f"VERIFIED #41 Win HW vs WARP offscreen parity: max_abs_err={hw_vs_warp_max_err} LSB (HW={parity_artifacts['hw']['adapter']['description']}, WARP={parity_artifacts['warp']['adapter']['description']})", flush=True)

    # 3. #43 Win D3D12 offscreen 1x & 2x asset oracle on physical AMD Radeon RX 6900 XT
    env_off = dict(os.environ)
    env_off["VEIN_WIN_RENDER_MODE"] = "assets_offscreen"
    env_off.pop("BLOOD_UI_FORCE_WARP", None)
    off_stdout = run_checked([args.native_exe], env=env_off, cwd=str(out))
    (out / "assets_offscreen.log").write_text(off_stdout, encoding="utf-8")
    assert "WIN_ASSETS_OFFSCREEN_OK" in off_stdout
    kv_off = parse_kv(off_stdout, "WIN_ASSETS_OFFSCREEN_")
    off1 = verify_assets_offscreen(1, json.loads(kv_off["WIN_ASSETS_OFFSCREEN_1X_JSON"]), bytes.fromhex(kv_off["WIN_ASSETS_OFFSCREEN_1X_BGRA_HEX"]), out)
    off2 = verify_assets_offscreen(2, json.loads(kv_off["WIN_ASSETS_OFFSCREEN_2X_JSON"]), bytes.fromhex(kv_off["WIN_ASSETS_OFFSCREEN_2X_BGRA_HEX"]), out)
    print("VERIFIED #43 Win D3D12 offscreen 1x & 2x CPU oracle parity", flush=True)

    # 4. Interactive Session 1 Win32/DirectComposition runs (#41 HW & WARP windowed + #43 RX 6900 XT windowed)
    s1_log = out / "session1_rendering.log"
    s1_bat = out / "session1_rendering.cmd"
    shot_parity_hw = out / "win_parity_hw.png"
    shot_parity_warp = out / "win_parity_warp.png"
    shot_assets_hw = out / "win_assets_rx6900xt.png"

    bat_body = f"""@echo off
setlocal
echo === PARITY_WINDOWED_HW === > "{s1_log}"
set "VEIN_WIN_RENDER_MODE=parity_windowed"
set "VEIN_WIN_PARITY_SCREENSHOT={shot_parity_hw}"
set "BLOOD_UI_FORCE_WARP="
"{args.native_exe}" >> "{s1_log}" 2>&1
echo PARITY_WIN_HW_EXIT=%errorlevel% >> "{s1_log}"

echo === PARITY_WINDOWED_WARP === >> "{s1_log}"
set "VEIN_WIN_RENDER_MODE=parity_windowed"
set "VEIN_WIN_PARITY_SCREENSHOT={shot_parity_warp}"
set "BLOOD_UI_FORCE_WARP=1"
"{args.native_exe}" >> "{s1_log}" 2>&1
echo PARITY_WIN_WARP_EXIT=%errorlevel% >> "{s1_log}"

echo === ASSETS_WINDOWED_RX6900XT === >> "{s1_log}"
set "VEIN_WIN_RENDER_MODE=assets_windowed"
set "VEIN_WIN_ASSETS_SCREENSHOT={shot_assets_hw}"
set "BLOOD_UI_FORCE_WARP="
"{args.native_exe}" >> "{s1_log}" 2>&1
echo ASSETS_WIN_EXIT=%errorlevel% >> "{s1_log}"
echo === SESSION1_DONE === >> "{s1_log}"
"""
    s1_bat.write_text(bat_body, encoding="utf-8")

    if is_session_zero():
        print("Detected Session 0; dispatching Session 1 Win32/DComp rendering checks via temporary schtasks /IT...", flush=True)
        full_s1 = dispatch_session1_batch(s1_bat, s1_log, "=== SESSION1_DONE ===", timeout_s=90.0)
    else:
        run_checked(["cmd.exe", "/c", str(s1_bat)], cwd=str(out))
        full_s1 = s1_log.read_text(encoding="utf-8", errors="replace")

    print("=== Session 1 Log ===")
    print(full_s1)

    for req in ("PARITY_WIN_HW_EXIT=0", "PARITY_WIN_WARP_EXIT=0", "ASSETS_WIN_EXIT=0", "WIN_PARITY_WINDOWED_OK", "WIN_ASSETS_NATIVE_OK"):
        if req not in full_s1:
            raise AssertionError(f"Session 1 missing marker: {req}")

    hw_win_sec = full_s1.split("=== PARITY_WINDOWED_HW ===")[1].split("PARITY_WIN_HW_EXIT=")[0]
    warp_win_sec = full_s1.split("=== PARITY_WINDOWED_WARP ===")[1].split("PARITY_WIN_WARP_EXIT=")[0]
    assets_win_sec = full_s1.split("=== ASSETS_WINDOWED_RX6900XT ===")[1].split("ASSETS_WIN_EXIT=")[0]

    hw_win_ad = parse_adapter("parity_windowed", hw_win_sec)
    warp_win_ad = parse_adapter("parity_windowed", warp_win_sec)
    assets_win_ad = parse_adapter("assets_windowed", assets_win_sec)
    assert not hw_win_ad["is_warp"] and warp_win_ad["is_warp"] and not assets_win_ad["is_warp"]

    markers = [
        "NATIVE_LIVE_1 ",
        "ANIM_STEP_2 ",
        "RESIZE_DPR_3 ",
        "HIDDEN_REDUCED_4 ",
        "SOURCE_REPLACE_RECREATE_5 ",
        "NEGATIVE_CONTROLS_6 ",
        "TEARDOWN_7 ",
        "WIN_ASSETS_NATIVE_OK",
    ]
    pos = 0
    for m in markers:
        pos = assets_win_sec.find(m, pos)
        if pos < 0:
            raise AssertionError(f"Missing or out-of-order #43 marker: {m}")
        pos += len(m)

    times = [int(x) for x in re.findall(r"presented_ns=(\d+)", assets_win_sec)]
    if len(times) != 6 or any(t <= 0 for t in times) or not all(times[i] < times[i + 1] for i in range(5)):
        raise AssertionError(f"Expected 6 strictly increasing #27 presented_ns receipts, got: {times}")

    m_td = re.search(
        r"TEARDOWN_7 allocated=(\d+) reclaimed=(\d+) gpu_uploads=(\d+) gpu_reclaimed=(\d+) "
        r"warm_alloc_delta=(\d+) explicit_errors=(\d+) prep_p95_ns=(\d+) prep_max_ns=(\d+) cache_bytes=(\d+)",
        assets_win_sec,
    )
    if not m_td:
        raise AssertionError("Missing TEARDOWN_7 telemetry summary")
    alloc, recl, gpu_up, gpu_rel, warm_alloc, errs, prep_p95, prep_max, cache_bytes = map(int, m_td.groups())
    assert alloc > 0 and alloc == recl, f"Lease leak: {alloc} != {recl}"
    assert gpu_up > 0 and gpu_up == gpu_rel, f"GPU texture leak: {gpu_up} != {gpu_rel}"
    assert warm_alloc == 0, f"Warm heap alloc delta != 0: {warm_alloc}"
    assert errs >= 5, f"Expected >=5 explicit negative errors, got {errs}"
    assert prep_p95 <= MAX_PREP_P95_NS, f"prep_p95_ns exceeded ceiling: {prep_p95}"
    assert cache_bytes <= MAX_CACHE_BYTES, f"cache_bytes exceeded ceiling: {cache_bytes}"

    for shot in (shot_parity_hw, shot_parity_warp, shot_assets_hw):
        if not shot.exists() or shot.read_bytes()[:8] != b"\x89PNG\r\n\x1a\n":
            raise AssertionError(f"Missing or invalid PNG screenshot: {shot}")

    def decode_png_rows(path: Path) -> tuple[int, int, bytes]:
        data = path.read_bytes()
        pos, w, h, idat = 8, 0, 0, bytearray()
        while pos < len(data):
            n, ctype = struct.unpack(">I4s", data[pos:pos + 8])
            chunk = data[pos + 8:pos + 8 + n]
            pos += 12 + n
            if ctype == b"IHDR":
                w, h = struct.unpack(">II", chunk[:8])
            elif ctype == b"IDAT":
                idat.extend(chunk)
        raw = zlib.decompress(bytes(idat))
        stride = w * 4
        out_px = bytearray()
        prev = bytearray(stride)
        for y in range(h):
            ft = raw[y * (stride + 1)]
            row = bytearray(raw[y * (stride + 1) + 1:(y + 1) * (stride + 1)])
            if ft == 1:
                for i in range(4, stride):
                    row[i] = (row[i] + row[i - 4]) & 0xFF
            elif ft == 2:
                for i in range(stride):
                    row[i] = (row[i] + prev[i]) & 0xFF
            elif ft == 3:
                for i in range(stride):
                    row[i] = (row[i] + ((row[i - 4] if i >= 4 else 0) + prev[i]) // 2) & 0xFF
            elif ft == 4:
                for i in range(stride):
                    a = row[i - 4] if i >= 4 else 0
                    b = prev[i]
                    c = prev[i - 4] if i >= 4 else 0
                    p = a + b - c
                    pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                    pr = a if (pa <= pb and pa <= pc) else (b if pb <= pc else c)
                    row[i] = (row[i] + pr) & 0xFF
            elif ft != 0:
                raise AssertionError(f"Unsupported PNG filter {ft} in {path}")
            out_px.extend(row)
            prev = row
        return w, h, bytes(out_px)

    pw1, ph1, px_hw_win = decode_png_rows(shot_parity_hw)
    pw2, ph2, px_warp_win = decode_png_rows(shot_parity_warp)
    assert (pw1, ph1) == (pw2, ph2) and pw1 >= 320 and ph1 >= 220
    hw_vs_warp_win_err = max(abs(a - b) for a, b in zip(px_hw_win, px_warp_win))
    assert hw_vs_warp_win_err <= LSB_TOLERANCE, f"Windowed HW vs WARP screenshot exceeded {LSB_TOLERANCE} LSB: {hw_vs_warp_win_err}"

    report = {
        "schema": 1,
        "source_hashes": source_hashes,
        "issue_40_text": {
            "d3d12_glyph_pso": "R8_GRAYSCALE_ONLY",
            "directwrite_cleartype_3x1_checked": True,
            "backends_verified": ["HW", "WARP"],
        },
        "issue_41_warp_parity": {
            "hw_vs_warp_offscreen_max_abs_err_lsb": hw_vs_warp_max_err,
            "hw_vs_warp_windowed_max_abs_err_lsb": hw_vs_warp_win_err,
            "hw_offscreen": parity_artifacts["hw"],
            "warp_offscreen": parity_artifacts["warp"],
            "hw_windowed_adapter": hw_win_ad,
            "warp_windowed_adapter": warp_win_ad,
        },
        "issue_43_d3d12_assets": {
            "offscreen_1x": off1,
            "offscreen_2x": off2,
            "windowed_adapter": assets_win_ad,
            "presented_ns": times,
            "allocated_leases": alloc,
            "reclaimed_leases": recl,
            "gpu_uploads": gpu_up,
            "gpu_reclaimed": gpu_rel,
            "warm_alloc_delta": warm_alloc,
            "explicit_negative_errors": errs,
            "prep_p95_ns": prep_p95,
            "prep_max_ns": prep_max,
            "cache_bytes": cache_bytes,
        },
    }
    (out / "win_rendering_report.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(
        f"VERIFIED #40/#41/#43 Windows rendering: hw_vs_warp_err={hw_vs_warp_max_err}LSB "
        f"presented_ns={times} leases={alloc}/{recl} gpu={gpu_up}/{gpu_rel} "
        f"prep_p95_ms={prep_p95/1e6:.3f}",
        flush=True,
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
