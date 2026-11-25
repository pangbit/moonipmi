"""Replay the event-enable read with no real device or control requests."""

import importlib.util
import json
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
EXAMPLE = ROOT / "examples/power_supply_replacement"
NAME = "Outlet Temp"
COMMAND = "sdr event-enables"


def main():
    spec = importlib.util.spec_from_file_location("offline_replay", EXAMPLE / "replay.py")
    replay = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(replay)
    fixtures = json.loads((ROOT / "tools/sdr_read_fixtures.json").read_text())
    full = bytes.fromhex(fixtures["fixed-log"]["sdr_records"][0])
    remote = full[:5] + b"\x22" + full[6:]
    reserved = full[:7] + b"\xff" + full[8:]
    non_sensor = full[:3] + b"\x03" + full[4:16] + bytes([0xc0 | len(NAME)]) + NAME.encode()
    non_sensor = non_sensor[:4] + bytes([len(non_sensor) - 5]) + non_sensor[5:]
    states = {
        "flags-only": (full, 0, b"\x3f"),
        "assertion-low": (full, 0, b"\x7f\x00"),
        "assertion-both": (full, 0, b"\xbf\x34\x12"),
        "deassertion-low": (full, 0, b"\xc0\x01\x02\x00"),
        "all": (full, 0, b"\xc0\x01\xc0\x12\x80"),
        "empty": (full, 0, b""),
        "long": (full, 0, b"\xc0\x01\x02\x03\x04\x05"),
        "unsupported": (full, 0xc1, b""),
        "nonlocal": (remote, None, b""),
        "reserved": (reserved, None, b""),
        "not-sensor": (non_sensor, None, b""),
    }

    def exchanges(_fixture, snapshot, _command):
        raw, completion, payload = states[snapshot["state"]]
        yield from replay.repository_reads([raw])
        if completion is not None:
            yield 4, 0x29, bytes([raw[7]]), completion, payload

    replay.COMMANDS = (COMMAND,)
    replay.exchanges = exchanges
    fixture = {"snapshots": {name: {"state": name} for name in states}}
    with tempfile.TemporaryDirectory(prefix="moonipmi-event-enables-") as tmp:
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

        for state, messages, scanning, assertion, deassertion in (
            ("flags-only", "disabled", "disabled", "not reported", "not reported"),
            ("assertion-low", "disabled", "enabled", "0x00", "not reported"),
            ("assertion-both", "enabled", "disabled", "0x34 0x12", "not reported"),
            ("deassertion-low", "enabled", "enabled", "0x01 0x02", "0x00"),
            ("all", "enabled", "enabled", "0x01 0xc0", "0x12 0x80"),
        ):
            want = (f"Sensor {NAME}: event enables\n  Event messages    : {messages}\n"
                    f"  Sensor scanning   : {scanning}\n  Assertion bytes   : {assertion}\n"
                    f"  Deassertion bytes : {deassertion}\n")
            result = run(state)
            check((result.returncode, result.stderr, result.stdout) == (0, "", want), result)
        for state, message in (
            ("empty", "Get Sensor Event Enable payload must contain 1..5 bytes"),
            ("long", "Get Sensor Event Enable payload must contain 1..5 bytes"),
            ("unsupported", "Get Sensor Event Enable failed (completion code 193)"),
            ("nonlocal", "unsupported sensor owner/channel/LUN"),
            ("reserved", "reserved sensor number"),
            ("not-sensor", "event enables require a Full or Compact sensor"),
        ):
            result = run(state)
            check(result.returncode == 1 and not result.stdout and message in result.stderr, result)
    print("Passed 11 in-memory native event-enable cases; no control, re-arm, or real BMC.")


if __name__ == "__main__":
    main()
