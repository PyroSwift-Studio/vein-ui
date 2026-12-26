#!/usr/bin/env python3
"""Bounded isolated verifier & CPU-vs-llvmpipe oracle for Linux #40, #41, and #43."""
from __future__ import annotations

import argparse
import atexit
import hashlib
import json
import os
from pathlib import Path
import re
import resource
import shutil
import signal
import socket
import struct
import subprocess
import sys
import tempfile
import time
import zlib

PARITY_W = 160
PARITY_H = 120
ASSET_W = 320
ASSET_H = 240
MAX_RSS_BYTES = 256 * 1024 * 1024
MAX_PREP_P95_NS = 50_000_000
LSB_TOL = 2
WEBP_LSB_TOL = 4
CLEAR_BGRA = (24, 22, 22, 255)  # wgpu_linux.c headless clear (#161618ff)

_ACTIVE_PROCS: list[subprocess.Popen] = []


def _cleanup_all_procs() -> None:
    for p in reversed(_ACTIVE_PROCS):
        if p and p.poll() is None:
            try:
                os.killpg(os.getpgid(p.pid), signal.SIGTERM)
            except Exception:
                try:
                    p.terminate()
                except Exception:
                    pass
    time.sleep(0.2)
    for p in reversed(_ACTIVE_PROCS):
        if p and p.poll() is None:
            try:
                os.killpg(os.getpgid(p.pid), signal.SIGKILL)
            except Exception:
                try:
                    p.kill()
                except Exception:
                    pass
    _ACTIVE_PROCS.clear()


atexit.register(_cleanup_all_procs)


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


def clean_isolated_env(rt_dir: str) -> dict[str, str]:
    env = os.environ.copy()
    for k in ("DISPLAY", "WAYLAND_DISPLAY", "WAYLAND_SOCKET", "DBUS_SESSION_BUS_ADDRESS", "AT_SPI_BUS_ADDRESS"):
        env.pop(k, None)
    env["XDG_RUNTIME_DIR"] = rt_dir
    os.makedirs(rt_dir, mode=0o700, exist_ok=True)
    return env


def start_weston(env: dict[str, str], rt_dir: str, sock_name: str) -> subprocess.Popen:
    log_f = open(os.path.join(rt_dir, "weston.log"), "w", encoding="utf-8")
    p = subprocess.Popen(
        ["weston", "--backend=headless-backend.so", f"--socket={sock_name}", "--width=1280", "--height=720", "--idle-time=0"],
        env=env, stdout=log_f, stderr=subprocess.STDOUT, start_new_session=True,
    )
    _ACTIVE_PROCS.append(p)
    sock_path = os.path.join(rt_dir, sock_name)
    deadline = time.time() + 10.0
    while time.time() < deadline:
        if p.poll() is not None:
            raise RuntimeError(f"weston exited early: {Path(log_f.name).read_text()}")
        if os.path.exists(sock_path):
            env["WAYLAND_DISPLAY"] = sock_name
            return p
        time.sleep(0.1)
    raise RuntimeError("weston socket timeout")


def start_xvfb(env: dict[str, str], rt_dir: str) -> subprocess.Popen:
    for dnum in range(60, 95):
        port = 6000 + dnum
        s = socket.socket()
        try:
            s.bind(("127.0.0.1", port))
            s.close()
        except OSError:
            s.close()
            continue
        log_f = open(os.path.join(rt_dir, f"xvfb_{dnum}.log"), "w", encoding="utf-8")
        p = subprocess.Popen(
            ["Xvfb", f":{dnum}", "-screen", "0", "1280x720x24", "-ac", "-noreset"],
            env=env, stdout=log_f, stderr=subprocess.STDOUT, start_new_session=True,
        )
        time.sleep(0.4)
        if p.poll() is None:
            _ACTIVE_PROCS.append(p)
            env["DISPLAY"] = f":{dnum}"
            return p
        p2 = subprocess.Popen(
            ["Xvfb", f":{dnum}", "-nolisten", "local", "-listen", "tcp", "-screen", "0", "1280x720x24", "-ac", "-noreset"],
            env=env, stdout=log_f, stderr=subprocess.STDOUT, start_new_session=True,
        )
        time.sleep(0.4)
        if p2.poll() is None:
            _ACTIVE_PROCS.append(p2)
            env["DISPLAY"] = f"127.0.0.1:{dnum}"
            return p2
    raise RuntimeError("failed to launch isolated Xvfb")


