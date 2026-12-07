"""Verify the normal native CLI can decode local SEL captures without a session."""

import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

EXAMPLE = Path(__file__).resolve().parents[1] / "examples/power_supply_replacement"


def check_saved_sel_chain(executable, fixtures, rows, work):
    command = [str(executable), "sel", "decode-entry-chain"]
    declared = "--same-log-and-batch"
    files = [fixtures / name for name in ("first.req", "first.rsp", "last.req", "last.rsp")]

    def check(argv, code, output=b"", error=b""):
        result = subprocess.run(argv, capture_output=True, timeout=10)
        if (result.returncode, result.stdout, result.stderr) != (code, output, error):
            raise SystemExit(str(result))
        return result.stdout

    listing = (b"Saved SEL chain (same log and batch declared by caller)\nSelector  Record ID  Next ID\n"
               b"0x0000    0x0021     0x0017\n0x0017    0x0017     0xffff\n")
    check([*command, declared, *files], 0, listing)
    dump = work / "ordered.sel"
    dump.write_bytes(check([*command, declared, "--raw", *files], 0, b"".join(rows)))
    csv = "".join(f"0x{int.from_bytes(row[:2], 'little'):04x},0x{row[2]:02x},{row.hex()}\n" for row in rows)
    check([str(executable), "-c", "sel", "readraw", dump], 0, csv.encode())

    last_only = work / "last-selector.req"
    last_only.write_bytes(bytes.fromhex("28 43 00 00 ff ff 00 ff"))
    check([str(executable), "sel", "decode-entry", last_only, files[-1], "raw"], 0, rows[-1])
    failed = work / "unavailable.rsp"
    failed.write_bytes(bytes.fromhex("2c 43 81"))
    usage = "expected sel decode-entry-chain --same-log-and-batch [--raw] <request> <reply> [<request> <reply> ...]"
    for args, reason in (
        ([declared, *files[:2]], "missing saved SEL entry for next ID 23"),
        ([declared, "--raw", *files[:2]], "missing saved SEL entry for next ID 23"),
        ([declared, last_only, files[-1]], "expected saved SEL selector 0, got 65535"),
        ([declared, *files[:2], last_only, files[-1]], "expected saved SEL selector 23, got 65535"),
        ([declared, *files, *files[-2:]], "extra saved SEL entry after the end marker"),
        ([declared, "--raw", *files[:-1], failed], "Get SEL Entry failed (completion code 129)"),
        ([declared, *files[:-1]], "expected 1..4096 saved SEL request/reply pairs"),
        (files, usage),
    ):
        check([*command, *args], 1, error=f"moonipmi: {reason}\n".encode())


def check_saved_sel_clock(cli, fixtures, work):
    def check(clock, offset, raw_clock, interpretation, declared):
        result = subprocess.run([cli, "sel", "decode-time", clock, offset],
                                capture_output=True, text=True, timeout=10, check=True)
        expected = ("Saved SEL clock and UTC offset\n"
                    f"Clock reading (raw): 0x{raw_clock:08x}\n"
                    f"Clock interpretation: {interpretation}\n"
                    f"Declared offset from UTC to SEL time: {declared}\n")
        if result.stdout != expected or result.stderr:
            raise SystemExit(f"Unexpected saved SEL clock summary: {result!r}")

    check(fixtures / "time.rsp", fixtures / "utc-offset.rsp", 1700000000,
          "1700000000 seconds since 1970-01-01 (SEL local time)", "-330 minutes (raw 0xfeb6)")
    clock, offset = work / "clock.rsp", work / "offset.rsp"
    for raw, minutes, interpretation, declared in (
        (0, 0, "0 seconds since SEL initialization", "0 minutes (raw 0x0000)"),
        (0x20000000, 330, "536870912 seconds since SEL initialization", "+330 minutes (raw 0x014a)"),
        (0x20000001, 0, "536870913 seconds since 1970-01-01 (SEL local time)", "0 minutes (raw 0x0000)"),
        (0xffffffff, 0x07ff, "invalid or unspecified (0xffffffff)", "unspecified (raw 0x07ff)"),
    ):
        clock.write_bytes(b"\x2c\x48\x00" + raw.to_bytes(4, "little"))
        offset.write_bytes(b"\x2c\x5c\x00" + minutes.to_bytes(2, "little"))
        check(clock, offset, raw, interpretation, declared)


def check_saved_sel_allocation(cli, fixtures):
    result = subprocess.run([cli, "sel", "decode-allocation", fixtures / "allocation.rsp"],
                            capture_output=True, text=True, timeout=10, check=True)
    expected = ("Saved Get SEL Allocation Info\n"
                "Possible allocation units: unspecified\n"
                "Allocation unit size (bytes): 16\n"
                "Free allocation units: 0\n"
                "Largest free block (units): 0\n"
                "Maximum record size (units): 1\n")
    if result.stdout != expected or result.stderr:
        raise SystemExit(f"Unexpected saved allocation summary: {result!r}")


def check_saved_sel_info(executable, fixtures, work):
    def summary(path, entries, overflow, space, addition, erase):
        result = subprocess.run([executable, "sel", "decode-info", path],
                                capture_output=True, text=True, timeout=10, check=True)
        expected = (f"Saved Get SEL Info\nReported entries: {entries}\nDevice overflow flag: {overflow}\n"
                    f"Reported free space: {space}\nMost recent addition: {addition}\nMost recent erase: {erase}\n")
        if (result.stdout, result.stderr) != (expected, ""):
            raise SystemExit(f"Unexpected saved SEL Info summary: {result!r}")

    summary(fixtures / "zero-overflow.rsp", 0, "set (events dropped for lack of space)", "at least 65535 bytes",
            "unavailable (0xffffffff, no entries ever added or retained time lost)", "invalid or unspecified (0xffffffff)")
    report = work / "ordinary-info.rsp"
    report.write_bytes(bytes.fromhex("2c 40 00 51 02 01 fe ff 00 f1 53 65 00 00 00 00 08"))
    summary(report, 258, "not set", "65534 bytes", "1700000000 seconds since 1970-01-01 (SEL local time)",
            "0 seconds since SEL initialization")
    full = work / "full-info.rsp"
    full.write_bytes(bytes.fromhex("2c 40 00 51 10 00 00 00 00 00 00 20 01 00 00 20 80"))
    summary(full, 16, "set (events dropped for lack of space)", "0 bytes", "536870912 seconds since SEL initialization",
            "536870913 seconds since 1970-01-01 (SEL local time)")


