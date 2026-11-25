"""Run two exact sample factors and defensive boundaries without a BMC."""

import importlib.util
import json
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
EXAMPLE = ROOT / "examples/power_supply_replacement"
NAME = "Outlet Temp"
COMMAND = "sdr factors"


def main():
    spec = importlib.util.spec_from_file_location("offline_replay", EXAMPLE / "replay.py")
    replay = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(replay)
    fixtures = json.loads((ROOT / "tools/sdr_read_fixtures.json").read_text())
    full = bytes.fromhex(fixtures["fixed-log"]["sdr_records"][0])
    dynamic = full[:23] + b"\x70" + full[24:]
    oem = full[:23] + b"\x71" + full[24:]
    discrete = full[:20] + b"\xc0" + full[21:]
    remote = full[:5] + b"\x22" + full[6:]
    reserved = full[:7] + b"\xff" + full[8:]

    bounds = b"\x00\x00\xbf\xff\x7f\xff\x87"
    small = b"\xac\x01\x02\xff\xc1\x14\x13"
    states = {
        "dynamic-bounds": (dynamic, "0x80", 0, bounds),
        "fixed-accuracy": (full, "0xff", 0, small),
        "malformed-short": (dynamic, "0", 0, bounds[:-1]),
        "malformed-long": (dynamic, "0", 0, bounds + b"\0"),
        "unsupported-command": (dynamic, "0", 0xc1, b""),
        "discrete": (discrete, "0", None, b""),
        "oem": (oem, "0", None, b""),
        "nonlocal": (remote, "0", None, b""),
        "reserved": (reserved, "0", None, b""),
    }

    def exchanges(_fixture, snapshot, _command):
        record, raw, completion, reply = states[snapshot["state"]]
        yield from replay.repository_reads([record])
        if completion is not None:
            yield 4, 0x23, bytes([record[7], int(raw, 0)]), completion, reply

    replay.COMMANDS = (COMMAND,)
    replay.exchanges = exchanges
    fixture = {"snapshots": {name: {"state": name} for name in states}}
    with tempfile.TemporaryDirectory(prefix="moonipmi-sensor-factors-") as tmp:
        executable = replay.build_replay(Path(tmp), fixture)

        def run(state):
            return subprocess.run([str(executable), "-E", "-H", "fixture.invalid", "-U", "fixture",
                                   *COMMAND.split(), NAME, states[state][1]],
                                  env={"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC",
                                       "PSU_REPLAY": state + "/" + COMMAND},
                                  capture_output=True, text=True, timeout=12)

        def check(condition, result):
            if not condition:
                raise SystemExit(str(result))

        for state, arguments, expected_raw in (
            ("dynamic-bounds", ("0x80", "0x00", "-512 / 511", "7 / -8", "63", "1023 / 3"), bounds),
            ("fixed-accuracy", ("0xff", "0xac", "1 / -1", "3 / 1", "2", "65 / 1"), small),
        ):
            requested, following, factors, exponents, tolerance, accuracy = arguments
            want = (f"Sensor {NAME}: reading factors for {requested}\n  Next reading        : {following}\n"
                    f"  M / B               : {factors}\n  B / result exponent : {exponents}\n"
                    f"  Tolerance half-counts : {tolerance}\n  Accuracy base / exponent : {accuracy}\n"
                    f"  Raw payload         : {expected_raw.hex()}\n")
            result = run(state)
            check((result.returncode, result.stderr, result.stdout) == (0, "", want), result)
        for state, message in (
            ("malformed-short", "Get Sensor Reading Factors payload must contain 7 bytes"),
            ("malformed-long", "Get Sensor Reading Factors payload must contain 7 bytes"),
            ("unsupported-command", "Get Sensor Reading Factors failed (completion code 193)"),
            ("discrete", "reading factors require a standard Full analog sensor"),
            ("oem", "reading factors require a standard Full analog sensor"),
            ("nonlocal", "unsupported sensor owner/channel/LUN"),
            ("reserved", "reserved sensor number"),
        ):
            result = run(state)
            check(result.returncode == 1 and not result.stdout and message in result.stderr, result)
    print("Passed 9 in-memory native factor cases; exact sample, no enumeration or BMC.")


if __name__ == "__main__":
    main()