def stop_proc(p: subprocess.Popen | None) -> None:
    if not p:
        return
    if p.poll() is None:
        try:
            os.killpg(os.getpgid(p.pid), signal.SIGTERM)
        except Exception:
            p.terminate()
        try:
            p.wait(timeout=3.0)
        except subprocess.TimeoutExpired:
            try:
                os.killpg(os.getpgid(p.pid), signal.SIGKILL)
            except Exception:
                p.kill()
            p.wait()
    if p in _ACTIVE_PROCS:
        _ACTIVE_PROCS.remove(p)


def parse_kv(stdout: str, prefix: str) -> dict[str, str]:
    kv: dict[str, str] = {}
    for line in stdout.splitlines():
        if "=" in line and line.startswith(prefix):
            k, v = line.split("=", 1)
            kv[k] = v
    return kv


def run_mode(binary: str, mode: str, env: dict[str, str], extra: dict[str, str] | None = None, timeout_s: int = 60) -> tuple[str, str, float, int]:
    run_env = env.copy()
    run_env["VEIN_LINUX_RENDER_MODE"] = mode
    if extra:
        run_env.update(extra)
    t0 = time.monotonic()
    res = subprocess.run([binary], env=run_env, capture_output=True, text=True, timeout=timeout_s)
    elapsed = time.monotonic() - t0
    rss = resource.getrusage(resource.RUSAGE_CHILDREN).ru_maxrss * 1024
    if res.returncode != 0:
        raise RuntimeError(f"mode={mode} failed rc={res.returncode}\nSTDOUT:\n{res.stdout}\nSTDERR:\n{res.stderr}")
    return res.stdout, res.stderr, elapsed, rss


# --- #40 FreeType/HarfBuzz Text Quality Verification ---

def check_text_pixels(bgra: bytes, w: int, h: int, bg_g: int, max_bg_diff: int) -> tuple[int, int]:
    assert len(bgra) == w * h * 4
    ink = 0
    partial = 0
    for i in range(0, len(bgra), 4):
        b, g, r, a = bgra[i], bgra[i + 1], bgra[i + 2], bgra[i + 3]
        assert abs(b - g) <= max_bg_diff and abs(g - r) <= 1 and abs(b - r) <= max_bg_diff, (
            f"RGB fringing detected: B={b} G={g} R={r} A={a}"
        )
        assert a == 255, f"unexpected alpha {a} on opaque/headless target"
        dg = abs(g - bg_g)
        if dg > 2:
            ink += 1
            if dg < 120:
                partial += 1
    assert ink > 40 and partial > 10, f"insufficient glyph coverage: ink={ink} partial={partial}"
    return ink, partial


def luma_centroid_x(bgra: bytes, w: int, h: int) -> float:
    sw = 0.0
    swx = 0.0
    for y in range(h):
        for x in range(w):
            lum = float(bgra[(y * w + x) * 4 + 1])
            if lum > 0.0:
                swx += x * lum
                sw += lum
    return swx / sw if sw > 0.0 else 0.0


