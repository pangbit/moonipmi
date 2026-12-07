"""Check offline SEL annotation against ordinary synthetic capture files."""

import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile


ROOT = Path(__file__).resolve().parents[1]
EXAMPLE = ROOT / "examples/power_supply_replacement"
FLAG = "--same-controller-and-batch"
USAGE = f"expected sel ereadraw [{FLAG} <sdr-file>] <sel-file>"


def compact_name(record, name):
    changed = bytearray(record[:31] + bytes([0xC0 | len(name)]) + name)
    changed[4] = len(changed) - 5
    return bytes(changed)


def compact_number(record, record_id, number):
    changed = bytearray(record)
    changed[:2] = record_id.to_bytes(2, "little")
    changed[7] = number
    return bytes(changed)


def annotation(name):
    return f"Saved SDR name   : {json.dumps(name)} (same controller and batch declared)\n"


def main():
    if len(sys.argv) != 2:
        raise SystemExit("Usage: python3 tools/sel_ereadraw_check.py <native-moonipmi-executable>")
    cli = Path(sys.argv[1]).resolve()
    repo = json.loads((EXAMPLE / "snapshots.json").read_text())
    events = json.loads((EXAMPLE / "saved_inventory_sel.json").read_text())
    event = bytes.fromhex(events["original"][0])
    compact = next(row for row in map(bytes.fromhex, repo["sdr_records"]) if row[3] == 2)
    shared = bytearray(compact_name(compact, b"PSU "))
    shared[7], shared[9], shared[23], shared[24] = 0x30, 7, 0x13, 0x99
    shared = bytes(shared)
    duplicate = compact_number(compact, 30, 0x41)
    duplicate_shared_name = compact_number(compact_name(compact, b"PSU AA"), 30, 0x41)
    overlap = compact_number(compact_name(compact, b"Other PSU"), 31, 0x31)
    conflicting_type = overlap[:12] + b"\x08" + overlap[13:]
    remote = compact[:6] + b"\x10" + compact[7:]
    event_remote = event[:8] + b"\x10" + event[9:]
    event_software = event[:7] + b"\x21" + event[8:]

    types = json.loads((ROOT / "tools/sdr_read_fixtures.json").read_text())
    full = next(row for row in map(bytes.fromhex, types["fixed-list-views"]["sdr_records"]) if row[3] == 1)
    event_only = next(row for row in map(bytes.fromhex, types["get-event-only"]["sdr_records"]) if row[3] == 3)
    full_event = event[:10] + b"\x01\x42\x01" + event[13:]
    metadata_event = event[:10] + b"\x08\x09\x6f" + event[13:]
    scenarios = (
        ("full", full_event, full, "Outlet Temp"),
        ("compact", event, compact, "PSU 1 presence"),
        ("event-only", metadata_event, event_only, "PSU Alarm"),
        ("shared", event, shared, "PSU AA"),
        ("name-conflict", event, compact + duplicate, None),
        ("shared-name-conflict", event, shared + duplicate_shared_name, None),
        ("number-conflict", event, shared + overlap, None),
        ("number-conflict-reversed", event, overlap + shared, None),
        ("number-conflict-different-type", event, compact + conflicting_type, None),
        ("wrong-source-event", event_remote, compact, None),
        ("wrong-source-sdr", event, remote, None),
        ("software-source", event_software, compact, None),
        ("unknown-number", event, duplicate, None),
        ("event-type-mismatch", event, compact[:13] + b"\x08" + compact[14:], None),
        ("empty-sdr", event, b"", None),
    )
    env = {"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC"}

    def run(*args):
        return subprocess.run([cli, *args], env=env, capture_output=True, text=True, timeout=15)

    def same(actual, expected):
        if (actual.returncode, actual.stdout, actual.stderr) != expected:
            raise SystemExit(f"Expected {expected!r}, got {actual!r}")

    with tempfile.TemporaryDirectory(prefix="moonipmi-sel-ereadraw-") as tmp:
        work = Path(tmp)
        sdr_path = work / "sdr.bin"
        sel_path = work / "sel.bin"
        for name, raw, stored, label in scenarios:
            sdr_path.write_bytes(stored)
            sel_path.write_bytes(raw)
            original = run("sel", "readraw", sel_path)
            same(original, (0, original.stdout, ""))
            same(
                run("sel", "ereadraw", FLAG, sdr_path, sel_path),
                (0, original.stdout + (annotation(label) if label else ""), ""),
            )
            if raw.hex() not in original.stdout:
                raise SystemExit(f"{name} lost the raw SEL record")

        sdr_path.write_bytes(compact)
        sel_path.write_bytes(event)
        original = run("sel", "readraw", sel_path)
        same(run("sel", "ereadraw", sel_path), (0, original.stdout, ""))
        same(run("sel", "ereadraw", sel_path, sdr_path), (1, "", f"moonipmi: {USAGE}\n"))
        same(run("sel", "ereadraw", FLAG), (1, "", f"moonipmi: {USAGE}\n"))
        for option in (("-H", "fixture.invalid"), ("-c",)):
            same(
                run(*option, "sel", "ereadraw", FLAG, sdr_path, sel_path),
                (1, "", "moonipmi: sel ereadraw accepts no BMC or CSV options\n"),
            )

        oem_path = work / "oem.bin"
        oem = b"\x22\x00\xe0" + bytes(range(13))
        oem_path.write_bytes(oem)
        oem_text = run("sel", "readraw", oem_path)
        same(oem_text, (0, oem_text.stdout, ""))
        sel_path.write_bytes(event + oem)
        same(
            run("sel", "ereadraw", FLAG, sdr_path, sel_path),
            (0, original.stdout + annotation("PSU 1 presence") + "\n" + oem_text.stdout, ""),
        )

        # Reject an invalid companion capture before rendering any partial rows.
        sdr_path.write_bytes(compact[:-1])
        same(
            run("sel", "ereadraw", FLAG, sdr_path, sel_path),
            (1, "", "moonipmi: SDR capture has an incomplete record body\n"),
        )
        sdr_path.write_bytes(compact)
        sel_path.write_bytes(b"")
        same(
            run("sel", "ereadraw", FLAG, sdr_path, sel_path),
            (0, "", "SEL capture is empty\n"),
        )
    print(f"Passed {len(scenarios) + 8} saved SEL annotation cases.")


if __name__ == "__main__":
    main()
