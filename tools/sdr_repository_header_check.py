"""Verify the direct central SDR header path, without a reservation or body read."""

import importlib.util
import os
from pathlib import Path
import struct
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
REPLAY = ROOT / "examples/power_supply_replacement/replay.py"
COMMANDS = tuple(f"sdr repository-header {selector}" for selector in ("first", "last", "0x1234"))


def header(next_id=0xffff, record_id=0x1234, version=0x51, kind=0x02, size=42):
    return struct.pack("<HHBBB", next_id, record_id, version, kind, size)


def main():
    spec = importlib.util.spec_from_file_location("offline_replay", REPLAY)
    replay = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(replay)
    replies = {
        "first": (0, header(0x1234, 17, kind=0xc1, size=255)),
        "last": (0, header(record_id=0xfffe, kind=0x03, size=0)),
        "exact": (0, header(0x4321)),
        "wrong-id": (0, header(record_id=0x1235)),
        "not-last": (0, header(0xfffe)),
        "reserved-id": (0, header(record_id=0xffff)),
        "short": (0, header()[:-1]),
        "long": (0, header() + b"\x00"),
        "wrong-record-version": (0, header(version=0x52)),
        "missing": (0xcb, b""),
    }
    info_only = {"empty", "unsupported-repository", "info-error"}

    def exchanges(_fixture, snapshot, command):
        state = snapshot["state"]
        code = 0xc1 if state == "info-error" else 0
        version = 0x42 if state == "unsupported-repository" else 0x51
        info = struct.pack("<BHHIIB", version, 0 if state == "empty" else 3, 0xffff, 0, 0, 0)
        yield 0x0a, 0x20, b"", code, info if not code else b""
        if state not in info_only:
            selector = (0, 0xffff, 0x1234)[COMMANDS.index(command)]
            code, payload = replies[state]
            yield 0x0a, 0x23, struct.pack("<HHBB", 0, selector, 0, 5), code, payload

    replay.COMMANDS = COMMANDS
    replay.exchanges = exchanges
    fixture = {"snapshots": {state: {"state": state} for state in replies.keys() | info_only}}
    with tempfile.TemporaryDirectory(prefix="moonipmi-repository-header-") as tmp:
        executable = replay.build_replay(Path(tmp), fixture)

        def run(state, command=COMMANDS[2]):
            return subprocess.run(
                [str(executable), "-E", "-H", "fixture.invalid", "-U", "fixture", *command.split()],
                env={"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC",
                     "PSU_REPLAY": state + "/" + command},
                capture_output=True, text=True, timeout=12,
            )

        for state, command, record, next_, kind, size in (
            ("first", COMMANDS[0], "0011", "0x1234", "c1", 255),
            ("last", COMMANDS[1], "fffe", "none", "03", 0),
            ("exact", COMMANDS[2], "1234", "0x4321", "02", 42),
        ):
            want = (f"SDR repository record ID: 0x{record}\nNext record ID: {next_}\n"
                    f"Record version: 0x51\nRecord type: 0x{kind}\nAdvertised body bytes: {size}\n")
            result = run(state, command)
            if (result.returncode, result.stdout, result.stderr) != (0, want, ""):
                raise SystemExit(str(result))
        result = run("empty", COMMANDS[0])
        if (result.returncode, result.stdout, result.stderr) != (0, "SDR repository has no records\n", ""):
            raise SystemExit(str(result))
        for state, command, message in (
            ("wrong-id", COMMANDS[2], "SDR repository header identity mismatch"),
            ("not-last", COMMANDS[1], "SDR repository header identity mismatch"),
            ("reserved-id", COMMANDS[0], "SDR repository header identity mismatch"),
            ("short", COMMANDS[2], "Get SDR header reply must contain next ID and 5 header bytes"),
            ("long", COMMANDS[2], "Get SDR header reply must contain next ID and 5 header bytes"),
            ("wrong-record-version", COMMANDS[2], "unsupported SDR record version"),
            ("missing", COMMANDS[2], "Get SDR failed (completion code 203)"),
            ("unsupported-repository", COMMANDS[0], "unsupported SDR repository version"),
            ("info-error", COMMANDS[0], "Get SDR Repository Info failed (completion code 193)"),
        ):
            result = run(state, command)
            if result.returncode != 1 or result.stdout or message not in result.stderr:
                raise SystemExit(str(result))
    print("Passed 13 in-memory native central SDR header cases; no reservation, body read or real BMC.")


if __name__ == "__main__":
    main()