def verify_text_quality_lane(binary: str, out_dir: Path) -> dict:
    iso = tempfile.mkdtemp(prefix="vn-f3-txt-")
    try:
        env = clean_isolated_env(iso)
        out1, _, dt1, _ = run_mode(binary, "text_specimen", env)
        out2, _, _, _ = run_mode(binary, "text_specimen", env)
        assert out1 == out2, "text_specimen output was not byte-deterministic across runs"
    finally:
        shutil.rmtree(iso, ignore_errors=True)

    assert "VEIN_TEXT_SPECIMEN_OK" in out1
    kv = parse_kv(out1, "VEIN_TEXT_")
    metrics = json.loads(kv["VEIN_TEXT_METRICS_JSON"])
    assert metrics["adv12"] > 0.0 and metrics["adv14"] > metrics["adv12"] and metrics["adv16"] > metrics["adv14"]
    assert metrics["ltr_end"] > 0.0 and metrics["rtl_start"] > metrics["rtl_end"] == 0.0

    summary = {"profile": kv["VEIN_TEXT_PROFILE"], "metrics": metrics, "scales": {}, "elapsed_s": dt1}
    for stag in ("1X", "125X", "2X"):
        scale_res = {}
        for mtag, max_diff in (("SURF_DARK", 2), ("OPAQUE_DARK", 1), ("HALF_MID", 1), ("OPAQUE_LIGHT", 1), ("HALF_SURF", 2)):
            w_s, h_s = kv[f"VEIN_TEXT_PX_{stag}_{mtag}_WH"].split("x")
            w, h = int(w_s), int(h_s)
            bgra = bytes.fromhex(kv[f"VEIN_TEXT_PX_{stag}_{mtag}_BGRA_HEX"])
            bg_g = bgra[1]
            ink, part = check_text_pixels(bgra, w, h, bg_g, max_diff)
            scale_res[mtag] = {"w": w, "h": h, "bg_g": bg_g, "ink_pixels": ink, "partial_aa_pixels": part}
            if (stag, mtag) in (("1X", "OPAQUE_DARK"), ("1X", "OPAQUE_LIGHT"), ("2X", "HALF_MID")):
                (out_dir / f"text_{stag.lower()}_{mtag.lower()}.png").write_bytes(
                    encode_png_rgba(w, h, bgra_to_rgba(bgra))
                )
        summary["scales"][stag] = scale_res

    w1, h1 = map(int, kv["VEIN_TEXT_PX_1X_OPAQUE_DARK_WH"].split("x"))
    rest_bgra = bytes.fromhex(kv["VEIN_TEXT_PX_1X_OPAQUE_DARK_BGRA_HEX"])
    shift_bgra = bytes.fromhex(kv["VEIN_TEXT_PX_1X_SHIFT05_BGRA_HEX"])
    assert rest_bgra != shift_bgra, "subpixel shift=0.5 did not alter rendered pixels"
    c0 = luma_centroid_x(rest_bgra, w1, h1)
    c1 = luma_centroid_x(shift_bgra, w1, h1)
    delta_c = c1 - c0
    assert 0.15 < delta_c < 0.85, f"subpixel centroid shift out of bounds: {delta_c}"
    summary["subpixel_shift_centroid_dx_px"] = delta_c
    print(
        f"[#40 TEXT] PASS profile={kv['VEIN_TEXT_PROFILE']} scales=1x,1.25x,2x "
        f"rgb_fringing=0 subpixel_dx={delta_c:.4f}px",
        flush=True,
    )
    return summary


# --- #41 VulkanLavapipe Parity & CPU Oracle Verification ---

def composite_rgba_over_clear(buf: bytearray, buf_w: int, buf_h: int, rect: dict, rgba: bytes, dpr: int = 1) -> None:
    rx = int(round(rect["x"] * dpr))
    ry = int(round(rect["y"] * dpr))
    rw = int(round(rect["w"] * dpr))
    rh = int(round(rect["h"] * dpr))
    assert len(rgba) == rw * rh * 4, f"rgba size {len(rgba)} != {rw*rh*4}"
    for py in range(rh):
        for px in range(rw):
            si = (py * rw + px) * 4
            sr, sg, sb, sa = rgba[si], rgba[si + 1], rgba[si + 2], rgba[si + 3]
            di = ((ry + py) * buf_w + (rx + px)) * 4
            if sa == 0:
                continue
            elif sa == 255:
                buf[di] = sb
                buf[di + 1] = sg
                buf[di + 2] = sr
                buf[di + 3] = 255
            else:
                a = sa / 255.0
                inv = 1.0 - a
                buf[di] = linear_to_srgb(srgb_to_linear(sb) * a + srgb_to_linear(buf[di]) * inv)
                buf[di + 1] = linear_to_srgb(srgb_to_linear(sg) * a + srgb_to_linear(buf[di + 1]) * inv)
                buf[di + 2] = linear_to_srgb(srgb_to_linear(sr) * a + srgb_to_linear(buf[di + 2]) * inv)
                buf[di + 3] = 255


def fill_clear_bgra(w: int, h: int) -> bytearray:
    buf = bytearray(w * h * 4)
    b, g, r, a = CLEAR_BGRA
    for i in range(0, len(buf), 4):
        buf[i] = b
        buf[i + 1] = g
        buf[i + 2] = r
        buf[i + 3] = a
    return buf


def max_region_err(bgra: bytes, oracle: bytes, width: int, height: int, rect: dict, dpr: int = 1, inset: int = 0) -> tuple[int, int]:
    x0 = max(0, int(round(rect["x"] * dpr)) + inset)
    y0 = max(0, int(round(rect["y"] * dpr)) + inset)
    x1 = min(width, int(round((rect["x"] + rect["w"]) * dpr)) - inset)
    y1 = min(height, int(round((rect["y"] + rect["h"]) * dpr)) - inset)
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


