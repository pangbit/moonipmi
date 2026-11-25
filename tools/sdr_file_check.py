"""Exercise the native CLI with synthetic binary SDR captures, not a BMC."""

import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

EXAMPLE = Path(__file__).resolve().parents[1] / "examples/power_supply_replacement"


def main():
    if len(sys.argv) != 2:
        raise SystemExit("Usage: python3 tools/sdr_file_check.py <native-moonipmi-executable>")
    cli = Path(sys.argv[1]).resolve(strict=True)
    fixture = json.loads((EXAMPLE / "snapshots.json").read_text())
    records = [bytes.fromhex(value) for value in fixture["sdr_records"]]
    opaque = b"\x55\x00\x51\xc0\x02\xaa\xbb"
    nameless = b"\x56\x00\x51\x02\x03\x20\x00\x31"
    total = b"".join([*records, opaque, nameless])
    raw_rows = [f"0x{int.from_bytes(r[:2], 'little'):04x},0x{r[3]:02x},{r[5:].hex()}"
                for r in [*records, opaque, nameless]]

    with tempfile.TemporaryDirectory(prefix="moonipmi-sdr-file-") as temp:
        work = Path(temp)

        def make(name, data):
            path = work / name
            path.write_bytes(data)
            return path

        def run(path, *options, view="readraw"):
            return subprocess.run([str(cli), *options, "sdr", view, str(path)],
                                  env={"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC"},
                                  capture_output=True, text=True, encoding="utf-8", timeout=10)

        def require(expectation, result):
            if not expectation:
                raise SystemExit(str(result))

        dump = make("captured sdr.bin", total)
        text = run(dump)
        require((text.returncode, text.stderr) == (0, "") and
                "Stored Name      : PSU 1 presence" in text.stdout and
                text.stdout.count("Local FRU ID     : 0x0a") == 2 and
                "Raw Payload      : aabb" in text.stdout and "Raw Payload      : 200031" in text.stdout, text)
        csv = run(dump, "-c")
        require((csv.returncode, csv.stderr, csv.stdout.splitlines()) == (0, "", raw_rows), csv)
        compact = next(r for r in records if r[3] == 2)
        locator = next(r for r in records if r[3] == 0x11)

        def write_id(source, record_id, offset, code, name):
            body = source[5:offset] + bytes([code]) + name
            return record_id.to_bytes(2, "little") + bytes([0x51, source[3], len(body)]) + body

        named_rows = (
            write_id(compact, 100, 31, 0xc4, b"Caf\xe9"),
            write_id(locator, 101, 15, 0xc6, b"Pi\xe8ce "),
            write_id(compact, 102, 31, 0xc2, b"A\x85"),
            write_id(locator, 103, 15, 0xe2, b"\xe9X"),
        )
        names_file = make("recorded latin1.bin", b"".join(named_rows))
        names = run(names_file)
        require((names.returncode, names.stderr) == (0, "") and
                [row for row in names.stdout.splitlines() if row.startswith("Stored Name")] ==
                ["Stored Name      : Café", "Stored Name      : Pièce "], names)
        name_csv = run(names_file, "-c")
        require((name_csv.returncode, name_csv.stderr) == (0, "") and
                name_csv.stdout.splitlines() ==
                [f"0x{int.from_bytes(r[:2], 'little'):04x},0x{r[3]:02x},{r[5:].hex()}" for r in named_rows],
                name_csv)
        fixtures = json.loads((EXAMPLE.parents[1] / "tools/sdr_read_fixtures.json").read_text())
        full = bytes.fromhex(fixtures["fixed-log"]["sdr_records"][0])
        fixed_names = (
            write_id(full, 104, 47, 0xc5, b"Power" + bytes(11)),
            write_id(compact, 105, 31, 0xc6, b"Padded" + bytes(10)),
            write_id(compact, 106, 31, 0xc6, b"Hidden" + bytes(9) + b"\xff"),
        )
        fixed_file = make("fixed length SDR.bin", b"".join(fixed_names))
        fixed_text = run(fixed_file)
        require((fixed_text.returncode, fixed_text.stderr) == (0, "") and
                [row for row in fixed_text.stdout.splitlines() if row.startswith("Stored Name")] ==
                ["Stored Name      : Power", "Stored Name      : Padded"], fixed_text)
        fixed_csv = run(fixed_file, "-c")
        require((fixed_csv.returncode, fixed_csv.stderr) == (0, "") and
                fixed_csv.stdout.splitlines() ==
                [f"0x{int.from_bytes(r[:2], 'little'):04x},0x{r[3]:02x},{r[5:].hex()}" for r in fixed_names],
                fixed_csv)

        def framed(record_id, kind, body):
            return record_id.to_bytes(2, "little") + bytes([0x51, kind, len(body)]) + body

        oems = (
            framed(110, 0xc0, b"\x57\x01\x00\xaa\xbb"),
            framed(111, 0xc0, b"\xff\xff\x0f"),
            framed(112, 0xc0, b"\x57\x01\x90\xdd"),
            framed(113, 0xc0, bytes(59)),
            framed(114, 0xc0, bytes(60)),
            framed(115, 0xc1, b"\x57\x01\x00\xaa"),
        )
        oem_file = make("oem envelopes.bin", b"".join(oems))
        oem_text = run(oem_file)
        require((oem_text.returncode, oem_text.stderr) == (0, "") and
                [row for row in oem_text.stdout.splitlines() if row.startswith("OEM Manufacturer")] ==
                ["OEM Manufacturer : 0x00157 (raw 570100)", "OEM Manufacturer : unrecognized (raw ffff0f)",
                 "OEM Manufacturer : unrecognized (raw 570190)", "OEM Manufacturer : unspecified (raw 000000)"] and
                [row for row in oem_text.stdout.splitlines() if row.startswith("OEM Payload Bytes")] ==
                ["OEM Payload Bytes: 2 (opaque)", "OEM Payload Bytes: 0 (opaque)",
                 "OEM Payload Bytes: 1 (opaque)", "OEM Payload Bytes: 56 (opaque)"], oem_text)
        oem_csv = run(oem_file, "-c")
        require((oem_csv.returncode, oem_csv.stderr) == (0, "") and
                oem_csv.stdout.splitlines() ==
                [f"0x{int.from_bytes(r[:2], 'little'):04x},0x{r[3]:02x},{r[5:].hex()}" for r in oems],
                oem_csv)
        legacy = b"\x34\x12\x01\x14\x0b\xa1\xb4\x75\x46\x1c\x00\xf0\x5f\x60\xff\xaa"
        legacy_file = make("legacy channel.bin", legacy)
        legacy_text = run(legacy_file, view="decode-legacy-channel")
        require((legacy_text.returncode, legacy_text.stderr) == (0, "") and
                legacy_text.stdout.splitlines() == [
                    "Saved legacy SDR channel declarations (not current routes)",
                    "  Record ID : 0x1234",
                    "  Channel 0: IPMB; receive LUN: 2; transmit: advertised (raw 0xa1)",
                    "  Channel 1: SMBus 1.0 Host; receive LUN: 3; transmit: advertised (raw 0xb4)",
                    "  Channel 2: System Format; receive LUN: not associated; transmit: not advertised (raw 0x75)",
                    "  Channel 3: unrecognized (raw 0x46)",
                    "  Channel 4: OEM protocol (opaque); receive LUN: 1; transmit: not advertised (raw 0x1c)",
                    "  Channel 5: not present (raw 0x00)",
                    "  Channel 6: not present (raw 0xf0)",
                    "  Channel 7: OEM protocol (opaque); receive LUN: unrecognized; transmit: not advertised (raw 0x5f)",
                    "  Messaging Interrupt (raw)   : 0x60",
                    "  Event Buffer Interrupt (raw): 0xff",
                    "  Reserved Tail (raw)          : 0xaa",
                ], legacy_text)
        bad_zero = make("legacy reserved channel zero.bin", legacy[:5] + b"\x81" + legacy[6:])
        bad_zero_text = run(bad_zero, view="decode-legacy-channel")
        require((bad_zero_text.returncode, bad_zero_text.stderr) == (0, "") and
                "  Channel 0: unrecognized (raw 0x81)" in bad_zero_text.stdout, bad_zero_text)
        for path, view, args, message in (
            (legacy_file, "readraw", (), "unsupported SDR record version"),
            (make("legacy wrong version.bin", legacy[:2] + b"\x51" + legacy[3:]),
             "decode-legacy-channel", (), "requires version 01h, type 14h and length 11"),
            (make("legacy short.bin", legacy[:-1]), "decode-legacy-channel", (), "must contain 16 bytes"),
            (legacy_file, "decode-legacy-channel", ("-E",), "accepts no BMC or CSV options"),
        ):
            result = run(path, *args, view=view)
            require(result.returncode == 1 and not result.stdout and message in result.stderr, result)
        duplicate = run(make("duplicate.bin", total + opaque), "-c")
        require((duplicate.returncode, duplicate.stderr, duplicate.stdout.splitlines()) ==
                (0, "", [*raw_rows, raw_rows[-2]]), duplicate)
        empty = run(make("empty.bin", b""))
        require((empty.returncode, empty.stdout, empty.stderr) == (0, "", "SDR capture is empty\n"), empty)
        limit = run(make("max.bin", opaque * 4096), "-c")
        require((limit.returncode, limit.stderr) == (0, "") and len(limit.stdout.splitlines()) == 4096, limit)
        for path, options, expected in (
            (make("header.bin", total + opaque[:4]), (), "SDR capture has an incomplete record header"),
            (make("body.bin", total + opaque[:-1]), (), "SDR capture has an incomplete record body"),
            (make("version.bin", total + b"\x00\x00\x02\xc0\x00"), (), "unsupported SDR record version"),
            (make("many.bin", opaque * 4097), (), "SDR capture exceeds record limit"),
            (make("big.bin", bytes(1064961)), (), "SDR capture exceeds the 1064960-byte limit"),
            (dump, ("-E",), "sdr readraw accepts -c but no BMC options"),
        ):
            result = run(path, *options)
            require(result.returncode == 1 and not result.stdout and expected in result.stderr, result)
        assert dump.read_bytes() == total and names_file.read_bytes() == b"".join(named_rows)
        assert oem_file.read_bytes() == b"".join(oems) and legacy_file.read_bytes() == legacy
        assert fixed_file.read_bytes() == b"".join(fixed_names)
    print("Passed 23 native SDR file cases; no credentials, live sensor reads, or input changes.")


if __name__ == "__main__":
    main()
