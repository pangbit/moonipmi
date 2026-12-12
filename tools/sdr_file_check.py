"""Exercise the native CLI with synthetic binary SDR captures, not a BMC."""

import json
import os
from pathlib import Path
import struct
import subprocess
import sys
import tempfile

EXAMPLE = Path(__file__).resolve().parents[1] / "examples/power_supply_replacement"


def check_bcd_name(cli, record):
    result = subprocess.run([cli, "sdr", "decode-bcd-name", record],
                            capture_output=True, check=True, timeout=10)
    if result.stdout != b"12:03\n" or result.stderr:
        raise SystemExit(f"Unexpected BCD Plus identifier: {result!r}")


def check_compact_sharing(cli, record):
    result = subprocess.run([cli, "sdr", "compact-sharing", record],
                            capture_output=True, check=True, timeout=10)
    expected = (b"Saved Compact SDR 0x0002\nShare count (stored): 3\n"
                b"ID suffix type: alpha (code 1)\nID suffix starting offset: 26\n"
                b"Entity instance increments: true\n")
    if result.stdout != expected or result.stderr:
        raise SystemExit(f"Unexpected Compact sharing output: {result!r}")


def check_repository_sdr_chain(cli, fixtures, rows, work):
    command = [str(cli), "sdr", "reassemble-repository-chain"]
    scope = "--same-repository-and-batch"
    files = [fixtures / name for name in ("first.mrs1", "second.mrs1", "last.mrs1")]
    ordered = [rows[0], rows[2], rows[1]]
    raw = b"".join(ordered)
    listing = (b"Saved SDR repository chain (same repository and batch declared by caller)\n"
               b"Selector  Record ID  Next ID\n"
               b"0x0000    0x0001     0x0003\n0x0003    0x0003     0x0002\n"
               b"0x0002    0x0002     0xffff\n")

    def check(argv, code, output=b"", error=b""):
        result = subprocess.run(argv, capture_output=True, timeout=10)
        if (result.returncode, result.stdout, result.stderr) != (code, output, error):
            raise SystemExit(str(result))
        return result.stdout

    check([*command, scope, *files], 0, listing)
    dump = work / "central-chain.sdr"
    dump.write_bytes(check([*command, scope, "--raw", *files], 0, raw))
    csv = "".join(f"0x{int.from_bytes(row[:2], 'little'):04x},0x{row[3]:02x},{row[5:].hex()}\n"
                  for row in ordered).encode()
    check([str(cli), "-c", "sdr", "readraw", dump], 0, csv)

    # A legitimate request for the last record is a useful standalone receipt.
    last_only = work / "last-selector.mrs1"
    reply = b"\x00\xff\xff" + ordered[-1]
    last_only.write_bytes(b"MRS1" + struct.pack("<HHBBH", 0, 0xffff, 0, 255, len(reply)) + reply)
    check([str(cli), "sdr", "reassemble-repository-record", last_only, "raw"], 0, ordered[-1])
    usage = "expected sdr reassemble-repository-chain --same-repository-and-batch [--raw] <file> [<file> ...]"
    for args, reason in (
        ([scope, *files[:-1]], "missing saved SDR repository record for next ID 2"),
        ([scope, "--raw", *files[:-1]], "missing saved SDR repository record for next ID 2"),
        ([scope, last_only], "expected saved Get SDR selector 0, got 65535"),
        ([scope, *files[:-1], last_only], "expected saved Get SDR selector 2, got 65535"),
        (files, usage),
        (["--different-batch", *files], usage),
    ):
        check([*command, *args], 1, error=f"moonipmi: {reason}\n".encode())


def check_saved_sdr_allocation(cli, fixtures):
    result = subprocess.run([cli, "sdr", "decode-allocation", fixtures / "allocation.rsp"],
                            capture_output=True, text=True, timeout=10, check=True)
    expected = ("Saved Get SDR Repository Allocation Info\n"
                "Possible allocation units: 513\n"
                "Allocation unit size (bytes): unspecified\n"
                "Free allocation units: 260\n"
                "Largest free block (units): 257\n"
                "Maximum record size (units): 16\n")
    if result.stdout != expected or result.stderr:
        raise SystemExit(f"Unexpected saved allocation summary: {result!r}")


def check_saved_repository_time(cli, fixtures, work):
    def check(path, raw, interpretation):
        result = subprocess.run([cli, "sdr", "decode-time", path],
                                capture_output=True, text=True, timeout=10, check=True)
        expected = (f"Saved Get SDR Repository Time\nClock reading (raw): 0x{raw:08x}\n"
                    f"Clock interpretation: {interpretation}\n")
        if result.stdout != expected or result.stderr:
            raise SystemExit(f"Unexpected saved SDR clock summary: {result!r}")

    check(fixtures / "time.rsp", 1704067200, "1704067200 seconds since 1970-01-01 (local time)")
    path = work / "sdr-clock.rsp"
    for raw, interpretation in (
        (0, "0 seconds (initialization-relative)"),
        (0x20000000, "536870912 seconds (initialization-relative)"),
        (0x20000001, "536870913 seconds since 1970-01-01 (local time)"),
        (0xffffffff, "invalid or unspecified (0xffffffff)"),
    ):
        path.write_bytes(b"\x2c\x28\x00" + struct.pack("<I", raw))
        check(path, raw, interpretation)

    sel_clock = fixtures.parent / "sel_entry_chain/time.rsp"
    result = subprocess.run([cli, "sdr", "decode-time", sel_clock],
                            capture_output=True, text=True, timeout=10)
    expected = "moonipmi: expected a saved direct LUN-0 Get SDR Repository Time reply\n"
    if (result.returncode, result.stdout, result.stderr) != (1, "", expected):
        raise SystemExit(f"Unexpected result for a saved SEL clock: {result!r}")


