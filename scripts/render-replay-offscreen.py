#!/usr/bin/env python3
"""Bounded witness + CPU pixel oracle + artifact writer for the pinned render-replay executable."""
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


def encode_png_rgba(width: int, height: int, rgba: bytes) -> bytes:
    assert len(rgba) == width * height * 4
    stride = width * 4
    raw = bytearray()
    for y in range(height):
        raw.append(0)  # filter type None
        row = rgba[y * stride : (y + 1) * stride]
        raw.extend(row)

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


def build_cpu_oracle_bgra(geom_by_name: dict) -> bytes:
    """Independent CPU reference buffer for deterministic solid/raster & surface regions."""
    buf = bytearray(EXPECTED_BGRA_LEN)  # transparent black background outside retained nodes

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

    # Control background plates (dark theme surface)
    fill_rect(geom_by_name["run"]["rect"], 19, 17, 17, 255)
    fill_rect(geom_by_name["field"]["rect"], 19, 17, 17, 255)
    # SVG #ff0000 raster -> BGRA (0, 0, 255, 255)
    fill_rect(geom_by_name["asset"]["rect"], 0, 0, 255, 255)
    # Rect #0080ff swatch -> BGRA (255, 128, 0, 255)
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


def verify_cpu_oracle(bgra: bytes, bundle: dict) -> tuple[dict, bytes]:
    geom_by_name = {g["name"]: g for g in bundle["geometry_resource_snapshot"]["geometry"]}
    for required in ("panel", "title", "asset", "run", "field", "swatch"):
        if required not in geom_by_name:
            sys.exit(f"FAIL missing geometry node in replay bundle: {required}")

    oracle_bgra = build_cpu_oracle_bgra(geom_by_name)

    # Exact pixel comparison on deterministic raster & solid rect interiors
    asset_err, asset_px = max_region_err(bgra, oracle_bgra, geom_by_name["asset"]["rect"], inset=1)
    swatch_err, swatch_px = max_region_err(bgra, oracle_bgra, geom_by_name["swatch"]["rect"], inset=1)
    # Clear margin below panel (y in [114, 120)) must remain transparent black (no bleed)
    margin_err, margin_px = max_region_err(
        bgra, oracle_bgra, {"x": 0, "y": 114, "w": WIDTH, "h": 6}, inset=0
    )

    # Title bright ink presence witness inside title rect (not byte-exact font parity)
    t_rect = geom_by_name["title"]["rect"]
    bright_title = 0
    for y in range(int(t_rect["y"]), int(t_rect["y"] + t_rect["h"])):
        for x in range(int(t_rect["x"]), int(t_rect["x"] + t_rect["w"])):
            i = (y * WIDTH + x) * 4
            if bgra[i] > 200 and bgra[i + 1] > 200 and bgra[i + 2] > 200 and bgra[i + 3] == 255:
                bright_title += 1

    # Opaque interior check for run button & field control rects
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

    if asset_err > LSB_TOLERANCE or asset_px == 0:
        sys.exit(f"FAIL cpu_oracle asset interior mismatch: max_err={asset_err} px={asset_px}")
    if swatch_err > LSB_TOLERANCE or swatch_px == 0:
        sys.exit(f"FAIL cpu_oracle swatch interior mismatch: max_err={swatch_err} px={swatch_px}")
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
        "asset_interior": {"checked_pixels": asset_px, "max_abs_err": asset_err, "pass": True},
        "swatch_interior": {"checked_pixels": swatch_px, "max_abs_err": swatch_err, "pass": True},
        "clear_margin": {"checked_pixels": margin_px, "max_abs_err": margin_err, "pass": True},
        "title_ink_presence": {"bright_pixels": bright_title, "pass": True},
        "control_surface_presence": {"run_opaque_pixels": run_opaque, "field_opaque_pixels": field_opaque, "pass": True},
        "evidence_lane": "cpu_oracle_vs_metal_offscreen",
        "physical_display_claimed": False,
    }
    return report, oracle_bgra