def verify_lavapipe_parity_lane(binary: str, out_dir: Path) -> dict:
    iso = tempfile.mkdtemp(prefix="vn-f3-par-")
    try:
        env = clean_isolated_env(iso)
        out1, _, dt1, _ = run_mode(binary, "lavapipe_parity", env)
        out2, _, _, _ = run_mode(binary, "lavapipe_parity", env)
    finally:
        shutil.rmtree(iso, ignore_errors=True)

    assert "VEIN_LAVAPIPE_PARITY_OK" in out1
    kv1 = parse_kv(out1, "VEIN_PARITY_")
    kv2 = parse_kv(out2, "VEIN_PARITY_")
    for k in ("VEIN_PARITY_ADAPTER_JSON", "VEIN_PARITY_BUNDLE_JSON", "VEIN_PARITY_SVG_RGBA_HEX", "VEIN_PARITY_PNG_RGBA_HEX", "VEIN_PARITY_BGRA_HEX"):
        assert kv1[k] == kv2[k], f"non-deterministic {k} across independent lavapipe runs"

    adapter = json.loads(kv1["VEIN_PARITY_ADAPTER_JSON"])
    assert adapter["classification"] == "SoftwareLavapipe"
    assert adapter["adapter_type"] == 3 and adapter["vendor_id"] == 0x10005
    assert "llvmpipe" in adapter["name"].lower()
    assert adapter["vulkan_hardware"] == "BLOCKED"

    bundle = json.loads(kv1["VEIN_PARITY_BUNDLE_JSON"])
    assert bundle["schema"] == 2
    assert bundle["evidence_lanes"]["vulkan_hardware"] == "BLOCKED"
    assert bundle["evidence_lanes"]["vulkan_lavapipe"] == "SEPARATE_SOFTWARE_LANE"

    svg_rgba = bytes.fromhex(kv1["VEIN_PARITY_SVG_RGBA_HEX"])
    png_rgba = bytes.fromhex(kv1["VEIN_PARITY_PNG_RGBA_HEX"])
    bgra = bytes.fromhex(kv1["VEIN_PARITY_BGRA_HEX"])
    assert len(svg_rgba) == 1024 and len(png_rgba) == 1024 and len(bgra) == PARITY_W * PARITY_H * 4

    geom_by_name = {g["name"]: g for g in bundle["geometry_resource_snapshot"]["geometry"]}
    oracle = fill_clear_bgra(PARITY_W, PARITY_H)
    composite_rgba_over_clear(oracle, PARITY_W, PARITY_H, geom_by_name["svg_asset"]["rect"], svg_rgba, 1)
    composite_rgba_over_clear(oracle, PARITY_W, PARITY_H, geom_by_name["png_asset"]["rect"], png_rgba, 1)

    def fill_rect(rect: dict, b: int, g: int, r: int, a: int) -> None:
        for y in range(int(rect["y"]), int(rect["y"] + rect["h"])):
            for x in range(int(rect["x"]), int(rect["x"] + rect["w"])):
                i = (y * PARITY_W + x) * 4
                oracle[i], oracle[i + 1], oracle[i + 2], oracle[i + 3] = b, g, r, a

    fill_rect(geom_by_name["run"]["rect"], 19, 17, 17, 255)
    fill_rect(geom_by_name["field"]["rect"], 19, 17, 17, 255)
    fill_rect(geom_by_name["swatch"]["rect"], 255, 128, 0, 255)

    svg_err, svg_px = max_region_err(bgra, bytes(oracle), PARITY_W, PARITY_H, geom_by_name["svg_asset"]["rect"], 1, inset=1)
    png_r = geom_by_name["png_asset"]["rect"]
    png_err, png_px = 0, 0
    for qx, qy in ((0, 0), (8, 0), (0, 8), (8, 8)):
        e, p = max_region_err(bgra, bytes(oracle), PARITY_W, PARITY_H, {"x": png_r["x"] + qx, "y": png_r["y"] + qy, "w": 8, "h": 8}, 1, inset=1)
        png_err = max(png_err, e)
        png_px += p
    swatch_err, swatch_px = max_region_err(bgra, bytes(oracle), PARITY_W, PARITY_H, geom_by_name["swatch"]["rect"], 1, inset=1)
    margin_err, margin_px = max_region_err(bgra, bytes(oracle), PARITY_W, PARITY_H, {"x": 0, "y": 108, "w": PARITY_W, "h": 12}, 1, inset=0)

    assert svg_px > 0 and svg_err <= LSB_TOL, f"svg_err={svg_err}"
    assert png_px > 0 and png_err <= LSB_TOL, f"png_err={png_err}"
    assert swatch_px > 0 and swatch_err <= LSB_TOL, f"swatch_err={swatch_err}"
    assert margin_px > 0 and margin_err <= LSB_TOL, f"margin_err={margin_err}"

    (out_dir / "parity_bundle.json").write_text(json.dumps(bundle, indent=2) + "\n")
    (out_dir / "offscreen.bgra").write_bytes(bgra)
    (out_dir / "offscreen.png").write_bytes(encode_png_rgba(PARITY_W, PARITY_H, bgra_to_rgba(bgra)))
    (out_dir / "cpu_oracle.png").write_bytes(encode_png_rgba(PARITY_W, PARITY_H, bgra_to_rgba(bytes(oracle))))
    diff_report = {
        "schema": 1,
        "adapter": adapter,
        "lsb_tolerance": LSB_TOL,
        "svg_asset_vs_pkg_svg": {"checked_pixels": svg_px, "max_abs_err": svg_err, "pass": True},
        "png_asset_vs_pkg_image": {"checked_pixels": png_px, "max_abs_err": png_err, "pass": True},
        "swatch_interior": {"checked_pixels": swatch_px, "max_abs_err": swatch_err, "pass": True},
        "clear_margin": {"checked_pixels": margin_px, "max_abs_err": margin_err, "pass": True},
        "physical_display_claimed": False,
        "vulkan_hardware_status": "BLOCKED",
    }
    (out_dir / "oracle_diff.json").write_text(json.dumps(diff_report, indent=2) + "\n")
    print(
        f"[#41 PARITY] PASS software_driver=VulkanLavapipe ({adapter['name']}) "
        f"svg_err={svg_err} png_err={png_err} swatch_err={swatch_err} margin_err={margin_err} "
        f"determinism=byte_identical vulkan_hardware=BLOCKED",
        flush=True,
    )
    return {"adapter": adapter, "diff": diff_report, "elapsed_s": dt1}


