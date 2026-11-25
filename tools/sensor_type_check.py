"""Compare sensor-reported types to a synthetic SDR without altering either."""

import importlib.util
import json
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
EXAMPLE = ROOT / "examples/power_supply_replacement"
NAME = "Outlet Temp"
COMMAND = "sdr sensor-type"


def main():
    spec = importlib.util.spec_from_file_location("offline_replay", EXAMPLE / "replay.py")
    replay = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(replay)
    fixtures = json.loads((ROOT / "tools/sdr_read_fixtures.json").read_text())
    full = bytes.fromhex(fixtures["fixed-log"]["sdr_records"][0])
    assert full[12:14] == b"\x01\x01"
    remote = full[:5] + b"\x22" + full[6:]
    reserved = full[:7] + b"\xff" + full[8:]

    states = {
        "same": (full, 0, b"\x01\x01"),
        "sensor-mismatch": (full, 0, b"\x08\x01"),
        "event-mismatch": (full, 0, b"\x01\x6f"),
        "reserved-raw-bit": (full, 0, b"\x01\x81"),
        "oem-raw": (full, 0, b"\xc0\x70"),
        "no-data": (full, 0, b""),
        "short": (full, 0, b"\x01"),
        "long": (full, 0, b"\x01\x01\x00"),
        "unsupported": (full, 0xc1, b""),
        "nonlocal": (remote, None, b""),
        "reserved-number": (reserved, None, b""),
    }

    def exchanges(_fixture, snapshot, _command):
        raw, completion, payload = states[snapshot["state"]]
        yield from replay.repository_reads([raw])
        if completion is not None:
            yield 4, 0x2f, bytes([raw[7]]), completion, payload

    replay.COMMANDS = (COMMAND,)
    replay.exchanges = exchanges
    fixture = {"snapshots": {name: {"state": name} for name in states}}
    with tempfile.TemporaryDirectory(prefix="moonipmi-sensor-type-") as tmp:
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

        for state, kind, event, raw, same in (
            ("same", "01", "01", "01", "yes"),
            ("sensor-mismatch", "08", "01", "01", "no"),
            ("event-mismatch", "01", "6f", "6f", "no"),
            ("reserved-raw-bit", "01", "01", "81", "yes"),
            ("oem-raw", "c0", "70", "70", "no"),
        ):
            want = (f"Sensor {NAME}: reported type\n  Sensor type      : 0x{kind}\n"
                    f"  Event type       : 0x{event}\n  Raw event byte   : 0x{raw}\n"
                    f"  SDR sensor/event : 0x01/0x01\n  Matches SDR      : {same}\n")
            result = run(state)
            check((result.returncode, result.stderr, result.stdout) == (0, "", want), result)
        for state, message in (
            ("no-data", "Get Sensor Type payload must contain 2 bytes"),
            ("short", "Get Sensor Type payload must contain 2 bytes"),
            ("long", "Get Sensor Type payload must contain 2 bytes"),
            ("unsupported", "Get Sensor Type failed (completion code 193)"),
            ("nonlocal", "unsupported sensor owner/channel/LUN"),
            ("reserved-number", "reserved sensor number"),
        ):
            result = run(state)
            check(result.returncode == 1 and not result.stdout and message in result.stderr, result)
    print("Passed 11 in-memory native sensor-type cases; read-only and no real BMC.")


if __name__ == "__main__":
    main()
