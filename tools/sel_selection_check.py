"""Run native SEL selection against a process-local synthetic transport."""

import importlib.util
import os
from pathlib import Path
import struct
import subprocess
import tempfile

REPLAY = Path(__file__).resolve().parents[1] / "examples/power_supply_replacement/replay.py"
RECORDS = (0x21, 0x17, 0x32)  # repository order, not numerical order
COMMANDS = ("sel list", "sel list first 2", "sel list last 2", "sel list first 0", "sel list first 10")


def info(entries, addition=60):
    return struct.pack("<BHHIIB", 0x51, entries, 0xffff, addition, 30, 0)


def exchanges(_fixture, snapshot, command):
    state = snapshot["state"]
    count = 0 if state == "empty" else 257 if state == "oversize" else len(RECORDS)
    yield 10, 0x40, b"", 0, info(count)
    if state in {"empty", "oversize"}:
        return
    ids = RECORDS[:2] if command == "sel list first 2" else RECORDS
    requested = 0
    for i, record_id in enumerate(ids):
        following = RECORDS[i + 1] if i + 1 < len(RECORDS) else 0xffff
        if state == "bad-link" and i + 1 == len(ids):
            following = RECORDS[0]
        request = struct.pack("<HHBB", 0, requested, 0, 255)
        response = struct.pack("<HHB", following, record_id, 0xe0) + b"\0" * 13
        yield 10, 0x43, request, 0, response
        requested = following
    if state != "bad-link":
        yield 10, 0x40, b"", 0, info(count, addition=61 if state == "changed" else 60)


def main():
    spec = importlib.util.spec_from_file_location("offline_replay", REPLAY)
    replay = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(replay)
    replay.COMMANDS = COMMANDS
    replay.exchanges = exchanges
    fixture = {"snapshots": {s: {"state": s} for s in ("normal", "empty", "oversize", "changed", "bad-link")}}
    with tempfile.TemporaryDirectory(prefix="moonipmi-sel-selection-") as tmp:
        executable = replay.build_replay(Path(tmp), fixture)

        def run(command, state="normal", csv=False, session=True):
            args = [str(executable), "-E", "-H", "fixture.invalid", "-U", "fixture"]
            if csv:
                args.append("-c")
            env = {"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC"}
            if session:
                env["PSU_REPLAY"] = state + "/" + command
            return subprocess.run(args + command.split(), env=env, capture_output=True, text=True, timeout=15)

        for command, values in zip(COMMANDS, (RECORDS, RECORDS[:2], RECORDS[-2:], RECORDS, RECORDS)):
            csv = " last " in command
            result = run(command, csv=csv)
            if result.returncode or result.stderr:
                raise SystemExit(f"{command}: {result}")
            sep = "," if csv else " | "
            received = [int(line.split(sep, 1)[0], 16) for line in result.stdout.splitlines()]
            if received != list(values):
                raise SystemExit(f"{command}: expected {values}, got {received}")
        empty = run("sel list first 2", "empty")
        if (empty.returncode, empty.stdout, empty.stderr) != (0, "", "SEL has no entries\n"):
            raise SystemExit(f"unexpected empty result: {empty}")
        for state, expected in (
                ("oversize", "SEL repository exceeds record limit"),
                ("changed", "SEL repository changed during read"),
                ("bad-link", "invalid next SEL record after selected prefix")):
            result = run("sel list first 2", state)
            if result.returncode != 1 or result.stdout or expected not in result.stderr:
                raise SystemExit(f"{state}: {result}")
        bad = run("sel list first -1", session=False)
        if bad.returncode != 1 or bad.stdout or "numeric argument out of supported range" not in bad.stderr:
            raise SystemExit(f"invalid count did not fail before transport creation: {bad}")
    print("Passed 10 in-memory native SEL selection cases (order, bounds, consistency and no partial output).")


if __name__ == "__main__":
    main()
