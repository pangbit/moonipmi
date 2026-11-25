"""Verify standard FRU ID boundaries and skip reserved locator targets."""

import importlib.util
import json
import os
from pathlib import Path
import struct
import subprocess
import tempfile

from fru_power_check import image

ROOT = Path(__file__).resolve().parents[1]
EXAMPLE = ROOT / "examples/power_supply_replacement"


def main():
    spec = importlib.util.spec_from_file_location("offline_replay", EXAMPLE / "replay.py")
    replay = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(replay)
    data = image()
    recorded = json.loads((EXAMPLE / "snapshots.json").read_text())
    locator = next(raw for field in recorded["sdr_records"] if (raw := bytes.fromhex(field))[3] == 0x11)
    reserved = b"\x41\x00" + locator[2:6] + b"\xff" + locator[7:]

    def metadata(device, size, access):
        return (f"FRU ID {device}: reported inventory area metadata\n"
                f"  Size in bytes : {size}\n  Access mode   : {access}\n")

    cases = {
        "reserved-power": ("fru power 255", 1, "", "numeric argument out of supported range"),
        "reserved-rails": ("fru rails 0xff", 1, "", "numeric argument out of supported range"),
        "reserved-print": ("fru print 255", 1, "", "FRU ID '255' is either invalid or out of range."),
        "reserved-list": ("fru list 0xff", 1, "", "FRU ID '0xff' is either invalid or out of range."),
        "upper-power": ("fru power 254", 0, "FRU ID 254: no Power Supply Information records\n", ""),
        "upper-rails": ("fru rails 254", 0, "FRU ID 254: no DC rail records\n", ""),
        "upper-print": ("fru print 254", 0, "", ""),
        "locator": ("fru print", 0,
                    "FRU Device Description : Builtin FRU Device (ID 0)\n"
                    "FRU Device Description : PSU inventory (ID 10)\n\n", ""),
        "reserved-info": ("fru info 255", 1, "", "numeric argument out of supported range"),
        "info-zero": ("fru info 0", 0, metadata(0, 0, "byte"), ""),
        "info-byte": ("fru info 10", 0, metadata(10, 65535, "byte"), ""),
        "info-word": ("fru info 254", 0, metadata(254, 65534, "word"), ""),
        "info-unreadable": ("fru info 10", 1, "", "Get FRU Inventory Area Info failed (completion code 203)"),
        "info-reserved-access": ("fru info 10", 1, "", "invalid FRU Inventory Area Info"),
        "info-short": ("fru info 10", 1, "", "invalid FRU Inventory Area Info"),
        "info-extra": ("fru info 10", 1, "", "invalid FRU Inventory Area Info"),
    }
    metadata_responses = {
        "info-zero": (0, 0, b"\x00\x00\x00"),
        "info-byte": (10, 0, b"\xff\xff\x00"),
        "info-word": (254, 0, b"\xfe\xff\x01"),
        "info-unreadable": (10, 0xcb, b""),
        "info-reserved-access": (10, 0, b"\x28\x00\x82"),
        "info-short": (10, 0, b"\x28\x00"),
        "info-extra": (10, 0, b"\x28\x00\x00\x00"),
    }

    def exchanges(_fixture, snapshot, command):
        state = snapshot["state"]
        if command != cases[state][0]:
            return
        if state in metadata_responses:
            device_id, completion, response = metadata_responses[state]
            yield 10, 0x10, bytes([device_id]), completion, response
            return
        if state == "locator":
            yield 6, 1, b"", 0, b"\x20\x01\x00\x00\x02\x00\x00\x00\x00\x00\x00"
            yield from replay.repository_reads([reserved, locator])
            device_id = 10
        elif state.startswith("upper-"):
            device_id = 254
        else:
            return
        yield 10, 0x10, bytes([device_id]), 0, struct.pack("<HB", len(data), 0)
        yield 10, 0x11, struct.pack("<BHB", device_id, 0, len(data)), 0, bytes([len(data)]) + data

    replay.COMMANDS = tuple(dict.fromkeys(value[0] for value in cases.values()))
    replay.exchanges = exchanges
    fixture = {"snapshots": {name: {"state": name} for name in cases}}
    with tempfile.TemporaryDirectory(prefix="moonipmi-reserved-fru-") as tmp:
        executable = replay.build_replay(Path(tmp), fixture)
        for state, (command, code, output, stderr) in cases.items():
            result = subprocess.run(
                [str(executable), "-E", "-H", "fixture.invalid", "-U", "fixture", *command.split()],
                env={"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC",
                     "PSU_REPLAY": state + "/" + command},
                capture_output=True, text=True, timeout=12,
            )
            if (result.returncode, result.stdout) != (code, output):
                raise SystemExit(str(result))
            if (stderr and stderr not in result.stderr) or (not stderr and result.stderr):
                raise SystemExit(str(result))
    print("Passed 16 native FRU ID and area metadata cases; no body read for info or real BMC.")


if __name__ == "__main__":
    main()
