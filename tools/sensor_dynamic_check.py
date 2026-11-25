"""Verify the explicit 0x70 workflow follows one reading with one factors read."""

import importlib.util
import json
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
EXAMPLE = ROOT / "examples/power_supply_replacement"
NAME = "Outlet Temp"
COMMAND = "sdr dynamic-value"


def main():
    spec = importlib.util.spec_from_file_location("offline_replay", EXAMPLE / "replay.py")
    replay = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(replay)
    fixtures = json.loads((ROOT / "tools/sdr_read_fixtures.json").read_text())
    fixed = bytes.fromhex(fixtures["fixed-log"]["sdr_records"][0])

    def build(format, conversion):
        record = bytearray(fixed)
        record[20] = format << 6
        record[23] = conversion
        return bytes(record)

    unsigned = build(0, 0x70)
    twos = build(2, 0x70)
    ones = build(1, 0x70)
    oem = build(0, 0x71)
    remote = twos[:5] + b"\x22" + twos[6:]
    factors = b"\x00\x02\x00\xfb\xc0\x00\xf0"  # (2*x - 5) * 0.1
    states = {
        "twos": (twos, b"\x80\xc0\x00", 0, (0, factors)),
        "ones": (ones, b"\xfe\xc0\x00", 0, (0, factors)),
        "unsigned-messages-off": (unsigned, b"\x80\x40\x00", 0, (0, factors)),
        "unavailable": (twos, b"\x80\xe0\x00", 0, None),
        "disabled": (twos, b"\x80\x80\x00", 0, None),
        "reading-failure": (twos, b"", 0xcb, None),
        "reading-short": (twos, b"\x80", 0, None),
        "factors-failure": (twos, b"\x80\xc0", 0, (0xc1, b"")),
        "factors-short": (twos, b"\x80\xc0", 0, (0, factors[:-1])),
        "fixed": (fixed, None, 0, None),
        "oem": (oem, None, 0, None),
        "nonlocal": (remote, None, 0, None),
    }

    def exchanges(_fixture, snapshot, _command):
        record, sample, completion, result = states[snapshot["state"]]
        yield from replay.repository_reads([record])
        if sample is not None:
            yield 4, 0x2d, bytes([record[7]]), completion, sample
        if result is not None:
            code, payload = result
            yield 4, 0x23, bytes([record[7], sample[0]]), code, payload

    replay.COMMANDS = (COMMAND,)
    replay.exchanges = exchanges
    fixture = {"snapshots": {name: {"state": name} for name in states}}
    with tempfile.TemporaryDirectory(prefix="moonipmi-dynamic-value-") as tmp:
        executable = replay.build_replay(Path(tmp), fixture)

        def run(state):
            return subprocess.run([str(executable), "-E", "-H", "fixture.invalid", "-U", "fixture",
                                   *COMMAND.split(), NAME],
                                  env={"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC",
                                       "PSU_REPLAY": state + "/" + COMMAND},
                                  capture_output=True, text=True, timeout=12)

        def check(condition, result):
            if not condition:
                raise SystemExit(str(result))

        prefix = f"Sensor {NAME}: dynamic value\n"
        for state, byte, value in (
            ("twos", "0x80", "-26.100"),
            ("ones", "0xfe", "-0.700"),
            ("unsigned-messages-off", "0x80", "25.100"),
        ):
            result = run(state)
            expected = prefix + f"  Raw reading : {byte}\n  Value       : {value} degrees C\n"
            check((result.returncode, result.stderr, result.stdout) == (0, "", expected), result)
        for state, reason in (("unavailable", "Unavailable"), ("disabled", "Scanning disabled")):
            result = run(state)
            expected = prefix + f"  {reason} (no factors requested)\n"
            check((result.returncode, result.stderr, result.stdout) == (0, "", expected), result)
        for state, message in (
            ("reading-failure", "Get Sensor Reading failed"),
            ("reading-short", "Get Sensor Reading"),
            ("factors-failure", "Get Sensor Reading Factors failed (completion code 193)"),
            ("factors-short", "Get Sensor Reading Factors payload must contain 7 bytes"),
            ("fixed", "dynamic value requires a standard 0x70 Full analog threshold sensor"),
            ("oem", "dynamic value requires a standard 0x70 Full analog threshold sensor"),
            ("nonlocal", "unsupported sensor owner/channel/LUN"),
        ):
            result = run(state)
            check(result.returncode == 1 and not result.stdout and message in result.stderr, result)
    print("Passed 12 in-memory native dynamic cases; no enumeration, OEM or real BMC.")


if __name__ == "__main__":
    main()
