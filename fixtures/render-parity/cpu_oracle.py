#!/usr/bin/env python3
"""CPU reference pixel oracle & #41 parity artifact writer for render-parity."""
import argparse
import json
import os
import resource
import struct
import subprocess
import sys
import time
import zlib

WIDTH = 160
HEIGHT = 120
EXPECTED_BGRA_LEN = WIDTH * HEIGHT * 4
MAX_RSS_BYTES = 256 * 1024 * 1024
LSB_TOLERANCE = 2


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


def build_cpu_oracle_bgra(geom_by_name: dict, svg_rgba: bytes, png_rgba: bytes) -> bytes:
    """Build independent CPU reference BGRA buffer from pkg/svg + pkg/image rasters & geometry."""
    buf = bytearray(EXPECTED_BGRA_LEN)

    def fill_rect(rect: dict, b: int, g: int, r: int, a: int) -> None:
        x0 = max(0, int(rect["x"]))
        y0 = max(0, int(rect["y"]))
        x1 = min(WIDTH, int(rect["x"] + rect["w"]))
        y1 = min(HEIGHT, int(rect["y"] + rect["h"]))
        for y in range(y0, y1):
            for x in range(x0, x1):
                i = (y * WIDTH + x) * 4
                buf[i] = b
                buf[i + 1] = g
                buf[i + 2] = r
                buf[i + 3] = a

    def blit_straight_rgba_over_clear(rect: dict, rgba: bytes) -> None:
        w = int(rect["w"])
        h = int(rect["h"])
        x0 = int(rect["x"])
        y0 = int(rect["y"])
        assert len(rgba) == w * h * 4
        for py in range(h):
            for px in range(w):
                si = (py * w + px) * 4
                sr, sg, sb, sa = rgba[si], rgba[si + 1], rgba[si + 2], rgba[si + 3]
                di = ((y0 + py) * WIDTH + (x0 + px)) * 4
                if sa == 0:
                    buf[di] = 0
                    buf[di + 1] = 0
                    buf[di + 2] = 0
                    buf[di + 3] = 0
                elif sa == 255:
                    buf[di] = sb
                    buf[di + 1] = sg
                    buf[di + 2] = sr
                    buf[di + 3] = 255
                else:
                    a = sa / 255.0
                    buf[di] = linear_to_srgb(srgb_to_linear(sb) * a)
                    buf[di + 1] = linear_to_srgb(srgb_to_linear(sg) * a)
                    buf[di + 2] = linear_to_srgb(srgb_to_linear(sr) * a)
                    buf[di + 3] = sa

    blit_straight_rgba_over_clear(geom_by_name["svg_asset"]["rect"], svg_rgba)
    blit_straight_rgba_over_clear(geom_by_name["png_asset"]["rect"], png_rgba)
    fill_rect(geom_by_name["run"]["rect"], 19, 17, 17, 255)
    fill_rect(geom_by_name["field"]["rect"], 19, 17, 17, 255)
    fill_rect(geom_by_name["swatch"]["rect"], 255, 128, 0, 255)
    return bytes(buf)


def max_region_err(bgra: bytes, oracle: bytes, rect: dict, inset: int = 0) -> tuple[int, int]:
    x0 = max(0, int(rect["x"]) + inset)
    y0 = max(0, int(rect["y"]) + inset)
    x1 = min(WIDTH, int(rect["x"] + rect["w"]) - inset)
    y1 = min(HEIGHT, int(rect["y"] + rect["h"]) - inset)
    max_err = 0
    checked = 0
    for y in range(y0, y1):
        for x in range(x0, x1):
            i = (y * WIDTH + x) * 4
            for c in range(4):
                err = abs(bgra[i + c] - oracle[i + c])
                if err > max_err:
                    max_err = err
            checked += 1
    return max_err, checked