def check_saved_repository_info(cli, fixtures, work):
    def summary(path, count, space, overflow, addition, erase):
        result = subprocess.run([cli, "sdr", "decode-repository-info", path],
                                capture_output=True, text=True, timeout=10, check=True)
        expected = (f"Saved Get SDR Repository Info\nReported records: {count}\nReported free space: {space}\n"
                    f"Repository overflow flag: {overflow}\nMost recent addition: {addition}\nMost recent erase: {erase}\n")
        if result.stdout != expected or result.stderr:
            raise SystemExit(f"Unexpected saved central repository summary: {result!r}")

    relative_zero = "0 seconds (initialization-relative)"
    unknown_time = "invalid or unspecified (0xffffffff)"
    summary(fixtures / "info.rsp", 3, "unspecified", "not set", relative_zero, relative_zero)
    summary(fixtures / "full-overflow.rsp", 259, "full (0 bytes)", "set (an SDR could not be written for lack of space)",
            "1700000000 seconds since 1970-01-01 (local time)", unknown_time)
    report = work / "saved-repository-space.rsp"
    for value, expected in ((0xfffd, "65533 bytes"), (0xfffe, "at least 65534 bytes")):
        report.write_bytes(b"\x2c\x20\x00" + struct.pack("<BHHIIB", 0x51, 0, value, 0xffffffff, 0x20000000, 0))
        summary(report, 0, expected, "not set", unknown_time, "536870912 seconds (initialization-relative)")


def check_repository_sdr_count(cli, fixtures, work):
    command = [str(cli), "sdr", "compare-repository-count"]
    scope = "--same-repository-and-batch"
    reply = fixtures / "info.rsp"
    chain = [fixtures / name for name in ("first.mrs1", "second.mrs1", "last.mrs1")]
    usage = "expected sdr compare-repository-count --same-repository-and-batch <info-reply> <file> [<file> ...]"

    def check(args, code, output="", error=""):
        result = subprocess.run([*command, *args], capture_output=True, text=True, timeout=10)
        if (result.returncode, result.stdout, result.stderr) != (code, output, error):
            raise SystemExit(str(result))

    for count, verdict in ((3, "equal"), (259, "different"), (0, "different")):
        report = reply
        if count != 3:
            report = work / f"repository-{count}.rsp"
            report.write_bytes(b"\x2c\x20\x00" + struct.pack("<BHHIIB", 0x51, count, 0xffff, 0, 0, 2))
        expected = ("Saved SDR repository counts (same repository and batch declared by caller)\n"
                    f"  Reported records: {count}\n  Saved chain records: 3\n  Count comparison: {verdict}\n")
        check([scope, report, *chain], 0, expected)

    failed = work / "repository-unavailable.rsp"
    failed.write_bytes(b"\x2c\x20\xc1")
    device_reply = fixtures.parent / "device_sdr_count/three.rsp"
    for args, reason in (
        ([scope, failed, *chain], "Get SDR Repository Info failed (completion code 193)"),
        ([scope, device_reply, *chain], "expected a saved direct LUN-0 Get SDR Repository Info reply"),
        ([scope, reply, *chain[:-1]], "missing saved SDR repository record for next ID 2"),
        ([scope, work / "repository-0.rsp"], usage),
        ([reply, *chain], usage),
    ):
        check(args, 1, error=f"moonipmi: {reason}\n")


def check_device_sdr_chain(cli, first, last):
    chain = [str(cli), "sdr", "reassemble-device-chain"]
    scope = "--same-device-and-batch"
    expected = ("Saved Device SDR chain (same device and batch declared by caller)\n"
                "Record ID  Next ID  Type\n0x0001     0x0002   0x11\n0x0002     0xffff   0x02\n")
    for args, code, output, error in (
        ([scope, first, last], 0, expected, ""),
        ([scope, first], 1, "", "moonipmi: missing saved Device SDR for next record ID 2\n"),
        ([first, last], 1, "", "moonipmi: expected sdr reassemble-device-chain "
                               "--same-device-and-batch <file> [<file> ...]\n"),
    ):
        result = subprocess.run([*chain, *args], capture_output=True, text=True, timeout=10)
        if (result.returncode, result.stdout, result.stderr) != (code, output, error):
            raise SystemExit(str(result))


def check_saved_device_sdr_info(cli, fixtures, work):
    records = fixtures / "records.req"
    zero = fixtures / "two-zero-indicator.rsp"
    sensors = work / "sensors-default.req"
    sensors.write_bytes(bytes.fromhex("10 20"))
    explicit = work / "sensors-explicit.req"
    explicit.write_bytes(bytes.fromhex("10 20 00"))
    dynamic = work / "sensors-multiple-luns.rsp"
    dynamic.write_bytes(bytes.fromhex("14 20 00 03 8b 04 03 02 01"))
    for req, rsp, scope, count, mask, indicator in (
        (records, zero, "device SDR records", 2, "0x01", "0"),
        (records, fixtures / "two.rsp", "device SDR records", 2, "0x01", "not reported"),
        (sensors, zero, "sensors on LUN 0", 2, "0x01", "0"),
        (explicit, dynamic, "sensors on LUN 0", 3, "0x0b", "16909060"),
    ):
        expected = ("Saved Device SDR Info\n"
                    f"  Count scope: {scope}\n  Reported count: {count}\n"
                    f"  LUNs with sensors (mask): {mask}\n"
                    f"  Population change indicator (raw): {indicator}\n")
        result = subprocess.run([cli, "sdr", "decode-device-info", req, rsp],
                                capture_output=True, text=True, timeout=10)
        if (result.returncode, result.stdout, result.stderr) != (0, expected, ""):
            raise SystemExit(str(result))


