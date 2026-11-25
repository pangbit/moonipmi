"""Replay event status and prove no request to clear, re-arm or change events."""

import importlib.util
import json
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
EXAMPLE = ROOT / "examples/power_supply_replacement"
NAME = "Outlet Temp"
COMMAND = "sdr event-status"
UNAVAILABLE = "not interpreted (state unavailable)"


def main():
    spec = importlib.util.spec_from_file_location("offline_replay", EXAMPLE / "replay.py")
    replay = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(replay)
    fixtures = json.loads((ROOT / "tools/sdr_read_fixtures.json").read_text())
    full = bytearray(bytes.fromhex(fixtures["fixed-log"]["sdr_records"][0]))
    full[11] &= ~0x40
    manual = bytes(full)
    full[11] |= 0x40
    automatic = bytes(full)
    remote = manual[:5] + b"\x22" + manual[6:]
    reserved = manual[:7] + b"\xff" + manual[8:]

    states = {
        "manual-short": (manual, 0, b"\xc0\x00"),
        "auto-short": (automatic, 0, b"\x5f\x21\x02"),
        "manual-longer": (manual, 0, b"\x9f\x21\x20\x00"),
        "auto-complete": (automatic, 0, b"\xc0\x21\x20\x00\x80"),
        "unavailable": (manual, 0, b"\xe0\xff\xff\xff\xff"),
        "too-short": (manual, 0, b"\xc0"),
        "too-long": (manual, 0, b"\xc0\x01\x02\x03\x04\x05"),
        "unsupported": (automatic, 0xc1, b""),
        "nonlocal": (remote, None, b""),
        "reserved": (reserved, None, b""),
    }

    def exchanges(_fixture, snapshot, _command):
        raw, completion, payload = states[snapshot["state"]]
        yield from replay.repository_reads([raw])
        if completion is not None:
            yield 4, 0x2b, bytes([raw[7]]), completion, payload

    replay.COMMANDS = (COMMAND,)
    replay.exchanges = exchanges
    fixture = {"snapshots": {name: {"state": name} for name in states}}
    with tempfile.TemporaryDirectory(prefix="moonipmi-event-status-") as tmp:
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
            ("manual-short", "enabled", "enabled", "0x00", "not reported"),
            ("auto-short", "disabled", "enabled", "0x21 0x02", "not reported"),
            ("manual-longer", "enabled", "disabled", "0x21 0x20", "0x00"),
            ("auto-complete", "enabled", "enabled", "0x21 0x20", "0x00 0x80"),
            ("unavailable", "enabled", "enabled", UNAVAILABLE, UNAVAILABLE),
        ):
            mode = "present (automatic re-arm)" if state.startswith("auto") else "latched (manual re-arm)"
            availability = "unavailable" if state == "unavailable" else "available"
            want = (f"Sensor {NAME}: event status\n  Event messages    : {messages}\n"
                    f"  Sensor scanning   : {scanning}\n  Status mode       : {mode}\n"
                    f"  State             : {availability}\n  Assertion bytes   : {assertion}\n"
                    f"  Deassertion bytes : {deassertion}\n")
            result = run(state)
            check((result.returncode, result.stderr, result.stdout) == (0, "", want), result)
        for state, message in (
            ("too-short", "Get Sensor Event Status payload must contain 2..5 bytes"),
            ("too-long", "Get Sensor Event Status payload must contain 2..5 bytes"),
            ("unsupported", "Get Sensor Event Status failed (completion code 193)"),
            ("nonlocal", "unsupported sensor owner/channel/LUN"),
            ("reserved", "reserved sensor number"),
        ):
            result = run(state)
            check(result.returncode == 1 and not result.stdout and message in result.stderr, result)
    print("Passed 10 in-memory native event-status cases; no changes, re-arm, or real BMC.")


if __name__ == "__main__":
    main()
