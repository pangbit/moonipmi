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

ROOT = Path(__file__).resolve().parents[1]
REPLAY = ROOT / "examples/power_supply_replacement/replay.py"
FIXTURE = Path(__file__).with_name("sdr_read_fixtures.json")
METADATA_SCENARIOS = (
    "mc-locator-list",
    "mc-locator-no-match",
    "generic-locator-list",
    "generic-locator-no-match",
    "get-event-only",
)


def check_output(output, expected, label):
    if (output.returncode, output.stdout, output.stderr) != (
            expected["exit"], "".join(expected["stdout"]), "".join(expected.get("stderr", []))):
        raise SystemExit(f"{label}: {output}")


def check_metadata_reference(profile, work, scenarios, replay):
    sys.path.insert(0, str(REPLAY.parent))
    from reference import build_reference

    base = json.loads((REPLAY.parent / "snapshots.json").read_text())
    env = {"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC"}
    verified = 0
    for name in METADATA_SCENARIOS:
        if name not in scenarios:
            continue
        scenario = scenarios[name]
        fixture = {**base, "sdr_records": scenario["sdr_records"]}
        case_dir = work / name
        case_dir.mkdir()
        info = replay.repository_info(len(fixture["sdr_records"]))
        exe = build_reference(profile, case_dir, fixture, info, require_bound_archives=True)
        for cli, expected in scenario["commands"].items():
            args = shlex.split(cli)
            if args[0] == "-c":
                args = args[1:] + ["-c"]  # The in-memory adapter accepts CSV as a final flag.
            output = subprocess.run([exe, "0", *args], env=env, text=True,
                                    capture_output=True, timeout=15)
            check_output(output, expected, f"ipmitool 1.8.19 / {name} / {cli}")
            verified += 1
    print(f"Passed {verified} in-memory ipmitool 1.8.19 SDR metadata command cases.", flush=True)


def main():
    scenarios = json.loads(FIXTURE.read_text())
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--scenario", action="append", choices=scenarios,
                        help="run a named fixture scenario (repeat to select several)")
    parser.add_argument("--reference-profile", type=Path,
                        help="also compare selected SDR metadata scenarios with a pinned reference profile")
    args = parser.parse_args()
    if args.scenario:
        scenarios = {name: scenarios[name] for name in args.scenario}
    if args.reference_profile and not any(name in scenarios for name in METADATA_SCENARIOS):
        parser.error("--reference-profile requires a selected SDR metadata scenario")
    spec = importlib.util.spec_from_file_location("offline_replay", REPLAY)
    replay = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(replay)

    def exchanges(_fixture, scenario, command):
        if command not in scenario["commands"]:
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
            check_metadata_reference(args.reference_profile, Path(tmp), scenarios, replay)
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
