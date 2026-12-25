#!/usr/bin/env python3
"""Independent verifier and CPU-vs-Metal-offscreen oracle for #43 native-assets qualification."""
import argparse
import hashlib
import json
import os
import re
import struct
import subprocess
import sys
import time
import zlib
from pathlib import Path

VIEWPORT_W = 320
VIEWPORT_H = 240
MAX_RSS_BYTES = 256 * 1024 * 1024
MAX_PREP_P95_NS = 50_000_000
OFFSCREEN_LSB_TOLERANCE = 2
WEBP_MIXED_LSB_TOLERANCE = 4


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


def verify_cross_fixture_hashes(repo: Path) -> dict:
    """Prove the unified consumer pins exact identical source bytes as #34-#39 fixtures."""
    consumer_txt = (repo / "fixtures/native-assets/asset_consumer.blood").read_text()

    def sha_hex(b: bytes) -> str:
        return hashlib.sha256(b).hexdigest()

    def extract_u8_array(txt: str, anchor: str) -> bytes:
        part = txt.split(anchor, 1)[1].split("]", 1)[0]
        return bytes(int(x) for x in re.findall(r"(\d+)u8", part))

    png_file = (repo / "fixtures/static-assets/fixture.png").read_bytes()
    png_consumer = extract_u8_array(consumer_txt, "pub fn static_png_bytes() -> Vec<u8> {")
    assert png_file == png_consumer, "static PNG mismatch vs fixtures/static-assets/fixture.png"

    gif_orig = extract_u8_array((repo / "fixtures/gif-assets/fixture.blood").read_text(), "fn gif() -> Vec<u8> { [")
    gif_cons = extract_u8_array(consumer_txt, "pub fn gif_bytes() -> Vec<u8> {")
    assert gif_orig == gif_cons, "GIF mismatch vs fixtures/gif-assets/fixture.blood"

    apng_orig = extract_u8_array((repo / "fixtures/apng-assets/fixture.blood").read_text(), "fn apng() -> Vec<u8> { [")
    apng_cons = extract_u8_array(consumer_txt, "pub fn apng_bytes() -> Vec<u8> {")
    assert apng_orig == apng_cons, "APNG mismatch vs fixtures/apng-assets/fixture.blood"

    webp_orig = extract_u8_array((repo / "fixtures/webp-assets/fixture.blood").read_text(), "fn mixed() -> Vec<u8> { [")
    webp_cons = extract_u8_array(consumer_txt, "pub fn webp_mixed_bytes() -> Vec<u8> {")
    assert webp_orig == webp_cons, "WebP mismatch vs fixtures/webp-assets/fixture.blood"

    static_svg_orig = "<svg xmlns='http://www.w3.org/2000/svg' width='2' height='2'><rect x='0' y='0' width='1' height='2' fill='#ff0000'/><rect x='1' y='1' width='1' height='1' fill='#0000ff'/></svg>".encode()
    async_svg_orig = ("<svg width='256' height='256'>" + "".join(f"<rect x='{i*16}' y='0' width='16' height='256' fill='#ff0000'/>" for i in range(16)) + "</svg>").encode()
    motion_svg_orig = b"<svg width='8' height='8'><rect id='1' x='1' y='1' width='2' height='2' fill='#ff0000'/></svg>"

    hashes = {
        "static_png": sha_hex(png_consumer),
        "static_svg": sha_hex(static_svg_orig),
        "async_svg": sha_hex(async_svg_orig),
        "gif": sha_hex(gif_cons),
        "apng": sha_hex(apng_cons),
        "webp_mixed": sha_hex(webp_cons),
        "motion_svg": sha_hex(motion_svg_orig),
    }
    for k, digest in hashes.items():
        if digest not in consumer_txt:
            raise AssertionError(f"Pinned digest for {k} ({digest}) missing from asset_consumer.blood")
    return hashes


