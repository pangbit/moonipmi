"""Exercise the normal native CLI on synthetic local FRU files."""

import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

from fru_power_check import image, payload, rail, record

EXAMPLE = Path(__file__).resolve().parents[1] / "examples/power_supply_replacement"


def main():
    if len(sys.argv) != 2:
        raise SystemExit("Usage: python3 tools/fru_file_check.py <native-moonipmi-executable>")
    cli = Path(sys.argv[1]).resolve(strict=True)
    snapshots = json.loads((EXAMPLE / "snapshots.json").read_text())["snapshots"]
    original = bytes.fromhex(snapshots["original"]["fru_image"])
    replacement = bytes.fromhex(snapshots["replacement"]["fru_image"])
    ratings = image(record(0, payload(750, 900, 0xa352, True), False),
                    record(9, rail(2, -1200, 20, 30, 200), True))

    with tempfile.TemporaryDirectory(prefix="moonipmi-fru-file-") as tmp:
        tmp = Path(tmp)

        def make(name, data):
            out = tmp / name
            out.write_bytes(data)
            return out

        def run(path, *views, options=()):
            return subprocess.run([str(cli), *options, "fru", "decode", str(path), *views],
                                  env={"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC"},
                                  capture_output=True, text=True, timeout=10)

        def require(test, result):
            if not test:
                raise SystemExit(str(result))

        old_path = make("original inventory.bin", original)
        new_path = make("replacement inventory.bin", replacement)
        for path, state in ((old_path, "original"), (new_path, "replacement")):
            expected = snapshots[state]["expected"]["fru print"]["stdout"]
            lines = {line.rstrip("\n") for line in expected if line.startswith((" Product Serial ", " Product Asset Tag "))}
            assert len(lines) == 2
            got = run(path, *(() if state == "original" else ("inventory",)))
            require((got.returncode, got.stderr) == (0, "") and lines <= set(got.stdout.splitlines()), got)
        data = make("ratings.bin", ratings)
        got = run(data, "power")
        require((got.returncode, got.stderr) == (0, "") and
                "FRU image Power Supply Information #1" in got.stdout and "750 W" in got.stdout, got)
        got = run(data, "rails")
        require((got.returncode, got.stderr) == (0, "") and
                "FRU image Extended DC Output (output 2)" in got.stdout and "-12000 mV" in got.stdout and
                "300..2000 mA" in got.stdout, got)
        absent = run(data)
        require((absent.returncode, absent.stderr, absent.stdout) ==
                (0, "", "FRU image: no formatted chassis, board or product fields\n"), absent)
        for path, views, options, error in (
            (make("short.bin", original[:7]), (), (), "truncated FRU common header"),
            (make("checksum.bin", original[:7] + bytes([original[7] ^ 1]) + original[8:]),
             (), (), "invalid FRU common header checksum"),
            (make("overlimit.bin", bytes(65536)), (), (), "FRU image exceeds the 65535-byte limit"),
            (tmp, (), (), "FRU image must be a regular file"),
            (data, ("power",), ("-E",), "fru decode accepts no BMC or CSV options"),
            (data, ("typo",), (), "expected fru decode"),
        ):
            got = run(path, *views, options=options)
            require(got.returncode == 1 and not got.stdout and error in got.stderr, got)
        assert old_path.read_bytes() == original and new_path.read_bytes() == replacement and data.read_bytes() == ratings
    print("Passed 11 native FRU file cases; no credentials, device, or input file modifications.")


if __name__ == "__main__":
    main()
