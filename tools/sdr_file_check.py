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

        def run(path, *options):
            return subprocess.run([str(cli), *options, "sdr", "readraw", str(path)],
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
        assert oem_file.read_bytes() == b"".join(oems)
    print("Passed 15 native SDR file cases; no credentials, live sensor reads, or input changes.")


if __name__ == "__main__":
    main()
