"""Verify optional current SDR labels without a BMC or live sensor reads."""

import csv
import importlib.util
import json
import os
from pathlib import Path
import struct
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
EXAMPLE = ROOT / "examples/power_supply_replacement"
COMMANDS = ("sel list first 1", "sel elist first 1", "sel elist last 1")


def replace_name(raw, name):
    record = bytearray(raw[:31])
    record.append(0xc0 | len(name))
    record.extend(name)
    record[4] = len(record) - 5
    return bytes(record)


def main():
    spec = importlib.util.spec_from_file_location("offline_replay", EXAMPLE / "replay.py")
    replay = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(replay)
    inventory = json.loads((EXAMPLE / "snapshots.json").read_text())
    event = bytes.fromhex(json.loads((EXAMPLE / "saved_inventory_sel.json").read_text())["original"][0])
    sdrs = [bytes.fromhex(r) for r in inventory["sdr_records"]]
    sensor = next(r for r in sdrs if r[3] == 2)
    assert sensor[5:10] == b"\x20\x00\x31\x0a\x01" and sensor[12:14] == b"\x25\x6f"
    assert event[7:13] == b"\x20\x00\x04\x25\x31\x6f"
    duplicate = b"\x42\x00" + replace_name(sensor, b"Other bay")[2:]
    opaque = b"\x42\x00" + replace_name(sensor, b"Unknown\xff")[2:]
    shared = bytearray(duplicate)
    shared[7], shared[23] = 0x30, 2
    wrong_type = sensor[:13] + b"\x01" + sensor[14:]
    quoted = replace_name(sensor, b'Bay, "A"')
    foreign = event[:7] + b"\x22" + event[8:]
    zero = event[:11] + b"\0" + event[12:]
    zero_sdr = sensor[:7] + b"\0" + sensor[8:]
    zero_foreign = zero[:7] + b"\x22" + zero[8:]
    sources = {
        "normal": (event, sdrs),
        "zero": (zero, [zero_sdr]),
        "zero-unmatched": (zero, [sensor]),
        "zero-foreign": (zero_foreign, []),
        "generic": (event[:10] + b"\x08\x31\x8b\x86\x25\x09", []),
        "psu-input-loss": (event[:10] + b"\x08\x31\x6f\x03\x00\x00", []),
        "psu-config": (event[:10] + b"\x08\x31\xef\xc6\x1b\xa5", []),
        "threshold-none": (event[:10] + b"\x01\x31\x01\x09\xff\xff", []),
        "threshold-reading": (event[:10] + b"\x01\x31\x01\x49\x42\xff", []),
        "threshold-both": (event[:10] + b"\x01\x31\x01\x59\x80\x00", []),
        "threshold-oem": (event[:10] + b"\x01\x31\x01\x89\x00\x00", []),
        "threshold-untagged": (event[:10] + b"\x01\x31\x01\x09\x15\xff", []),
        "threshold-missing-reading": (event[:10] + b"\x01\x31\x01\x19\x00\x00", []),
        "duplicate": (event, [*sdrs, duplicate]),
        "opaque": (event, [*sdrs, opaque]),
        "shared": (event, [bytes(shared), *sdrs]),
        "wrong-type": (event, [wrong_type]),
        "quoted": (event, [quoted]),
        "foreign": (foreign, []),
        "over-limit": (event, [sensor] * 65),
    }

    def exchanges(_fixture, snapshot, command):
        raw, records = sources[snapshot["state"]]
        info = struct.pack("<BHHIIB", 0x51, 1, 0xffff, 60, 30, 0)
        yield 10, 0x40, b"", 0, info
        yield 10, 0x43, b"\0\0\0\0\0\xff", 0, b"\xff\xff" + raw
        yield 10, 0x40, b"", 0, info
        if command.startswith("sel elist") and len(records) > 64:
            yield 10, 0x20, b"", 0, replay.repository_info(len(records))
        elif command.startswith("sel elist") and records:
            yield from replay.repository_reads(records)

    replay.COMMANDS = COMMANDS
    replay.exchanges = exchanges
    fixture = {"snapshots": {s: {"state": s} for s in sources}}
    with tempfile.TemporaryDirectory(prefix="moonipmi-sel-labels-") as tmp:
        exe = replay.build_replay(Path(tmp), fixture)

        def run(command, state="normal", csv_mode=False, error=None):
            options = ["-c"] if csv_mode else []
            argv = [str(exe), "-E", "-H", "fixture.invalid", "-U", "fixture", *options, *command.split()]
            env = {"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC", "PSU_REPLAY": state + "/" + command}
            result = subprocess.run(argv, env=env, capture_output=True, text=True, timeout=15)
            if error:
                require(result.returncode == 1 and not result.stdout and error in result.stderr, state)
            elif result.returncode or result.stderr:
                raise SystemExit(str(result))
            return result.stdout

        def require(test, label):
            if not test:
                raise SystemExit(f"Unexpected output for {label}.")

        basic = run("sel list first 1")
        require("Entity Presence #0x31 | Present | Asserted" in basic and "current SDR:" not in basic, "basic list")
        named = run("sel elist first 1")
        require("Entity Presence #0x31 (current SDR: PSU 1 presence)" in named, "unique local sensor")
        for state in ("duplicate", "opaque", "shared", "wrong-type", "foreign"):
            require(run("sel elist last 1", state) == basic, state)
        row, = csv.reader(run("sel elist first 1", "quoted", csv_mode=True).splitlines())
        require(len(row) == 6 and row[3] == 'Entity Presence #0x31 (current SDR: Bay, "A")', "escaped CSV")
        run("sel elist first 1", "over-limit", error="SDR repository exceeds record limit")
        generic = run("sel list first 1", "generic")
        require("Power Supply #0x31 | Redundancy: degraded from fully redundant | Deasserted" in generic,
                "generic SEL direction and base label")
        lost = run("sel list first 1", "psu-input-loss")
        require("Power Supply #0x31 | PSU input lost | Asserted" in lost and "AC lost" not in lost,
                "PSU input can be AC or DC")
        config, = csv.reader(run("sel list first 1", "psu-config", csv_mode=True).splitlines())
        require(config[-2:] == ["PSU configuration error", "Deasserted"],
                "PSU configuration does not assume vendor information")
        base = run("sel list first 1", "threshold-none")
        require("Temperature #0x31 | Upper Critical going high | Asserted" in base and
                "Trigger" not in base, "base threshold transition")
        for state in ("threshold-reading", "threshold-both"):
            require(run("sel list first 1", state) == base, state)
        for state in ("threshold-oem", "threshold-untagged", "threshold-missing-reading"):
            run("sel list first 1", state, error="unsupported SEL threshold event data")
        unnumbered = run("sel list first 1", "zero")
        require("Entity Presence | Present | Asserted" in unnumbered and "#0x00" not in unnumbered,
                "basic zero-number output remains compatible")
        numbered, = csv.reader(run("sel elist first 1", "zero", csv_mode=True).splitlines())
        require(numbered[3] == "Entity Presence #0x00 (current SDR: PSU 1 presence)", "zero-number label")
        for state in ("zero-unmatched", "zero-foreign"):
            text = run("sel elist first 1", state)
            require("Entity Presence #0x00 | Present | Asserted" in text and "current SDR:" not in text, state)
    print("Passed 22 in-memory native SEL-label cases; no live sensor or FRU requests.")


if __name__ == "__main__":
    main()