def main() -> None:
    if sys.platform != "darwin":
        sys.exit("usage: render-replay-offscreen.py <built Mac render-replay fixture> [--out-dir <dir>]")

    parser = argparse.ArgumentParser(add_help=True)
    parser.add_argument("binary", help="Path to built render-replay executable")
    parser.add_argument("--out-dir", default=None, help="Directory to write replay JSON, BGRA, and PNG artifacts")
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
            timeout=20,
        )
    except subprocess.TimeoutExpired:
        sys.exit("FAIL offscreen timeout (20 s)")
    elapsed = time.monotonic() - start
    rss = resource.getrusage(resource.RUSAGE_CHILDREN).ru_maxrss

    if outcome.stderr:
        print(outcome.stderr.rstrip(), flush=True)
    print(f"native_exit={outcome.returncode} elapsed_s={elapsed:.6f} peak_process_rss_bytes={rss}", flush=True)

    if outcome.returncode:
        sys.exit(outcome.returncode)
    if rss > MAX_RSS_BYTES:
        sys.exit("FAIL offscreen peak process RSS > 256 MiB")

    bundle_raw = None
    bgra_hex = None
    for line in outcome.stdout.splitlines():
        if line.startswith("VEIN_REPLAY_BUNDLE_JSON="):
            bundle_raw = line.split("=", 1)[1]
        elif line.startswith("VEIN_REPLAY_BGRA_HEX="):
            bgra_hex = line.split("=", 1)[1]

    if not bundle_raw:
        sys.exit("FAIL missing VEIN_REPLAY_BUNDLE_JSON in executable stdout")
    if not bgra_hex:
        sys.exit("FAIL missing VEIN_REPLAY_BGRA_HEX in executable stdout")

    bundle = json.loads(bundle_raw)
    if bundle.get("schema") != 2:
        sys.exit(f"FAIL unexpected replay schema: {bundle.get('schema')}")
    negs = bundle.get("negative_controls", [])
    if not negs or any(not n.get("passed", False) for n in negs):
        sys.exit("FAIL one or more negative controls did not pass")

    bgra = bytes.fromhex(bgra_hex)
    if len(bgra) != EXPECTED_BGRA_LEN:
        sys.exit(f"FAIL unexpected BGRA readback size: {len(bgra)} != {EXPECTED_BGRA_LEN}")

    oracle_report, oracle_bgra = verify_cpu_oracle(bgra, bundle)

    # Write deterministic artifacts
    with open(os.path.join(out_dir, "replay_bundle.json"), "w", encoding="utf-8") as f:
        json.dump(bundle, f, indent=2, sort_keys=False)
        f.write("\n")
    with open(os.path.join(out_dir, "replay_trace.json"), "w", encoding="utf-8") as f:
        json.dump(bundle["trace"], f, indent=2)
        f.write("\n")
    with open(os.path.join(out_dir, "semantic_snapshot.json"), "w", encoding="utf-8") as f:
        json.dump(bundle["semantic_snapshot"], f, indent=2)
        f.write("\n")
    with open(os.path.join(out_dir, "geometry_resource_snapshot.json"), "w", encoding="utf-8") as f:
        json.dump(bundle["geometry_resource_snapshot"], f, indent=2)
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
        f"LANE cpu_oracle: PASS (asset_max_err={oracle_report['asset_interior']['max_abs_err']} "
        f"swatch_max_err={oracle_report['swatch_interior']['max_abs_err']} "
        f"margin_max_err={oracle_report['clear_margin']['max_abs_err']})",
        flush=True,
    )
    print("LANE offscreen_gpu: PASS (backend=Metal adapter_identity=unverified physical_display=false)", flush=True)
    print("LANE physical_hardware: BLOCKED_OR_NOT_CLAIMED (offscreen Metal readback is not physical scanout)", flush=True)
    print(f"Artifacts written: {out_dir}", flush=True)


if __name__ == "__main__":
    main()
