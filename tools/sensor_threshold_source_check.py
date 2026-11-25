"""Ensure fixed threshold metadata does not issue a Get Thresholds query."""

import importlib.util
import json
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
EXAMPLE = ROOT / "examples/power_supply_replacement"
NAME = "Outlet Temp"
COMMAND = "sdr thresholds"


def main():
    spec = importlib.util.spec_from_file_location("offline_replay", EXAMPLE / "replay.py")
    replay = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(replay)
    fixtures = json.loads((ROOT / "tools/sdr_read_fixtures.json").read_text())
    full = bytes.fromhex(fixtures["fixed-log"]["sdr_records"][0])

    def make(access, *, owner=0x20, number=0x42, threshold=True):
        record = bytearray(full)
        record[5], record[7] = owner, number
        record[11] = (record[11] & ~0x0c) | (access << 2)
        record[13] = 1 if threshold else 0x6f
        record[18] = 0xeb
        record[36:42] = b"\xff\xa0\x70\x31\x12\x00"
        return bytes(record)

    readout = b"\x15\x13\x25\x37\x49\x5b\x6d"
    states = {
        "fixed": (make(3), None, b""),
        "readable": (make(1), 0, readout),
        "readable-settable": (make(2), 0, b"\x00" + readout[1:]),
        "not-advertised": (make(0), None, b""),
        "unsupported-command": (make(1), 0xc1, b""),
        "short": (make(1), 0, readout[:-1]),
        "long": (make(1), 0, readout + b"\x00"),
        "nonlocal": (make(3, owner=0x22), None, b""),
        "reserved": (make(1, number=0xff), None, b""),
        "not-threshold": (make(3, threshold=False), None, b""),
    }

    def exchanges(_fixture, snapshot, _command):
        raw, completion, payload = states[snapshot["state"]]
        yield from replay.repository_reads([raw])
        if completion is not None:
            yield 4, 0x27, bytes([raw[7]]), completion, payload

    replay.COMMANDS = (COMMAND,)
    replay.exchanges = exchanges
    fixture = {"snapshots": {name: {"state": name} for name in states}}
    with tempfile.TemporaryDirectory(prefix="moonipmi-threshold-source-") as tmp:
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

        labels = ("Lower noncritical", "Lower critical", "Lower nonrecoverable",
                  "Upper noncritical", "Upper critical", "Upper nonrecoverable")
        absent = "not reported"
        for state, source, values in (
            ("fixed", "fixed SDR", ("0x00", "0x12", absent, "0x70", absent, "0xff")),
            ("readable", "sensor read", ("0x13", absent, "0x37", absent, "0x5b", absent)),
            ("readable-settable", "sensor read", (absent,) * 6),
        ):
            want = f"Sensor {NAME}: thresholds (raw bytes from {source})\n"
            want += "".join(f"  {label:21}: {value}\n" for label, value in zip(labels, values))
            result = run(state)
            check((result.returncode, result.stderr, result.stdout) == (0, "", want), result)
        unknown = run("not-advertised")
        check((unknown.returncode, unknown.stderr, unknown.stdout) ==
              (0, "", f"Sensor {NAME}: thresholds not advertised\n"), unknown)
        for state, message in (
            ("unsupported-command", "Get Sensor Thresholds failed (completion code 193)"),
            ("short", "Get Sensor Thresholds payload must contain 7 bytes"),
            ("long", "Get Sensor Thresholds payload must contain 7 bytes"),
            ("nonlocal", "unsupported sensor owner/channel/LUN"),
            ("reserved", "reserved sensor number"),
            ("not-threshold", "advertised thresholds require a Full threshold sensor"),
        ):
            result = run(state)
            check(result.returncode == 1 and not result.stdout and message in result.stderr, result)
    print("Passed 10 in-memory native threshold-source cases; read-only and no real BMC.")


if __name__ == "__main__":
    main()