def check_device_sdr_info_comparison(cli, fixtures, work):
    command = [str(cli), "sdr", "compare-device-info"]
    declared = "--same-device-and-lun"
    records = fixtures / "records.req"
    two, three = fixtures / "two.rsp", fixtures / "three.rsp"
    zero = fixtures / "two-zero-indicator.rsp"

    def save(name, hex_bytes):
        path = work / name
        path.write_bytes(bytes.fromhex(hex_bytes))
        return path

    sensors = save("implicit-sensors.req", "10 20")
    explicit = save("explicit-sensors.req", "10 20 00")
    empty = save("zero-count-zero-indicator.rsp", "14 20 00 00 81 00 00 00 00")
    high = save("two-high.rsp", "14 20 00 02 81 ff ff ff ff")
    high_after = save("three-high.rsp", "14 20 00 03 81 ff ff ff ff")
    failed = save("completion.rsp", "14 20 cb")
    absent = "not reported"
    for req1, rsp1, req2, rsp2, scope, a, b, old, new, verdict in (
        (records, zero, records, three, "device SDR records", 2, 3, 0, absent, "not comparable"),
        (records, three, records, zero, "device SDR records", 3, 2, absent, 0, "not comparable"),
        (records, two, records, three, "device SDR records", 2, 3, absent, absent, "not comparable"),
        (records, high, records, high_after, "device SDR records", 2, 3, 4294967295, 4294967295, "equal"),
        (records, high, records, zero, "device SDR records", 2, 2, 4294967295, 0, "different"),
        (sensors, empty, explicit, zero, "sensors on LUN 0", 0, 2, 0, 0, "equal"),
    ):
        result = subprocess.run([*command, declared, req1, rsp1, req2, rsp2],
                                capture_output=True, text=True, timeout=10)
        expected = ("Saved Device SDR Info (same device and LUN declared by caller)\n"
                    f"  Count scope: {scope}\n  Before count: {a}\n  After count: {b}\n"
                    f"  Before change indicator (raw): {old}\n  After change indicator (raw): {new}\n"
                    f"  Indicator comparison: {verdict}\n")
        if (result.returncode, result.stdout, result.stderr) != (0, expected, ""):
            raise SystemExit(str(result))
    for args, reason in (
        ([declared, records, two, sensors, two], "Device SDR Info reports use different count scopes"),
        ([records, two, records, three], "expected sdr compare-device-info --same-device-and-lun "
                                         "<before-request> <before-reply> <after-request> <after-reply>"),
        ([declared, records, two, records, failed], "Get Device SDR Info failed (completion code 203)"),
    ):
        result = subprocess.run([*command, *args], capture_output=True, text=True, timeout=10)
        if (result.returncode, result.stdout, result.stderr) != (1, "", f"moonipmi: {reason}\n"):
            raise SystemExit(str(result))