# --- #43 Integrated Asset Qualification Verification ---

def verify_cross_fixture_hashes(repo: Path) -> dict[str, str]:
    txt = (repo / "fixtures/linux-rendering/native_main.blood.txt").read_text()

    def extract_u8(src: str, anchor: str) -> bytes:
        part = src.split(anchor, 1)[1].split("]", 1)[0]
        return bytes(int(x) for x in re.findall(r"(\d+)u8", part))

    png_file = (repo / "fixtures/static-assets/fixture.png").read_bytes()
    png_cons = extract_u8(txt, "pub fn static_png_bytes() -> Vec<u8> {")
    assert png_file == png_cons

    gif_orig = extract_u8((repo / "fixtures/gif-assets/fixture.blood").read_text(), "fn gif() -> Vec<u8> { [")
    gif_cons = extract_u8(txt, "pub fn gif_bytes() -> Vec<u8> {")
    assert gif_orig == gif_cons

    apng_orig = extract_u8((repo / "fixtures/apng-assets/fixture.blood").read_text(), "fn apng() -> Vec<u8> { [")
    apng_cons = extract_u8(txt, "pub fn apng_bytes() -> Vec<u8> {")
    assert apng_orig == apng_cons

    webp_orig = extract_u8((repo / "fixtures/webp-assets/fixture.blood").read_text(), "fn mixed() -> Vec<u8> { [")
    webp_cons = extract_u8(txt, "pub fn webp_mixed_bytes() -> Vec<u8> {")
    assert webp_orig == webp_cons

    digests = {
        "static_png": hashlib.sha256(png_cons).hexdigest(),
        "gif": hashlib.sha256(gif_cons).hexdigest(),
        "apng": hashlib.sha256(apng_cons).hexdigest(),
        "webp_mixed": hashlib.sha256(webp_cons).hexdigest(),
    }
    for k, d in digests.items():
        if d not in txt:
            raise AssertionError(f"digest {k}={d} missing from wgpu_assets_tests.blood")
    return digests


