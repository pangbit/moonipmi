"""Compare saved synthetic SEL rows to the pinned handler with no interface."""

import argparse
import hashlib
import json
import os
from datetime import datetime, timezone
from pathlib import Path
import re
import subprocess
import sys
import tempfile

EXAMPLE = Path(__file__).resolve().parents[1] / "examples/power_supply_replacement"
sys.path.insert(0, str(EXAMPLE))
from reference import build_reference
from replay import repository_info
from replay_saved_inventory import write_saved_inputs


def exact_binary(directory, expected):
    manifest = directory / "receipt.json"
    if manifest.is_symlink() or not manifest.is_file() or manifest.stat().st_size > 65536:
        raise SystemExit("A regular, bounded local receipt file is required.")
    receipt = json.loads(manifest.read_text())
    source = receipt.get("source", {})
    if not re.fullmatch(r"[0-9a-f]{40}|[0-9a-f]{64}", expected) or (
            receipt.get("schema") != "moonipmi.offline-verification/v1" or
            receipt.get("scope") != "offline_synthetic_only" or
            source != {"kind": "clean_commit", "head": expected, "exact_commit": expected,
                       "required_commit": expected}):
        raise SystemExit("A retained offline receipt for the specified clean commit is required.")
    binary = directory / "moonipmi.exe"
    if binary.is_symlink() or not binary.is_file() or binary.stat().st_size > 64 * 1024 * 1024:
        raise SystemExit("A regular, bounded local MoonIPMI build is required.")
    digest = hashlib.sha256(binary.read_bytes()).hexdigest()
    if receipt.get("native_cli") != {"filename": binary.name, "sha256": digest}:
        raise SystemExit("The native CLI bytes do not match the retained offline receipt.")
    return binary, {"source_commit": expected, "binary_sha256": digest}


def run(command, env):
    result = subprocess.run(command, env=env, capture_output=True, text=True, timeout=15)
    return {"exit": result.returncode, "stdout": result.stdout, "stderr": result.stderr}


def wanted_rows(raw):
    rows = []
    for i in range(0, len(raw), 16):
        item = raw[i:i + 16]
        assert len(item) == 16 and item[2] == 2 and item[7:12] == b"\x20\x00\x04\x25\x31"
        assert item[12] in (0x6F, 0xEF) and item[13:] in (b"\x00\x00\x00", b"\x01\x00\x00")
        rows.append({
            "record_id": int.from_bytes(item[:2], "little"),
            "epoch": int.from_bytes(item[3:7], "little"),
            "sensor_number": 0x31,
            "description": ("Present", "Absent")[item[13]],
            "direction": "Deasserted" if item[12] & 0x80 else "Asserted",
        })
    return rows


def moon_rows(stdout, raw):
    rows = []
    for i, block in enumerate(stdout.strip().split("\n\n") if stdout else []):
        fields = dict(tuple(part.strip() for part in line.split(":", 1)) for line in block.splitlines())
        if (fields["Record Type"] != "0x02" or fields["Sensor Type"] != "0x25" or
                fields["Timestamp class"] != "Unix seconds" or
                fields["Raw Record"] != raw[16 * i:16 * i + 16].hex()):
            raise SystemExit("MoonIPMI lost an event class, timestamp category or the saved bytes.")
        rows.append({
            "record_id": int(fields["SEL Record ID"], 16),
            "epoch": int(fields["Timestamp (raw)"]),
            "sensor_number": int(fields["Sensor Number"], 16),
            "description": fields["Description"],
            "direction": fields["Event Direction"],
        })
    return rows


def utc_seconds(date, clock):
    clock, zone = clock.rsplit(" ", 1)
    if zone not in ("UTC", "GMT"):
        raise SystemExit("Reference output was not UTC.")
    for pattern in ("%m/%d/%y %H:%M:%S", "%m/%d/%Y %H:%M:%S"):
        try:
            return int(datetime.strptime(date + " " + clock, pattern).replace(tzinfo=timezone.utc).timestamp())
        except ValueError:
            continue
    raise SystemExit("Unrecognized absolute time in reference output.")