def check_device_sdr_count(cli, fixtures, work):
    command = [str(cli), "sdr", "compare-device-count"]
    scope = "--same-device-and-batch"
    request = fixtures / "records.req"
    two = fixtures / "two.rsp"
    chain = [fixtures / "first.mds1", fixtures / "last.mds1"]
    usage = "expected sdr compare-device-count --same-device-and-batch <info-request> <info-reply> <file> [<file> ...]"
    prefix = "Saved Device SDR counts (same device and batch declared by caller)\n"
    for reply, count, verdict in ((two, 2, "equal"), (fixtures / "three.rsp", 3, "different")):
        result = subprocess.run([*command, scope, request, reply, *chain], capture_output=True, text=True, timeout=10)
        expected = prefix + f"  Reported records: {count}\n  Saved chain records: 2\n  Count comparison: {verdict}\n"
        if (result.returncode, result.stdout, result.stderr) != (0, expected, ""):
            raise SystemExit(str(result))

    cases = [
        ([scope, request, two, chain[0]], "missing saved Device SDR for next record ID 2"),
        ([request, two, *chain], usage),
        (["--mixed-batch", request, two, *chain], usage),
    ]
    for name, data in (("default", "1020"), ("sensors", "102000")):
        sensor_request = work / (name + ".req")
        sensor_request.write_bytes(bytes.fromhex(data))
        cases.append(([scope, sensor_request, two, *chain], "Device SDR chain count comparison requires a device record count"))
    for args, reason in cases:
        result = subprocess.run([*command, *args], capture_output=True, text=True, timeout=10)
        if (result.returncode, result.stdout, result.stderr) != (1, "", f"moonipmi: {reason}\n"):
            raise SystemExit(str(result))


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

        locations = (
            (0x22, 0x00, 0, 10, "Recorded FRU ID  "),
            (0x22, 0x10, 0, 10, "Recorded FRU ID  "),
            (0x20, 0x00, 1, 10, "Recorded FRU ID  "),
            (0x20, 0x00, 0, 10, "Local FRU ID     "),
            (0x20, 0x00, 0, 11, "Local FRU ID     "),
        )
        scoped = [
            framed(0x400 + index, 0x11, bytes([
                address, id_, 0x80 | (lun << 3), channel, 0, 0x10, 0, 0x0A, 0x61, 0, 0xC5,
            ]) + b"PSU 1")
            for index, (address, channel, lun, id_, _) in enumerate(locations)
        ]
        scoped_file = make("FRU locator scopes.sdr", b"".join(scoped))
        scoped_summary = run(scoped_file)
        paragraphs = scoped_summary.stdout.strip().split("\n\n")
        require((scoped_summary.returncode, scoped_summary.stderr, len(paragraphs)) ==
                (0, "", len(locations)), scoped_summary)
        for index, (paragraph, (address, channel, lun, id_, label)) in enumerate(zip(paragraphs, locations)):
            require(f"SDR Record ID    : 0x{0x400 + index:04x}" in paragraph and
                    "Stored Name      : PSU 1" in paragraph and "FRU Entity       : 10.97" in paragraph and
                    f"FRU Access Address Byte: 0x{address:02x}" in paragraph and
                    f"FRU Channel      : {channel >> 4} (raw 0x{channel:02x})" in paragraph and
                    f"FRU Access LUN   : {lun}" in paragraph and f"{label}: 0x{id_:02x}" in paragraph,
                    scoped_summary)
        scoped_csv = run(scoped_file, "-c")
        require((scoped_csv.returncode, scoped_csv.stderr, scoped_csv.stdout.splitlines()) ==
                (0, "", [f"0x{0x400 + i:04x},0x11,{row[5:].hex()}" for i, row in enumerate(scoped)]) and
                scoped_file.read_bytes() == b"".join(scoped), scoped_csv)

        def packed_record(number, kind, code, payload):
            id_offset = {1: 42, 2: 26, 3: 11, 0x10: 10, 0x11: 10, 0x12: 10}[kind]
            return framed(number, kind, bytes(id_offset) + bytes([code]) + payload)

        packed_name = bytes.fromhex("29dca6")  # IPMI E7 Figure 43-1.
        packed_ids = (
            packed_record(0x500, 1, 0x84, packed_name),
            packed_record(0x501, 2, 0x84, packed_name + bytes(13)),
            packed_record(0x502, 3, 0x81, b"\xe9"),
            packed_record(0x503, 0x10, 0x82, bytes.fromhex("29fc")),
            packed_record(0x504, 0x11, 0x83, bytes.fromhex("29dcce")),
            packed_record(0x505, 0x12, 0x84, packed_name),
        )
        packed_file = make("packed six bit names.bin", b"".join(packed_ids))
        packed = run(packed_file)
        require((packed.returncode, packed.stderr) == (0, "") and
                [row for row in packed.stdout.splitlines() if row.startswith("Stored Name")] ==
                [f"Stored Name      : {name}" for name in ("IPMI", "IPMI", "I", "IP", "IPM", "IPMI")], packed)
        raw_packed = run(packed_file, "-c")
        require((raw_packed.returncode, raw_packed.stderr, raw_packed.stdout.splitlines()) ==
                (0, "", [f"0x{int.from_bytes(r[:2], 'little'):04x},0x{r[3]:02x},{r[5:].hex()}" for r in packed_ids]), raw_packed)
        opaque_names = (
            packed_record(0x510, 1, 0xa4, packed_name),
            packed_record(0x511, 2, 0x84, packed_name[:2]),
            packed_record(0x512, 0x11, 0x84, packed_name + bytes(13)),
            packed_record(0x513, 2, 0x84, packed_name + bytes(12) + b"\x01"),
            packed_record(0x514, 1, 0x44, packed_name),
        )
        unknown_packed = run(make("ambiguous six bit names.bin", b"".join(opaque_names)))
        require((unknown_packed.returncode, unknown_packed.stderr) == (0, "") and
                "Stored Name" not in unknown_packed.stdout and
                unknown_packed.stdout.count("Raw Payload") == len(opaque_names), unknown_packed)
        assert packed_file.read_bytes() == b"".join(packed_ids)

        first = bytearray(full[5:])
        first[15] = (first[15] & 0x3f) | 0x80
        first[18:31] = bytes.fromhex("70fed5efe5aabaa3009055fe01")
        second = bytearray(first)
        second[15] = (second[15] & 0x3f) | 0x40
        second[23], second[25], second[28] = 0xaf, 0x84, 0
        discrete = bytearray(first)
        discrete[15] |= 0xc0
        calibration = framed(0x98, 1, first) + compact + framed(0x99, 1, discrete) + opaque + framed(0x98, 1, second)
        calibration_path = make("recorded calibration.bin", calibration)
        cal = run(calibration_path, view="decode-calibration")
        expected_first = [
            "SDR record #1 (ID 0x0098) calibration fields (stored, not measured)",
            "  Analog Format        : two's complement",
            "  Linearization (raw)  : 0x70",
            "  Factors (stored)     : M -2, B -17, R exp -5, B exp -6",
            "  Tolerance (stored)   : 21 half-counts",
            "  Accuracy (stored)    : 677 × 10^2 hundredths of a percent",
            "  Direction (stored)   : output (raw 0x02)",
            "  Characteristics flags (raw): 0xa3",
            "  Nominal (raw)        : 0x00",
            "  Normal maximum (raw) : 0x90",
            "  Normal minimum (raw) : not specified",
            "  Sensor bounds (raw)  : min 0x01, max 0xfe",
            f"  Source Bytes         : {first[18:31].hex()}",
        ]
        expected_second = [
            "SDR record #5 (ID 0x0098) calibration fields (stored, not measured)",
            "  Analog Format        : one's complement",
            *expected_first[2:5],
            "  Accuracy (stored)    : 677 × 10^3 hundredths of a percent",
            "  Direction (stored)   : unrecognized (raw 0x03)",
            "  Characteristics flags (raw): 0x84",
            "  Nominal (raw)        : not specified",
            "  Normal maximum (raw) : not specified",
            "  Normal minimum (raw) : 0x00",
            expected_first[-2],
            f"  Source Bytes         : {second[18:31].hex()}",
        ]
        require((cal.returncode, cal.stderr, cal.stdout.splitlines()) == (0, "", expected_first + expected_second), cal)
        no_cal = run(make("no Full analog.bin", compact + framed(0x99, 1, discrete)), view="decode-calibration")
        require((no_cal.returncode, no_cal.stderr, no_cal.stdout) ==
                (0, "", "SDR capture: no Full analog sensor calibration records\n"), no_cal)
        short_cal = make("bad full record.bin", calibration + framed(0x100, 1, b""))
        for path, options, message in (
            (short_cal, (), "truncated Full/Compact Sensor SDR"),
            (calibration_path, ("-c",), "accepts no BMC or CSV options"),
            (calibration_path, ("-Hfixture.invalid",), "accepts no BMC or CSV options"),
        ):
            result = run(path, *options, view="decode-calibration")
            require(result.returncode == 1 and not result.stdout and message in result.stderr, result)
        assert calibration_path.read_bytes() == calibration

        def threshold_record(number, access, initialized, access_mask, event_type=1,
                             event_control=3, assertion=0xdfff, deassertion=0xafff):
            body = bytearray(full[5:])
            body[5] = 0x10 if initialized else 0x20
            body[6] = 0xf0 | access << 2 | event_control
            body[8] = event_type
            body[9:15] = struct.pack("<HHH", assertion, deassertion, access_mask)
            body[31:37] = bytes.fromhex("ef5044258000")
            return framed(number, 1, body)

        fixed_threshold = threshold_record(0x200, 3, False, 0xc0e1)
        initialize = threshold_record(0x201, 2, True, 0xe1c2)
        do_not_initialize = threshold_record(0x202, 2, False, 0xe1c2)
        read_only = threshold_record(0x203, 1, True, 0xffff)
        discrete_threshold_data = threshold_record(0x204, 3, False, 0xffff, event_type=0x6f)
        threshold_data = (compact + fixed_threshold + discrete_threshold_data + initialize +
                          do_not_initialize + read_only)
        threshold_file = make("recorded thresholds.bin", threshold_data)
        thresholds = run(threshold_file, view="threshold-metadata")
        all_rows = thresholds.stdout.splitlines()
        rows = [line.split("; event flags:", 1)[0] for line in all_rows if "Event control:" not in line]
        require((thresholds.returncode, thresholds.stderr, len(rows)) == (0, "", 40) and rows[:10] == [
            "SDR record #2 (ID 0x0200) threshold declarations (stored, not live)",
            "  Access: fixed, not readable by command (capabilities 0xff)",
            "  Initialization flags (raw): 0x20",
            "  Masks (raw): assertion 0xdfff, deassertion 0xafff, access 0xc0e1",
            "  Lower noncritical: compare-status field yes, readable no, settable no; fixed (raw 0x00)",
            "  Lower critical: compare-status field no, readable no, settable no; no applicable stored value (raw 0x80)",
            "  Lower nonrecoverable: compare-status field yes, readable no, settable no; no applicable stored value (raw 0x25)",
            "  Upper noncritical: compare-status field no, readable no, settable no; no applicable stored value (raw 0x44)",
            "  Upper critical: compare-status field yes, readable no, settable no; no applicable stored value (raw 0x50)",
            "  Upper nonrecoverable: compare-status field no, readable no, settable no; fixed (raw 0xef)",
        ] and rows[10] == "SDR record #4 (ID 0x0201) threshold declarations (stored, not live)" and
            rows[14:16] == [
                "  Lower noncritical: compare-status field yes, readable no, settable yes; initialization only (raw 0x00)",
                "  Lower critical: compare-status field no, readable yes, settable no; no applicable stored value (raw 0x80)",
            ] and rows[19].endswith("initialization only (raw 0xef)") and
            rows[24].endswith("settable yes; no applicable stored value (raw 0x00)") and
            rows[34].endswith("readable yes, settable no; no applicable stored value (raw 0x00)"), thresholds)
        require([row.strip() for row in all_rows if "Event control:" in row] ==
                ["Event control: no event messages (declared)"] * 4 and
                sum(row.endswith("event flags: assert low, assert high, deassert low, deassert high") for row in all_rows) == 24,
                thresholds)
        event_bytes = threshold_record(0x206, 2, False, 0, event_control=0, assertion=0xc081, deassertion=0xa014)
        events = run(make("separate declared event directions.bin", event_bytes), view="threshold-metadata")
        require((events.returncode, events.stderr) == (0, "") and "Event control: per event (declared)" in events.stdout and
                [row.split("; event flags: ", 1)[1] for row in events.stdout.splitlines() if "; event flags: " in row] ==
                ["assert low", "deassert low", "deassert low", "assert high", "none", "none"], events)
        no_threshold_data = run(make("no Full threshold.bin", compact + discrete_threshold_data), view="threshold-metadata")
        require((no_threshold_data.returncode, no_threshold_data.stderr, no_threshold_data.stdout) ==
                (0, "", "SDR capture: no Full threshold sensor records\n"), no_threshold_data)
        short_threshold = make("incomplete Full threshold.bin", threshold_data + framed(0x205, 1, b""))
        for path, options, message in (
            (short_threshold, (), "truncated Full/Compact Sensor SDR"),
            (threshold_file, ("-c",), "accepts no BMC or CSV options"),
            (threshold_file, ("-Hfixture.invalid",), "accepts no BMC or CSV options"),
        ):
            result = run(path, *options, view="threshold-metadata")
            require(result.returncode == 1 and not result.stdout and message in result.stderr, result)
        for args in ((), (str(threshold_file), "extra")):
            result = subprocess.run([str(cli), "sdr", "threshold-metadata", *args],
                                    capture_output=True, text=True, encoding="utf-8", timeout=10)
            require(result.returncode == 1 and not result.stdout and
                    "expected sdr threshold-metadata <file>" in result.stderr, result)
        assert threshold_file.read_bytes() == threshold_data

        def reading_record(number, is_compact=False, event_type=1, unit=1, linearization=0):
            body = bytearray((compact if is_compact else full)[5:])
            body[0:3] = bytes.fromhex("200034")
            body[8] = event_type
            body[15:18] = bytes([0, unit, 0])
            if is_compact:
                body[18] &= 0xf0
            else:
                body[18:25] = bytes([linearization, 2, 0, 1, 0, 0, 0])
            return framed(number, 2 if is_compact else 1, body)

        def run_reading(record, request, reply, *options, factors=(), view="decode-reading"):
            return subprocess.run([str(cli), *options, "sdr", view, str(record), str(request), str(reply),
                                   *(str(path) for path in factors)],
                                  env={"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC"},
                                  capture_output=True, text=True, encoding="utf-8", timeout=10)

        analog_bytes = reading_record(0x300)
        analog_input = make("saved analog sensor.bin", analog_bytes)
        compact_input = make("saved discrete sensor.bin", reading_record(0x301, is_compact=True, event_type=0x6f))
        unknown_event = make("opaque event type.bin", reading_record(0x302, is_compact=True, event_type=0x70))
        unknown_unit = make("opaque unit.bin", reading_record(0x303, unit=0xff))
        dynamic_input = make("dynamic factors requested.bin", reading_record(0x304, linearization=0x70))
        reading_request = make("saved logical request.bin", b"\x10\x2d\x34")
        cases = (
            ("analog", analog_input, "142d001440d500", (
                "matching fields, not current state or verified origin", "SDR record ID: 0x0300",
                "Sensor number: 0x34", "reading available yes, scanning enabled, event messages disabled",
                "degrees C (stored factors)", "threshold status bits 0x15", "Reply data (raw): 1440d500",
            )),
            ("unavailable", analog_input, "142d0014e0d5", (
                "reading available no, scanning enabled, event messages enabled",
                "Reading: unavailable", "Status : unavailable", "Reply data (raw): 14e0d5",
            )),
            ("scanning stopped", analog_input, "142d001480d5", (
                "reading available yes, scanning disabled, event messages enabled",
                "Reading: scanning disabled", "Status : scanning disabled",
            )),
            ("discrete low", compact_input, "142d00ff4005", (
                "not a supported analog reading", "discrete state bits 0x0005 (only low byte supplied)",
            )),
            ("discrete both", compact_input, "142d00ff4005d3", ("discrete state bits 0x5305", "ff4005d3")),
            ("missing status", compact_input, "142d00ff40", ("Status : not supplied", "Reply data (raw): ff40")),
            ("unknown event", unknown_event, "142d00ff4000", ("event/reading type not decoded", "ff4000")),
            ("unknown unit", unknown_unit, "142d001440d5", ("unrecognized unit (stored factors)", "threshold status bits 0x15")),
            ("dynamic factors", dynamic_input, "142d001440d5", ("Reading: not converted", "threshold status bits 0x15")),
        )
        for name, record, binary, expected in cases:
            reply = make(f"{name}.reply", bytes.fromhex(binary))
            result = run_reading(record, reading_request, reply)
            require((result.returncode, result.stderr) == (0, "") and
                    all(fragment in result.stdout for fragment in expected), result)
            if name == "analog":
                value = next(row for row in result.stdout.splitlines() if row.strip().startswith("Reading: "))
                require(float(value.split()[1]) == 41.0, result)
            assert reply.read_bytes().hex() == binary
        regular_reply = make("normal saved reply.bin", bytes.fromhex("142d001440d5"))
        # A packed ID leaves the saved sensor number and reading unchanged.
        for source, offset in ((analog_input, 47), (compact_input, 31)):
            original = source.read_bytes()
            expected = run_reading(source, reading_request, regular_reply)
            require((expected.returncode, expected.stderr) == (0, ""), expected)
            for code, raw in ((0x84, packed_name), (0x45, bytes.fromhex("210d03"))):
                data = write_id(original, int.from_bytes(original[:2], "little"), offset, code, raw)
                path = make(f"packed {offset} {code}.bin", data)
                result = run_reading(path, reading_request, regular_reply)
                require((result.returncode, result.stderr, result.stdout) == (0, "", expected.stdout) and
                        path.read_bytes() == data, result)
        bad_packed = make("extra packed byte.bin", write_id(analog_bytes, 0x300, 47, 0x84, packed_name + b"\0"))
        oversized_reply = make("saved oversized reply.bin", bytes.fromhex("142d001440d50000"))
        for record, query, response, flags, reason in (
            (bad_packed, reading_request, regular_reply, (), "invalid SDR sensor ID length"),
            (make("multiple SDRs.bin", analog_bytes * 2), reading_request, regular_reply, (), "SDR record length mismatch"),
            (analog_input, make("wrong number.req", bytes.fromhex("102d35")), regular_reply, (), "number does not match"),
            (analog_input, make("wrong command.req", bytes.fromhex("102c34")), regular_reply, (), "expected a saved direct LUN-0"),
            (analog_input, reading_request, make("wrong reply LUN.bin", bytes.fromhex("152d00")), (), "reply header does not match"),
            (analog_input, reading_request, make("saved completion error.bin", bytes.fromhex("142dc1")), (), "completion code 193"),
            (analog_input, reading_request, make("saved nonzero threshold padding.bin", bytes.fromhex("142d001440d501")), (), "nonzero discrete-only status byte"),
            (analog_input, reading_request, oversized_reply, (), "reply exceeds the 7-byte limit"),
            (analog_input, reading_request, regular_reply, ("-Hfixture.invalid",), "accepts no BMC or CSV options"),
            (analog_input, reading_request, regular_reply, ("-c",), "accepts no BMC or CSV options"),
        ):
            result = run_reading(record, query, response, *flags)
            require(result.returncode == 1 and not result.stdout and reason in result.stderr, result)
        assert analog_input.read_bytes() == analog_bytes and reading_request.read_bytes() == b"\x10\x2d\x34"

        factors_request = make("matching factors request.bin", bytes.fromhex("10233414"))
        factor_raw = "1423007f040002000000"
        factors_reply = make("saved factors reply.bin", bytes.fromhex(factor_raw))
        paired = run_reading(dynamic_input, reading_request, regular_reply, factors=(factors_request, factors_reply))
        require((paired.returncode, paired.stderr) == (0, "") and
                "degrees C (matching saved factors)" in paired.stdout and
                "Status : threshold status bits 0x15" in paired.stdout and
                "Factor data (raw): " + factor_raw[6:] in paired.stdout, paired)
        value = next(row for row in paired.stdout.splitlines() if row.strip().startswith("Reading: "))
        require(float(value.split()[1]) == 82.0, paired)
        for record, reply, factors, message in (
            (dynamic_input, regular_reply, (make("factors for another raw value.bin", bytes.fromhex("10233415")), factors_reply),
             "number or raw sample does not match"),
            (dynamic_input, regular_reply, (make("factors for another sensor.bin", bytes.fromhex("10233514")), factors_reply),
             "number or raw sample does not match"),
            (dynamic_input, regular_reply, (factors_request, make("factors rejected.bin", bytes.fromhex("1423c1"))),
             "Get Sensor Reading Factors failed (completion code 193)"),
            (analog_input, regular_reply, (factors_request, factors_reply), "require a standard 0x70"),
            (dynamic_input, make("unavailable dynamic reply.bin", bytes.fromhex("142d0014e0d5")),
             (factors_request, factors_reply), "no available scanned sample"),
            (dynamic_input, regular_reply, (factors_request,), "expected sdr decode-reading"),
        ):
            result = run_reading(record, reading_request, reply, factors=factors)
            require(result.returncode == 1 and not result.stdout and message in result.stderr, result)
        assert factors_request.read_bytes().hex() == "10233414" and factors_reply.read_bytes().hex() == factor_raw

        def sensor_threshold_record(number, capability, compact=False):
            row = bytearray(reading_record(number, is_compact=compact))
            row[11] = capability
            return bytes(row)

        fixed_declaration = make("fixed threshold declaration.bin", sensor_threshold_record(0x400, 0x0c))
        none_declaration = make("compact threshold declaration.bin", sensor_threshold_record(0x401, 0, True))
        threshold_query = make("Get Sensor Thresholds request.bin", bytes.fromhex("102734"))
        mixed_response = make("saved threshold report.bin", bytes.fromhex("142700c50010203040ff"))
        result = run_reading(fixed_declaration, threshold_query, mixed_response, view="decode-thresholds")
        require((result.returncode, result.stderr, result.stdout.splitlines()) == (0, "", [
            "Saved Get Sensor Thresholds (matching fields, not live settings or verified origin)",
            "  SDR record ID: 0x0400", "  Sensor number: 0x34",
            "  SDR declared access: fixed, not readable by command (raw 0x0c)",
            "  Reply readable mask (raw): 0xc5",
            "  Lower noncritical: 0x00 (reported)", "  Lower critical: not reported (raw 0x10)",
            "  Lower nonrecoverable: 0x20 (reported)", "  Upper noncritical: not reported (raw 0x30)",
            "  Upper critical: not reported (raw 0x40)", "  Upper nonrecoverable: not reported (raw 0xff)",
        ]), result)
        no_response_values = make("saved no readable values.bin", bytes.fromhex("142700c00010203040ff"))
        no_values = run_reading(none_declaration, threshold_query, no_response_values, view="decode-thresholds")
        require((no_values.returncode, no_values.stderr) == (0, "") and
                "SDR declared access: none (raw 0x00)" in no_values.stdout and
                no_values.stdout.count("not reported (raw") == 6, no_values)
        for query, response, options, expected in (
            (make("Get Sensor Thresholds selector mismatch.bin", bytes.fromhex("102735")), mixed_response, (), "number does not match"),
            (threshold_query, make("wrong threshold response header.bin", bytes.fromhex("142d00")), (), "reply header does not match"),
            (threshold_query, make("threshold rejected.bin", bytes.fromhex("1427c1")), (), "Get Sensor Thresholds failed (completion code 193)"),
            (threshold_query, make("short threshold settings.bin", bytes.fromhex("142700c5001020")), (), "payload must contain 7 bytes"),
            (threshold_query, mixed_response, ("-c",), "accepts no BMC or CSV options"),
        ):
            result = run_reading(fixed_declaration, query, response, *options, view="decode-thresholds")
            require(result.returncode == 1 and not result.stdout and expected in result.stderr, result)
        assert mixed_response.read_bytes().hex() == "142700c50010203040ff"

        status_query = make("saved event-status request.bin", bytes.fromhex("102b34"))
        auto_rearm = make("automatic rearm SDR.bin", sensor_threshold_record(0x402, 0x40))
        for source, reply, fragments in (
            (fixed_declaration, "142b00c700", (
                "manual re-arm (latched-status format)", "Reply flags (raw): 0xc7",
                "State: marked available in the saved reply", "Assertion bytes (raw): 0x00",
                "Deassertion bytes (raw): not reported",
            )),
            (auto_rearm, "142b00e901020300", (
                "automatic re-arm (present-status format)", "Reply flags (raw): 0xe9",
                "State: unavailable; masks not interpreted", "Assertion bytes (raw): 0x01 0x02",
                "Deassertion bytes (raw): 0x03 0x00",
            )),
            (auto_rearm, "142b0081000203", (
                "automatic re-arm (present-status format)", "Reply flags (raw): 0x81",
                "State: marked available with scanning disabled; masks kept raw",
                "Assertion bytes (raw): 0x00 0x02", "Deassertion bytes (raw): 0x03",
            )),
        ):
            raw_event_reply = make("saved event status reply.bin", bytes.fromhex(reply))
            parsed = run_reading(source, status_query, raw_event_reply, view="decode-event-status")
            require((parsed.returncode, parsed.stderr) == (0, "") and
                    "not a current condition or verified origin" in parsed.stdout and
                    all(fragment in parsed.stdout for fragment in fragments), parsed)
            assert raw_event_reply.read_bytes().hex() == reply
        for query, response, options, expected in (
            (make("event status mismatch.bin", bytes.fromhex("102b35")), bytes.fromhex("142b00c000"), (), "number does not match"),
            (status_query, bytes.fromhex("142900c000"), (), "reply header does not match"),
            (status_query, bytes.fromhex("142bc1"), (), "Get Sensor Event Status failed (completion code 193)"),
            (status_query, bytes.fromhex("142b00c0"), (), "payload must contain 2..5 bytes"),
            (status_query, bytes.fromhex("142b00c000"), ("-E",), "accepts no BMC or CSV options"),
        ):
            parsed = run_reading(auto_rearm, query, make("invalid status reply.bin", response), *options,
                                 view="decode-event-status")
            require(parsed.returncode == 1 and not parsed.stdout and expected in parsed.stderr, parsed)

        def pair(reservation, selector, offset, count, reply):
            return struct.pack("<HHBBH", reservation, selector, offset, count, len(reply)) + reply

        device_record = bytes.fromhex("791351c10412345678")
        leading = pair(0, 0x1379, 0, 3, b"\x00\x43\x21" + device_record[:3])
        middle = pair(0x8844, 0x1379, 3, 2, b"\x00\x43\x21" + device_record[3:5])
        tail = pair(0x8844, 0x1379, 5, 4, b"\x00\x43\x21" + device_record[5:])
        capture = b"MDS1" + leading + middle + tail
        fragments_path = make("Device SDR pairs.bin", capture)
        entire = b"MDS1" + pair(0, 0, 0, 255, b"\x00\xff\xff" + device_record)
        entire_path = make("Device SDR first.bin", entire)
        for path, next_id in ((fragments_path, "0x2143"), (entire_path, "end marker (0xffff)")):
            assembled = run(path, view="reassemble-device-record")
            require((assembled.returncode, assembled.stderr, assembled.stdout.splitlines()) == (0, "", [
                "Saved Device SDR (locally reassembled, source not verified)",
                "  Record ID       : 0x1379", f"  Next Record ID  : {next_id}",
                "  Record Type     : 0xc1", "  Raw Payload     : 12345678",
            ]), assembled)
        for data, message, options in (
            (b"MDS1" + leading + middle, "saved Device SDR capture is incomplete", ()),
            (b"MDS1" + leading + middle + pair(0x8844, 0x1379, 5, 4, b"\x00\x44\x21" + device_record[5:]),
             "saved Device SDR next-record ID changed", ()),
            (b"MDS1" + leading + middle + pair(0x8844, 0x1379, 6, 4, b"\x00\x43\x21" + device_record[5:]),
             "saved Device SDR fragment offset does not continue the record", ()),
            (b"MDS1" + leading + middle + pair(0, 0x1379, 5, 4, b"\x00\x43\x21" + device_record[5:]),
             "saved Device SDR continuation needs a nonzero reservation", ()),
            (b"MDS1" + leading + middle + pair(0x8844, 0x1379, 5, 4, b"\x80"),
             "saved Device SDR reports that the record changed", ()),
            (device_record, "expected a bounded MDS1 Device SDR capture", ()),
            (capture, "sdr reassemble-device-record accepts no BMC or CSV options", ("-E",)),
        ):
            result = run(make("bad Device SDR pairs.bin", data), *options, view="reassemble-device-record")
            require(result.returncode == 1 and not result.stdout and message in result.stderr, result)
        assert fragments_path.read_bytes() == capture and entire_path.read_bytes() == entire

        first = make("first locator.mds1", b"MDS1" + pair(0, 0, 0, 255, b"\x00\x02\x00" + locator))
        last = make("last sensor.mds1", b"MDS1" + pair(0, 2, 0, 255, b"\x00\xff\xff" + compact))
        check_device_sdr_chain(cli, first, last)
        check_device_sdr_count(cli, EXAMPLE.parent / "device_sdr_count", work)
        check_saved_device_sdr_info(cli, EXAMPLE.parent / "device_sdr_count", work)
        check_device_sdr_info_comparison(cli, EXAMPLE.parent / "device_sdr_count", work)
        bcd_record = EXAMPLE.parent / "sdr" / "bcd-plus-name.sdr"
        check_bcd_name(cli, bcd_record)
        bcd_sharing = run(bcd_record, view="compact-sharing")
        require((bcd_sharing.returncode, bcd_sharing.stderr) == (0, "") and
                "Share count (stored): 0\n" in bcd_sharing.stdout, bcd_sharing)
        check_compact_sharing(cli, EXAMPLE.parent / "sdr" / "shared-presence.sdr")
        check_repository_sdr_chain(cli, EXAMPLE.parent / "sdr_repository_chain", records, work)
        check_saved_sdr_allocation(cli, EXAMPLE.parent / "sdr_repository_chain")
        check_saved_repository_time(cli, EXAMPLE.parent / "sdr_repository_chain", work)
        check_saved_repository_info(cli, EXAMPLE.parent / "sdr_repository_chain", work)
        check_repository_sdr_count(cli, EXAMPLE.parent / "sdr_repository_chain", work)

        reported_next = b"\x00\x43\x21"
        repo_head = pair(0, 0, 0, 5, reported_next + device_record[:5])
        repo_head_reserved = pair(0x8844, 0, 0, 5, reported_next + device_record[:5])
        repo_tail = pair(0x8844, 0x1379, 5, 4, reported_next + device_record[5:])
        last_repo = pair(0, 0xffff, 0, 255, b"\x00\xff\xff" + device_record)
        for name, pairs, selector, next_id in (
            ("first", repo_head + repo_tail, "first (0x0000)", "0x2143"),
            ("first with same reservation", repo_head_reserved + repo_tail, "first (0x0000)", "0x2143"),
            ("last", last_repo, "last (0xffff)", "end marker (0xffff)"),
        ):
            captured_repo = b"MRS1" + pairs
            path = make(f"repository {name}.bin", captured_repo)
            repo = run(path, view="reassemble-repository-record")
            require((repo.returncode, repo.stderr, repo.stdout.splitlines()) == (0, "", [
                "Saved SDR repository record (locally reassembled, source not verified)",
                f"  Request Selector: {selector}", "  Record ID       : 0x1379",
                f"  Next Record ID  : {next_id}", "  Record Type     : 0xc1", "  Raw Payload     : 12345678",
            ]), repo)
            assert path.read_bytes() == captured_repo
        for raw_capture, reason, flags in (
            (b"MRS1" + pair(0, 0xffff, 0, 255, reported_next + device_record),
             "record selector does not match the header", ()),
            (b"MRS1" + repo_head + pair(0x8844, 0, 5, 4, reported_next + device_record[5:]),
             "continuation must select the concrete record ID", ()),
            (b"MRS1" + repo_head_reserved + pair(0x8845, 0x1379, 5, 4, reported_next + device_record[5:]),
             "continuation needs a consistent nonzero reservation", ()),
            (b"MRS1" + repo_head, "SDR repository capture is incomplete", ()),
            (b"MRS1" + repo_head + pair(0x8844, 0x1379, 5, 4, b"\xc5"),
             "saved Get SDR failed (completion code 197)", ()),
            (capture, "expected a bounded MRS1 SDR repository capture", ()),
            (b"MRS1" + last_repo, "accepts no BMC or CSV options", ("-c",)),
        ):
            result = run(make("bad saved central pairs.bin", raw_capture), *flags, view="reassemble-repository-record")
            require(result.returncode == 1 and not result.stdout and reason in result.stderr, result)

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
    print("Passed native SDR file checks without credentials, live sensor reads, or input changes.")


if __name__ == "__main__":
    main()
