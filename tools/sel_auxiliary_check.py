"""Read auxiliary log metadata through the native CLI with an in-memory peer."""

import importlib.util
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
COMMAND = "sel aux-info"
SELECTOR = {"mca": 0, "oem1": 1, "oem2": 2}


def main():
    spec = importlib.util.spec_from_file_location(
        "offline_replay", ROOT / "examples/power_supply_replacement/replay.py")
    replay = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(replay)
    mca0 = b"\x00\x00\x00\x00\x00\x00\x00\x00"
    oem = b"\xff\xff\xff\xff\x56\x34\x12\x00\x11\x22\x33\x44\x55\xfe\xff"
    success = {
        "empty": ("mca", mca0,
                  "Auxiliary log MCA (metadata only)\n  Last Addition : 0 (relative (no calendar time))\n"
                  "  Entries       : 0\n"),
        "large": ("mca", b"\x00\x00\x00\x20\xfe\xff\xff\xff",
                  "Auxiliary log MCA (metadata only)\n  Last Addition : 536870912 (Unix seconds)\n"
                  "  Entries       : 4294967294\n"),
        "unspecified": ("mca", b"\xff" * 8,
                        "Auxiliary log MCA (metadata only)\n  Last Addition : 4294967295 (unspecified)\n"
                        "  Entries       : unspecified\n"),
    }
    for value in (1, 2):
        success[f"oem-{value}"] = (
            f"oem{value}", oem,
            f"Auxiliary log OEM {value} (metadata only)\n  Last Addition : 4294967295 (unspecified)\n"
            "  Enterprise ID : 0x123456\n  OEM Status    : 001122334455feff\n")
    errors = {
        "short-mca": ("mca", 0, mca0[:-1], "MCA Auxiliary Log Status payload must contain 8 bytes"),
        "long-mca": ("mca", 0, mca0 + b"\0", "MCA Auxiliary Log Status payload must contain 8 bytes"),
        "short-oem": ("oem1", 0, oem[:-1], "OEM Auxiliary Log Status payload must contain 15 bytes"),
        "long-oem": ("oem2", 0, oem + b"\0", "OEM Auxiliary Log Status payload must contain 15 bytes"),
        "no-oem": ("oem2", 0xc1, b"", "Get Auxiliary Log Status failed (completion code 193)"),
    }
    states = {key: (name, 0, data) for key, (name, data, _) in success.items()}
    states.update({key: case[:3] for key, case in errors.items()})

    def exchanges(_fixture, snapshot, _command):
        name, status, data = states[snapshot["state"]]
        yield 0x0a, 0x5a, bytes([SELECTOR[name]]), status, data

    replay.COMMANDS = (COMMAND,)
    replay.exchanges = exchanges
    fixture = {"snapshots": {key: {"state": key} for key in states}}
    with tempfile.TemporaryDirectory(prefix="moonipmi-auxiliary-check-") as tmp:
        executable = replay.build_replay(Path(tmp), fixture)

        def run(key, name):
            return subprocess.run([str(executable), "-E", "-H", "fixture.invalid", "-U", "fixture",
                                   *COMMAND.split(), name],
                                  env={"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC",
                                       "PSU_REPLAY": key + "/" + COMMAND},
                                  capture_output=True, text=True, timeout=10)

        for key, (name, _, expected) in success.items():
            result = run(key, name)
            if (result.returncode, result.stderr, result.stdout) != (0, "", expected):
                raise SystemExit(str(result))
        for key, (name, _, _, message) in errors.items():
            result = run(key, name)
            if result.returncode != 1 or result.stdout or message not in result.stderr:
                raise SystemExit(str(result))
    print("Passed 10 in-memory native auxiliary status cases; only one metadata read, no device or writes.")


if __name__ == "__main__":
    main()