def verify_assets_offscreen_lane(binary: str, out_dir: Path) -> dict:
    iso = tempfile.mkdtemp(prefix="vn-f3-off-")
    try:
        env = clean_isolated_env(iso)
        out, _, dt, _ = run_mode(binary, "assets_offscreen", env)
    finally:
        shutil.rmtree(iso, ignore_errors=True)
    assert "VEIN_LINUX_ASSETS_OFFSCREEN_OK" in out
    kv = parse_kv(out, "VEIN_LINUX_ASSETS_OFFSCREEN_")

    res = {}
    for dpr, tag in ((1, "1X"), (2, "2X")):
        meta = json.loads(kv[f"VEIN_LINUX_ASSETS_OFFSCREEN_{tag}_JSON"])
        bgra = bytes.fromhex(kv[f"VEIN_LINUX_ASSETS_OFFSCREEN_{tag}_BGRA_HEX"])
        assert meta["physical_display"] is False and meta["display_receipt_promoted"] is False
        assert meta["software_driver"] == "VulkanLavapipe"
        w, h = ASSET_W * dpr, ASSET_H * dpr
        assert len(bgra) == w * h * 4

        oracle = fill_clear_bgra(w, h)
        for asset in meta["assets"]:
            composite_rgba_over_clear(oracle, w, h, asset["rect"], bytes.fromhex(asset["cpu_rgba_hex"]), dpr)

        asset_diffs = {}
        for asset in meta["assets"]:
            name = asset["name"]
            tol = WEBP_LSB_TOL if name == "webp_asset" else LSB_TOL
            err, px = max_region_err(bgra, bytes(oracle), w, h, asset["rect"], dpr, inset=dpr)
            assert px > 0 and err <= tol, f"offscreen {dpr}x {name} err={err} > tol={tol}"
            asset_diffs[name] = {"checked_pixels": px, "max_abs_err": err, "tolerance_lsb": tol, "pass": True}

        margin_err, margin_px = max_region_err(
            bgra, bytes(oracle), w, h, {"x": 0, "y": 180, "w": ASSET_W, "h": 60}, dpr, inset=0
        )
        assert margin_px > 0 and margin_err <= LSB_TOL, f"offscreen {dpr}x margin_err={margin_err}"

        (out_dir / f"assets_offscreen_{dpr}x.png").write_bytes(encode_png_rgba(w, h, bgra_to_rgba(bgra)))
        (out_dir / f"assets_cpu_oracle_{dpr}x.png").write_bytes(encode_png_rgba(w, h, bgra_to_rgba(bytes(oracle))))
        res[f"{dpr}x"] = {"assets": asset_diffs, "margin_err": margin_err, "margin_px": margin_px}
    print("[#43 OFFSCREEN] PASS 1x & 2x all 6 adapters matched CPU oracle (<=2 LSB; <=4 LSB WebP)", flush=True)
    return {"elapsed_s": dt, "dprs": res}


