"""Assert entire, single Device SDR reads in the production native CLI."""

import importlib.util
import os
from pathlib import Path
import struct
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
REPLAY = ROOT / "examples/power_supply_replacement/replay.py"
COMMANDS = ("sdr device-record first", "sdr device-record 0x1234", "sdr device-record 65534")


def reply(record, next_id, kind, body=b"", version=0x51, length=None):
    return struct.pack("<HHBBB", next_id, record, version, kind,
                       len(body) if length is None else length) + body


def main():
    spec = importlib.util.spec_from_file_location("offline_replay", REPLAY)
    replay = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(replay)
    replies = {
        "first": (0, reply(2, 0x1234, 0xc1, b"\x7f\x00\xff")),
        "exact": (0, reply(0x1234, 0xffff, 0x12)),
        "highest": (0, reply(0xfffe, 0xffff, 0x03, b"\x01")),
        "wrong-id": (0, reply(0x1235, 0xffff, 0x12)),
        "reserved-id": (0, reply(0xffff, 0xffff, 0xc1)),
        "short": (0, reply(0x1234, 0xffff, 0x12, b"\xaa", length=2)),
        "long": (0, reply(0x1234, 0xffff, 0x12, b"\xaa", length=0)),
        "version": (0, reply(0x1234, 0xffff, 0x12, version=0x52)),
        "missing-next": (0, b"\x01"),
        "missing-header": (0, b"\xff\xff"),
        "changed": (0x80, b""),
        "unsupported": (0xca, b""),
    }

    def exchanges(_fixture, snapshot, command):
        selected = (0, 0x1234, 0xfffe)[COMMANDS.index(command)]
        code, payload = replies[snapshot["state"]]
        yield 0x04, 0x21, struct.pack("<HHBB", 0, selected, 0, 0xff), code, payload

    replay.COMMANDS = COMMANDS
    replay.exchanges = exchanges
    fixture = {"snapshots": {state: {"state": state} for state in replies}}
    with tempfile.TemporaryDirectory(prefix="moonipmi-device-record-") as tmp:
        executable = replay.build_replay(Path(tmp), fixture)

        def run(state, command=COMMANDS[1]):
            return subprocess.run(
                [str(executable), "-E", "-H", "fixture.invalid", "-U", "fixture", *command.split()],
                env={"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC",
                     "PSU_REPLAY": state + "/" + command},
                capture_output=True, text=True, timeout=12,
            )

        for state, command, record, next_, kind, body in (
            ("first", COMMANDS[0], "0002", "0x1234", "c1", "7f00ff"),
            ("exact", COMMANDS[1], "1234", "none", "12", ""),
            ("highest", COMMANDS[2], "fffe", "none", "03", "01"),
        ):
            want = (f"Device SDR record ID: 0x{record}\nNext record ID: {next_}\n"
                    f"Record type: 0x{kind}\nRecord body (hex): {body}\n")
            result = run(state, command)
            if (result.returncode, result.stdout, result.stderr) != (0, want, ""):
                raise SystemExit(str(result))
        for state, message in (
            ("wrong-id", "Device SDR record identity mismatch"),
            ("reserved-id", "Device SDR record identity mismatch"),
            ("short", "SDR record length mismatch"),
            ("long", "SDR record length mismatch"),
            ("version", "unsupported SDR record version"),
            ("missing-next", "Get Device SDR payload is missing the next-record ID"),
            ("missing-header", "truncated SDR header"),
            ("changed", "Get Device SDR failed (completion code 128)"),
            ("unsupported", "Get Device SDR failed (completion code 202)"),
        ):
            result = run(state, COMMANDS[0] if state == "reserved-id" else COMMANDS[1])
            if result.returncode != 1 or result.stdout or message not in result.stderr:
                raise SystemExit(str(result))
    print("Passed 12 in-memory native single Device SDR cases; no traversal, reservation or real BMC.")


if __name__ == "__main__":
    main()
