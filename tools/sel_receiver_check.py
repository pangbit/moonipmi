"""Trace one native Event Receiver metadata read using the in-memory peer."""

import importlib.util
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
COMMAND = "sel receiver get"


def main():
    spec = importlib.util.spec_from_file_location(
        "offline_replay", ROOT / "examples/power_supply_replacement/replay.py")
    replay = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(replay)
    unknown = "Receiver encoding unrecognized; no address inferred"
    success = {
        "declared": (b"\x20\x02", "Declared 7-bit IPMB address: 0x10; LUN: 2"),
        "other-lun": (b"\xfe\x03", "Declared 7-bit IPMB address: 0x7f; LUN: 3"),
        "disabled": (b"\xff\x00", "Event message generation reported disabled"),
        "disabled-reserved": (b"\xff\x80", "Event message generation reported disabled"),
        "odd-address": (b"\x21\x02", unknown),
        "reserved-lun": (b"\x20\xc2", unknown),
    }
    errors = {
        "empty": (0, b"", "Get Event Receiver payload must contain 2 bytes"),
        "short": (0, b"\x20", "Get Event Receiver payload must contain 2 bytes"),
        "extra": (0, b"\x20\x03\xff", "Get Event Receiver payload must contain 2 bytes"),
        "unsupported": (0xc1, b"", "Get Event Receiver failed (completion code 193)"),
    }
    states = {key: (0, data) for key, (data, _) in success.items()}
    states.update({key: value[:2] for key, value in errors.items()})

    def exchanges(_fixture, snapshot, _command):
        completion, data = states[snapshot["state"]]
        yield 4, 1, b"", completion, data

    replay.COMMANDS = (COMMAND,)
    replay.exchanges = exchanges
    fixture = {"snapshots": {key: {"state": key} for key in states}}
    with tempfile.TemporaryDirectory(prefix="moonipmi-sel-receiver-") as tmp:
        executable = replay.build_replay(Path(tmp), fixture)

        def run(key):
            return subprocess.run([str(executable), "-E", "-H", "fixture.invalid", "-U", "fixture",
                                   *COMMAND.split()],
                                  env={"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC",
                                       "PSU_REPLAY": key + "/" + COMMAND},
                                  capture_output=True, text=True, timeout=10)

        for key, (data, setting) in success.items():
            text = ("Event receiver setting (reported, not verified)\n"
                    f"  Raw address and LUN: 0x{data[0]:02x} 0x{data[1]:02x}\n"
                    f"  {setting}\n")
            result = run(key)
            if (result.returncode, result.stderr, result.stdout) != (0, "", text):
                raise SystemExit(str(result))
        for key, (_, _, message) in errors.items():
            result = run(key)
            if result.returncode != 1 or result.stdout or message not in result.stderr:
                raise SystemExit(str(result))
    print("Passed 10 in-memory native Event Receiver cases; no receiver followed and no event sent.")


if __name__ == "__main__":
    main()
