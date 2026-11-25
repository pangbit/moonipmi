"""Verify the CLI decodes only the controller-reported ACPI read in memory."""

import importlib.util
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
COMMAND = "mc acpi get"


def main():
    spec = importlib.util.spec_from_file_location(
        "offline_replay", ROOT / "examples/power_supply_replacement/replay.py")
    replay = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(replay)
    success = {
        "normal": (b"\x03\x01", "System ACPI S3 sleep; memory retained", "ACPI D1"),
        "legacy-alias": (b"\x21\x03", "System ACPI legacy off", "ACPI D3"),
        "reported-unknown": (b"\x2a\x2a", "System ACPI state reported as unknown",
                             "Device ACPI state reported as unknown"),
        "raw-high-bits": (b"\x80\x83", "unrecognized", "unrecognized"),
        "not-sel-offset": (b"\x0e\x00", "unrecognized", "ACPI D0"),
        "not-setter": (b"\x7f\x2b", "unrecognized", "unrecognized"),
    }
    errors = {
        "zero": (0, b"", "Get ACPI Power State payload must contain 2 bytes"),
        "short": (0, b"\x00", "Get ACPI Power State payload must contain 2 bytes"),
        "extra": (0, b"\x00\x03\xff", "Get ACPI Power State payload must contain 2 bytes"),
        "unsupported": (0xc1, b"", "Get ACPI Power State failed (completion code 193)"),
    }
    states = {key: (0, data) for key, (data, _, _) in success.items()}
    states.update({key: (code, data) for key, (code, data, _) in errors.items()})

    def exchanges(_fixture, snapshot, _command):
        status, response = states[snapshot["state"]]
        yield 6, 0x07, b"", status, response

    replay.COMMANDS = (COMMAND,)
    replay.exchanges = exchanges
    fixture = {"snapshots": {k: {"state": k} for k in states}}
    with tempfile.TemporaryDirectory(prefix="moonipmi-mc-acpi-") as tmp:
        executable = replay.build_replay(Path(tmp), fixture)

        def run(key):
            action = ["bmc", "acpi", "get"] if key == "legacy-alias" else COMMAND.split()
            return subprocess.run([str(executable), "-E", "-H", "fixture.invalid", "-U", "fixture", *action],
                                  env={"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC",
                                       "PSU_REPLAY": key + "/" + COMMAND},
                                  capture_output=True, text=True, timeout=10)

        for key, (data, system, device) in success.items():
            result = run(key)
            text = ("ACPI settings reported by the controller, not a power measurement\n"
                    f"  System : {system} (0x{data[0]:02x})\n"
                    f"  Device : {device} (0x{data[1]:02x})\n")
            if (result.returncode, result.stderr, result.stdout) != (0, "", text):
                raise SystemExit(str(result))
        for key, (_, _, message) in errors.items():
            result = run(key)
            if result.returncode != 1 or result.stdout or message not in result.stderr:
                raise SystemExit(str(result))
    print("Passed 10 in-memory native reported ACPI cases; exactly one read, no device or writes.")


if __name__ == "__main__":
    main()