def reference_rows(stdout):
    rows = []
    for line in stdout.splitlines():
        record, date, clock, sensor, description, direction = [part.strip() for part in line.split("|")]
        prefix = "Entity Presence #0x"
        if not sensor.startswith(prefix):
            raise SystemExit("Unexpected sensor type in reference output.")
        rows.append({
            "record_id": int(record, 16),
            "epoch": utc_seconds(date, clock),
            "sensor_number": int(sensor[len(prefix):], 16),
            "description": description,
            "direction": direction,
        })
    return rows


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--evidence-dir", required=True, type=Path, help="directory from --keep-evidence")
    parser.add_argument("--expect-commit", required=True, help="full commit expected in that local receipt")
    parser.add_argument("--reference-profile", required=True, type=Path,
                        help="new pinned profile with hash-bound static archives")
    parser.add_argument("--output", type=Path, help="write the synthetic comparison JSON to a new file")
    args = parser.parse_args()
    cli, implementation = exact_binary(args.evidence_dir.resolve(), args.expect_commit)
    factory = json.loads((EXAMPLE / "snapshots.json").read_text())
    environment = {"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC"}
    profile = {}
    cases = []
    with tempfile.TemporaryDirectory(prefix="moonipmi-sel-reference-") as temp:
        work = Path(temp).resolve()
        adapter = build_reference(args.reference_profile, work, factory, repository_info(len(factory["sdr_records"])),
                                  require_bound_archives=True, evidence_out=profile)
        captures = work / "captures"
        write_saved_inputs(captures, create_root=True)
        sources = [(name, captures / name / "sel.bin")
                   for name in ("original", "empty-slot", "replacement", "original-fru-unreadable")]
        original = sources[0][1].read_bytes()
        full = sources[2][1].read_bytes()
        for name, raw in (
            ("duplicate-rows", full + original),
            ("deasserted", original[:12] + b"\xef" + original[13:]),
            ("empty-capture", b""),
        ):
            path = work / (name + ".bin")
            path.write_bytes(raw)
            sources.append((name, path))
        for name, path in sources:
            raw = path.read_bytes()
            upstream = run([adapter, "sel", "readraw", path], environment)
            moon = run([cli, "sel", "readraw", path], environment)
            expected = wanted_rows(raw)
            if path.read_bytes() != raw:
                raise SystemExit("The saved capture bytes changed during verification.")
            if name == "empty-capture":
                if (upstream != {"exit": 0, "stdout": "", "stderr": ""} or
                        moon != {"exit": 0, "stdout": "", "stderr": "SEL capture is empty\n"}):
                    raise SystemExit("Review the observed empty-capture difference before updating its evidence.")
                classification = "different_empty_file_diagnostic"
            elif (upstream["exit"] or upstream["stderr"] or moon["exit"] or moon["stderr"] or
                  reference_rows(upstream["stdout"]) != expected or moon_rows(moon["stdout"], raw) != expected):
                raise SystemExit(f"Saved SEL projections differ: {name}.")
            else:
                classification = "matched_projection"
            cases.append({"id": name, "classification": classification, "rows": expected,
                          "input_sha256": hashlib.sha256(raw).hexdigest(), "reference": upstream, "moonipmi": moon})
    rows = sum(len(case["rows"]) for case in cases)
    receipt = {"schema": "moonipmi.saved-sel-reference/v1", "implementation": implementation,
               "reference": profile, "reference_entry": "ipmi_sel_main/readraw (no interface open or requests)",
               "scope": "standard_saved_entity_presence_files_only", "cases": cases,
               "projected_rows": rows, "matched_file_projections": len(cases) - 1,
               "retained_differences": ["different_empty_file_diagnostic"], "byte_for_byte_cli_parity": False}
    if args.output is not None:
        with args.output.open("x", encoding="utf-8") as output:
            json.dump(receipt, output, indent=2, sort_keys=True)
            output.write("\n")
    print(f"PASS: {rows} standard SEL row projections across {len(cases) - 1} saved files; no interface or hardware.")
    print("DIFFERENT: empty files exit zero on both; only MoonIPMI emits an empty-capture diagnostic.")


if __name__ == "__main__":
    main()