def build_cpu_oracle_bgra(width: int, height: int, dpr: int, assets: list[dict]) -> bytes:
    """Composites CPU reference RGBA rasters into a BGRA framebuffer matching offscreen target."""
    buf = bytearray(width * height * 4)
    for asset in assets:
        rgba = bytes.fromhex(asset["cpu_rgba_hex"])
        rx = int(round(asset["rect"]["x"] * dpr))
        ry = int(round(asset["rect"]["y"] * dpr))
        rw = int(round(asset["rect"]["w"] * dpr))
        rh = int(round(asset["rect"]["h"] * dpr))
        assert len(rgba) == rw * rh * 4, f"{asset['name']} size mismatch: {len(rgba)} vs {rw*rh*4}"
        for py in range(rh):
            for px in range(rw):
                si = (py * rw + px) * 4
                sr, sg, sb, sa = rgba[si], rgba[si + 1], rgba[si + 2], rgba[si + 3]
                di = ((ry + py) * width + (rx + px)) * 4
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
    return bytes(buf)


def compare_region(bgra: bytes, oracle: bytes, width: int, rect: dict, dpr: int, inset: int) -> tuple[int, int]:
    x0 = int(round(rect["x"] * dpr)) + inset
    y0 = int(round(rect["y"] * dpr)) + inset
    x1 = int(round((rect["x"] + rect["w"]) * dpr)) - inset
    y1 = int(round((rect["y"] + rect["h"]) * dpr)) - inset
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


def verify_offscreen_lane(dpr: int, meta: dict, bgra: bytes, out_dir: Path) -> dict:
    assert meta["physical_display"] is False, "Offscreen Metal readback must declare physical_display=false"
    assert meta["display_receipt_promoted"] is False, "Offscreen readback must not promote #27 receipt"
    width = VIEWPORT_W * dpr
    height = VIEWPORT_H * dpr
    assert len(bgra) == width * height * 4, f"BGRA size mismatch at {dpr}x"

    oracle_bgra = build_cpu_oracle_bgra(width, height, dpr, meta["assets"])
    asset_results = {}
    for asset in meta["assets"]:
        name = asset["name"]
        tol = WEBP_MIXED_LSB_TOLERANCE if name == "webp_asset" else OFFSCREEN_LSB_TOLERANCE
        err, px_count = compare_region(bgra, oracle_bgra, width, asset["rect"], dpr, inset=dpr)
        if px_count == 0 or err > tol:
            raise AssertionError(
                f"Offscreen vs CPU oracle mismatch at {dpr}x for {name}: max_err={err} > tol={tol} (px={px_count})"
            )
        asset_results[name] = {"checked_pixels": px_count, "max_abs_err": err, "tolerance_lsb": tol, "pass": True}

    # Check bottom clear margin (y = 180..240 pt) has zero bleed.
    margin_err, margin_px = compare_region(
        bgra, oracle_bgra, width, {"x": 0, "y": 180, "w": VIEWPORT_W, "h": 60}, dpr, inset=0
    )
    if margin_px == 0 or margin_err > OFFSCREEN_LSB_TOLERANCE:
        raise AssertionError(f"Offscreen margin bleed at {dpr}x: max_err={margin_err}")

    (out_dir / f"offscreen_{dpr}x.png").write_bytes(encode_png_rgba(width, height, bgra_to_rgba(bgra)))
    (out_dir / f"cpu_oracle_{dpr}x.png").write_bytes(encode_png_rgba(width, height, bgra_to_rgba(oracle_bgra)))
    return {
        "dpr": dpr,
        "width": width,
        "height": height,
        "physical_display": False,
        "display_receipt_promoted": False,
        "assets": asset_results,
        "clear_margin": {"checked_pixels": margin_px, "max_abs_err": margin_err, "pass": True},
    }


