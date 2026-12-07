"""Exercise one SEL entry or the clock's current offset with no BMC transport."""

import importlib.util
import json
import os
from pathlib import Path
import struct
import subprocess
import tempfile

EXAMPLE = Path(__file__).resolve().parents[1] / "examples/power_supply_replacement"
COMMANDS = ("sel get 33", "sel get 0x21")
CLOCK_OFFSET = "sel time utc-offset"


def main():
    spec = importlib.util.spec_from_file_location("offline_replay", EXAMPLE / "replay.py")
    replay = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(replay)
    event = bytes.fromhex(json.loads((EXAMPLE / "saved_inventory_sel.json").read_text())["original"][0])
    raw = b"\x21\x00" + event[2:]
    opaque = raw[:2] + b"\xf0" + raw[3:]
    qualified = raw[:10] + b"\x08\x31\x6f\x36\xff\x04"
    raw_threshold = raw[:10] + b"\x01\x31\x01\x59\x00\xff"
    threshold_only = raw_threshold[:13] + b"\x19\xff\x00"
    raw_context = raw[:10] + b"\x08\x31\x8b\x46\x20\xa5"
    unspecified_time = raw[:3] + b"\xff\xff\xff\xff" + raw[7:]
    assert len(raw) == 16 and raw[2] == 2
    variants = {
        "normal": (0, raw),
        "raw-only": (0, opaque),
        "qualified": (0, qualified),
        "threshold": (0, raw_threshold),
        "threshold-only": (0, threshold_only),
        "context": (0, raw_context),
        "unspecified-time": (0, unspecified_time),
        "missing": (0xcb, b""),
        "wrong-id": (0, b"\x22\x00" + raw[2:]),
        "short": (0, raw[:-1]),
        "long": (0, raw + b"\x00"),
    }

    offsets = {
        "offset-negative": (0, struct.pack("<h", -480), "-480"),
        "offset-positive": (0, struct.pack("<h", 330), "330"),
        "offset-minimum": (0, struct.pack("<h", -1440), "-1440"),
        "offset-maximum": (0, struct.pack("<h", 1440), "1440"),
        "offset-zero": (0, b"\x00\x00", "0"),
        "offset-unspecified": (0, b"\xff\x07", "unspecified"),
    }
    offset_errors = {
        "offset-below-minimum": (0, struct.pack("<h", -1441),
                                 "SEL time UTC offset is outside -1440..1440 minutes"),
        "offset-above-maximum": (0, struct.pack("<h", 1441),
                                 "SEL time UTC offset is outside -1440..1440 minutes"),
        "offset-short": (0, b"\x01", "Get SEL Time UTC Offset payload must contain 2 bytes"),
        "offset-long": (0, b"\x01\x00\x00", "Get SEL Time UTC Offset payload must contain 2 bytes"),
        "offset-unavailable": (0xc1, b"", "Get SEL Time UTC Offset failed (completion code 193)"),
    }
    all_offsets = offsets | offset_errors

    def exchanges(_fixture, snapshot, command):
        state = snapshot["state"]
        if command == CLOCK_OFFSET:
            code, data, _message = all_offsets.get(state, offsets["offset-zero"])
            yield 10, 0x5c, b"", code, data
            return
        code, body = variants.get(state, variants["normal"])
        # The deliberately unrelated next record ID is not followed.
        yield 10, 0x43, b"\0\0\x21\0\0\xff", code, b"\x02\x00" + body if not code else body

    replay.COMMANDS = (*COMMANDS, CLOCK_OFFSET)
    replay.exchanges = exchanges
    fixture = {"snapshots": {name: {"state": name} for name in variants | all_offsets}}
    with tempfile.TemporaryDirectory(prefix="moonipmi-one-sel-") as tmp:
        executable = replay.build_replay(Path(tmp), fixture)

        def run(command, state=None, csv=False):
            args = [str(executable), "-E", "-H", "fixture.invalid", "-U", "fixture"]
            if csv:
                args.append("-c")
            env = {"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC"}
            if state:
                env["PSU_REPLAY"] = state + "/" + command
            return subprocess.run(args + command.split(), env=env, capture_output=True, text=True, timeout=15)

        def check(condition, result):
            if not condition:
                raise SystemExit(str(result))

        detail = run(COMMANDS[0], "normal")
        check((detail.returncode, detail.stderr) == (0, "") and all(s in detail.stdout for s in (
            "SEL Record ID    : 0x0021", "Record Type      : 0x02",
            "Raw Record       : " + raw.hex(), "Generator ID     : 0x0020",
            "Sensor Number    : 0x31", "Event Direction  : Asserted", "Description      : Present",
        )), detail)
        row = run(COMMANDS[1], "normal", csv=True)
        check((row.returncode, row.stderr, row.stdout) == (0, "", "0x0021,0x02," + raw.hex() + "\n"), row)
        unknown = run(COMMANDS[0], "raw-only")
        check((unknown.returncode, unknown.stderr) == (0, "") and unknown.stdout.splitlines() == [
            "SEL Record ID    : 0x0021", "Record Type      : 0xf0", "Raw Record       : " + opaque.hex(),
        ], unknown)
        power = run(COMMANDS[0], "qualified")
        check((power.returncode, power.stderr) == (0, "") and qualified.hex() in power.stdout and
              "Event Qualifier  : Supply voltage rating mismatch" in power.stdout, power)
        threshold = run(COMMANDS[0], "threshold")
        check((threshold.returncode, threshold.stderr) == (0, "") and raw_threshold.hex() in threshold.stdout and
              "Trigger Reading Raw   : 0x00" in threshold.stdout and
              "Trigger Threshold Raw : 0xff" in threshold.stdout, threshold)
        only = run(COMMANDS[0], "threshold-only")
        check((only.returncode, only.stderr) == (0, "") and threshold_only.hex() in only.stdout and
              "Trigger Threshold Raw : 0x00" in only.stdout and "Trigger Reading Raw" not in only.stdout, only)
        context = run(COMMANDS[0], "context")
        check((context.returncode, context.stderr) == (0, "") and raw_context.hex() in context.stdout and
              "Previous State   : Redundancy: full" in context.stdout and
              "Event Severity   : Severity: rose to critical" in context.stdout, context)
        unspecified = run(COMMANDS[0], "unspecified-time")
        check((unspecified.returncode, unspecified.stderr) == (0, "") and
              "Timestamp (raw)  : 4294967295" in unspecified.stdout and
              "Timestamp class  : unspecified" in unspecified.stdout and
              unspecified_time.hex() in unspecified.stdout, unspecified)
        for state, expected in (
            ("missing", "Get SEL Entry failed (completion code 203)"),
            ("wrong-id", "SEL record identity mismatch"),
            ("short", "Get SEL Entry must return a complete record"),
            ("long", "Get SEL Entry must return a complete record"),
        ):
            result = run(COMMANDS[0], state)
            check(result.returncode == 1 and not result.stdout and expected in result.stderr, result)
        for command in ("sel get 0", "sel get 0xffff", "sel get -1", "sel get 65536"):
            bad = run(command)
            check(bad.returncode == 1 and not bad.stdout and "numeric argument out of supported range" in bad.stderr, bad)
        for state, (_code, _data, want) in offsets.items():
            result = run(CLOCK_OFFSET, state)
            check((result.returncode, result.stderr, result.stdout) ==
                  (0, "", f"SEL clock UTC offset (minutes): {want}\n"), result)
        for state, (_code, _data, message) in offset_errors.items():
            result = run(CLOCK_OFFSET, state)
            check(result.returncode == 1 and not result.stdout and message in result.stderr, result)
    print("Passed 16 in-memory native single-SEL cases; exactly one read and no asset lookup.")
    print("Passed 11 in-memory native SEL UTC-offset cases; no clock fallback or writes.")


if __name__ == "__main__":
    main()