def check_saved_sel_count(executable, fixtures, work):
    command = [str(executable), "sel", "compare-entry-count"]
    scope = "--same-log-and-batch"
    chain = [fixtures / name for name in ("first.req", "first.rsp", "last.req", "last.rsp")]
    two, zero = fixtures / "info.rsp", fixtures / "zero-info.rsp"
    high = work / "many-entries.rsp"
    high.write_bytes(bytes.fromhex("2c 40 00 51 02 81 ff ff") + bytes(9))
    failed = work / "unavailable-info.rsp"
    failed.write_bytes(bytes.fromhex("2c 40 81"))
    header = "Saved SEL counts (same log and batch declared by caller)\n"

    def check(args, code, output="", error=""):
        result = subprocess.run([*command, *args], text=True, capture_output=True, timeout=10)
        if (result.returncode, result.stdout, result.stderr) != (code, output, error):
            raise SystemExit(str(result))

    for report, count, verdict in ((two, 2, "equal"), (high, 33026, "different"), (zero, 0, "different")):
        check([scope, report, *chain], 0, header + f"Reported entries: {count}\n"
              f"Saved chain entries: 2\nCount comparison: {verdict}\n")
    check([scope, zero], 0, header + "Reported entries: 0\nSaved entry chain: not supplied\n")

    usage = "expected sel compare-entry-count --same-log-and-batch <info-reply> [<request> <reply> ...]"
    for args, reason in (
        ([scope, two], "Get SEL Info reports 2 entries but no saved entry chain was supplied"),
        ([scope, zero, *chain[:2]], "missing saved SEL entry for next ID 23"),
        ([scope, two, *chain[:-1]], "expected 1..4096 saved SEL request/reply pairs"),
        ([scope, failed, *chain], "Get SEL Info failed (completion code 129)"),
        ([scope, fixtures.parent / "sdr_repository_chain/info.rsp", *chain], "expected a saved direct LUN-0 Get SEL Info reply"),
        ([two, *chain], usage),
        ([zero], usage),
    ):
        check(args, 1, error=f"moonipmi: {reason}\n")


