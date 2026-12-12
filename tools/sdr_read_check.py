"""Check SDR reads through the native CLI with in-memory fixtures."""

import argparse
import importlib.util
import json
import os
from pathlib import Path
import shlex
import subprocess
import sys
import tempfile

from sdr_fixture import event_only

ROOT = Path(__file__).resolve().parents[1]
REPLAY = ROOT / "examples/power_supply_replacement/replay.py"
FIXTURE = Path(__file__).with_name("sdr_read_fixtures.json")
REFERENCE_SCENARIOS = (
    "mc-locator-list",
    "mc-locator-no-match",
    "generic-locator-list",
    "generic-locator-no-match",
    "get-event-only",
    "get-fru-locator",
    "compact-list-unavailable",
    "named-last-64",
    "named-last-65",
    "named-last-1024",
    "named-duplicate-65",
    "named-event-first-65",
    "named-mixed-ids",
)


def add_named_scenarios(scenarios):
    # Keep distinct sensor numbers and sequential record IDs for the C adapter.
    def records(count, *tail):
        prefix = [event_only(i, 0x80 + i, f"Alarm {i}", (7, 1))
                  for i in range(1, count - len(tail) + 1)]
        return [(i.to_bytes(2, "little") + row[2:]).hex()
                for i, row in enumerate([*prefix, *tail], 1)]

    analog = scenarios["mixed-analog"]
    first, second = map(bytes.fromhex, analog["sdr_records"][2:4])
    reading = 'sensor reading "Outlet Temp"'
    get = '-c sdr get "Outlet Temp"'
    single = {reading: analog["commands"][reading], get: scenarios["get-full"]["commands"][get]}
    for count in (64, 65):
        scenarios[f"named-last-{count}"] = {"sdr_records": records(count, first), "commands": single}

    # Use opaque OEM records instead of exhausting the local sensor numbers.
    oem = [bytes.fromhex("00 00 51 c0 05 00 00 00") + i.to_bytes(2, "little")
           for i in range(1023)]
    scenarios["named-last-1024"] = {
        "sdr_records": records(1024, *oem, first), "commands": {reading: single[reading]},
    }

    # Same name at positions 64 and 65. Repeated arguments resample sensor 42h.
    scenarios["named-duplicate-65"] = {
        "sdr_records": records(65, first, second),
        "commands": {'-c sensor reading "Outlet Temp" "Outlet Temp"': {
            "reads": [[0x42, "7d c0 00 00"], [0x42, "82 c0 00 00"]],
            "stdout": ["Outlet Temp,12.500\n", "Outlet Temp,13\n"], "exit": 0,
        }},
    }
    events = scenarios["get-event-only"]
    event, compact = map(bytes.fromhex, events["sdr_records"][1:3])
    event_get = 'sdr get "PSU Alarm"'
    scenarios["named-event-first-65"] = {
        "sdr_records": records(65, event, compact),
        "commands": {
            event_get: events["commands"][event_get],
            'sensor reading "PSU Alarm"': {"reads": [], "stdout": [], "exit": 0},
        },
    }
    # A stored BCD Plus Compact ID, six-bit ASCII locator ("IPMI"), Latin-1
    # Event-Only ID and unnamed Full record all precede a selectable ASCII ID.
    bcd = (ROOT / "examples/sdr/bcd-plus-name.sdr").read_bytes()
    packed = bytes.fromhex("02 00 51 11 0e 20 0a 80 00 00 10 00 0a 01 00 84 29 dc a6")
    latin = bytes.fromhex("03 00 51 03 10 20 00 09 0a 81 08 6f 00 00 00 00 c4 43 61 66 e9")
    unnamed = second[:4] + b"\x2b" + second[5:47] + b"\x00"
    scenarios["named-mixed-ids"] = {
        "sdr_records": records(5, bcd, packed, latin, unnamed, first), "commands": single,
    }
    presence = scenarios["get-original"]["commands"]['sdr get "PSU 1 presence"']
    scenarios["named-sensor-get-65"] = {
        "sdr_records": records(65, bytes.fromhex(analog["sdr_records"][1])),
        "commands": {'sensor get "PSU 1 presence"': {
            **presence, "stdout": [*presence["stdout"], "Entity Presence: Present\n"],
        }},
    }
    # These local boundaries must stop after the repository info response.
    scenarios["named-empty"] = {
        "advertised_count": 0,
        "commands": {
            reading: {"reads": [], "stdout": [], "exit": 1, "stderr": ['Sensor "Outlet Temp" not found!\n']},
            get: {"reads": [], "stdout": [], "exit": 0, "stderr": ["Unable to find sensor id 'Outlet Temp'\n"]},
            'sensor get "Outlet Temp"': {"reads": [], "stdout": [], "exit": 1,
                                         "stderr": ["moonipmi: Unable to find sensor id 'Outlet Temp'\n"]},
        },
    }
    scenarios["named-over-limit"] = {
        "advertised_count": 1025,
        "commands": {cmd: {"reads": [], "stdout": [], "exit": 1,
                           "stderr": ["moonipmi: SDR repository exceeds record limit\n"]}
                     for cmd in (reading, get, 'sensor get "Outlet Temp"')},
    }
    scenarios["list-over-limit"] = {
        "advertised_count": 65,
        "commands": {cmd: {"reads": [], "stdout": [], "exit": 1,
                           "stderr": ["moonipmi: SDR repository exceeds record limit\n"]}
                     for cmd in ("sdr list", "sdr list all", "sdr elist", "sdr elist all", "sensor list")},
    }
    scenarios["zero-link"] = {
        "invalid_header": first[:5],
        "commands": {reading: {"reads": [], "stdout": [], "exit": 1,
                               "stderr": ["moonipmi: invalid next SDR record ID\n"]}},
    }


