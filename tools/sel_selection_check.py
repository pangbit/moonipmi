"""Run native SEL selection against a process-local synthetic transport."""

import argparse
import importlib.util
import json
import os
from pathlib import Path
import struct
import subprocess
import sys
import tempfile

REPLAY = Path(__file__).resolve().parents[1] / "examples/power_supply_replacement/replay.py"
RECORDS = (0x21, 0x17, 0x32)  # repository order, not numerical order
NAMED_CASES = (
    ("sel list", RECORDS, False),
    ("sel list first 2", RECORDS[:2], False),
    ("sel list last 2", RECORDS[-2:], True),
    ("sel list first 0", RECORDS, False),
    ("sel list first 10", RECORDS, False),
)
COUNT_CASES = (
    ("sel list 2", RECORDS[:2], False),
    ("sel list -2", RECORDS[-2:], False),
    ("sel list 0", RECORDS, False),
    ("sel list 10", RECORDS, False),
    ("sel list -10", RECORDS, False),
    ("sel elist +0x2", RECORDS[:2], True),
    ("sel elist -2", RECORDS[-2:], True),
)
EMPTY_COUNTS = (("sel list 2", False), ("sel elist -2", True))
EMPTY_DIAGNOSTIC = "SEL has no entries\n"


def record(record_id):
    return struct.pack("<HB", record_id, 0xe0) + b"\0" * 13


def info(entries, addition=60):
    return struct.pack("<BHHIIB", 0x51, entries, 0xffff, addition, 30, 0)


def exchanges(_fixture, snapshot, command):
    state = snapshot["state"]
    count = 0 if state == "empty" else 257 if state == "oversize" else len(RECORDS)
    yield 10, 0x40, b"", 0, info(count)
    if state in {"empty", "oversize"}:
        return
    ids = RECORDS[:2] if command in ("sel list first 2", "sel list 2", "sel elist +0x2") else RECORDS
    requested = 0
    for i, record_id in enumerate(ids):
        following = RECORDS[i + 1] if i + 1 < len(RECORDS) else 0xffff
        if state == "bad-link" and i + 1 == len(ids):
            following = RECORDS[0]
        if state == "zero-link":
            following = 0
        request = struct.pack("<HHBB", 0, requested, 0, 255)
        response = struct.pack("<H", following) + record(record_id)
        yield 10, 0x43, request, 0, response
        if state == "zero-link":
            return  # Selector zero may only be issued once.
        requested = following
    if state != "bad-link":
        yield 10, 0x40, b"", 0, info(count, addition=61 if state == "changed" else 60)


def outcome(result):
    return result.returncode, result.stdout, result.stderr


def expect_records(result, wanted, csv):
    if result.returncode or result.stderr:
        raise SystemExit(str(result))
    separator = "," if csv else " | "
    received = tuple(int(line.split(separator, 1)[0], 16) for line in result.stdout.splitlines())
    if received != wanted:
        raise SystemExit(f"expected SEL record IDs {wanted}, got {received}")


def reference_counts(profile, work, replay, env):
    sys.path.insert(0, str(REPLAY.parent))
    from reference import build_reference

    base = json.loads((REPLAY.parent / "snapshots.json").read_text())
    results = {}
    for state, records in (("normal", RECORDS), ("empty", ())):
        fixture = {**base, "sel_records": [record(i).hex() for i in records]}
        folder = work / state
        folder.mkdir()
        info = replay.repository_info(len(fixture["sdr_records"]))
        exe = build_reference(profile, folder, fixture, info, require_bound_archives=True)
        cases = COUNT_CASES if records else [(command, (), csv) for command, csv in EMPTY_COUNTS]
        for command, wanted, csv in cases:
            argv = [exe, *command.split(), *(["-c"] if csv else [])]
            result = subprocess.run(argv, env=env, capture_output=True, text=True, timeout=15)
            if records:
                expect_records(result, wanted, csv)
            elif outcome(result) != (0, "", EMPTY_DIAGNOSTIC):
                raise SystemExit(f"unexpected reference empty result: {result}")
            results[state, command, csv] = outcome(result)
    print(f"Verified {len(results)} positional-count cases on the pinned ipmitool 1.8.19 handler.", flush=True)
    return results


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--reference-profile", type=Path, help="pinned profile for the positional-count comparison")
    options = parser.parse_args()
    spec = importlib.util.spec_from_file_location("offline_replay", REPLAY)
    replay = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(replay)
    replay.COMMANDS = tuple(command for command, _, _ in (*NAMED_CASES, *COUNT_CASES))
    replay.exchanges = exchanges
    states = ("normal", "empty", "oversize", "changed", "bad-link", "zero-link")
    fixture = {"snapshots": {s: {"state": s} for s in states}}
    env = {"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC"}
    with tempfile.TemporaryDirectory(prefix="moonipmi-sel-selection-") as tmp:
        work = Path(tmp)
        native_work = work / "moonipmi"
        native_work.mkdir()
        reference = reference_counts(options.reference_profile, work, replay, env) if options.reference_profile else {}
        executable = replay.build_replay(native_work, fixture)
        checked = 0

        def run(command, state="normal", csv=False, session=True):
            args = [str(executable), "-E", "-H", "fixture.invalid", "-U", "fixture"]
            if csv:
                args.append("-c")
            execution_env = env.copy()
            if session:
                execution_env["PSU_REPLAY"] = state + "/" + command
            return subprocess.run(args + command.split(), env=execution_env, capture_output=True, text=True, timeout=15)

        for command, wanted, csv in (*NAMED_CASES, *COUNT_CASES):
            result = run(command, csv=csv)
            expect_records(result, wanted, csv)
            expected = reference.get(("normal", command, csv))
            if expected is not None and outcome(result) != expected:
                raise SystemExit(f"{command}: output differs from the pinned reference")
            checked += 1
        for command, csv in (("sel list first 2", False), *EMPTY_COUNTS):
            empty = run(command, "empty", csv=csv)
            expected = reference.get(("empty", command, csv), (0, "", EMPTY_DIAGNOSTIC))
            if outcome(empty) != expected:
                raise SystemExit(f"unexpected empty result: {empty}")
            checked += 1
        for state, expected in (
                ("oversize", "SEL repository exceeds record limit"),
                ("changed", "SEL repository changed during read"),
                ("zero-link", "invalid next SEL record ID"),
                ("bad-link", "invalid next SEL record after selected prefix")):
            result = run("sel list first 2", state)
            if result.returncode != 1 or result.stdout or expected not in result.stderr:
                raise SystemExit(f"{state}: {result}")
            checked += 1
        for command, diagnostic in (
                ("sel list first -1", "numeric argument out of supported range"),
                ("sel list -2147483648", "invalid numeric argument"),
                ("sel list 2147483648", "invalid numeric argument"),
                ("sel elist 2junk", "invalid numeric argument")):
            bad = run(command, session=False)
            if bad.returncode != 1 or bad.stdout or diagnostic not in bad.stderr:
                raise SystemExit(f"invalid count did not fail before transport creation: {bad}")
            checked += 1
    print(f"Passed {checked} in-memory native SEL selection cases, including {len(reference)} exact reference comparisons.")


if __name__ == "__main__":
    main()
