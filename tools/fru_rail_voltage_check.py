"""Verify stored FRU DC voltage fields, not inferred or measured limits."""

import os
from pathlib import Path
import struct
import subprocess
import sys
import tempfile

from fru_power_check import image, record


def rail(flags, nominal, first, second):
    return struct.pack("<BhhhHHH", flags, nominal, first, second, 7, 10, 20)


def main():
    if len(sys.argv) != 2:
        raise SystemExit("Usage: python3 tools/fru_rail_voltage_check.py <native-moonipmi-executable>")
    executable = Path(sys.argv[1]).resolve(strict=True)
    output = rail(0x81, -1200, -1320, -1080)
    ext_output = rail(0x13, 500, -5, 10)
    load = rail(0, 0, -32768, 32767)
    ext_load = rail(0x1f, 1200, 1180, 1210)
    mixed = image(record(1, output, False), record(0xc0, b"\x01", False),
                  record(9, ext_output, False), record(2, load, False), record(10, ext_load, True))
    cases = {
        "rated": mixed,
        "no records": image(),
        "opaque": image(record(0xc0, b"\x01", True)),
        "short": image(record(1, output, False), record(10, ext_load[:-1], True)),
        "checksum": mixed[:-1] + bytes([mixed[-1] ^ 1]),
    }
    with tempfile.TemporaryDirectory(prefix="moonipmi-rail-voltage-") as tmp:
        paths = {}
        for key, contents in cases.items():
            path = Path(tmp) / (key + ".bin")
            path.write_bytes(contents)
            paths[key] = path

        def run(key, *options, view="rail-voltage"):
            return subprocess.run(
                [str(executable), *options, "fru", "decode", str(paths[key]), view],
                env={"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC"},
                capture_output=True, text=True, timeout=10,
            )

        def check(condition, result):
            if not condition:
                raise SystemExit(str(result))

        want = [
            "FRU image DC Output voltage fields (output 1)",
            "  Nominal voltage: -12000 mV",
            "  Maximum negative voltage field: -13200 mV",
            "  Maximum positive voltage field: -10800 mV",
            "FRU image Extended DC Output voltage fields (output 3)",
            "  Nominal voltage: 5000 mV",
            "  Maximum negative voltage field: -50 mV",
            "  Maximum positive voltage field: 100 mV",
            "FRU image DC Load voltage fields (output unspecified)",
            "  Nominal voltage: 0 mV",
            "  Specified minimum voltage field: -327680 mV",
            "  Specified maximum voltage field: 327670 mV",
            "FRU image Extended DC Load voltage fields (output 15)",
            "  Nominal voltage: 12000 mV",
            "  Specified minimum voltage field: 11800 mV",
            "  Specified maximum voltage field: 12100 mV",
        ]
        result = run("rated")
        check((result.returncode, result.stderr, result.stdout.splitlines()) == (0, "", want), result)
        for key in ("no records", "opaque"):
            result = run(key)
            check((result.returncode, result.stderr, result.stdout) ==
                  (0, "", "FRU image: no DC rail records\n"), result)
        for key, options, error in (
            ("short", (), "invalid FRU DC rail record length"),
            ("checksum", (), "invalid FRU multirecord payload checksum"),
            ("rated", ("-E",), "fru decode accepts no BMC or CSV options"),
        ):
            result = run(key, *options)
            check(result.returncode == 1 and not result.stdout and error in result.stderr, result)
        compatible = run("rated", view="rails")
        check((compatible.returncode, compatible.stderr) == (0, "") and
              "  Nominal voltage : 5000 mV" in compatible.stdout and
              "  Current range   : 1000..2000 mA" in compatible.stdout and
              "voltage field" not in compatible.stdout, compatible)
        for key, contents in cases.items():
            assert paths[key].read_bytes() == contents
    print("Passed 7 native saved FRU voltage cases; no device or voltage-limit inference.")


if __name__ == "__main__":
    main()
