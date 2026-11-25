"""Verify one direct Device SDR Info request and the count/indicator semantics."""

import importlib.util
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
REPLAY = ROOT / "examples/power_supply_replacement/replay.py"
COMMANDS = ("sdr device-info", "sdr device-info sensors", "sdr device-info records")


def main():
    spec = importlib.util.spec_from_file_location("offline_replay", REPLAY)
    replay = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(replay)
    replies = {
        "static": (0, b"\x00\x50"),
        "sensors": (0, b"\x03\x09"),
        "records": (0, b"\x0c\xf5\x78\x56\x34\x12"),
        "zero-indicator": (0, b"\x00\x80\x00\x00\x00\x00"),
        "failed": (0xc1, b""),
        "no-flags": (0, b"\x00"),
        "static-extra": (0, b"\x00\x00\x00"),
        "dynamic-missing": (0, b"\x00\x80"),
        "dynamic-extra": (0, b"\x00\x80\x00\x00\x00\x00\x00"),
    }

    def exchanges(_fixture, snapshot, command):
        code, reply = replies[snapshot["state"]]
        request = b"\x01" if command == COMMANDS[2] else b""
        yield 0x04, 0x20, request, code, reply

    replay.COMMANDS = COMMANDS
    replay.exchanges = exchanges
    fixture = {"snapshots": {state: {"state": state} for state in replies}}
    with tempfile.TemporaryDirectory(prefix="moonipmi-device-sdr-") as tmp:
        executable = replay.build_replay(Path(tmp), fixture)

        def run(state, command):
            return subprocess.run(
                [str(executable), "-E", "-H", "fixture.invalid", "-U", "fixture", *command.split()],
                env={"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC",
                     "PSU_REPLAY": state + "/" + command},
                capture_output=True, text=True, timeout=12,
            )

        for state, command, want in (
            ("static", COMMANDS[0],
             "Sensors on LUN 0: 0\nLUNs with sensors: none reported\nSensor population: static\n"),
            ("sensors", COMMANDS[1],
             "Sensors on LUN 0: 3\nLUNs with sensors: 0, 3\nSensor population: static\n"),
            ("records", COMMANDS[2],
             "Device SDR records: 12\nLUNs with sensors: 0, 2\nSensor population: dynamic\n"
             "Population change indicator (raw): 305419896\n"),
            ("zero-indicator", COMMANDS[2],
             "Device SDR records: 0\nLUNs with sensors: none reported\nSensor population: dynamic\n"
             "Population change indicator (raw): 0\n"),
        ):
            result = run(state, command)
            if (result.returncode, result.stdout, result.stderr) != (0, want, ""):
                raise SystemExit(str(result))
        for state, message in (
            ("failed", "Get Device SDR Info failed (completion code 193)"),
            ("no-flags", "Get Device SDR Info payload must contain count and flags"),
            ("static-extra", "static Device SDR Info payload must contain 2 bytes"),
            ("dynamic-missing", "dynamic Device SDR Info payload must contain 6 bytes"),
            ("dynamic-extra", "dynamic Device SDR Info payload must contain 6 bytes"),
        ):
            result = run(state, COMMANDS[2])
            if result.returncode != 1 or result.stdout or message not in result.stderr:
                raise SystemExit(str(result))
    print("Passed 9 in-memory native Device SDR Info cases; no extra requests, discovery or real BMC.")


if __name__ == "__main__":
    main()