def check_output(output, expected, label):
    if (output.returncode, output.stdout, output.stderr) != (
            expected["exit"], "".join(expected["stdout"]), "".join(expected.get("stderr", []))):
        raise SystemExit(f"{label}: {output}")


def check_reference(profile, work, scenarios, replay):
    sys.path.insert(0, str(REPLAY.parent))
    from reference import build_reference

    base = json.loads((REPLAY.parent / "snapshots.json").read_text())
    env = {"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC"}
    verified = 0
    for name in REFERENCE_SCENARIOS:
        if name not in scenarios:
            continue
        scenario = scenarios[name]
        if not scenario.get("sdr_records"):
            raise SystemExit(f"{name}: refusing to run ipmitool with an empty repository")
        commands = scenario["commands"]
        readings = next(iter(commands.values()))["reads"]
        if any(case["reads"] != readings for case in commands.values()):
            raise SystemExit(f"{name}: reference modes must use the same sensor readings")
        fixture = {**base, "sdr_records": scenario["sdr_records"], "sensor_list_readings": readings}
        case_dir = work / name
        case_dir.mkdir()
        info = replay.repository_info(len(fixture["sdr_records"]))
        exe = build_reference(profile, case_dir, fixture, info, require_bound_archives=True)
        for cli, expected in commands.items():
            args = shlex.split(cli)
            if args[0] == "-c":
                args = args[1:] + ["-c"]  # The in-memory adapter accepts CSV as a final flag.
            output = subprocess.run([exe, "0", *args], env=env, text=True,
                                    capture_output=True, timeout=15)
            check_output(output, expected, f"ipmitool 1.8.19 / {name} / {cli}")
            verified += 1
    print(f"Passed {verified} in-memory ipmitool 1.8.19 SDR command cases.", flush=True)


def main():
    scenarios = json.loads(FIXTURE.read_text())
    add_named_scenarios(scenarios)
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--scenario", action="append", choices=scenarios,
                        help="run a named fixture scenario (repeat to select several)")
    parser.add_argument("--reference-profile", type=Path,
                        help="also compare supported scenarios with a pinned reference profile")
    args = parser.parse_args()
    if args.scenario:
        scenarios = {name: scenarios[name] for name in args.scenario}
    if args.reference_profile and not any(name in scenarios for name in REFERENCE_SCENARIOS):
        parser.error("--reference-profile requires a selected scenario with reference coverage")
    spec = importlib.util.spec_from_file_location("offline_replay", REPLAY)
    replay = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(replay)

    def exchanges(_fixture, scenario, command):
        if command not in scenario["commands"]:
            return
        if "advertised_count" in scenario:
            yield 10, 0x20, b"", 0, replay.repository_info(scenario["advertised_count"])
            return
        if "invalid_header" in scenario:
            # A zero link would restart the walk. Stop at the first header.
            yield 10, 0x20, b"", 0, replay.repository_info(2)
            yield 10, 0x22, b"", 0, b"\x01\x00"
            yield 10, 0x23, b"\x01\x00\x00\x00\x00\x05", 0, b"\0\0" + scenario["invalid_header"]
            return
        yield from replay.repository_reads([bytes.fromhex(record) for record in scenario["sdr_records"]])
        for sensor, response, *request in scenario["commands"][command]["reads"]:
            code, = request or [0x2d]
            assert code in (0x27, 0x2d), "the fixture only reads sensors or thresholds"
            yield 4, code, bytes([sensor]), 0, bytes.fromhex(response)

    replay.COMMANDS = tuple(dict.fromkeys(command for s in scenarios.values() for command in s["commands"]))
    replay.exchanges = exchanges
    verified = 0
    with tempfile.TemporaryDirectory(prefix="moonipmi-sdr-reads-") as tmp:
        if args.reference_profile:
            check_reference(args.reference_profile, Path(tmp), scenarios, replay)
        exe = replay.build_replay(Path(tmp), {"snapshots": scenarios})
        for name, scenario in scenarios.items():
            for cli, expected in scenario["commands"].items():
                argv = [str(exe), "-E", "-H", "fixture.invalid", "-U", "fixture", *shlex.split(cli)]
                env = {"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC", "PSU_REPLAY": name + "/" + cli}
                output = subprocess.run(argv, env=env, text=True, capture_output=True, timeout=15)
                check_output(output, expected, f"{name} / {cli}")
                verified += 1
    print(f"Passed {verified} in-memory native SDR command cases.")


if __name__ == "__main__":
    main()