def verify_cpu_oracle(bgra: bytes, bundle: dict, svg_rgba: bytes, png_rgba: bytes) -> tuple[dict, bytes]:
    geom_by_name = {g["name"]: g for g in bundle["geometry_resource_snapshot"]["geometry"]}
    for required in ("panel", "title", "svg_asset", "png_asset", "run", "field", "swatch"):
        if required not in geom_by_name:
            sys.exit(f"FAIL missing geometry node in parity bundle: {required}")

    oracle_bgra = build_cpu_oracle_bgra(geom_by_name, svg_rgba, png_rgba)

    svg_err, svg_px = max_region_err(bgra, oracle_bgra, geom_by_name["svg_asset"]["rect"], inset=1)
    # Check PNG asset interior with inset=1 across top-left, top-right (50% alpha), bottom-left, bottom-right.
    png_r = geom_by_name["png_asset"]["rect"]
    png_err = 0
    png_px = 0
    for qx, qy in ((0, 0), (8, 0), (0, 8), (8, 8)):
        e, p = max_region_err(
            bgra,
            oracle_bgra,
            {"x": png_r["x"] + qx, "y": png_r["y"] + qy, "w": 8, "h": 8},
            inset=1,
        )
        png_err = max(png_err, e)
        png_px += p

    swatch_err, swatch_px = max_region_err(bgra, oracle_bgra, geom_by_name["swatch"]["rect"], inset=1)
    margin_err, margin_px = max_region_err(
        bgra, oracle_bgra, {"x": 0, "y": 108, "w": WIDTH, "h": 12}, inset=0
    )

    t_rect = geom_by_name["title"]["rect"]
    bright_title = 0
    for y in range(int(t_rect["y"]), int(t_rect["y"] + t_rect["h"])):
        for x in range(int(t_rect["x"]), int(t_rect["x"] + t_rect["w"])):
            i = (y * WIDTH + x) * 4
            if bgra[i] > 200 and bgra[i + 1] > 200 and bgra[i + 2] > 200 and bgra[i + 3] == 255:
                bright_title += 1

    def count_opaque(rect: dict) -> int:
        cnt = 0
        for y in range(int(rect["y"]) + 2, int(rect["y"] + rect["h"]) - 2):
            for x in range(int(rect["x"]) + 2, int(rect["x"] + rect["w"]) - 2):
                i = (y * WIDTH + x) * 4
                if bgra[i + 3] == 255:
                    cnt += 1
        return cnt

    run_opaque = count_opaque(geom_by_name["run"]["rect"])
    field_opaque = count_opaque(geom_by_name["field"]["rect"])

    if svg_err > LSB_TOLERANCE or svg_px == 0:
        sys.exit(f"FAIL cpu_oracle svg_asset mismatch: max_err={svg_err} px={svg_px}")
    if png_err > LSB_TOLERANCE or png_px == 0:
        sys.exit(f"FAIL cpu_oracle png_asset mismatch: max_err={png_err} px={png_px}")
    if swatch_err > LSB_TOLERANCE or swatch_px == 0:
        sys.exit(f"FAIL cpu_oracle swatch mismatch: max_err={swatch_err} px={swatch_px}")
    if margin_err > LSB_TOLERANCE or margin_px == 0:
        sys.exit(f"FAIL cpu_oracle margin bleed: max_err={margin_err} px={margin_px}")
    if bright_title == 0:
        sys.exit("FAIL cpu_oracle title ink presence: 0 bright pixels")
    if run_opaque == 0 or field_opaque == 0:
        sys.exit(f"FAIL cpu_oracle control surfaces not opaque: run={run_opaque} field={field_opaque}")

    report = {
        "schema": 1,
        "viewport": {"w": WIDTH, "h": HEIGHT},
        "lsb_tolerance": LSB_TOLERANCE,
        "svg_asset_vs_pkg_svg": {"checked_pixels": svg_px, "max_abs_err": svg_err, "pass": True},
        "png_asset_vs_pkg_image": {"checked_pixels": png_px, "max_abs_err": png_err, "pass": True},
        "swatch_interior": {"checked_pixels": swatch_px, "max_abs_err": swatch_err, "pass": True},
        "clear_margin": {"checked_pixels": margin_px, "max_abs_err": margin_err, "pass": True},
        "title_ink_presence": {"bright_pixels": bright_title, "pass": True},
        "control_surface_presence": {"run_opaque_pixels": run_opaque, "field_opaque_pixels": field_opaque, "pass": True},
        "evidence_lane": "cpu_pkg_svg_image_oracle_vs_metal_offscreen",
        "whole_scene_cpu_fallback_claimed": False,
        "physical_display_claimed": False,
    }
    return report, oracle_bgra


