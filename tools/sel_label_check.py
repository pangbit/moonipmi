"""Verify optional current SDR labels without a BMC or live sensor reads."""

import argparse
import csv
import importlib.util
import json
import os
from pathlib import Path
import struct
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
EXAMPLE = ROOT / "examples/power_supply_replacement"
COMMANDS = ("sel list first 1", "sel elist first 1", "sel elist last 1",
            "sel list 0", "sel elist 0", "sel elist -3")


def replace_name(raw, name):
    record = bytearray(raw[:31])
    record.append(0xc0 | len(name))
    record.extend(name)
    record[4] = len(record) - 5
    return bytes(record)


def fixed_name(raw):
    id_at = 47 if raw[3] == 1 else 31
    length = raw[id_at] & 31
    if not 2 <= length < 16 or len(raw) != id_at + 1 + length:
        raise ValueError("expected a variable-length fixture name of 2..15 bytes")
    record = bytearray(raw + bytes(16 - length))
    record[:2] = b"\x01\x00"
    record[4] = len(record) - 5
    return bytes(record)


def compare_padded_labels(profile, work, inventory, sources, labels, replay):
    from reference import build_reference

    env = {"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC"}
    for state, (kind, _, name) in labels.items():
        event, records = sources[state]
        fixture = {**inventory, "sel_records": [event.hex()], "sdr_records": [record.hex() for record in records]}
        case_dir = work / state
        case_dir.mkdir()
        exe = build_reference(profile, case_dir, fixture, replay.repository_info(len(records)),
                              require_bound_archives=True)
        result = subprocess.run([exe, "sel", "elist", "1", "-c"],
                                env=env, capture_output=True, text=True, timeout=15)
        rows = list(csv.reader(result.stdout.splitlines()))
        # The reference can append threshold detail after the common columns.
        if (result.returncode or result.stderr or len(rows) != 1 or len(rows[0]) < 6
                or rows[0][3] != f"{kind} {name}"):
            raise SystemExit(f"ipmitool 1.8.19 / {state}: {result!r}")
    print(f"Passed {len(labels)} in-memory ipmitool 1.8.19 fixed SDR label cases.", flush=True)


