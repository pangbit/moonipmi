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
                                  capture_output=True, text=True, timeout=10)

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
        assert dump.read_bytes() == total
    print("Passed 11 native SDR file cases; no credentials, live sensor reads, or input changes.")


if __name__ == "__main__":
    main()