def main():
    if len(sys.argv) != 2:
        raise SystemExit("Usage: python3 tools/sel_readraw_check.py <native-moonipmi-executable>")
    executable = Path(sys.argv[1]).resolve(strict=True)
    snapshots = json.loads((EXAMPLE / "saved_inventory_sel.json").read_text())
    event = bytes.fromhex(snapshots["original"][0])
    raw = b"\x21\x00" + event[2:]
    opaque = b"\x17\x00\xf0" + event[3:]
    generic = raw[:10] + b"\x08\x31\x8b\x86\x25\x09"
    reserved = generic[:13] + b"\x88" + generic[14:]
    supply = raw[:10] + b"\x08\x31\xef\xc6\x1b\xa5"
    qualified = supply[:13] + b"\x36\xff\x03"
    vendor = supply[:13] + b"\x26\xff\x03"
    threshold = raw[:10] + b"\x01\x31\x01\x59\xff\x00"
    no_reading_tag = threshold[:13] + b"\x19\xff\x00"
    context = generic[:13] + b"\x46\x20\xa5"
    no_context = generic[:13] + b"\x86\x20\xa5"
    no_severity = generic[:13] + b"\x46\xf2\xff"
    raw_rows = "0x0021,0x02," + raw.hex() + "\n0x0017,0xf0," + opaque.hex() + "\n"

    with tempfile.TemporaryDirectory(prefix="moonipmi-sel-readraw-") as tmp:
        tmp = Path(tmp)
        check_saved_sel_clock(executable, EXAMPLE.parent / "sel_entry_chain", tmp)
        check_saved_sel_allocation(executable, EXAMPLE.parent / "sel_entry_chain")
        check_saved_sel_info(executable, EXAMPLE.parent / "sel_entry_chain", tmp)
        check_saved_sel_count(executable, EXAMPLE.parent / "sel_entry_chain", tmp)
        check_saved_sel_chain(executable, EXAMPLE.parent / "sel_entry_chain",
                              [bytes.fromhex(row) for row in snapshots["empty-slot"]], tmp)

        def make(name, data):
            path = tmp / name
            path.write_bytes(data)
            return path

        def run(path, *options, as_json=False, with_source=False):
            if with_source:
                mode = ("--json-with-source",)
            else:
                mode = ("--json",) if as_json else ()
            return subprocess.run([str(executable), *options, "sel", "readraw", *mode, str(path)],
                                  env={"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC"},
                                  capture_output=True, text=True, timeout=10)

        def check(condition, result):
            if not condition:
                raise SystemExit(str(result))

        capture = make("some log.bin", raw + opaque)
        text = run(capture)
        check((text.returncode, text.stderr) == (0, "") and
              text.stdout.index("0x0021") < text.stdout.index("0x0017") and
              "Description      : Present" in text.stdout and opaque.hex() in text.stdout, text)
        csv = run(capture, "-c")
        check((csv.returncode, csv.stderr, csv.stdout) == (0, "", raw_rows), csv)
        structured = run(capture, as_json=True)
        check((structured.returncode, structured.stderr, structured.stdout.count("\n")) == (0, "", 1) and
              json.loads(structured.stdout) == {
                  "schema": "moonipmi.saved-sel/v1", "scope": "saved_inputs_origin_unverified", "record_count": 2,
                  "records": [
                      {"record_id": 33, "record_type": 2, "raw_hex": raw.hex(), "kind": "standard_system_event",
                       "timestamp": {"raw": 1700000000, "kind": "unix_seconds"},
                       "event": {"generator_id": 32, "revision": 4, "sensor_type": 37, "sensor_number": 49,
                                 "event_type": 111, "direction": "asserted", "event_data_hex": "000000",
                                 "description": "Present"}},
                      {"record_id": 23, "record_type": 240, "raw_hex": opaque.hex(), "kind": "oem_untimed",
                       "timestamp": None, "event": None},
                  ],
              }, structured)
        def saved_entry(query, reply, *options):
            query_path = make("selected Get SEL Entry request.bin", query)
            reply_path = make("selected Get SEL Entry reply.bin", reply)
            result = subprocess.run([str(executable), *options, "sel", "decode-entry", str(query_path), str(reply_path)],
                                    env={"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC"},
                                    capture_output=True, text=True, timeout=10)
            assert query_path.read_bytes() == query and reply_path.read_bytes() == reply
            return result

        first_request = bytes.fromhex("28430000000000ff")
        concrete_request = bytes.fromhex("28430000210000ff")
        last_request = bytes.fromhex("28430000ffff00ff")
        ready = bytes.fromhex("2c4300")
        for query, record, next_id, selector, printed_next in (
            (first_request, raw, b"\x17\x00", "first (0x0000)", "0x0017"),
            (concrete_request, raw, b"\xff\xff", "0x0021", "end marker (0xffff)"),
            (last_request, opaque, b"\xff\xff", "last (0xffff)", "end marker (0xffff)"),
        ):
            entry = saved_entry(query, ready + next_id + record)
            check((entry.returncode, entry.stderr) == (0, "") and entry.stdout.startswith(
                "Saved Get SEL Entry (matching fields, not verified origin)\n" +
                f"Request Selector : {selector}\nReported Next ID : {printed_next}\n") and
                record.hex() in entry.stdout and "Asset" not in entry.stdout and
                ("Description      : Present" in entry.stdout if record == raw else "Timestamp      : not stored" in entry.stdout),
                entry)
        actual_reply = ready + b"\xff\xff" + raw
        for query, answer, options, expected in (
            (bytes.fromhex("28430100210000ff"), actual_reply, (), "expected a saved direct LUN-0 whole Get SEL Entry request"),
            (bytes.fromhex("28430000220000ff"), actual_reply, (), "record selector does not match"),
            (concrete_request, ready + b"\x21\x00" + raw, (), "invalid next record ID"),
            (concrete_request, b"\x2d\x43\x00", (), "reply header does not match"),
            (concrete_request, b"\x2c\x43\x81", (), "Get SEL Entry failed (completion code 129)"),
            (concrete_request, actual_reply[:-1], (), "one complete 16-byte record"),
            (concrete_request, actual_reply, ("-c",), "accepts no BMC or CSV options"),
            (concrete_request, actual_reply, ("-H", "fixture.invalid"), "accepts no BMC or CSV options"),
        ):
            result = saved_entry(query, answer, *options)
            check(result.returncode == 1 and not result.stdout and expected in result.stderr, result)
        repeated = run(make("repeats.bin", raw + opaque + raw), "-c")
        check((repeated.returncode, repeated.stderr, repeated.stdout) ==
              (0, "", raw_rows + raw_rows.splitlines()[0] + "\n"), repeated)
        generic_read = run(make("generic-and-unknown.bin", generic + reserved))
        check((generic_read.returncode, generic_read.stderr) == (0, "") and
              generic_read.stdout.count("Description      : Redundancy: degraded from fully redundant") == 1 and
              generic_read.stdout.count("Event Direction  : Deasserted") == 2 and
              generic.hex() in generic_read.stdout and reserved.hex() in generic_read.stdout, generic_read)
        supply_details = run(make("power-supply.bin", supply))
        check((supply_details.returncode, supply_details.stderr) == (0, "") and
              "Description      : PSU configuration error" in supply_details.stdout and
              "Event Data       : c61ba5" in supply_details.stdout and
              "Event Direction  : Deasserted" in supply_details.stdout and
              "Asset" not in supply_details.stdout, supply_details)
        qualification = run(make("qualified-and-oem.bin", qualified + vendor))
        check((qualification.returncode, qualification.stderr) == (0, "") and
              qualification.stdout.count("Event Qualifier  : Supply wattage rating mismatch") == 1 and
              qualification.stdout.count("Description      : PSU configuration error") == 2 and
              qualified.hex() in qualification.stdout and vendor.hex() in qualification.stdout, qualification)
        zero_threshold = "Trigger Threshold Raw : 0x00"
        threshold_cases = (
            (threshold, True, ["Trigger Reading Raw   : 0xff", zero_threshold]),
            (no_reading_tag, True, [zero_threshold]),
            (threshold[:13] + b"\x49\x00\xff", True, ["Trigger Reading Raw   : 0x00"]),
            (threshold[:13] + b"\x09\xff\xff", True, []),
            (threshold[:13] + b"\x19\x00\x00", True, []),
            (threshold[:13] + b"\x99\xa5\x00", True, []),
            (threshold[:13] + b"\x1c\xff\x00", False, []),
            (opaque, False, []),
        )
        threshold_details = run(make("threshold-samples.bin", b"".join(row for row, _, _ in threshold_cases)))
        blocks = threshold_details.stdout.strip().split("\n\n")
        check((threshold_details.returncode, threshold_details.stderr, len(blocks)) == (0, "", len(threshold_cases)),
              threshold_details)
        for block, (row, known, fields) in zip(blocks, threshold_cases):
            lines = block.splitlines()
            check("Raw Record       : " + row.hex() in lines and
                  ("Description      : Upper Critical going high" in lines) == known and
                  [line for line in lines if line.startswith("Trigger ")] == fields,
                  threshold_details)
        contextual_details = run(make("generic-context.bin", context + no_context + no_severity))
        check((contextual_details.returncode, contextual_details.stderr) == (0, "") and
              contextual_details.stdout.count("Previous State   : Redundancy: full") == 1 and
              contextual_details.stdout.count("Previous State   : Redundancy: partial") == 1 and
              [line for line in contextual_details.stdout.splitlines() if line.startswith("Event Severity")] ==
              ["Event Severity   : Severity: rose to critical"] and
              all(row.hex() in contextual_details.stdout for row in (context, no_context, no_severity)),
              contextual_details)
        stamps = (0, 0x1fffffff, 0x20000000, 0xffffffff)
        records = [raw[:3] + stamp.to_bytes(4, "little") + raw[7:] for stamp in stamps]
        capture_times = run(make("time-classes.bin", b"".join(records)))
        expected = []
        for stamp, kind in zip(stamps, ("relative (no calendar time)", "relative (no calendar time)",
                                       "Unix seconds", "unspecified")):
            expected += [f"Timestamp (raw)  : {stamp}", f"Timestamp class  : {kind}"]
        shown = [line for line in capture_times.stdout.splitlines() if line.startswith("Timestamp ")]
        check((capture_times.returncode, capture_times.stderr, shown) == (0, "", expected), capture_times)
        timestamped = bytes.fromhex("0100c0000000203412a500102030feff")
        unspecified = bytes.fromhex("0200dfffffffff000000000010203040")
        untimed = bytes.fromhex("0300e0000000203412a500102030feff")
        untimed_last = bytes.fromhex("0400ffffffffff3412a500102030feff")
        wrapped = (timestamped, unspecified, untimed, untimed_last)
        oem_capture = make("stored-oem.bin", b"".join(wrapped))
        oem_text = run(oem_capture)
        expected_oem = [
            "OEM Timestamp (raw) : 536870912",
            "OEM Timestamp class : Unix seconds",
            "OEM Manufacturer field (raw): 0xa51234",
            "OEM Payload (raw): 00102030feff",
            "OEM Timestamp (raw) : 4294967295",
            "OEM Timestamp class : unspecified",
            "OEM Manufacturer field (raw): 0x000000",
            "OEM Payload (raw): 000010203040",
            "OEM Timestamp      : not stored by this format",
            "OEM Payload (raw): " + untimed[3:].hex(),
            "OEM Timestamp      : not stored by this format",
            "OEM Payload (raw): " + untimed_last[3:].hex(),
        ]
        check((oem_text.returncode, oem_text.stderr) == (0, "") and
              [line for line in oem_text.stdout.splitlines() if line.startswith("OEM ")] == expected_oem,
              oem_text)
        oem_csv = run(oem_capture, "-c")
        check((oem_csv.returncode, oem_csv.stderr, oem_csv.stdout) ==
              (0, "", "".join(f"0x{i:04x},0x{row[2]:02x},{row.hex()}\n" for i, row in enumerate(wrapped, 1))),
              oem_csv)
        unknown_type = timestamped[:2] + b"\xbf" + timestamped[3:]
        unknown = run(make("not-oem.bin", unknown_type))
        check((unknown.returncode, unknown.stderr) == (0, "") and
              unknown_type.hex() in unknown.stdout and "OEM " not in unknown.stdout, unknown)
        memory_error = raw[:10] + b"\x0c\x36\x6f\xc0\x12\x34"
        memory_temp = raw[:10] + b"\x0c\x36\xef\xca\xff\x00"
        memory_reserved = raw[:10] + b"\x0c\x36\x6f\xcb\x12\x34"
        memory_spare = [raw[:10] + b"\x0c\x36\x6f" + data for data in (
            b"\x38\x11\x2a", b"\xf8\x99\xff", b"\x28\x11\x2b", b"\x30\x11\x2c",
        )]
        memory_result = run(make("memory-state.bin", memory_error + memory_temp + memory_reserved +
                                 b"".join(memory_spare)))
        check((memory_result.returncode, memory_result.stderr) == (0, "") and
              [line for line in memory_result.stdout.splitlines() if line.startswith("Description")] ==
              ["Description      : Correctable memory error (ECC or other)",
               "Description      : Memory critical overtemperature", "Description      : Spare memory",
               "Description      : Spare memory", "Description      : Spare memory",
               "Description      : Correctable memory error (ECC or other)"] and
              [line for line in memory_result.stdout.splitlines() if line.startswith("Memory Module Code")] ==
              ["Memory Module Code: 0x2a (reported, relative to sensor entity)",
               "Memory Module Code: 0xff (reported, relative to sensor entity)"] and
              "Event Direction  : Deasserted" in memory_result.stdout and
              "Event Data       : c01234" in memory_result.stdout and
              memory_reserved.hex() in memory_result.stdout and
              all(row.hex() in memory_result.stdout for row in memory_spare) and
              "DIMM" not in memory_result.stdout, memory_result)
        unit_off = raw[:10] + b"\x09\x36\x6f\xc0\x12\x34"
        unit_reserved = raw[:10] + b"\x09\x36\x6f\xc8\x12\x34"
        psu_present = raw[:10] + b"\x08\x36\x6f\xc0\x12\x34"
        power_result = run(make("power-unit-and-supply.bin", unit_off + unit_reserved + psu_present))
        check((power_result.returncode, power_result.stderr) == (0, "") and
              [line for line in power_result.stdout.splitlines() if line.startswith("Description")] ==
              ["Description      : Power unit powered off or down",
               "Description      : PSU presence detected"] and
              unit_reserved.hex() in power_result.stdout and "Event Data       : c81234" in power_result.stdout,
              power_result)
        drive_present = raw[:10] + b"\x0d\x36\x6f\xc0\x12\x34"
        drive_rebuild = raw[:10] + b"\x0d\x36\xef\xc8\x37\x38"
        drive_reserved = raw[:10] + b"\x0d\x36\x6f\xc9\x12\x34"
        drive_result = run(make("drive-slot-state.bin", drive_present + drive_rebuild + drive_reserved))
        check((drive_result.returncode, drive_result.stderr) == (0, "") and
              [line for line in drive_result.stdout.splitlines() if line.startswith("Description")] ==
              ["Description      : Drive Present", "Description      : Rebuild Aborted"] and
              "Event Direction  : Deasserted" in drive_result.stdout and
              drive_reserved.hex() in drive_result.stdout and "Event Data       : c83738" in drive_result.stdout,
              drive_result)
        processor_thermal = raw[:10] + b"\x07\x36\x6f\xc1\x11\x22"
        processor_correctable = raw[:10] + b"\x07\x36\xef\xcc\x17\x81"
        processor_reserved = raw[:10] + b"\x07\x36\x6f\xcd\x11\x22"
        processor_result = run(make("processor-state.bin", processor_thermal + processor_correctable + processor_reserved))
        check((processor_result.returncode, processor_result.stderr) == (0, "") and
              [line for line in processor_result.stdout.splitlines() if line.startswith("Description")] ==
              ["Description      : Thermal Trip", "Description      : Correctable machine check error"] and
              "Event Direction  : Deasserted" in processor_result.stdout and
              processor_reserved.hex() in processor_result.stdout and "Event Data       : cc1781" in processor_result.stdout,
              processor_result)
        firmware = raw[:10] + b"\x0f\x36\x6f"
        reports = [firmware + data for data in (
            b"\xc0\x0b\x23", b"\xc1\x19\x23", b"\xc2\x14\x23",
            b"\x82\x14\x23", b"\xc2\x15\x23", b"\x02\x14\x23", b"\xc5\x14\x23",
        )]
        firmware_result = run(make("firmware-events.bin", b"".join(reports)))
        check((firmware_result.returncode, firmware_result.stderr) == (0, "") and
              [line for line in firmware_result.stdout.splitlines() if line.startswith("Firmware Detail")] ==
              ["Firmware Detail  : Firmware reported BIOS ROM corruption",
               "Firmware Detail  : Initializing the primary CPU",
               "Firmware Detail  : Initializing the system board"] and
              firmware_result.stdout.count("Description      : Firmware progress") == 4 and
              all(report.hex() in firmware_result.stdout for report in reports),
              firmware_result)
        log_sensor = raw[:10] + b"\x10\x36\x6f"
        log_records = [log_sensor + fields for fields in (
            b"\x02\x12\x34", b"\x34\x12\x64", b"\x35\x12\x4b",
            b"\x35\x12\x00", b"\x35\x12\x64", b"\x25\x12\x5f",
            b"\x05\x12\x64", b"\x35\x12\x65",
            b"\x06\xab\x34", b"\xc6\x12\xab", b"\xf6\x20\x00", b"\xf6\x04\x80",
            b"\xf6\x04\x81", b"\xe6\x04\x80", b"\x86\x04\x80", b"\x36\x04\x80",
        )]
        logging = run(make("logged-fill-status.bin", b"".join(log_records)))
        check((logging.returncode, logging.stderr) == (0, "") and
              [line for line in logging.stdout.splitlines() if line.startswith("Logged SEL fill")] ==
              ["Logged SEL fill  : 75%", "Logged SEL fill  : 0%", "Logged SEL fill  : 100%"] and
              [line for line in logging.stdout.splitlines() if line.startswith("MCE Scope")] ==
              ["MCE Scope (reported): all processor sensors (no processor field)",
               "MCE Scope (reported): processor entity instance 0x12",
               "MCE Scope (reported): processor entity instance 0x20",
               "MCE Scope (reported): vendor processor number 0x04",
               "MCE Scope (reported): raw processor code 0x04, qualifier 0x81 (uninterpreted)",
               "MCE Scope (reported): raw processor code 0x04, qualifier 0x80 (uninterpreted)"] and
              "Description      : Event log reset or cleared" in logging.stdout and
              "Description      : Event log full" in logging.stdout and
              logging.stdout.count("Description      : Event log almost full") == 6 and
              logging.stdout.count("Description      : Correctable machine-check logging disabled") == 8 and
              all(row.hex() in logging.stdout for row in log_records), logging)
        boot_records = [raw[:10] + body for body in (
            b"\x1d\x36\x6f\xf7\x14\x05", b"\x1e\x36\xef\xc4\x28\x91",
            b"\x1f\x36\x6f\xc8\x28\x91", b"\x1d\x36\x6f\xf8\x14\x05",
            b"\x1d\x36\xef\xc7\x04\xaa", b"\x1d\x36\x6f\x37\xff\x21",
            b"\x1d\x36\x6f\x87\x04\x05", b"\x1d\x36\x6f\xf6\x04\x05",
            b"\x20\x36\x6f\x02\x28\x91", b"\x20\x36\xef\x03\x28\x91",
            b"\x20\x36\x6f\x05\x28\x91", b"\x20\x36\x6f\x06\x28\x91",
        )]
        boot = run(make("boot-lifecycle.bin", b"".join(boot_records)))
        check((boot.returncode, boot.stderr) == (0, "") and
              [line for line in boot.stdout.splitlines() if line.startswith("Description")] ==
              ["Description      : System restart reported",
               "Description      : Boot-source selection timed out",
               "Description      : Base OS or hypervisor installation completed",
               "Description      : System restart reported", "Description      : System restart reported",
               "Description      : System restart reported",
               "Description      : Warm reset initiated by OS or runtime software",
               "Description      : Graceful OS stop; system stayed powered",
               "Description      : Graceful shutdown by the OS",
               "Description      : Local agent did not complete the graceful shutdown request"] and
              "Event Data       : f71405" in boot.stdout and
              [line for line in boot.stdout.splitlines() if line.startswith("Restart Cause Code")] ==
              ["Restart Cause Code: unrecognized (raw 0x14)", "Restart Cause Code: watchdog expired (raw 0x04)"] and
              [line for line in boot.stdout.splitlines() if line.startswith("Restart Channel Raw")] ==
              ["Restart Channel Raw: 0x05 (reported)", "Restart Channel Raw: 0x21 (reported)"] and
              all(row.hex() in boot.stdout for row in boot_records),
              boot)
        connector = raw[:10] + b"\x21\x36\x6f"
        connector_reports = [connector + payload for payload in (
            b"\xf2\x09\x07", b"\xc1\x89\x00", b"\x37\x09\xff",
            b"\xa5\x09\x06", b"\xfa\x09\x06",
        )]
        slots = run(make("slot-connector-history.bin", b"".join(connector_reports)))
        check((slots.returncode, slots.stderr) == (0, "") and
              [line for line in slots.stdout.splitlines() if line.startswith(("Slot Type", "Slot Number"))] ==
              ["Slot Type        : PCI Express (0x09)", "Slot Number      : 7",
               "Slot Type        : unrecognized (0x89)", "Slot Number      : 255"] and
              [line for line in slots.stdout.splitlines() if line.startswith("Description")] ==
              ["Description      : Device installed or attached to slot",
               "Description      : Slot identify indication reported",
               "Description      : Slot interlock asserted", "Description      : Slot power off reported"] and
              all(row.hex() in slots.stdout for row in connector_reports), slots)
        acpi_records = [raw[:10] + b"\x22\x36\x6f" + bytes([offset, 0x29, 0x31])
                        for offset in (5, 6, 7, 0x0d, 0x0e, 0x0f)]
        acpi = run(make("system-acpi-history.bin", b"".join(acpi_records)))
        check((acpi.returncode, acpi.stderr) == (0, "") and
              [line for line in acpi.stdout.splitlines() if line.startswith("Description")] ==
              ["Description      : System ACPI S5/G2 soft-off",
               "Description      : System ACPI S4/S5 soft-off; exact state unspecified",
               "Description      : System ACPI G3 mechanical off",
               "Description      : System ACPI state reported as unknown"] and
              all(row.hex() in acpi.stdout for row in acpi_records), acpi)
        watchdog_prefix = raw[:10] + b"\x23\x36\x6f"
        reports = [watchdog_prefix + body for body in (
            b"\xc8\x23\x12", b"\xc1\xa4\x12", b"\xc0\xff\x12",
            b"\x88\x23\x12", b"\xc4\x23\x12",
        )]
        watchdog = run(make("watchdog-2-history.bin", b"".join(reports)))
        check((watchdog.returncode, watchdog.stderr) == (0, "") and
              [line for line in watchdog.stdout.splitlines() if line.startswith("Watchdog ")] ==
              ["Watchdog Interrupt: NMI (0x2)", "Watchdog Timer Use: loading the OS (0x3)",
               "Watchdog Interrupt: unrecognized (0xa)", "Watchdog Timer Use: system-management software or OS (0x4)",
               "Watchdog Interrupt: unspecified (0xf)", "Watchdog Timer Use: unspecified (0xf)"] and
              watchdog.stdout.count("Description      : Watchdog timer interrupt reported") == 2 and
              "Description      : Watchdog hard reset reported" in watchdog.stdout and
              all(row.hex() in watchdog.stdout for row in reports), watchdog)
        health_prefix = raw[:10] + b"\x28\x36\x6f"
        health_reports = [health_prefix + payload for payload in (
            b"\x02\xff\xff", b"\x03\xff\xff", b"\xc0\x45\xff", b"\xc4\x46\xff",
            b"\x84\x47\xff", b"\xf5\x98\xfe", b"\xf5\x00\xa4", b"\xf5\x1d\xa6",
            b"\xf5\x20\xa4", b"\xf5\x00\xa5", b"\xf5\x99\x65", b"\xf5\x98\xff", b"\xc6\x41\xff",
        )]
        health = run(make("management-health-history.bin", b"".join(health_reports)))
        check((health.returncode, health.stderr) == (0, "") and
              [line for line in health.stdout.splitlines() if line.startswith(("Affected Sensor", "Reported FRU"))] ==
              ["Affected Sensor   : 0x45 (reported)", "Affected Sensor   : 0x46 (reported)",
               "Reported FRU ID   : 0xfe (LUN 3, event controller only)",
               "Reported FRU Address: 0x52 (7-bit, LUN 0, private bus field 0)",
               "Reported FRU Address: 0x53 (7-bit, LUN 3, private bus field 5)"] and
              "Description      : Management controller intentionally offline" in health.stdout and
              "Description      : Management controller unavailable due to an error" in health.stdout and
              health.stdout.count("Description      : FRU failure reported") == 7 and
              all(row.hex() in health.stdout for row in health_reports), health)
        sources = (
            (0x1222, 4, "IPMB address 0x11 (7-bit), channel 1, LUN 2", True),
            (0x0023, 4, "System software ID 0x11, channel 0", False),
            (0x1422, 4, None, False),
            (0x0020, 3, None, False),
            (0x0123, 4, None, False),
            (0x0020, 4, "IPMB address 0x10 (7-bit), channel 0, LUN 0", True),
        )
        source_rows = [
            (33 + i).to_bytes(2, "little") + raw[2:7] + generator.to_bytes(2, "little") +
            bytes([revision]) + b"\x28\x31\x6f\xf5\x88\x0a"
            for i, (generator, revision, _, _) in enumerate(sources)
        ]
        source_capture = make("mixed SEL generator sources.bin", b"".join(source_rows))
        source_details = run(source_capture)
        details = source_details.stdout.strip().split("\n\n")
        check((source_details.returncode, source_details.stderr, len(details)) == (0, "", len(sources)),
              source_details)
        for paragraph, row, (generator, _, source, fru) in zip(details, source_rows, sources):
            check(f"Generator ID     : 0x{generator:04x}" in paragraph and row.hex() in paragraph and
                  ("Generator Source" in paragraph) == (source is not None) and
                  (source is None or f"Generator Source : {source}" in paragraph) and
                  ("Reported FRU ID   : 0x0a (LUN 1, event controller only)" in paragraph) == fru,
                  source_details)
        source_csv = run(source_capture, "-c")
        check((source_csv.returncode, source_csv.stderr, source_csv.stdout) ==
              (0, "", "".join(f"0x{33+i:04x},0x02,{row.hex()}\n" for i, row in enumerate(source_rows))),
              source_csv)
        source_json = run(source_capture, as_json=True)
        projected = json.loads(source_json.stdout)["records"]
        check((source_json.returncode, source_json.stderr) == (0, "") and
              [item["raw_hex"] for item in projected] == [row.hex() for row in source_rows] and
              [item["event"]["generator_id"] for item in projected] == [case[0] for case in sources] and
              source_capture.read_bytes() == b"".join(source_rows), source_json)
        source_and_oem = make("generator sources with OEM event.sel", b"".join(source_rows) + opaque)
        source_view = run(source_and_oem, with_source=True)
        expected_source = json.loads(source_json.stdout)
        expected_source["schema"] = "moonipmi.saved-sel-source/v1"
        expected_source["record_count"] += 1
        for row, generator in zip(expected_source["records"], (
            {"kind": "ipmb", "address_7bit": 0x11, "channel": 1, "lun": 2},
            {"kind": "system_software", "software_id": 0x11, "channel": 0},
            None, None, None,
            {"kind": "ipmb", "address_7bit": 0x10, "channel": 0, "lun": 0},
        )):
            row["event"]["generator_source"] = generator
        expected_source["records"].append(json.loads(structured.stdout)["records"][1])
        check((source_view.returncode, source_view.stderr) == (0, "") and
              json.loads(source_view.stdout) == expected_source and
              source_and_oem.read_bytes() == b"".join(source_rows) + opaque, source_view)
        empty_source = run(make("empty source archive.sel", b""), with_source=True)
        check((empty_source.returncode, empty_source.stderr) == (0, "") and
              json.loads(empty_source.stdout) == {
                  "schema": "moonipmi.saved-sel-source/v1", "scope": "saved_inputs_origin_unverified",
                  "record_count": 0, "records": [],
              }, empty_source)
        for path, options, expected in (
            (source_capture, ("-c",), "sel readraw --json-with-source cannot be combined with -c"),
            (source_capture, ("-E",), "no BMC options"),
            (make("incomplete generator source.sel", raw[:-1]), (), "incomplete 16-byte record"),
        ):
            rejected_source = run(path, *options, with_source=True)
            check(rejected_source.returncode == 1 and not rejected_source.stdout and
                  expected in rejected_source.stderr, rejected_source)
        system_reports = [raw[:3] + stamp.to_bytes(4, "little") + raw[7:10] + b"\x12\x36\x6f" + payload
                          for stamp, payload in (
                              (40, b"\xc5\x00\xff"), (5, b"\xc5\x80\xff"),
                              (50, b"\xc5\x81\xff"), (42, b"\xc5\x91\xff"),
                              (60, b"\x85\x01\xff"), (17, b"\xc4\x0c\xff"),
                              (70, b"\xc3\x20\xff"), (71, b"\xc3\x41\xff"),
                              (72, b"\xc3\xb9\xff"), (73, b"\x83\x41\xff"),
                              (75, b"\xc4\x40\xff"), (76, b"\xc4\x21\xff"),
                              (77, b"\x84\x3f\xff"),
                          )]
        system = run(make("system-event-history.bin", b"".join(system_reports)))
        check((system.returncode, system.stderr) == (0, "") and
              [line for line in system.stdout.splitlines() if line.startswith("Clock Marker")] ==
              ["Clock Marker      : SEL, first of pair (reported)",
               "Clock Marker      : SEL, second of pair (reported)",
               "Clock Marker      : SDR repository, second of pair (reported)"] and
              [line for line in system.stdout.splitlines() if line.startswith("Timestamp (raw)")] ==
              [f"Timestamp (raw)  : {stamp}" for stamp in (40, 5, 50, 42, 60, 17, 70, 71, 72, 73, 75, 76, 77)] and
              [line for line in system.stdout.splitlines() if line.startswith(("Auxiliary Log Code", "Auxiliary Action"))] ==
              ["Auxiliary Log Code: MCA (0x0)", "Auxiliary Action  : entry added alongside SEL entries (reported) (0x2)",
               "Auxiliary Log Code: OEM 1 (0x1)", "Auxiliary Action  : log disabled (0x4)",
               "Auxiliary Log Code: unrecognized (0x9)", "Auxiliary Action  : unrecognized (0xb)"] and
              [line for line in system.stdout.splitlines() if line.startswith(("Prepared PEF Actions", "PEF Reserved Mask"))] ==
              ["Prepared PEF Actions: reset, power cycle (raw 0x0c; outcome unknown)",
               "Prepared PEF Actions: no standard action bits (raw 0x40; outcome unknown)",
               "PEF Reserved Mask   : 0x40",
               "Prepared PEF Actions: alert, diagnostic interrupt (raw 0x21; outcome unknown)"] and
              "Description      : Platform event filtering prepared an action; outcome unknown" in system.stdout and
              all(row.hex() in system.stdout for row in system_reports), system)
        fru_prefix = raw[:10] + b"\x2c\x36\x6f"
        fru_reports = [fru_prefix + payload for payload in (
            b"\xc4\x03\xff", b"\xc4\xf4\xff", b"\xc7\x55\xff",
            b"\xc0\xba\xff", b"\x84\x74\xff", b"\xc8\x73\xff",
        )]
        fru = run(make("fru-state-history.bin", b"".join(fru_reports)))
        check((fru.returncode, fru.stderr) == (0, "") and
              [line for line in fru.stdout.splitlines() if line.startswith("Prior FRU State")] ==
              ["Prior FRU State   : FRU activation in progress (0x3)",
               "Prior FRU State   : not established (0x4)",
               "Prior FRU State   : FRU deactivation requested (0x5)",
               "Prior FRU State   : not established (0xa)"] and
              [line for line in fru.stdout.splitlines() if line.startswith("FRU Change Cause")] ==
              ["FRU Change Cause  : normal state change (0x0)", "FRU Change Cause  : reported cause unknown (0xf)",
               "FRU Change Cause  : communication lost (0x5)", "FRU Change Cause  : unrecognized (0xb)"] and
              "Description      : FRU communication lost" in fru.stdout and
              all(row.hex() in fru.stdout for row in fru_reports) and "Asset" not in fru.stdout, fru)
        platform_reports = [raw[:10] + bytes([sensor, 0x36, reading, offset, 0x34, 0x99])
                            for sensor, reading, offset in (
                                (0x13, 0x6f, 0x00), (0x13, 0x6f, 0x07), (0x13, 0xef, 0x08),
                                (0x13, 0x6f, 0x0a), (0x13, 0x6f, 0x0b), (0x13, 0x6f, 0x0c),
                                (0x14, 0x6f, 0x03), (0x14, 0x6f, 0xa4), (0x14, 0x6f, 0x05),
                                (0x1b, 0x6f, 0x00), (0x1b, 0x6f, 0xd1), (0x1b, 0x6f, 0x02),
                                (0x24, 0x6f, 0x00), (0x24, 0x6f, 0x01), (0x24, 0x6f, 0xa2),
                                (0x24, 0x6f, 0xc3), (0x24, 0x6f, 0x04),
                                (0x27, 0x6f, 0x00), (0x27, 0x6f, 0x01), (0x27, 0x6f, 0x02),
                                (0x29, 0x6f, 0x00), (0x29, 0x6f, 0x01), (0x29, 0xef, 0x02),
                                (0x29, 0x6f, 0x03),
                            )]
        platform = run(make("platform-state-history.bin", b"".join(platform_reports)))
        check((platform.returncode, platform.stderr) == (0, "") and
              [line for line in platform.stdout.splitlines() if line.startswith("Description")] ==
              ["Description      : Front-panel diagnostic NMI", "Description      : Correctable bus error",
               "Description      : Uncorrectable bus error", "Description      : Fatal bus error",
               "Description      : Bus running in a degraded state", "Description      : FRU latch open",
               "Description      : FRU service requested", "Description      : Cable or interconnect connected",
               "Description      : Cable or interconnect configuration error",
               "Description      : Platform generated a page", "Description      : Platform generated a LAN alert",
               "Description      : Platform Event Trap generated (PET)", "Description      : Platform generated an OEM SNMP trap",
               "Description      : LAN heartbeat loss reported", "Description      : LAN heartbeat reported",
               "Description      : Low battery (predictive failure)",
               "Description      : Battery failure", "Description      : Battery presence detected"] and
              platform.stdout.count("Event Direction  : Deasserted") == 2 and
              all(row.hex() in platform.stdout for row in platform_reports) and
              "Asset" not in platform.stdout and "Prior FRU State" not in platform.stdout and
              "delivered" not in platform.stdout, platform)
        audit = raw[:10] + b"\x2a\x36"
        audit_records = [audit + data for data in (
            b"\x6f\x00\x31\xad", b"\x6f\xf1\x89\xaa", b"\x6f\xa2\xc3\xf0",
            b"\xef\xc3\x44\xcc", b"\x6f\xf4\x22\x44",
        )]
        audit_records += [raw[:10] + bytes([sensor, 0x36, 0x6f, tag, 0x24, 0x95])
                          for sensor, tag in (
                              (0x06, 0x00), (0x06, 0x01), (0x06, 0xb2), (0x06, 0x03),
                              (0x06, 0x04), (0x06, 0xf5), (0x06, 0x06),
                              (0x11, 0xc0), (0x11, 0xc1), (0x11, 0xc2), (0x11, 0xc5),
                              (0x11, 0xc6), (0x11, 0xc7), (0x11, 0xc8),
                          )]
        audit_path = make("session-audit-history.bin", b"".join(audit_records))
        audit_result = run(audit_path)
        check((audit_result.returncode, audit_result.stderr) == (0, "") and
              [line for line in audit_result.stdout.splitlines() if line.startswith("Description")] ==
              ["Description      : Session activation reported", "Description      : Session deactivation reported",
               "Description      : Invalid username or password reported",
               "Description      : Access disabled after invalid passwords (reported)",
               "Description      : Front-panel lockout violation attempt reported",
               "Description      : Pre-boot user password violation reported",
               "Description      : Pre-boot setup password violation reported",
               "Description      : Network-boot password violation reported",
               "Description      : Other pre-boot password violation reported",
               "Description      : Out-of-band access password violation reported",
               "Description      : Legacy BIOS watchdog reset reported",
               "Description      : Legacy OS watchdog reset reported",
               "Description      : Legacy OS watchdog shutdown reported",
               "Description      : Legacy OS watchdog diagnostic NMI reported",
               "Description      : Legacy OS watchdog expiry reported (status only)",
               "Description      : Legacy OS watchdog pre-timeout interrupt reported (non-NMI)"] and
              audit_result.stdout.count("Event Direction  : Deasserted") == 1 and
              "Watchdog Interrupt:" not in audit_result.stdout and
              all(row.hex() in audit_result.stdout for row in audit_records) and
              audit_path.read_bytes() == b"".join(audit_records), audit_result)
        chipset = raw[:10] + b"\x19\x36"
        chipset_reports = [chipset + data for data in (
            b"\x6f\xc0\x05\x00", b"\xef\x30\x05\x00", b"\x6f\xf0\x0d\x0d",
            b"\x6f\xa0\x05\x00", b"\x6f\xf1\x05\x00", b"\x6f\xf2\x05\x00",
        )]
        chipset_result = run(make("chipset-power-history.bin", b"".join(chipset_reports)))
        check((chipset_result.returncode, chipset_result.stderr) == (0, "") and
              [line for line in chipset_result.stdout.splitlines()
               if line.startswith(("Requested Power", "Power at Request"))] ==
              ["Requested Power   : System ACPI S5/G2 soft-off (raw 0x05)",
               "Power at Request  : System ACPI S0/G0 working (raw 0x00)",
               "Requested Power   : unrecognized (raw 0x0d)",
               "Power at Request  : state at request reported as unknown (raw 0x0d)"] and
              [line for line in chipset_result.stdout.splitlines() if line.startswith("Description")] ==
              ["Description      : Chipset did not respond to a power-state request"] * 4 +
              ["Description      : Chipset thermal trip"] and
              all(row.hex() in chipset_result.stdout for row in chipset_reports), chipset_result)
        version_reports = [raw[:10] + b"\x2b\x36" + payload for payload in (
            b"\xef\xc1\x09\xff", b"\xef\xc6\x15\xff", b"\x6f\x87\x09\xff",
            b"\xef\xc5\x00\xff", b"\x6f\xc2\x80\xff", b"\x6f\xc8\x01\xff",
        )]
        versions = run(make("version-change-history.bin", b"".join(version_reports)))
        check((versions.returncode, versions.stderr) == (0, "") and
              [line for line in versions.stdout.splitlines() if line.startswith("Change Result")] ==
              ["Change Result     : unsuccessful (reported)", "Change Result     : successful (reported)"] and
              [line for line in versions.stdout.splitlines() if line.startswith("Change Type")] ==
              ["Change Type       : system firmware (EFI or BIOS) (0x09)",
               "Change Type       : controller reports newer-version FRU replacement (0x15)",
               "Change Type       : unspecified (0x00)", "Change Type       : unrecognized (0x80)"] and
              all(row.hex() in versions.stdout for row in version_reports) and "Asset" not in versions.stdout, versions)
        empty = run(make("empty.bin", b""))
        check((empty.returncode, empty.stdout, empty.stderr) == (0, "", "SEL capture is empty\n"), empty)
        empty_json = run(tmp / "empty.bin", as_json=True)
        check((empty_json.returncode, empty_json.stderr) == (0, "") and json.loads(empty_json.stdout) == {
            "schema": "moonipmi.saved-sel/v1", "scope": "saved_inputs_origin_unverified",
            "record_count": 0, "records": [],
        }, empty_json)
        json_times = run(tmp / "time-classes.bin", as_json=True)
        check((json_times.returncode, json_times.stderr) == (0, "") and
              [row["timestamp"] for row in json.loads(json_times.stdout)["records"]] ==
              [{"raw": stamp, "kind": kind} for stamp, kind in zip(stamps, (
                  "relative", "relative", "unix_seconds", "unspecified",
              ))], json_times)
        json_repeat = run(tmp / "repeats.bin", as_json=True)
        check((json_repeat.returncode, json_repeat.stderr) == (0, "") and
              [row["raw_hex"] for row in json.loads(json_repeat.stdout)["records"]] ==
              [row.hex() for row in (raw, opaque, raw)], json_repeat)
        opaque_type = raw[:2] + b"\x7e" + raw[3:]
        unknown_rev = raw[:9] + b"\x03" + raw[10:]
        unexplained = run(make("unknown-rows.bin", opaque_type + unknown_rev), as_json=True)
        check((unexplained.returncode, unexplained.stderr) == (0, ""), unexplained)
        unknown = json.loads(unexplained.stdout)["records"]
        check(unknown[0] == {"record_id": 33, "record_type": 126, "raw_hex": opaque_type.hex(),
                             "kind": "unrecognized", "timestamp": None, "event": None} and
              unknown[1]["event"]["description"] is None and unknown[1]["raw_hex"] == unknown_rev.hex(),
              unexplained)
        for path, options, diagnostic in (
            (make("json-short.bin", raw + b"\x00"), (), "incomplete 16-byte record"),
            (capture, ("-c",), "cannot be combined with -c"),
            (capture, ("-E",), "no BMC options"),
        ):
            bad_json = run(path, *options, as_json=True)
            check(bad_json.returncode == 1 and not bad_json.stdout and diagnostic in bad_json.stderr, bad_json)
        limit = run(make("maximum.bin", raw * 4096), "-c")
        check((limit.returncode, limit.stderr) == (0, "") and
              len(limit.stdout.splitlines()) == 4096, limit)
        symlink = tmp / "alias"
        symlink.symlink_to(capture)
        pipe = tmp / "pipe"
        os.mkfifo(pipe)
        for path, options, expected in (
            (make("short.bin", raw + b"\0"), (), "SEL capture has an incomplete 16-byte record"),
            (make("large.bin", raw * 4097), (), "SEL capture exceeds the 65536-byte limit"),
            (tmp / "missing", (), "could not read a complete SEL capture"),
            (tmp, (), "SEL capture must be a regular file"),
            (symlink, (), "SEL capture must be a regular file"),
            (pipe, (), "SEL capture must be a regular file"),
            (capture, ("-H", "fixture.invalid"), "sel readraw accepts -c but no BMC options"),
        ):
            result = run(path, *options)
            check(result.returncode == 1 and not result.stdout and expected in result.stderr, result)
        assert capture.read_bytes() == raw + opaque
    print("Passed 65 native SEL file cases; no credentials, BMC connection, or file modification.")


if __name__ == "__main__":
    main()
