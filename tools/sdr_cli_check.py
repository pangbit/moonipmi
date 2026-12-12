#!/usr/bin/env python3
"""Compare actual SDR info/list and sensor list/reading CLIs with ipmitool."""
import argparse
import json
import struct

from lan_cli_check import execute_cli
from lan_print_cli_check import COMPACT
import reference_profile
import sdr_fixture
from sdr_check import FAULTS, verify_trace


class DynamicSensorBatch(sdr_fixture.Repository):
    """One non-sorted repository with healthy, unavailable and rejected samples."""

    def __init__(self, case):
        super().__init__()
        records = [
            sdr_fixture.full(9, 0x30, "Inlet Temp"),
            sdr_fixture.full(3, 0x31, "Outlet Temp", fmt=2, linear=0x70, m=99, b=17),
            sdr_fixture.full(16, 0x32, "Idle Power", unit=6, sensor_type=0x0B, linear=0x70, m=99, b=17),
            sdr_fixture.full(5, 0x33, "Missing Temp", linear=0x70, m=99, b=17),
            sdr_fixture.full(7, 0x34, "Failed Temp", linear=0x70, m=99, b=17),
            sdr_fixture.full(11, 0x35, "Disabled Temp", linear=0x70, m=99, b=17),
            sdr_fixture.full(4, 0x36, "Fan", unit=18, sensor_type=4, m=60),
        ]
        self.records = {int.from_bytes(record[:2], "little"): record for record in records}
        self.ids = list(self.records)
        self.readings = {
            0x30: bytes.fromhex("1e c0 00"),
            0x31: bytes.fromhex("fe c0 10"),
            0x32: bytes.fromhex("00 40 00"),
            0x33: bytes.fromhex("fb e0 10"),
            0x34: bytes.fromhex("12 c0 10"),
            0x35: bytes.fromhex("fc 80 10"),
            0x36: bytes.fromhex("28 c0 00"),
        }
        self.factors = {
            b"\x31\xfe": (bytes.fromhex("f0 03 00 fd c0 00 f0"), 0),  # (3*x - 3) / 10
            b"\x32\x00": (bytes.fromhex("30 04 00 00 00 00 f0"), 0),
            b"\x33\x00": (bytes.fromhex("fa 05 00 00 00 00 f0"), 0),  # reference's unavailable lookup
            b"\x34\x12": (b"", 0xC1),
        }
        self.threshold_responses = {
            0x30: (bytes.fromhex("3f 14 10 0a 28 32 3c"), 0),
            0x31: (bytes.fromhex("10 00 00 00 00 64 00"), 0),
        }
        if case == "absent":
            self.reading_responses = {0x30: (b"", 0xCB), 0x33: (b"", 0xCB)}
        elif case == "reading-error":
            self.reading_responses[0x31] = (b"", 0xC1)
        elif case == "short-factors":
            payload, _ = self.factors[b"\x31\xfe"]
            self.factors[b"\x31\xfe"] = (payload[:-1], 0)

    def command(self, netfn, command, data):
        if (netfn, command) == (4, 0x23):
            return self.factors[data]
        return super().command(netfn, command, data)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    listing = parser.add_mutually_exclusive_group()
    listing.add_argument("--sdr-full", action="store_true", help="compare the Full Sensor listing")
    listing.add_argument("--sdr-compact", action="store_true", help="compare the Compact Sensor listing")
    listing.add_argument("--sdr-elist-compact", action="store_true", help="compare the extended Compact Sensor listing")
    listing.add_argument("--sdr-elist", action="store_true", help="compare the default and Full extended listings")
    listing.add_argument("--sdr-event", action="store_true", help="compare Event-Only metadata listings")
    listing.add_argument("--unit-labels", action="store_true", help="compare sensor unit labels with rate flags")
    listing.add_argument("--listing-states", action="store_true", help="check Processor events, missing threshold status and CSV defaults")
    listing.add_argument("--dynamic-sensor-list", action="store_true", help="check mixed fixed and dynamic sensor list rows")
    parser.add_argument("--moon-client", required=True)
    parser.add_argument("--output", required=True)
    reference_profile.add_arguments(parser)
    args = parser.parse_args()
    ipmitool, reference = reference_profile.resolve(args)
    executions, leaves = [], []

    def run(model, moon, command, *, timezone="UTC", options=COMPACT):
        result, trace, elapsed = execute_cli(args.moon_client if moon else ipmitool, model, command,
                                             options=options, timezone=timezone)
        allowed = {(0x0a, 0x20), (0x0a, 0x22), (0x0a, 0x23), (4, 0x27), (4, 0x2d), (6, 0x3b), (6, 0x3c)}
        if args.dynamic_sensor_list:
            allowed.add((4, 0x23))
        if not moon:
            allowed |= {(6, 1), (0x2c, 0), (0x2c, 0x3e)}
        assert all((row["netfn"], row["command"]) in allowed for row in trace["commands"])
        assert trace["open_privilege"] == 2 and trace["rakp_role"] == 2
        index = len(executions)
        executions.append({"id": index, "client": "moonipmi" if moon else "ipmitool", "argv": result.args,
                           "stdout_hex": result.stdout.hex(), "stderr_hex": result.stderr.hex(),
                           "exit_code": result.returncode, "trace": trace, "elapsed_seconds": elapsed})
        return result, index

    def record(name, status, ids, **details):
        family = "C11.sensor-cli." if name.startswith("sensor") else "C10.sdr-cli."
        leaves.append({"id": family + name, "status": status, "executions": ids, **details})
        print(status, name, flush=True)

    def threshold_requests(index):
        return [row["request_data"] for row in executions[index]["trace"]["commands"]
                if (row["netfn"], row["command"]) == (4, 0x27)]

    def reading_requests(index):
        return [row["request_data"] for row in executions[index]["trace"]["commands"]
                if (row["netfn"], row["command"]) == (4, 0x2d)]

    def finish(scope):
        assert len({leaf["id"] for leaf in leaves}) == len(leaves)
        summary = {status: sum(leaf["status"] == status for leaf in leaves)
                   for status in sorted({leaf["status"] for leaf in leaves})}
        with open(args.output, "w") as output:
            json.dump({"scope": scope, "reference": reference,
                       "implementation": reference_profile.implementation(args.moon_client),
                       "summary": summary, "leaves": leaves, "executions": executions}, output, indent=2)
            output.write("\n")
        print(f"PASS: {len(executions)} executions / {len(leaves)} leaves; {summary}")

    def compare_table(name, models, command, moon_options, options, reads, thresholds, rows, *, expected=None):
        moon, mid = run(models[0], True, command, options=moon_options)
        ref, rid = run(models[1], False, command, options=options)
        assert moon.returncode == ref.returncode == 0
        assert moon.stderr == ref.stderr == b"", (moon.stderr, ref.stderr)
        if expected is None:
            assert moon.stdout == ref.stdout, (moon.stdout, ref.stdout)
        else:
            assert (moon.stdout, ref.stdout) == expected, (name, moon.stdout, ref.stdout)
        assert moon.stdout.count(b"\n") == ref.stdout.count(b"\n") == rows
        assert reading_requests(mid) == reading_requests(rid) == reads
        assert threshold_requests(mid) == threshold_requests(rid) == thresholds
        for i, model in zip((mid, rid), models):
            trace = executions[i]["trace"]
            assert trace["authenticated"] and trace["closed"]
            chunks = [bytes.fromhex(row["request_data"]) for row in trace["commands"]
                      if (row["netfn"], row["command"]) == (0x0a, 0x23)]
            headers = [int.from_bytes(chunk[2:4], "little") for chunk in chunks if chunk[4] == 0]
            assert headers == [0, *model.ids[1:]]
        status = "PASS_STDOUT_STDERR_EXIT_AND_READS" if moon.stdout == ref.stdout else "DOCUMENTED_DISPLAY_DIFFERENCE"
        record(name, status, [mid, rid])

    def compare_listing(name, models, selector, options, reads, *, action="list", rows=None):
        command = ["sdr", action]
        if selector is not None:
            command.append(selector)
        compare_table(f"sdr {action}.{name}", models, command, None if selector == "all" else options,
                      options, reads, [], len(reads) if rows is None else rows)

    if args.dynamic_sensor_list:
        command = ["sensor", "list"]
        no_settings = ",na,na,na,na,na,na\n"
        options = ["-N3" if option == "-N1" else option for option in COMPACT]
        read, factors, settings = 0x2D, 0x23, 0x27
        prefix = [(read, "30"), (settings, "30"), (read, "31"), (factors, "31fe")]
        native_reads = prefix + [
            (read, "32"), (factors, "3200"), (read, "33"), (read, "34"),
            (factors, "3412"), (read, "35"), (read, "36"), (settings, "36"),
        ]

        def check(case, moon, cli_options, *, output="", error="", code=0, expected):
            result, index = run(DynamicSensorBatch(case), moon, command, options=cli_options)
            assert (result.returncode, result.stdout, result.stderr) == (
                code, output.encode(), error.encode(),
            ), (case, moon, result)
            trace = executions[index]["trace"]
            assert trace["authenticated"] and (code != 0 or trace["closed"])
            actual = [(row["command"], row["request_data"])
                      for row in trace["commands"] if row["netfn"] == 4]
            assert actual == expected, (case, moon, actual)
            return index

        for case in ("mixed", "absent"):
            inlet = "Inlet Temp,na,,na" if case == "absent" else "Inlet Temp,30.000,degrees C,ok"
            absent_unit = "" if case == "absent" else "degrees C"
            outlet = "Outlet Temp,-0.900,degrees C,cr"
            beginning = inlet + ",10.000,16.000,20.000,40.000,50.000,60.000\n"
            ending = "".join(row + no_settings for row in (
                "Idle Power,0.000,Watts,ok", f"Missing Temp,na,{absent_unit},na",
                "Failed Temp,na,,na", "Disabled Temp,na,,na", "Fan,2400.000,RPM,ok",
            ))
            native_output = beginning + outlet + no_settings + ending
            reference_output = beginning + outlet + ",na,na,na,na,29.700,na\n" + ending
            reference_reads = prefix + [
                (settings, "31"), (read, "32"), (factors, "3200"), (settings, "32"), (read, "33"),
                *([] if case == "absent" else [(factors, "3300")]),
                (settings, "33"), (read, "34"), (factors, "3412"), (settings, "34"),
                (read, "35"), (settings, "35"), (read, "36"), (settings, "36"),
            ]
            mid = check(case, True, options, output=native_output, expected=native_reads)
            rid = check(case, False, options, output=reference_output, expected=reference_reads)
            record("sensor list.dynamic-" + case, "DOCUMENTED_DISPLAY_AND_READ_DIFFERENCE", [mid, rid],
                   reason="no dynamic threshold extrapolation or factors for an unavailable sample")
            if case == "mixed":
                mid = check(case, True, ["-E", *options[1:]], output=native_output, expected=native_reads)
                record("sensor list.dynamic-default-csv", "PASS_CSV_DEFAULT", [mid])

        for case, reason, expected in (
            ("reading-error", "Get Sensor Reading failed (completion code 193)", prefix[:3]),
            ("short-factors", "Get Sensor Reading Factors payload must contain 7 bytes", prefix),
        ):
            mid = check(case, True, options, error=f"moonipmi: {reason}\n", code=1, expected=expected)
            record("sensor list.dynamic-" + case, "PASS_NO_PARTIAL_INVENTORY", [mid])
        result, mid = run(DynamicSensorBatch("mixed"), True, ["sdr", "list", "all"], options=options)
        assert result.returncode == 1 and not result.stdout
        assert b"nonlinear/OEM sensor conversion is not implemented" in result.stderr
        assert not any(row["netfn"] == 4 for row in executions[mid]["trace"]["commands"])
        record("sdr list.dynamic-outside-scope", "PASS_SAFE_LOCAL_BOUNDARY", [mid])
        finish("Mixed fixed and standard dynamic sensor inventory over isolated loopback")
        return

    if args.listing_states:
        def check(name, record_data, reading, command, options, moon_row, ref_row=None):
            models = [sdr_fixture.Repository(), sdr_fixture.Repository()]
            for model in models:
                model.records, model.ids, model.readings = {1: record_data}, [1], {0x30: reading}
            expected = (moon_row.encode(), (moon_row if ref_row is None else ref_row).encode())
            compare_table(name, models, command, options, options, ["30"], [], 1, expected=expected)

        cpu = sdr_fixture.compact(1, 0x30, "CPU", 7, 0x6f, entity=(3, 1))
        cpu_csv = "CPU,30h,ok,3.1,"
        asserted = bytes([0, 0xc0, 1])
        check("sdr list.processor-ierr-csv", cpu, asserted, ["sdr", "list", "compact"], COMPACT,
              cpu_csv + "IERR\n")
        check("sdr elist.processor-ierr-text", cpu, asserted, ["sdr", "elist", "compact"], None,
              f"{'CPU':16} | 30h | ok  |  3.1 | IERR\n")
        check("sdr elist.processor-ierr-csv", cpu, asserted, ["sdr", "elist", "compact"], COMPACT,
              cpu_csv + "IERR\n")
        generic_cpu = sdr_fixture.compact(1, 0x30, "CPU", 7, 8, entity=(3, 1))
        check("sdr list.processor-generic-presence", generic_cpu, asserted, ["sdr", "list", "compact"],
              COMPACT, cpu_csv + "Device Absent\n")
        for mask, moon_event, ref_event in [(0, "", ""), (2, "Thermal Trip", "Thermal Trip"),
                                           (3, "IERR, Thermal Trip", "IERR, Thermal Trip"),
                                           (0x2000, "0x2000", ""), (0x4003, "0x4003", "IERR, Thermal Trip")]:
            check(f"sdr list.processor-mask-{mask}", cpu, bytes([0, 0xc0, mask & 255, mask >> 8]),
                  ["sdr", "list", "compact"], COMPACT, cpu_csv + moon_event + "\n", cpu_csv + ref_event + "\n")

        # Read each defined offset and a combination spanning both state bytes.
        for batch in ([1 << offset for offset in range(7)],
                      [1 << offset for offset in range(7, 13)] + [0x1103]):
            models = [sdr_fixture.Repository(), sdr_fixture.Repository()]
            for model in models:
                model.records = {}
                for index, mask in enumerate(batch, 1):
                    number = 0x30 + index
                    model.records[index] = sdr_fixture.compact(index, number, f"CPU {index}", 7, 0x6f,
                                                               entity=(3, index))
                    model.readings[number] = bytes([0, 0xc0, mask & 255, mask >> 8])
                model.ids = list(model.records)
            reads = [f"{0x30 + index:02x}" for index in models[0].ids]
            for options, mode in [(None, "text"), (COMPACT, "csv")]:
                compare_listing(f"processor-{batch[0]:04x}-{mode}", models, "compact", options, reads,
                                action="elist")

        full = sdr_fixture.full(1, 0x30, "Temp")

        def short_row(value, status):
            return f"{'Temp':16} | {value:17} | {status}\n"

        for name, payload, value, moon_status, ref_status in [
            ("missing", "2a c0", "42 degrees C", "ns", "ok"),
            ("clear", "2a c0 c0", "42 degrees C", "ok", "ok"),
            ("upper-critical", "2a c0 d0", "42 degrees C", "cr", "cr"),
            ("unavailable", "2a e0", "no reading", "ns", "ns"),
            ("disabled", "2a 80", "disabled", "ns", "ns"),
        ]:
            check("sdr list.full-status-" + name, full, bytes.fromhex(payload), ["sdr", "list", "full"], None,
                  short_row(value, moon_status), short_row(value, ref_status))
        check("sdr elist.full-status-missing", full, bytes.fromhex("2a c0"), ["sdr", "elist", "full"], None,
              f"{'Temp':16} | 30h | ok  |  7.1 | 42 degrees C\n")

        valid = bytes.fromhex("2a c0 c0")
        csv_row = "Temp,42,degrees C,ok\n"
        check("sdr list.legacy-default", full, valid, ["sdr", "list"], None, csv_row, short_row("42 degrees C", "ok"))
        for selector in ([], ["all"]):
            check("sdr list.explicit-csv-" + ("all" if selector else "default"), full, valid,
                  ["sdr", "list"] + selector, COMPACT, csv_row)
        finish("Compact Processor states, Full threshold status and unfiltered list defaults")
        return

    if args.unit_labels:
        # Base unit, rate (bits 5:3), percentage/relation flags, modifier unit.
        units = [(7, 0, 0, 0), (7, 1, 0, 0), (6, 2, 2, 4), (7, 3, 0, 0),
                 (0, 4, 1, 0), (4, 5, 5, 5), (6, 6, 1, 0), (6, 0, 2, 4)]
        reads = [f"{0x30 + i:02x}" for i in range(len(units))]
        reads.append("40")
        for command, options in [(["sdr", "list", "full"], None), (["sdr", "list", "full"], COMPACT),
                                 (["sdr", "elist", "full"], None), (["sdr", "elist", "full"], COMPACT),
                                 (["sensor", "list"], COMPACT)]:
            models = [sdr_fixture.Repository(), sdr_fixture.Repository()]
            for model in models:
                model.records = {}
                for i, (base, rate, flags, modifier) in enumerate(units):
                    number = 0x30 + i
                    model.records[i + 1] = sdr_fixture.full(i + 1, number, f"Unit {i}", unit=base,
                                                            unit_flags=(rate << 3) | flags, modifier=modifier)
                    model.readings[number] = bytes([42, 0xc0, 0, 0])
                record_id = len(units) + 1
                model.records[record_id] = sdr_fixture.full(record_id, 0x40, "Unavailable", unit=7,
                                                            unit_flags=3 << 3)
                model.readings[0x40] = bytes([42, 0xe0, 0, 0])
                model.ids = list(model.records)
            name = " ".join(command) + (".units-csv" if options else ".units-text")
            compare_table(name, models, command, options, options, reads,
                          reads if command[0] == "sensor" else [], len(reads))
        finish("Read-only sensor unit display with percentage, modifier and all valid rate codes")
        return

    if args.sdr_event:
        for action in ("list", "elist"):
            for csv in (False, True):
                for mixed in (True, False):
                    models = [sdr_fixture.Repository(), sdr_fixture.Repository()]
                    for model in models:
                        model.records[22] = sdr_fixture.event_only(22, 0x0a, "Door,Event", (7, 2))
                        model.records[23] = sdr_fixture.event_only(23, 0xae, "Local Event 1234", (23, 0x8c))
                        model.records[24] = sdr_fixture.event_only(24, 0xf0, "", (7, 1))
                        model.ids = [1, 23, 21, 22, 24] if mixed else [21, 1]
                        model.records = {key: model.records[key] for key in model.ids}
                    case = "mixed" if mixed else "no-matches"
                    mode = "csv" if csv else "text"
                    compare_listing(f"event-{case}-{mode}", models, "event", COMPACT if csv else None,
                                    [], action=action, rows=3 if mixed else 0)
        finish("Event-Only metadata on synthetic mixed and Full/Compact repositories")
        return

    if args.sdr_compact or args.sdr_elist_compact:
        action = "elist" if args.sdr_elist_compact else "list"
        # Place Full records around the Compact records to check filtering and read order.
        sensors = [
            (0x3a, "Intrusion", 5, 0x6f, b"\x07\xc0\x03\x00"),
            (0x3b, "Presence", 5, 8, b"\x00\xc0\x02"),
            (0x3c, "Enablement", 5, 9, b"\x00\xc0\x01"),
            (0x3d, "Unavailable", 5, 0x6f, b"\xff\xe0\x00"),
            (0x3e, "Disabled", 5, 0x6f, b"\xff\x80\x00"),
            (0x3f, "No events", 5, 0x6f, b"\x00\xc0"),
            (0x40, "Threshold", 1, 1, b"\x00\xc0\x01\x02"),
            (0x41, "Power Supply", 8, 0x6f, b"\x00\xc0\x80"),
        ]
        for name, options, matches in [("mixed-text", None, True), ("mixed-csv", COMPACT, True),
                                       ("no-matches", None, False)]:
            models = [sdr_fixture.Repository(), sdr_fixture.Repository()]
            for model in models:
                model.records = {1: model.records[1]}
                if matches:
                    for record_id, (number, label, kind, event, reading) in enumerate(sensors, 2):
                        entity = (23, 0x80 | 12) if label == "Presence" else (7, 1)
                        model.records[record_id] = sdr_fixture.compact(record_id, number, label, kind, event,
                                                                       entity=entity)
                        model.readings[number] = reading
                model.records[19] = sdr_fixture.full(19, 0x39, "Critical")
                model.ids = list(model.records)
            reads = [f"{sensor[0]:02x}" for sensor in sensors] if matches else []
            compare_listing("compact-" + name, models, "compact", options, reads, action=action)
        if args.sdr_elist_compact:
            # Cover all six severity codes and priority when multiple bits are set.
            masks = (0, 1, 8, 2, 16, 4, 32, 63)
            models = [sdr_fixture.Repository(), sdr_fixture.Repository()]
            for model in models:
                model.records = {}
                for idx, mask in enumerate(masks, 1):
                    model.records[idx] = sdr_fixture.compact(idx, idx, f"Threshold {idx}", 1, 1)
                    model.readings[idx] = bytes([0, 0xc0, mask, 0])
                model.ids = list(model.records)
            compare_listing("compact-severities", models, "compact", None,
                            [f"{idx:02x}" for idx in range(1, len(masks) + 1)], action=action)
        finish(f"sdr {action} compact text and CSV on mixed and Full-only synthetic SDR repositories")
        return

    if args.sdr_full or args.sdr_elist:
        action = "elist" if args.sdr_elist else "list"
        mixed_reads = ["30", "36", "37", "39", "3b"]
        if args.sdr_elist:
            mixed_reads.extend(["3c", "3d"])
        cases = [
            ("full-text", "full", None, False, mixed_reads),
            ("full-csv", "full", COMPACT, False, mixed_reads),
            ("full-no-matches", "full", None, True, []),
        ]
        if args.sdr_full:
            cases.append(("all-compatibility", "all", COMPACT, False, ["30", "36", "37", "39", "3a", "3b"]))
        for name, selector, options, compact_only, reads in cases:
            models = [sdr_fixture.Repository(), sdr_fixture.Repository()]
            for model in models:
                ids = [21] if compact_only else [1, 13, 15, 19, 21, 23]
                model.records[23] = sdr_fixture.full(23, 0x3b, "Latency", unit=20, exp=0xf0)
                if args.sdr_elist and not compact_only:
                    ids.extend([24, 25])
                    model.records[24] = sdr_fixture.full(24, 0x3c, "Discrete", fmt=3)
                    model.readings[0x3c] = bytes([0, 0xc0, 4, 0])
                    model.records[25] = sdr_fixture.full(25, 0x3d, "Offset", fmt=2, exp=0xe0)
                    model.readings[0x3d] = bytes([249, 0xc0, 0x20])
                model.records = {record_id: model.records[record_id] for record_id in ids}
                model.ids = ids
                model.readings[0x3b] = bytes([42, 0xc0, 0, 0])
            compare_listing(name, models, selector, options, reads, action=action)
        if args.sdr_elist:
            for name, options, matching in [("mixed-text", None, True), ("mixed-csv", COMPACT, True),
                                            ("no-sensors", None, False)]:
                models = [sdr_fixture.Repository(), sdr_fixture.Repository()]
                for model in models:
                    # System chassis 23.1 contains system board 7.1. This is an
                    # Entity Association record (08h), not a sensor to read.
                    body = bytes([23, 1, 0, 7, 1, 0, 0, 0, 0, 0, 0])
                    model.records[22] = struct.pack("<HBBB", 22, 0x51, 8, len(body)) + body
                    ids = [1, 22, 21, 19] if matching else [22]
                    model.records = {record_id: model.records[record_id] for record_id in ids}
                    model.ids = ids
                compare_listing("default-" + name, models, None, options,
                                ["30", "3a", "39"] if matching else [], action=action)
        finish("Default and Full extended sensor listings" if args.sdr_elist else
               "Full Sensor listing on synthetic mixed and Compact-only SDR repositories")
        return

    info_cases = [
        ("default", 0x51, 0xffff, 0, 0, 2, [], "UTC"),
        ("all-flags-non-utc", 0x02, 0, 0x20000000, 0xffffffff, 0xef,
         ["ignored"], "America/New_York"),
        ("relative-nonmodal", 0x51, 0xfffe, 86400, 0, 0x24, [], "UTC"),
        ("numeric-modal", 0x51, 4096, 0, 0, 0x40, [], "UTC"),
    ]
    for name, version, free, addition, erase, operations, extra, timezone in info_cases:
        models = [sdr_fixture.Repository(), sdr_fixture.Repository()]
        for model in models:
            model.info_response = struct.pack("<BHHIIB", version, len(model.ids), free,
                                              addition, erase, operations)
        command = ["sdr", "info"] + extra
        moon, mid = run(models[0], True, command, timezone=timezone)
        ref, rid = run(models[1], False, command, timezone=timezone)
        assert moon.returncode == ref.returncode == 0
        assert moon.stdout == ref.stdout and moon.stderr == ref.stderr == b"", (moon.stdout, ref.stdout, moon.stderr, ref.stderr)
        assert [row["command"] for row in executions[mid]["trace"]["commands"]
                if row["netfn"] == 0x0a] == [0x20]
        record("sdr info." + name, "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])

    short_info = sdr_fixture.Repository()
    short_info.info_response = bytes(13)
    result, mid = run(short_info, True, ["sdr", "info"])
    assert result.returncode != 0 and not result.stdout
    assert b"SDR Repository Info must contain 14 bytes" in result.stderr
    record("sdr info.short-response", "PASS_SAFE_LOCAL_BOUNDARY", [mid])

    for mode, command in [("sdr list all", ["sdr", "list", "all"]), ("sensor list", ["sensor", "list"])]:
        model = sdr_fixture.Repository()
        moon, mid = run(model, True, command)
        assert moon.returncode == 0
        verify_trace(executions[mid]["trace"], model, "moonipmi")
        reference_model = sdr_fixture.Repository()
        ref, rid = run(reference_model, False, command)
        assert ref.returncode == 0
        verify_trace(executions[rid]["trace"], reference_model, mode)
        assert threshold_requests(mid) == threshold_requests(rid)
        assert moon.stdout == ref.stdout and moon.stderr == ref.stderr == b"", (moon.stdout, ref.stdout, moon.stderr, ref.stderr)
        record(mode, "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])

    model = sdr_fixture.Repository()
    model.records[23] = sdr_fixture.full(23, 0x3b, "Decimal", exp=0xf0)
    model.ids.append(23)
    model.readings[0x3b] = bytes([42, 0xc0, 0, 0])
    for mode, command in [("sdr list all", ["sdr", "list", "all"]), ("sensor list", ["sensor", "list"])]:
        moon, mid = run(model, True, command)
        reference_model = sdr_fixture.Repository()
        reference_model.records[23] = sdr_fixture.full(23, 0x3b, "Decimal", exp=0xf0)
        reference_model.ids.append(23)
        reference_model.readings[0x3b] = bytes([42, 0xc0, 0, 0])
        ref, rid = run(reference_model, False, command)
        assert moon.returncode == ref.returncode == 0
        assert threshold_requests(mid) == threshold_requests(rid)
        assert moon.stdout == ref.stdout and moon.stderr == ref.stderr == b"", (moon.stdout, ref.stdout, moon.stderr, ref.stderr)
        record(mode + ".decimal", "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])

    def compare_repository(name, command, configure):
        models = [sdr_fixture.Repository(), sdr_fixture.Repository()]
        for model in models:
            configure(model)
        moon, mid = run(models[0], True, command)
        ref, rid = run(models[1], False, command)
        assert moon.returncode == ref.returncode == 0
        assert threshold_requests(mid) == threshold_requests(rid)
        assert moon.stdout == ref.stdout and moon.stderr == ref.stderr == b"", (moon.stdout, ref.stdout, moon.stderr, ref.stderr)
        record(name, "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])

    def configure_temp(model, response, m=1, b=0, exp=0):
        model.records = {1: sdr_fixture.full(1, 0x30, "Temp", m=m, b=b, exp=exp)}
        model.ids = [1]
        model.readings = {0x30: bytes([42, 0xc0, 0, 0])}
        model.threshold_responses[0x30] = response

    for mask in [1, 2, 4, 8, 16, 32, 63]:
        response = (bytes([mask, 10, 20, 30, 40, 50, 60]), 0)
        compare_repository(f"sensor list.threshold-mask-{mask:02x}", ["sensor", "list"],
                           lambda model, response=response: configure_temp(model, response))
    compare_repository("sensor list.threshold-conversion", ["sensor", "list"],
                       lambda model: configure_temp(model, (bytes([63, 10, 20, 30, 40, 50, 60]), 0),
                                                    m=2, b=-10, exp=0xf0))
    for name, response in [("completion", (b"", 0xc1)), ("empty", (b"", 0))]:
        compare_repository("sensor list.threshold-" + name, ["sensor", "list"],
                           lambda model, response=response: configure_temp(model, response))

    for name, response in [("short", bytes(6)), ("extra", bytes(8))]:
        model = sdr_fixture.Repository()
        model.threshold_responses[0x30] = (response, 0)
        result, mid = run(model, True, ["sensor", "list"])
        assert result.returncode != 0 and not result.stdout
        assert b"Get Sensor Thresholds payload must contain 7 bytes" in result.stderr
        record("sensor list.threshold-" + name, "PASS_SAFE_LOCAL_BOUNDARY", [mid])

    short_later = sdr_fixture.Repository()
    short_later.threshold_responses[0x31] = (bytes(6), 0)
    result, mid = run(short_later, True, ["sensor", "list"])
    assert result.returncode != 0 and not result.stdout
    record("sensor list.threshold-short-no-partial", "PASS_NO_PARTIAL_INVENTORY", [mid])

    def compare_reading(name, names, configure=None, csv=True, exit_code=0):
        models = [sdr_fixture.Repository(), sdr_fixture.Repository()]
        if configure is not None:
            for model in models:
                configure(model)
        options = COMPACT if csv else None
        command = ["sensor", "reading"] + names
        moon, mid = run(models[0], True, command, options=options)
        ref, rid = run(models[1], False, command, options=options)
        assert moon.returncode == ref.returncode == exit_code, (moon.returncode, ref.returncode, moon.stdout, moon.stderr, ref.stdout, ref.stderr)
        assert reading_requests(mid) == reading_requests(rid)
        assert threshold_requests(mid) == threshold_requests(rid) == []
        assert moon.stdout == ref.stdout and moon.stderr == ref.stderr, (moon.stdout, ref.stdout, moon.stderr, ref.stderr)
        record(name, "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])

    compare_reading("sensor reading.help", [], csv=False, exit_code=1)
    compare_reading("sensor reading.help-argument", ["help", "Temp"], csv=False, exit_code=1)
    compare_reading("sensor reading.single-text", ["Temp"], csv=False)
    compare_reading("sensor reading.single-csv", ["Temp"])
    compare_reading("sensor reading.multiple", ["Temp", "Power", "Fan"], csv=False)
    compare_reading("sensor reading.repeated", ["Temp", "Temp"])
    compare_reading("sensor reading.missing-continues", ["Temp", "Missing", "Fan"], exit_code=1)
    compare_reading("sensor reading.case-sensitive", ["temp"], csv=False, exit_code=1)
    compare_reading("sensor reading.compact", ["Intrusion"], csv=False)
    compare_reading("sensor reading.unavailable-disabled", ["Unavailable", "Disabled", "EventsOff"], csv=False)

    def configure_discrete(model):
        model.records = {1: sdr_fixture.full(1, 0x30, "Discrete", fmt=3)}
        model.ids = [1]
        model.readings = {0x30: bytes([1, 0xc0, 1, 0])}

    compare_reading("sensor reading.discrete-full", ["Discrete"], configure_discrete, csv=False)

    def configure_reading_response(model, response):
        model.reading_responses[0x30] = response

    for name, response in [("completion", (b"", 0xcb)), ("short", (b"\x2a", 0))]:
        compare_reading("sensor reading.reading-" + name, ["Temp"],
                        lambda model, response=response: configure_reading_response(model, response),
                        csv=False)

    def configure_decimal_reading(model):
        model.records = {23: sdr_fixture.full(23, 0x3b, "Decimal", exp=0xf0)}
        model.ids = [23]
        model.readings = {0x3b: bytes([42, 0xc0, 0, 0])}

    compare_reading("sensor reading.decimal", ["Decimal"], configure_decimal_reading)

    def configure_duplicate_names(model):
        model.records = {1: sdr_fixture.full(1, 0x30, "Temp"),
                         3: sdr_fixture.full(3, 0x31, "Temp")}
        model.ids = [1, 3]
        model.readings = {0x30: bytes([42, 0xc0, 0, 0]),
                          0x31: bytes([120, 0xc0, 0, 0])}

    compare_reading("sensor reading.first-duplicate", ["Temp"], configure_duplicate_names, csv=False)

    extra_reading = sdr_fixture.Repository()
    extra_reading.reading_responses[0x30] = (bytes([42, 0xc0, 0, 0, 0]), 0)
    result, mid = run(extra_reading, True, ["sensor", "reading", "Temp"], options=None)
    assert result.returncode != 0 and not result.stdout
    assert b"Get Sensor Reading payload must contain 2..4 bytes" in result.stderr
    record("sensor reading.extra-response", "PASS_SAFE_LOCAL_BOUNDARY", [mid],
           reason="the strict SDK rejects extra bytes; the reference ignores them")

    for mode, command in [("sdr list all", ["sdr", "list", "all"]), ("sensor list", ["sensor", "list"])]:
        model = sdr_fixture.Repository("empty")
        moon, mid = run(model, True, command)
        assert moon.returncode == 0 and moon.stdout == moon.stderr == b""
        assert all(row["netfn"] != 0x0a or row["command"] == 0x20
                   for row in executions[mid]["trace"]["commands"])
        record(mode + ".empty", "PASS_NO_REFERENCE_REBUILD", [mid],
               reason="ipmitool attempts to rebuild an empty SDR repository; this read-only CLI does not")

    for fault, expected_error in FAULTS.items():
        model = sdr_fixture.Repository(fault)
        result, mid = run(model, True, ["sdr", "list", "all"])
        assert result.returncode != 0 and expected_error.encode() in result.stdout + result.stderr
        assert not result.stdout
        assert not any((row["netfn"], row["command"]) == (4, 0x2d)
                       for row in executions[mid]["trace"]["commands"])
        record("fault." + fault, "PASS_NO_PARTIAL_INVENTORY", [mid])

    def local_unsupported(name, repository):
        result, mid = run(repository, True, ["sdr", "list", "all"])
        assert result.returncode != 0 and not result.stdout
        assert not any((row["netfn"], row["command"]) == (4, 0x2d)
                       for row in executions[mid]["trace"]["commands"])
        record("unsupported." + name, "PASS_SAFE_LOCAL_BOUNDARY", [mid])

    oem_repo = sdr_fixture.Repository()
    oem_repo.records = {1: sdr_fixture.full(1, 0x30, "OEM Temp", linear=0x71)}
    oem_repo.ids = [1]
    local_unsupported("oem-conversion", oem_repo)
    owner_record = bytearray(sdr_fixture.full(1, 0x30, "Temp"))
    owner_record[5] = 0x22
    owner_repo = sdr_fixture.Repository()
    owner_repo.records = {1: bytes(owner_record)}
    owner_repo.ids = [1]
    local_unsupported("owner", owner_repo)
    shared_record = bytearray(sdr_fixture.compact(1, 0x30))
    shared_record[23] = 0x22  # Two members with a reserved ID modifier.
    shared_repo = sdr_fixture.Repository()
    shared_repo.records = {1: bytes(shared_record)}
    shared_repo.ids = [1]
    local_unsupported("shared-reserved-modifier", shared_repo)
    unknown_repo = sdr_fixture.Repository()
    unknown_repo.records = {1: b"\x01\x00\x51\xc0\x01\xff"}
    unknown_repo.ids = [1]
    local_unsupported("record-type", unknown_repo)

    finish("Actual SDR info/list and sensor list/reading CLIs against fixed ipmitool; local linear Full/Compact subset and threshold-setting reads; no hardware contacted")


if __name__ == "__main__":
    main()
