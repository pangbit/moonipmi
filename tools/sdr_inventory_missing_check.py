"""Exercise an individual missing sensor in a mixed local SDR inventory."""

import argparse
import json
import os
from pathlib import Path
import shlex
import subprocess
import sys
import tempfile


ROOT = Path(__file__).resolve().parents[1]
EXAMPLE = ROOT / "examples/power_supply_replacement"
NOT_PRESENT = 0xCB


def inventory_records(base):
    fixtures = json.loads((ROOT / "tools/sdr_read_fixtures.json").read_text())
    outlet = bytes.fromhex(fixtures["fixed-list-views"]["sdr_records"][0])
    missing, present = map(bytes.fromhex, fixtures["compact-list-unavailable"]["sdr_records"][1:])
    primary = bytes.fromhex(base["sdr_records"][0])
    spare = bytearray(primary.replace(b"PSU inventory", b"PSU spare bay", 1))
    spare[6], spare[13] = 11, 2
    backup = bytearray(outlet.replace(b"Outlet Temp", b"Backup Temp", 1))
    backup[7], backup[9] = 0x43, 2
    records = (outlet, primary, missing, spare, backup, present)
    return [bytes([record_id, 0]) + record[2:] for record_id, record in enumerate(records, 1)]


def check_result(label, result, stdout, error):
    expected = (1, "", f"moonipmi: {error}\n") if error else (0, stdout, "")
    if (result.returncode, result.stdout, result.stderr) != expected:
        raise SystemExit(f"{label}: {result!r}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--reference-profile", type=Path, help="run the pinned ipmitool SDR handler")
    args = parser.parse_args()
    sys.path.insert(0, str(EXAMPLE))
    import replay

    base = json.loads((EXAMPLE / "snapshots.json").read_text())
    records = inventory_records(base)
    readings = [(0x42, "64 c0 00 00", 0), (0x32, "", NOT_PRESENT),
                (0x43, "", NOT_PRESENT), (0x33, "00 c0 01 00", 0)]
    text = (
        "Outlet Temp      | 42h | ok  | 10.1 | 2 degrees C\n",
        "PSU inventory    | 00h | ns  | 10.1 | Logical FRU @0Ah\n",
        "PSU 2 presence   | 32h | ns  | 10.2 | No Reading\n",
        "PSU spare bay    | 00h | ns  | 10.2 | Logical FRU @0Bh\n",
        "Backup Temp      | 43h | ns  | 10.2 | No Reading\n",
        "PSU 3 presence   | 33h | ok  | 10.3 | Present\n",
    )
    csv_rows = (
        "Outlet Temp,2,degrees C,ok\n",
        "PSU inventory,00h,ns,10.1\n",
        "PSU 2 presence,32h,ns,10.2,No Reading\n",
        "PSU spare bay,00h,ns,10.2\n",
        "Backup Temp,,,ns\n",
        "PSU 3 presence,33h,ok,10.3,Present\n",
    )
    inventory = "sdr elist all"
    cases = {
        "mixed-text": (inventory, readings, "".join(text), ""),
        "mixed-csv": ("-c " + inventory, readings, "".join(csv_rows), ""),
        "one-entity": ("sdr entity 10.2", readings[1:3], "".join(text[2:5]), ""),
        "one-type": ("-c sdr type Temperature", [readings[0], readings[2]], csv_rows[0] + csv_rows[4], ""),
        "busy": (inventory, [*readings[:2], (0x43, "", 0xC0)], "",
                 "Get Sensor Reading failed (completion code 192)"),
        "not-present-with-data": (inventory, [*readings[:2], (0x43, "00", NOT_PRESENT)], "",
                                  "Get Sensor Reading failed (completion code 203)"),
        "short-success": (inventory, [*readings[:2], (0x43, "00", 0)], "",
                          "Get Sensor Reading payload must contain 2..4 bytes"),
    }

    def exchanges(_fixture, snapshot, command):
        selected, reads, _, _ = cases[snapshot["state"]]
        if command == selected:
            yield from replay.repository_reads(records)
            for number, data, completion in reads:
                yield 4, 0x2D, bytes([number]), completion, bytes.fromhex(data)

    replay.COMMANDS = tuple(dict.fromkeys(command for command, *_ in cases.values()))
    replay.exchanges = exchanges
    env = {"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC"}
    with tempfile.TemporaryDirectory(prefix="moonipmi-sdr-inventory-missing-") as temp:
        work = Path(temp)
        if args.reference_profile:
            from reference import build_reference

            reference_fixture = {**base, "sdr_records": [record.hex() for record in records],
                                 "sensor_list_readings": readings}
            reference = build_reference(args.reference_profile, work, reference_fixture,
                                        replay.repository_info(len(records)), require_bound_archives=True)
            for flags, rows in (([], text), (["-c"], csv_rows)):
                result = subprocess.run([reference, "0", *inventory.split(), *flags], env=env,
                                        capture_output=True, text=True, timeout=15)
                check_result("ipmitool 1.8.19 mixed inventory", result, "".join(rows), "")
            print("Passed 2 in-memory ipmitool 1.8.19 missing-sensor inventory cases.", flush=True)

        fixture = {"snapshots": {state: {"state": state} for state in cases}}
        cli = replay.build_replay(work, fixture)
        for state, (command, _, output, error) in cases.items():
            result = subprocess.run([cli, "-E", "-H", "fixture.invalid", "-U", "fixture", *shlex.split(command)],
                                    env={**env, "PSU_REPLAY": f"{state}/{command}"},
                                    capture_output=True, text=True, timeout=15)
            check_result(f"MoonIPMI {state}", result, output, error)
    print(f"Passed {len(cases)} in-memory native missing-sensor inventory cases.")


if __name__ == "__main__":
    main()
