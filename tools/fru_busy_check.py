"""Verify one explicit FRU busy restart without mixing old and new capture bytes."""

import importlib.util
import json
import os
from pathlib import Path
import struct
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
EXAMPLE = ROOT / "examples/power_supply_replacement"
RETRY = "fru retry-busy 10"
NORMAL = "fru print 10"
DEVICE = b"\x0a"


def main():
    spec = importlib.util.spec_from_file_location("offline_replay", EXAMPLE / "replay.py")
    replay = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(replay)
    snapshots = json.loads((EXAMPLE / "snapshots.json").read_text())["snapshots"]
    old = bytes.fromhex(snapshots["original"]["fru_image"])
    new = bytes.fromhex(snapshots["replacement"]["fru_image"])
    assert b"SN-010" in old[:48] and b"SN-020" in new[:48] and len(old) > 48
    assert len(new) % 2 == 0

    def info(data, word=False, completion=0):
        return 10, 0x10, DEVICE, completion, b"" if completion else struct.pack("<HB", len(data), word)

    def read(data, offset, *, word=False, completion=0, response=None):
        chunk = data[offset:offset + 16]
        request = struct.pack("<BHB", DEVICE[0], offset // (2 if word else 1), len(chunk))
        if response is None:
            response = b"" if completion else bytes([len(chunk) // (2 if word else 1)]) + chunk
        return 10, 0x11, request, completion, response

    busy_at_start = [info(old), read(old, 0, completion=0x81)]
    cases = {
        "normal": (RETRY, [info(old), *[read(old, at) for at in range(0, len(old), 16)]],
                   ("SN-010", "AT-ORIGINAL"), ""),
        "replaced-after-busy": (RETRY, [info(old), *[read(old, at) for at in (0, 16, 32)],
                                       read(old, 48, completion=0x81), info(new, word=True),
                                       *[read(new, at, word=True) for at in range(0, len(new), 16)]],
                                ("SN-020", "AT-NEW"), ""),
        "still-busy": (RETRY, [*busy_at_start, info(old), read(old, 0, completion=0x81)], (),
                       "Read FRU Data failed (completion code 129)"),
        "new-info-failure": (RETRY, [*busy_at_start, info(new, completion=0xcb)], (),
                             "Get FRU Inventory Area Info failed (completion code 203)"),
        "other-completion": (RETRY, [info(old), read(old, 0, completion=0xc0)], (),
                             "Read FRU Data failed (completion code 192)"),
        "area-info-not-retried": (RETRY, [info(old, completion=0x81)], (),
                                  "Get FRU Inventory Area Info failed (completion code 129)"),
        "malformed": (RETRY, [info(old), read(old, 0, response=b"\x10" + old[:10])], (),
                      "FRU returned count or length mismatch"),
        "default-no-retry": (NORMAL, busy_at_start, (), "Read FRU Data failed (completion code 129)"),
    }

    def exchanges(_fixture, snapshot, command):
        request, rows, _, _ = cases[snapshot["state"]]
        if request == command:
            yield from rows

    replay.COMMANDS = (RETRY, NORMAL)
    replay.exchanges = exchanges
    fixture = {"snapshots": {key: {"state": key} for key in cases}}
    with tempfile.TemporaryDirectory(prefix="moonipmi-fru-busy-check-") as tmp:
        executable = replay.build_replay(Path(tmp), fixture)
        for key, (command, _, values, error) in cases.items():
            result = subprocess.run(
                [str(executable), "-E", "-H", "fixture.invalid", "-U", "fixture", *command.split()],
                env={"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC",
                     "PSU_REPLAY": key + "/" + command},
                capture_output=True, text=True, timeout=12)
            if error:
                good = result.returncode == 1 and not result.stdout and error in result.stderr
            else:
                lines = result.stdout.splitlines()
                found = tuple(line.split(":", 1)[1].strip() for line in lines
                              if line.lstrip().startswith(("Product Serial", "Product Asset Tag")))
                good = result.returncode == 0 and not result.stderr and found == values
            if not good:
                raise SystemExit(str(result))
    print("Passed 8 in-memory native FRU busy cases; restarted after one busy reply, never mixed snapshots.")


if __name__ == "__main__":
    main()