def verify_assets_windowed_lane(binary: str, lane: str) -> dict:
    iso = tempfile.mkdtemp(prefix=f"vn-f3-{lane[:2]}-")
    env = clean_isolated_env(iso)
    disp_proc = None
    try:
        if lane == "wayland":
            disp_proc = start_weston(env, iso, f"wl-f3-{os.getpid()}")
        else:
            disp_proc = start_xvfb(env, iso)
        out, _, dt, rss = run_mode(binary, "assets_windowed", env, {"VEIN_LINUX_RENDER_LANE": lane}, timeout_s=60)
    finally:
        stop_proc(disp_proc)
        shutil.rmtree(iso, ignore_errors=True)

    markers = [
        f"ADAPTER_INFO lane={lane} ",
        f"NATIVE_LIVE_1 lane={lane} ",
        f"ANIM_STEP_2 lane={lane} ",
        f"RESIZE_DPR_3 lane={lane} ",
        f"HIDDEN_REDUCED_4 lane={lane} ",
        f"SOURCE_REPLACE_RECREATE_5 lane={lane} ",
        f"NEGATIVE_CONTROLS_6 lane={lane} ",
        f"TEARDOWN_7 lane={lane} ",
        f"LINUX_ASSETS_LIVE_OK lane={lane}",
    ]
    pos = 0
    for m in markers:
        idx = out.find(m, pos)
        if idx < 0:
            raise AssertionError(f"[{lane}] missing or out-of-order marker: {m}\n{out}")
        pos = idx + len(m)

    times = [int(x) for x in re.findall(r"presented_ns=(\d+)", out)]
    if len(times) != 6 or any(t <= 0 for t in times) or not all(times[i] < times[i + 1] for i in range(5)):
        raise AssertionError(f"[{lane}] expected 6 monotonic positive receipts, got: {times}")

    m_td = re.search(
        rf"TEARDOWN_7 lane={lane} allocated=(\d+) reclaimed=(\d+) gpu_uploads=(\d+) gpu_reclaimed=(\d+) "
        r"warm_alloc_delta=(\d+) explicit_errors=(\d+) prep_p95_ns=(\d+) prep_max_ns=(\d+) cache_bytes=(\d+)",
        out,
    )
    assert m_td, f"[{lane}] missing TEARDOWN_7 summary"
    alloc, recl, gpu_up, gpu_rel, warm_alloc, errs, prep_p95, prep_max, cache_bytes = map(int, m_td.groups())
    assert alloc > 0 and alloc == recl
    assert gpu_up > 0 and gpu_up == gpu_rel
    assert warm_alloc == 0
    assert errs >= 4
    assert prep_p95 <= MAX_PREP_P95_NS
    assert cache_bytes <= 524288
    assert rss <= MAX_RSS_BYTES

    print(
        f"[#43 LIVE:{lane}] PASS software_driver=VulkanLavapipe presented_ns={times} "
        f"leases={alloc}/{recl} gpu={gpu_up}/{gpu_rel} warm_alloc={warm_alloc} errs={errs} "
        f"prep_p95_ms={prep_p95/1e6:.3f} elapsed_s={dt:.3f}",
        flush=True,
    )
    return {
        "lane": lane,
        "software_driver": "VulkanLavapipe",
        "presented_ns": times,
        "allocated": alloc,
        "reclaimed": recl,
        "gpu_uploads": gpu_up,
        "gpu_reclaimed": gpu_rel,
        "warm_alloc_delta": warm_alloc,
        "explicit_errors": errs,
        "prep_p95_ns": prep_p95,
        "prep_max_ns": prep_max,
        "cache_bytes": cache_bytes,
        "elapsed_s": dt,
    }


def main() -> None:
    if sys.platform != "linux":
        sys.exit("BLOCKED: verify_linux_rendering.py requires Linux")

    parser = argparse.ArgumentParser()
    parser.add_argument("binary", help="Path to vein_linux_rendering.main executable")
    parser.add_argument("--repo", required=True, help="Repository root path")
    parser.add_argument("--out-dir", required=True, help="Output directory for artifacts")
    args = parser.parse_args()

    repo = Path(args.repo)
    out_dir = Path(args.out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)

    source_hashes = verify_cross_fixture_hashes(repo)
    text_summary = verify_text_quality_lane(args.binary, out_dir)
    parity_summary = verify_lavapipe_parity_lane(args.binary, out_dir)
    offscreen_summary = verify_assets_offscreen_lane(args.binary, out_dir)
    wayland_summary = verify_assets_windowed_lane(args.binary, "wayland")
    x11_summary = verify_assets_windowed_lane(args.binary, "x11")

    report = {
        "schema": 1,
        "source_hashes": source_hashes,
        "capability_matrix": {
            "linux_headless_lavapipe": "Supported (Software VulkanLavapipe / Mesa llvmpipe)",
            "linux_weston_wayland_lavapipe": "Supported (Isolated headless Weston + Software VulkanLavapipe / Mesa llvmpipe)",
            "linux_xvfb_x11_lavapipe": "Supported (Isolated Xvfb + Software VulkanLavapipe / Mesa llvmpipe)",
            "linux_vulkan_hardware": "BLOCKED (#4 bare-metal physical Linux Vulkan hardware GPU unavailable)",
        },
        "ticket_40_text": text_summary,
        "ticket_41_lavapipe_parity": parity_summary,
        "ticket_43_assets": {
            "offscreen_oracle": offscreen_summary,
            "weston_wayland": wayland_summary,
            "xvfb_x11": x11_summary,
        },
    }
    (out_dir / "linux_rendering_report.json").write_text(json.dumps(report, indent=2) + "\n")
    print("VERIFIED Linux F3 (#40, #41 VulkanLavapipe, #43 Weston/Xvfb/Offscreen); VulkanHardware=BLOCKED", flush=True)


if __name__ == "__main__":
    main()