def compare_mixed_history(profile, work, inventory, history, sdr, views, replay):
    from reference import build_reference

    work.mkdir()
    fixture = {**inventory, "sel_records": [row.hex() for row in history], "sdr_records": [sdr.hex()]}
    exe = build_reference(profile, work, fixture, replay.repository_info(1), require_bound_archives=True)
    env = {"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC"}
    for command, csv_mode, output in views:
        wanted = output
        if command.startswith("sel elist"):
            separator = "," if csv_mode else " | "
            wanted = wanted.replace("Temperature #0x42 (current SDR: Outlet Temp)", "Temperature Outlet Temp", 1)
            transition = f"Upper Critical going high{separator}Asserted"
            wanted = wanted.replace(transition + "\n", f"{transition}{separator}Reading 0 > Threshold 2 degrees C\n", 1)
        result = subprocess.run([exe, *command.split(), *(["-c"] if csv_mode else [])],
                                env=env, capture_output=True, text=True, timeout=15)
        if (result.returncode, result.stdout, result.stderr) != (0, wanted, ""):
            raise SystemExit(f"ipmitool 1.8.19 / {command}: {result!r}")
    print(f"Passed {len(views)} in-memory ipmitool 1.8.19 mixed SEL comparisons.", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--reference-profile", type=Path, help="compare fixed SDR labels and mixed history with the pinned reference")
    args = parser.parse_args()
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
    member = bytearray(replace_name(sensor, b'Bay, "A" '))
    member[7], member[23], member[24] = 0x30, 0x13, 0x99
    wrong_type = sensor[:13] + b"\x01" + sensor[14:]
    quoted = replace_name(sensor, b'Bay, "A"')
    foreign = event[:7] + b"\x22" + event[8:]
    zero = event[:11] + b"\0" + event[12:]
    zero_sdr = sensor[:7] + b"\0" + sensor[8:]
    zero_foreign = zero[:7] + b"\x22" + zero[8:]
    reserved = b"\x22\x00" + event[2:11] + b"\xff" + event[12:]
    reserved_sdr = b"\x42\x00" + sensor[2:7] + b"\xff" + sensor[8:]
    boundary = [struct.pack("<HBI", i, 2, stamp) + event[7:]
                for i, stamp in enumerate((0x1fffffff, 0x20000000, 0x20000001), 1)]
    fixtures = json.loads((ROOT / "tools/sdr_read_fixtures.json").read_text())
    full = bytes.fromhex(fixtures["fixed-list-views"]["sdr_records"][0])
    event_only = bytes.fromhex(fixtures["get-event-only"]["sdr_records"][1])
    padded = fixed_name(sensor)
    full_padded = fixed_name(full)
    full_event = event[:10] + b"\x01\x42\x01\x09\xff\xff"
    current = b"\x01\x00" + full[2:]
    history = (
        struct.pack("<HBI", 0x32, 2, 0xffffffff) + event[7:],
        struct.pack("<HBI", 0x17, 2, 7) + full_event[7:13] + b"\x19\xff\x64",
        struct.pack("<HBI", 0x52, 0xc0, 9) + b"\x57\x01\x00\x01\x02\x03\x04\x05\x06",
        struct.pack("<HB", 0x31, 0xe0) + bytes(range(13)),
    )
    padded_labels = {
        "padded-compact": ("Entity Presence", "31", "PSU 1 presence"),
        "padded-full": ("Temperature", "42", "Outlet Temp"),
    }
    sources = {
        "normal": (event, sdrs),
        "zero": (zero, [zero_sdr]),
        "zero-unmatched": (zero, [sensor]),
        "zero-foreign": (zero_foreign, []),
        "reserved-only": (reserved, []),
        "reserved-mixed": (reserved + event, [reserved_sdr, sensor]),
        "time-boundary": (b"".join(boundary), []),
        "generic": (event[:10] + b"\x08\x31\x8b\x86\x25\x09", []),
        "psu-input-loss": (event[:10] + b"\x08\x31\x6f\x03\x00\x00", []),
        "psu-config": (event[:10] + b"\x08\x31\xef\xc6\x1b\xa5", []),
        "threshold-none": (event[:10] + b"\x01\x31\x01\x09\xff\xff", []),
        "threshold-reading": (event[:10] + b"\x01\x31\x01\x49\x42\xff", []),
        "threshold-both": (event[:10] + b"\x01\x31\x01\x59\x80\x00", []),
        "threshold-oem": (event[:10] + b"\x01\x31\x01\x89\x00\x00", []),
        "threshold-untagged": (event[:10] + b"\x01\x31\x01\x09\x15\xff", []),
        "threshold-bad-placeholder": (event[:10] + b"\x01\x31\x01\x19\x00\x00", []),
        "mixed-history": (b"".join(history), [current]),
        "duplicate": (event, [*sdrs, duplicate]),
        "opaque": (event, [*sdrs, opaque]),
        "shared": (event, [bytes(shared), *sdrs]),
        "shared-reversed": (event, [*sdrs, bytes(shared)]),
        "shared-member": (event, [bytes(member)]),
        "padded-compact": (event, [padded]),
        "padded-full": (full_event, [full_padded]),
        "nonzero-padding": (event, [padded[:-1] + b"X"]),
        "padded-duplicate": (event, [padded, sensor]),
        "padded-other-channel": (event, [padded[:6] + b"\x10" + padded[7:]]),
        "event-only": (event[:10] + b"\x08\x09\x6f\x03\x00\x00", [event_only]),
        "wrong-type": (event, [wrong_type]),
        "quoted": (event, [quoted]),
        "foreign": (foreign, []),
        "over-limit": (event, [sensor] * 65),
    }

    def exchanges(_fixture, snapshot, command):
        raw, records = sources[snapshot["state"]]
        info = struct.pack("<BHHIIB", 0x51, len(raw) // 16, 0xffff, 60, 30, 0)
        yield 10, 0x40, b"", 0, info
        selector = b"\0\0"
        for offset in range(0, len(raw), 16):
            next_id = raw[offset + 16:offset + 18] or b"\xff\xff"
            yield 10, 0x43, b"\0\0" + selector + b"\0\xff", 0, next_id + raw[offset:offset + 16]
            selector = next_id
        yield 10, 0x40, b"", 0, info
        if command.startswith("sel elist") and len(records) > 64:
            yield 10, 0x20, b"", 0, replay.repository_info(len(records))
        elif command.startswith("sel elist") and records:
            yield from replay.repository_reads(records)

    replay.COMMANDS = COMMANDS
    replay.exchanges = exchanges
    fixture = {"snapshots": {s: {"state": s} for s in sources}}
    with tempfile.TemporaryDirectory(prefix="moonipmi-sel-labels-") as tmp:
        work = Path(tmp)
        if args.reference_profile:
            sys.path.insert(0, str(EXAMPLE))
            compare_padded_labels(args.reference_profile, work, inventory, sources, padded_labels, replay)
        exe = replay.build_replay(work, fixture)

        checked = 0

        def run(command, state="normal", csv_mode=False, error=None, timezone="UTC"):
            nonlocal checked
            options = ["-c"] if csv_mode else []
            argv = [str(exe), "-E", "-H", "fixture.invalid", "-U", "fixture", *options, *command.split()]
            env = {"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": timezone, "PSU_REPLAY": state + "/" + command}
            result = subprocess.run(argv, env=env, capture_output=True, text=True, timeout=15)
            if error:
                require(result.returncode == 1 and not result.stdout and error in result.stderr, state)
            elif result.returncode or result.stderr:
                raise SystemExit(str(result))
            checked += 1
            return result.stdout

        def require(test, label):
            if not test:
                raise SystemExit(f"Unexpected output for {label}.")

        basic = run("sel list first 1")
        require("Entity Presence #0x31 | Present | Asserted" in basic and "current SDR:" not in basic, "basic list")
        named = run("sel elist first 1")
        require("Entity Presence #0x31 (current SDR: PSU 1 presence)" in named, "unique local sensor")
        current_member = 'Entity Presence #0x31 (current SDR: Bay, "A" AA)'
        require(run("sel elist first 1", "shared-member") ==
                basic.replace("Entity Presence #0x31", current_member), "unique shared member")
        row, = csv.reader(run("sel elist first 1", "shared-member", csv_mode=True).splitlines())
        require(len(row) == 6 and row[3:] == [current_member, "Present", "Asserted"],
                "shared member CSV")
        for state, (kind, number, name) in padded_labels.items():
            row, = csv.reader(run("sel elist first 1", state, csv_mode=True).splitlines())
            require(len(row) == 6 and row[3] == f"{kind} #0x{number} (current SDR: {name})", f"{state}: {row!r}")
        require("Power Supply #0x09 (current SDR: PSU Alarm)" in run("sel elist first 1", "event-only"),
                "event-only label")
        for state in ("duplicate", "opaque", "shared", "shared-reversed", "wrong-type", "foreign",
                      "nonzero-padding", "padded-duplicate", "padded-other-channel"):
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
        for state in ("threshold-oem", "threshold-untagged", "threshold-bad-placeholder"):
            run("sel list first 1", state, error="unsupported SEL threshold event data")
        # The threshold byte is recorded, while the reading is marked unspecified.
        basic_text = (
            "  32 | Unspecified | Unspecified | Entity Presence #0x31 | Present | Asserted\n",
            "  17 |  Pre-Init  |0000000007| Temperature #0x42 | Upper Critical going high | Asserted\n",
            "  52 |  Pre-Init  |0000000009| OEM record c0 | 000157 | 010203040506\n",
            "  31 | OEM record e0 | 000102030405060708090a0b0c\n",
        )
        basic_csv = (
            "32,Unspecified,Unspecified,Entity Presence #0x31,Present,Asserted\n",
            "17, Pre-Init ,0000000007,Temperature #0x42,Upper Critical going high,Asserted\n",
            "52, Pre-Init ,0000000009,OEM record c0,000157,010203040506\n",
            "31,,,OEM record e0,000102030405060708090a0b0c\n",
        )
        views = []
        for csv_mode, rows in ((False, basic_text), (True, basic_csv)):
            label = rows[1].replace("Temperature #0x42", "Temperature #0x42 (current SDR: Outlet Temp)")
            tail = label + "".join(rows[2:])
            views.append(("sel list 0", csv_mode, "".join(rows)))
            views.append(("sel elist 0", csv_mode, rows[0] + tail))
            views.append(("sel elist -3", csv_mode, tail))
        for command, csv_mode, output in views:
            require(run(command, "mixed-history", csv_mode=csv_mode) == output, "mixed threshold history")
        if args.reference_profile:
            compare_mixed_history(args.reference_profile, work / "mixed-history", inventory,
                                  history, current, views, replay)
        unnumbered = run("sel list first 1", "zero")
        require("Entity Presence | Present | Asserted" in unnumbered and "#0x00" not in unnumbered,
                "basic zero-number output remains compatible")
        numbered, = csv.reader(run("sel elist first 1", "zero", csv_mode=True).splitlines())
        require(numbered[3] == "Entity Presence #0x00 (current SDR: PSU 1 presence)", "zero-number label")
        for state in ("zero-unmatched", "zero-foreign"):
            text = run("sel elist first 1", state)
            require("Entity Presence #0x00 | Present | Asserted" in text and "current SDR:" not in text, state)
        # The boundary is the first calendar timestamp, but the reference
        # applies the local zone only to strictly later values.
        output = run("sel list 0", "time-boundary", csv_mode=True, timezone="EST5")
        rows = list(csv.reader(output.splitlines()))
        require([row[2].split()[0] for row in rows] == ["0536870911", "18:48:32", "13:48:33"], output)
        if args.reference_profile:
            from reference import build_reference

            fixture = {**inventory, "sel_records": [row.hex() for row in boundary]}
            folder = work / "time-boundary"
            folder.mkdir()
            adapter = build_reference(args.reference_profile, folder, fixture,
                                      replay.repository_info(len(sdrs)), require_bound_archives=True)
            result = subprocess.run([adapter, "sel", "list", "0", "-c"], capture_output=True,
                                    text=True, timeout=15, env={"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "EST5"})
            require((result.returncode, result.stdout, result.stderr) == (0, output, ""), f"SEL boundary: {result!r}")
            print("Passed the in-memory ipmitool 1.8.19 SEL timestamp boundary comparison.", flush=True)

        # A reserved number alone must not trigger repository access. Even
        # when a valid event needs SDR, never label the reserved row.
        numeric = run("sel elist first 1", "reserved-only")
        require("Entity Presence #0xff | Present | Asserted" in numeric and "current SDR:" not in numeric,
                "reserved sensor number")
        require(run("sel elist 0", "reserved-mixed") == numeric + named, "reserved number alongside valid label")
    print(f"Passed {checked} in-memory native SEL-label cases; no live sensor or FRU requests.")


if __name__ == "__main__":
    main()
