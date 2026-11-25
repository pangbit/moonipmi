"""Verify FRU PSU ratings in the native CLI using only synthetic read replies."""

import importlib.util
import os
from pathlib import Path
import struct
import subprocess
import tempfile

REPLAY = Path(__file__).resolve().parents[1] / "examples/power_supply_replacement/replay.py"
COMMAND = "fru power 10"


def checksum(data):
    return -sum(data) % 256


def record(kind, data, last):
    header = bytes((kind, 0x82 if last else 0x02, len(data), checksum(data)))
    return header + bytes([checksum(header)]) + data


def payload(capacity, peak_va, peak_watts, hot_swap):
    data = bytearray(24)
    struct.pack_into("<HH", data, 0, capacity, peak_va)
    data[17] = 8 if hot_swap else 0
    struct.pack_into("<H", data, 18, peak_watts)
    return bytes(data)


def image(*records):
    header = bytes((1, 0, 0, 0, 0, bool(records), 0))
    return header + bytes([checksum(header)]) + b"".join(records)


def main():
    spec = importlib.util.spec_from_file_location("offline_replay", REPLAY)
    replay = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(replay)
    rated = payload(0xa2ee, 900, 0xa352, True)
    unspecified = payload(0, 0xffff, 0xffff, False)
    normal = image(record(0xc0, b"\x01", False), record(0, rated, False), record(0, unspecified, True))
    bad_checksum = normal[:13] + b"\x02" + normal[14:]
    missing_end = image(record(0, rated, False))
    word = normal if len(normal) % 2 == 0 else normal + b"\0"
    states = {
        "normal": (normal, 0, 0),
        "word": (word, 1, 0),
        "empty": (image(), 0, 0),
        "only-opaque": (image(record(0xc0, b"\x01", True)), 0, 0),
        "short-power": (image(record(0, rated, False), record(0, rated[:-1], True)), 0, 0),
        "bad-checksum": (bad_checksum, 0, 0),
        "missing-end": (missing_end, 0, 0),
        "unreadable": (b"", 0, 0xcb),
    }

    def exchanges(_fixture, snapshot, _command):
        inventory, word_access, completion = states[snapshot["state"]]
        yield 10, 0x10, b"\x0a", completion, b"" if completion else struct.pack("<HB", len(inventory), word_access)
        for start in range(0, len(inventory), 16):
            data = inventory[start:start + 16]
            request = struct.pack("<BHB", 10, start // (word_access + 1), len(data))
            yield 10, 0x11, request, 0, bytes([len(data) // (word_access + 1)]) + data

    replay.COMMANDS = (COMMAND,)
    replay.exchanges = exchanges
    fixture = {"snapshots": {s: {"state": s} for s in states}}
    with tempfile.TemporaryDirectory(prefix="moonipmi-fru-power-") as tmp:
        executable = replay.build_replay(Path(tmp), fixture)

        def run(state=None, command=COMMAND):
            args = [str(executable), "-E", "-H", "fixture.invalid", "-U", "fixture"]
            env = {"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC"}
            if state:
                env["PSU_REPLAY"] = state + "/" + command
            return subprocess.run(args + command.split(), env=env, capture_output=True, text=True, timeout=15)

        def require(condition, result):
            if not condition:
                raise SystemExit(str(result))

        for state in ("normal", "word"):
            got = run(state)
            require((got.returncode, got.stderr) == (0, "") and got.stdout.splitlines() == [
                "FRU ID 10 Power Supply Information #1", "  Rated capacity : 750 W",
                "  Peak input     : 900 VA", "  Peak output    : 850 W for 10 s", "  Hot-swap rated : Yes",
                "FRU ID 10 Power Supply Information #2", "  Rated capacity : 0 W",
                "  Peak input     : Unspecified", "  Peak output    : Unspecified", "  Hot-swap rated : No",
            ], got)
        for state in ("empty", "only-opaque"):
            got = run(state)
            require((got.returncode, got.stderr, got.stdout) ==
                    (0, "", "FRU ID 10: no Power Supply Information records\n"), got)
        for state, expected in (
            ("short-power", "invalid FRU Power Supply Information record length"),
            ("bad-checksum", "invalid FRU multirecord payload checksum"),
            ("missing-end", "missing FRU multirecord end marker"),
            ("unreadable", "Get FRU Inventory Area Info failed (completion code 203)"),
        ):
            got = run(state)
            require(got.returncode == 1 and not got.stdout and expected in got.stderr, got)
        got = run(command="fru power 256")
        require(got.returncode == 1 and not got.stdout and "numeric argument out of supported range" in got.stderr, got)
    print("Passed 9 in-memory native FRU power cases; no writes, discovery or live measurements.")


if __name__ == "__main__":
    main()