def main() -> None:
    if sys.platform != "darwin":
        sys.exit("BLOCKED: verify_assets.py Metal qualification requires arm64 macOS")

    parser = argparse.ArgumentParser()
    parser.add_argument("binary", help="Path to built native_assets binary")
    parser.add_argument("--repo", required=True, help="Repository root path")
    parser.add_argument("--out-dir", required=True, help="Output directory for qualification artifacts")
    args = parser.parse_args()

    repo = Path(args.repo)
    out_dir = Path(args.out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)

    source_hashes = verify_cross_fixture_hashes(repo)

    stdout_path = out_dir / "stdout.log"
    stderr_path = out_dir / "stderr.log"
    t0 = time.monotonic()
    with stdout_path.open("w", encoding="utf-8") as fout, stderr_path.open("w", encoding="utf-8") as ferr:
        proc = subprocess.Popen(
            [args.binary],
            stdout=fout,
            stderr=ferr,
            env={**os.environ, "BLOOD_UI_METAL_TRACE": "2"},
        )
        rss_samples_kb = []
        while proc.poll() is None:
            ps = subprocess.run(["ps", "-o", "rss=", "-p", str(proc.pid)], capture_output=True, text=True)
            val = ps.stdout.strip()
            if val.isdigit():
                rss_samples_kb.append(int(val))
            if time.monotonic() - t0 > 90:
                proc.kill()
                proc.wait()
                sys.exit("FAIL native_assets timed out after 90s")
            time.sleep(0.05)
    elapsed_s = time.monotonic() - t0
    stdout = stdout_path.read_text(encoding="utf-8", errors="replace")
    stderr = stderr_path.read_text(encoding="utf-8", errors="replace")
    peak_rss = max(rss_samples_kb) * 1024 if rss_samples_kb else 0
    try:
        import resource
        ru_max = resource.getrusage(resource.RUSAGE_CHILDREN).ru_maxrss
        peak_rss = max(peak_rss, ru_max)
    except Exception:
        pass

    for line in stdout.splitlines():
        if not line.startswith("NATIVE_ASSETS_OFFSCREEN_"):
            print(line, flush=True)
        elif line.startswith("NATIVE_ASSETS_OFFSCREEN_") and "_BGRA_HEX=" not in line:
            print(line[:180] + ("..." if len(line) > 180 else ""), flush=True)
    if stderr:
        print(stderr.rstrip(), file=sys.stderr, flush=True)

    print(f"TELEMETRY exit={proc.returncode} elapsed_s={elapsed_s:.3f} peak_rss_bytes={peak_rss}", flush=True)
    if proc.returncode != 0:
        sys.exit(f"FAIL native_assets exited with code {proc.returncode}")
    if peak_rss == 0 or peak_rss > MAX_RSS_BYTES:
        sys.exit(f"FAIL peak RSS out of bounds: {peak_rss} > {MAX_RSS_BYTES}")

    kv = {}
    for line in stdout.splitlines():
        if "=" in line and line.startswith("NATIVE_ASSETS_"):
            k, v = line.split("=", 1)
            kv[k] = v

    off1 = verify_offscreen_lane(
        1,
        json.loads(kv["NATIVE_ASSETS_OFFSCREEN_1X_JSON"]),
        bytes.fromhex(kv["NATIVE_ASSETS_OFFSCREEN_1X_BGRA_HEX"]),
        out_dir,
    )
    off2 = verify_offscreen_lane(
        2,
        json.loads(kv["NATIVE_ASSETS_OFFSCREEN_2X_JSON"]),
        bytes.fromhex(kv["NATIVE_ASSETS_OFFSCREEN_2X_BGRA_HEX"]),
        out_dir,
    )

    markers = [
        "NATIVE_LIVE_1 ",
        "ANIM_STEP_2 ",
        "RESIZE_DPR_3 ",
        "HIDDEN_REDUCED_4 ",
        "SOURCE_REPLACE_RECREATE_5 ",
        "NEGATIVE_CONTROLS_6 ",
        "TEARDOWN_7 ",
        "NATIVE_ASSETS_ALL_OK",
    ]
    pos = 0
    for m in markers:
        pos = stdout.find(m, pos)
        if pos < 0:
            sys.exit(f"FAIL missing or out-of-order marker: {m}")
        pos += len(m)

    times = [int(x) for x in re.findall(r"presented_ns=(\d+)", stdout)]
    if len(times) != 6 or any(t <= 0 for t in times) or not all(times[i] < times[i + 1] for i in range(5)):
        sys.exit(f"FAIL expected 6 strictly increasing positive #27 presented_ns receipts, got: {times}")

    m_td = re.search(
        r"TEARDOWN_7 allocated=(\d+) reclaimed=(\d+) gpu_uploads=(\d+) gpu_reclaimed=(\d+) "
        r"warm_alloc_delta=(\d+) explicit_errors=(\d+) prep_p95_ns=(\d+) prep_max_ns=(\d+) cache_bytes=(\d+)",
        stdout,
    )
    if not m_td:
        sys.exit("FAIL missing TEARDOWN_7 telemetry summary")
    alloc, recl, gpu_up, gpu_rel, warm_alloc, errs, prep_p95, prep_max, cache_bytes = map(int, m_td.groups())
    assert alloc > 0 and alloc == recl, f"lease leak: {alloc} != {recl}"
    assert gpu_up > 0 and gpu_up == gpu_rel, f"GPU texture leak: {gpu_up} != {gpu_rel}"
    assert warm_alloc == 0, f"warm heap alloc regression: {warm_alloc}"
    assert errs >= 4, f"expected >=4 explicit negative-control errors, got {errs}"
    assert prep_p95 <= MAX_PREP_P95_NS, f"prep_p95_ns exceeded ceiling: {prep_p95}"
    assert cache_bytes <= 524288, f"cache_bytes exceeded ceiling: {cache_bytes}"

    report = {
        "schema": 1,
        "source_hashes": source_hashes,
        "capability_matrix": {
            "mac_arm64_metal": "Supported",
            "windows_d3d12": "BLOCKED (#3 physical Windows x64 D3D12 host unavailable)",
            "linux_wayland_vulkan": "BLOCKED (#4 physical Linux Wayland Vulkan host unavailable)",
            "linux_x11_vulkan": "BLOCKED (#4 physical Linux X11 Vulkan host unavailable)",
        },
        "oracles": {
            "cpu_reference": {"pass": True, "prep_p95_ns": prep_p95, "prep_max_ns": prep_max, "cache_bytes": cache_bytes},
            "metal_offscreen_1x": off1,
            "metal_offscreen_2x": off2,
            "metal_native_window": {
                "surface_mode": "SurfaceMode.Standard",
                "physical_display_receipts": True,
                "presented_ns": times,
                "allocated_leases": alloc,
                "reclaimed_leases": recl,
                "gpu_uploads": gpu_up,
                "gpu_reclaimed": gpu_rel,
                "warm_alloc_delta": warm_alloc,
                "explicit_negative_errors": errs,
            },
        },
        "memory_latency": {
            "elapsed_s": elapsed_s,
            "peak_rss_bytes": peak_rss,
            "max_rss_bytes_ceiling": MAX_RSS_BYTES,
            "prep_p95_ns": prep_p95,
            "prep_p95_ns_ceiling": MAX_PREP_P95_NS,
        },
    }
    (out_dir / "qualification_report.json").write_text(json.dumps(report, indent=2) + "\n")
    print(
        f"VERIFIED #43 native-assets: presented_ns={times} leases={alloc}/{recl} gpu={gpu_up}/{gpu_rel} "
        f"warm_alloc_delta={warm_alloc} explicit_errors={errs} prep_p95_ms={prep_p95/1e6:.3f} "
        f"peak_rss_mib={peak_rss/(1024*1024):.2f}",
        flush=True,
    )


if __name__ == "__main__":
    main()
