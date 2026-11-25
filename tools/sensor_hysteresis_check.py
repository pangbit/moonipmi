"""Prove advertised hysteresis selects SDR metadata or one actual read."""

import importlib.util
import json
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
EXAMPLE = ROOT / "examples/power_supply_replacement"
COMMAND = "sdr hysteresis"


def main():
    spec = importlib.util.spec_from_file_location("offline_replay", EXAMPLE / "replay.py")
    replay = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(replay)
    cases = json.loads((ROOT / "tools/sdr_read_fixtures.json").read_text())
    full = bytes.fromhex(cases["fixed-log"]["sdr_records"][0])
    data = json.loads((EXAMPLE / "snapshots.json").read_text())
    compact = next(record for record in map(bytes.fromhex, data["sdr_records"]) if record[3] == 2)
    assert full[48:] == b"Outlet Temp" and compact[32:] == b"PSU 1 presence"

    def sensor(raw, mode, *, counts=b"\x92\x83", owner=0x20, number=None, threshold=True):
        record = bytearray(raw)
        record[5] = owner
        if number is not None:
            record[7] = number
        record[11] = (record[11] & ~0x30) | (mode << 4)
        record[13] = 1 if threshold else 0x6f
        at = 5 + (37 if record[3] == 1 else 20)
        record[at:at + 2] = counts
        return bytes(record)

    definitions = {
        "fixed-full": (sensor(full, 3, counts=b"\x02\x00"), None, "Outlet Temp"),
        "fixed-compact": (sensor(compact, 3, counts=b"\x10\x20"), None, "PSU 1 presence"),
        "readable": (sensor(full, 1), (0, b"\x08\x05"), "Outlet Temp"),
        "readable-settable": (sensor(full, 2), (0, b"\x00\xff"), "Outlet Temp"),
        "not-advertised": (sensor(full, 0), None, "Outlet Temp"),
        "unsupported-route": (sensor(full, 1, owner=0x22), None, "Outlet Temp"),
        "reserved": (sensor(full, 1, number=0xff), None, "Outlet Temp"),
        "not-threshold": (sensor(full, 1, threshold=False), None, "Outlet Temp"),
        "unsupported-command": (sensor(full, 1), (0xc1, b""), "Outlet Temp"),
        "short": (sensor(full, 1), (0, b"\x08"), "Outlet Temp"),
        "long": (sensor(full, 1), (0, b"\x08\x05\x00"), "Outlet Temp"),
        "missing": (sensor(full, 1), None, "Another Name"),
    }

    def exchanges(_fixture, snapshot, name):
        raw, result, wanted = definitions[snapshot["state"]]
        if name != wanted:
            return
        yield from replay.repository_reads([raw])
        if result is not None:
            code, payload = result
            yield 4, 0x25, bytes([raw[7], 0xff]), code, payload

    replay.COMMANDS = tuple(dict.fromkeys(name for _, _, name in definitions.values()))
    replay.exchanges = exchanges
    fixture = {"snapshots": {key: {"state": key} for key in definitions}}
    with tempfile.TemporaryDirectory(prefix="moonipmi-hysteresis-") as tmp:
        executable = replay.build_replay(Path(tmp), fixture)

        def run(state):
            name = definitions[state][2]
            return subprocess.run([str(executable), "-E", "-H", "fixture.invalid", "-U", "fixture",
                                   *COMMAND.split(), name],
                                  env={"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC",
                                       "PSU_REPLAY": state + "/" + name},
                                  capture_output=True, text=True, timeout=12)

        def check(condition, result):
            if not condition:
                raise SystemExit(str(result))

        for state, source, values in (
            ("fixed-full", "fixed SDR", ("0x02", "0x00")),
            ("fixed-compact", "fixed SDR", ("0x10", "0x20")),
            ("readable", "sensor read", ("0x08", "0x05")),
            ("readable-settable", "sensor read", ("0x00", "0xff")),
        ):
            name = definitions[state][2]
            expected = (f"Sensor {name}: hysteresis (raw counts from {source})\n"
                        f"  Positive-going : {values[0]}\n  Negative-going : {values[1]}\n")
            result = run(state)
            check((result.returncode, result.stderr, result.stdout) == (0, "", expected), result)
        unknown = run("not-advertised")
        check((unknown.returncode, unknown.stderr, unknown.stdout) ==
              (0, "", "Sensor Outlet Temp: hysteresis not advertised\n"), unknown)
        for state, message in (
            ("unsupported-route", "unsupported sensor owner/channel/LUN"),
            ("reserved", "reserved sensor number"),
            ("not-threshold", "hysteresis requires a Full or Compact threshold sensor"),
            ("unsupported-command", "Get Sensor Hysteresis failed (completion code 193)"),
            ("short", "Get Sensor Hysteresis payload must contain 2 bytes"),
            ("long", "Get Sensor Hysteresis payload must contain 2 bytes"),
            ("missing", "Unable to find sensor id"),
        ):
            result = run(state)
            check(result.returncode == 1 and not result.stdout and message in result.stderr, result)
    print("Passed 12 in-memory native hysteresis cases; no setter, extra read, or real BMC.")


if __name__ == "__main__":
    main()