def main() -> None:
    if sys.platform != "darwin":
        sys.exit("BLOCKED: render-parity CPU oracle harness requires arm64 macOS")

    parser = argparse.ArgumentParser(add_help=True)
    parser.add_argument("binary", help="Path to built render-parity executable")
    parser.add_argument("--out-dir", default=None, help="Directory to write parity artifacts")
    args = parser.parse_args()

    out_dir = args.out_dir or os.path.join(os.path.dirname(os.path.abspath(args.binary)), "artifacts")
    os.makedirs(out_dir, exist_ok=True)

    start = time.monotonic()
    try:
        outcome = subprocess.run(
            [args.binary],
            env={**os.environ, "BLOOD_UI_METAL_TRACE": "2"},
            capture_output=True,
            text=True,
            timeout=60,
        )
    except subprocess.TimeoutExpired:
        sys.exit("FAIL render-parity timeout (60 s)")
    elapsed = time.monotonic() - start
    rss = resource.getrusage(resource.RUSAGE_CHILDREN).ru_maxrss

    if outcome.stderr:
        print(outcome.stderr.rstrip(), flush=True)
    print(f"native_exit={outcome.returncode} elapsed_s={elapsed:.6f} peak_process_rss_bytes={rss}", flush=True)

    if outcome.returncode:
        sys.exit(outcome.returncode)
    if rss > MAX_RSS_BYTES:
        sys.exit("FAIL render-parity peak process RSS > 256 MiB")

    kv = {}
    for line in outcome.stdout.splitlines():
        if "=" in line and line.startswith("VEIN_PARITY_"):
            k, v = line.split("=", 1)
            kv[k] = v

    for req in ("VEIN_PARITY_BUNDLE_JSON", "VEIN_PARITY_SVG_RGBA_HEX", "VEIN_PARITY_PNG_RGBA_HEX", "VEIN_PARITY_BGRA_HEX"):
        if req not in kv:
            sys.exit(f"FAIL missing {req} in executable stdout")

    bundle = json.loads(kv["VEIN_PARITY_BUNDLE_JSON"])
    if bundle.get("schema") != 2:
        sys.exit(f"FAIL unexpected parity schema: {bundle.get('schema')}")
    lanes = bundle.get("evidence_lanes", {})
    if lanes.get("d3d12_warp") != "BLOCKED" or lanes.get("vulkan_lavapipe") != "BLOCKED":
        sys.exit(f"FAIL unexpected cross-OS software driver status: {lanes}")
    if lanes.get("mac_cpu_whole_scene") != "Unsupported":
        sys.exit(f"FAIL unexpected Mac whole-scene CPU status: {lanes}")

    negs = bundle.get("negative_controls", [])
    if not negs or any(not n.get("passed", False) for n in negs):
        sys.exit("FAIL one or more #41 negative controls did not pass")

    svg_rgba = bytes.fromhex(kv["VEIN_PARITY_SVG_RGBA_HEX"])
    png_rgba = bytes.fromhex(kv["VEIN_PARITY_PNG_RGBA_HEX"])
    bgra = bytes.fromhex(kv["VEIN_PARITY_BGRA_HEX"])
    if len(svg_rgba) != 1024 or len(png_rgba) != 1024 or len(bgra) != EXPECTED_BGRA_LEN:
        sys.exit("FAIL unexpected pixel buffer sizes")

    oracle_report, oracle_bgra = verify_cpu_oracle(bgra, bundle, svg_rgba, png_rgba)

    with open(os.path.join(out_dir, "parity_bundle.json"), "w", encoding="utf-8") as f:
        json.dump(bundle, f, indent=2)
        f.write("\n")
    with open(os.path.join(out_dir, "offscreen.bgra"), "wb") as f:
        f.write(bgra)
    with open(os.path.join(out_dir, "offscreen.png"), "wb") as f:
        f.write(encode_png_rgba(WIDTH, HEIGHT, bgra_to_rgba(bgra)))
    with open(os.path.join(out_dir, "cpu_oracle.png"), "wb") as f:
        f.write(encode_png_rgba(WIDTH, HEIGHT, bgra_to_rgba(oracle_bgra)))
    with open(os.path.join(out_dir, "oracle_diff.json"), "w", encoding="utf-8") as f:
        json.dump(oracle_report, f, indent=2)
        f.write("\n")

    print(f"LANE pure_replay: PASS (negatives={len(negs)}/{len(negs)} trace_steps={len(bundle['trace'])})", flush=True)
    print(
        f"LANE cpu_oracle: PASS (svg_max_err={oracle_report['svg_asset_vs_pkg_svg']['max_abs_err']} "
        f"png_max_err={oracle_report['png_asset_vs_pkg_image']['max_abs_err']} "
        f"swatch_max_err={oracle_report['swatch_interior']['max_abs_err']} "
        f"margin_max_err={oracle_report['clear_margin']['max_abs_err']})",
        flush=True,
    )
    print("LANE offscreen_gpu: PASS (backend=Metal adapter_identity=unverified physical_display=false)", flush=True)
    print("LANE mac_cpu_whole_scene: Unsupported (CPU pkg/svg+pkg/image is asset reference only)", flush=True)
    print("LANE d3d12_warp: BLOCKED (no physical/virtual Windows x64 + D3D12 host)", flush=True)
    print("LANE vulkan_lavapipe: BLOCKED (no Linux Wayland/X11 + Vulkan/Mesa host)", flush=True)
    print("LANE physical_hardware: BLOCKED_OR_NOT_CLAIMED (offscreen Metal readback is not physical scanout)", flush=True)


if __name__ == "__main__":
    main()
