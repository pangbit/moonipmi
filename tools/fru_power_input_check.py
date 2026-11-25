"""Check the real offline CLI against synthetic FRU power input ratings."""

import os
from pathlib import Path
import struct
import subprocess
import sys
import tempfile

from fru_power_check import image, payload, record


def supply_input(amps, inrush_ms, r1_low, r1_high, r2_low, r2_high, hz_low, hz_high, dropout):
    data = bytearray(payload(750, 900, 0xffff, True))
    struct.pack_into("<BBhhhhBBB", data, 4, amps, inrush_ms, r1_low, r1_high, r2_low, r2_high,
                     hz_low, hz_high, dropout)
    return bytes(data)


def main():
    if len(sys.argv) != 2:
        raise SystemExit("Usage: python3 tools/fru_power_input_check.py <native-moonipmi-executable>")
    executable = Path(sys.argv[1]).resolve(strict=True)
    ac = supply_input(33, 5, 9000, 13200, 18000, 26400, 47, 63, 20)
    dc = supply_input(0xff, 0x09, -4000, -7000, 0, 0, 0, 0, 0)
    zero_end = supply_input(0, 0, 0, 200, 0, -2000, 0, 50, 7)
    multi = image(record(0, ac, False), record(0xc0, b"\x01", False), record(0, dc, True))
    bad_checksum = multi[:-1] + bytes([multi[-1] ^ 1])
    cases = {
        "rated": multi,
        "zero end": image(record(0, zero_end, True)),
        "no records": image(),
        "opaque": image(record(0xc0, b"\x02", True)),
        "short": image(record(0, ac, False), record(0, dc[:-1], True)),
        "checksum": bad_checksum,
    }
    with tempfile.TemporaryDirectory(prefix="moonipmi-input-ratings-") as tmp:
        paths = {}
        for key, contents in cases.items():
            target = Path(tmp) / (key + ".bin")
            target.write_bytes(contents)
            paths[key] = target

        def run(key, *options, view="input"):
            return subprocess.run(
                [str(executable), *options, "fru", "decode", str(paths[key]), view],
                env={"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC"},
                capture_output=True, text=True, timeout=10,
            )

        def check(condition, result):
            if not condition:
                raise SystemExit(str(result))

        for key, expected in (
            ("rated", [
                "FRU image Power Supply Input #1",
                "  Input voltage range 1 : 90000..132000 mV",
                "  Input voltage range 2 : 180000..264000 mV",
                "  Input frequency range : 47..63 Hz",
                "  Inrush rating         : 33 A for 5 ms",
                "  Dropout tolerance     : 20 ms",
                "FRU image Power Supply Input #2",
                "  Input voltage range 1 : -40000..-70000 mV",
                "  Input voltage range 2 : not recorded",
                "  Input frequency range : DC only (recorded 0/0)",
                "  Inrush rating         : unspecified",
                "  Dropout tolerance     : 0 ms",
            ]),
            ("zero end", [
                "FRU image Power Supply Input #1",
                "  Input voltage range 1 : 0..2000 mV",
                "  Input voltage range 2 : 0..-20000 mV",
                "  Input frequency range : 0..50 Hz",
                "  Inrush rating         : 0 A for 0 ms",
                "  Dropout tolerance     : 7 ms",
            ]),
            ("no records", ["FRU image: no Power Supply Information records"]),
            ("opaque", ["FRU image: no Power Supply Information records"]),
        ):
            result = run(key)
            check((result.returncode, result.stderr, result.stdout.splitlines()) == (0, "", expected), result)
        for key, options, error in (
            ("short", (), "invalid FRU Power Supply Information record length"),
            ("checksum", (), "invalid FRU multirecord payload checksum"),
            ("rated", ("-Hfixture.invalid",), "fru decode accepts no BMC or CSV options"),
        ):
            result = run(key, *options)
            check(result.returncode == 1 and not result.stdout and error in result.stderr, result)
        compatible = run("rated", view="power")
        check((compatible.returncode, compatible.stderr) == (0, "") and
              compatible.stdout.count("  Rated capacity : 750 W") == 2 and
              "Input voltage range" not in compatible.stdout, compatible)
        for key, contents in cases.items():
            assert paths[key].read_bytes() == contents
    print("Passed 8 native saved FRU power input cases; no device, settings, or measured data.")


if __name__ == "__main__":
    main()
