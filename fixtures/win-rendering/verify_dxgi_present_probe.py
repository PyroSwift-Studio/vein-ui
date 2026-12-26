"""Classify a bounded diagnostic transcript, not a display qualification."""
import json
import re
import sys

FIELDS = {
    "PROBE": "remote software vendor device qpc_freq",
    "BASE": "hr id refresh sync_refresh qpc",
    "SUBMIT": "epoch serial before_hr before present_hr after_hr after qpc",
    "FENCE": "epoch serial qpc",
    "STAT": "epoch serial hr id refresh sync_refresh qpc observed",
    "END": "epoch serial",
    "PROBE_END": "",
}
DISJOINT = 0x887A000B

def parse(line):
    kind, *tokens = line.split()
    if kind not in FIELDS:
        raise ValueError("unknown marker")
    expected = set(FIELDS[kind].split())
    result = {}
    for token in tokens:
        key, sep, value = token.partition("=")
        if not sep or key not in expected or key in result:
            raise ValueError("unexpected or duplicate key")
        hex_value = key.endswith("hr")
        pattern = r"[0-9a-fA-F]{8}" if hex_value else r"0|[1-9][0-9]{0,18}"
        if not re.fullmatch(pattern, value):
            raise ValueError("invalid value")
        result[key] = int(value, 16 if hex_value else 10)
    if set(result) != expected:
        raise ValueError("missing field")
    return kind, result

def audit(lines):
    records = iter(parse(line) for line in lines if line.strip())
    def expect(kind):
        record = next(records, None)
        if record is None or record[0] != kind:
            raise ValueError(f"expected {kind}")
        return record[1]

    host = expect("PROBE")
    if host["remote"] not in (0, 1) or host["software"] not in (0, 1) or host["qpc_freq"] <= 0:
        raise ValueError("invalid host provenance")
    baseline = expect("BASE")
    last_count = baseline["id"] if baseline["hr"] == 0 else None
    last_qpc = baseline["qpc"] if baseline["hr"] == 0 else 0
    last_refresh = baseline["refresh"] if baseline["hr"] == 0 else 0
    frames = []
    for serial in range(1, 5):
        sub = expect("SUBMIT")
        token = (1, serial)
        if (sub["epoch"], sub["serial"]) != token:
            raise ValueError("foreign or repeated submission")
        fence = expect("FENCE")
        if (fence["epoch"], fence["serial"]) != token or fence["qpc"] < sub["qpc"]:
            raise ValueError("invalid GPU fence witness")
        status = "UNKNOWN"
        count_ok = (
            sub["before_hr"] == sub["present_hr"] == sub["after_hr"] == 0
            and 0 <= sub["before"] < 0xffffffff
            and sub["after"] == sub["before"] + 1
            and (last_count is None or last_count <= sub["before"])
        )
        count = sub["after"]
        disjoint = False
        samples = 0
        prior_observed = fence["qpc"]
        while True:
            kind, stat = next(records, (None, None))
            if kind not in ("STAT", "END") or (stat["epoch"], stat["serial"]) != token:
                raise ValueError("missing or foreign statistics/end")
            if kind == "END":
                break
            samples += 1
            if samples > 100 or stat["observed"] < prior_observed:
                raise ValueError("invalid sample bound/order")
            prior_observed = stat["observed"]
            if stat["hr"] == DISJOINT:
                disjoint = True
                continue
            if not count_ok or stat["hr"] != 0 or disjoint or status == "EXACT_STATS_MATCH":
                if status == "EXACT_STATS_MATCH":
                    raise ValueError("extra samples after terminal match")
                continue
            if stat["id"] > count:
                disjoint = True  # skipped IDs are not retroactive confirmation
                continue
            if (
                stat["id"] == count and stat["qpc"] > last_qpc
                and sub["qpc"] <= stat["qpc"] <= stat["observed"]
                and stat["refresh"] > last_refresh
                and stat["sync_refresh"] > 0
            ):
                status = "EXACT_STATS_MATCH"
                last_count, last_qpc, last_refresh = count, stat["qpc"], stat["refresh"]
        if not samples:
            raise ValueError("missing statistics sample")
        if host["remote"] or host["software"]:
            status = "REMOTE_OR_SOFTWARE_DIAGNOSTIC_" + status
        frames.append({"epoch": 1, "serial": serial, "present_id": count if count_ok else None,
                       "classification": status, "samples": samples})
    expect("PROBE_END")
    if next(records, None) is not None:
        raise ValueError("records after end")
    return {"host": host, "frames": frames, "physical_qualification": False,
            "note": "Exact stats match is a diagnostic OS observation, not proof of physical scanout."}

if __name__ == "__main__":
    try:
        with open(sys.argv[1], encoding="utf-8") as stream:
            print(json.dumps(audit(stream), indent=2))
    except (OSError, ValueError, IndexError) as exc:
        print(f"invalid or incomplete probe: {exc}", file=sys.stderr)
        sys.exit(2)
