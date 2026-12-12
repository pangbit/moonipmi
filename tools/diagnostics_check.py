#!/usr/bin/env python3
"""Compare bounded read-only diagnostics with ipmitool 1.8.19, no real BMC."""
import argparse
import json
import socket
import struct
import subprocess
import threading
import time

import diagnostics_fixture as fixture
import shared_bmc
import reference_profile


def execute(executable, mode, *, moon=False, fault=None, word=False, cwd=None, model=None, binary=False):
    trace = {"authenticated": False, "closed": False, "commands": []}
    model = fixture.Diagnostics(fault, word) if model is None else model
    errors = []
    stop = threading.Event()
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as server:
        server.bind(("127.0.0.1", 0))
        server.settimeout(0.1)
        port = server.getsockname()[1]

        def worker():
            try:
                shared_bmc.serve(server, stop, trace, command_handler=model.command, max_exchanges=192)
            except shared_bmc.Stopped:
                pass
            except Exception as error:
                errors.append(f"{type(error).__name__}: {error}")

        thread = threading.Thread(target=worker, daemon=True)
        thread.start()
        args = [executable, str(port), mode] if moon else [executable, "-I", "lanplus", "-C", "17",
            "-L", "USER", "-U", "tester", "-P", "synthetic-password", "-H", "127.0.0.1",
            "-p", str(port), "-N", "1", "-R", "1", *mode.split()]
        start = time.monotonic()
        try:
            result = subprocess.run(args, capture_output=True, text=not binary, timeout=15, cwd=cwd, stdin=subprocess.DEVNULL,
                                    env=reference_profile.environment())
        finally:
            stop.set()
            thread.join(timeout=2)
        elapsed = time.monotonic() - start
        assert not thread.is_alive() and not errors, (errors, result.stdout, result.stderr)
    assert trace["authenticated"], (result.returncode, result.stdout, result.stderr)
    return result, trace, elapsed


def parsed(result):
    return [json.loads(line) for line in result.stdout.splitlines()]


def fields(output):
    pairs = [line.split(":", 1) for line in output.splitlines() if ":" in line]
    result = {key.strip(): value.strip() for key, value in pairs}
    assert len(result) == len(pairs), "duplicate labels must not be silently discarded"
    return result


def chassis_fields(value):
    result = {
        "System Power": "on" if value["power_on"] else "off",
        "Power Overload": str(value["power_overload"]).lower(),
        "Power Interlock": "active" if value["power_interlock"] else "inactive",
        "Main Power Fault": str(value["power_fault"]).lower(),
        "Power Control Fault": str(value["power_control_fault"]).lower(),
        "Power Restore Policy": ["always-off", "previous", "always-on", "unknown"][value["restore_policy"]],
        "Last Power Event": " ".join(label for bit, label in enumerate(
            ["ac-failed", "overload", "interlock", "fault", "command"]) if value["last_power_event"] & (1 << bit)),
    }
    for bit, label in enumerate(["Chassis Intrusion", "Front-Panel Lockout", "Drive Fault", "Cooling/Fan Fault"]):
        enabled = bool(value["misc_status"] & (1 << bit))
        result[label] = ("active" if enabled else "inactive") if bit < 2 else str(enabled).lower()
    buttons = value["front_panel_buttons"]
    if buttons == 0:
        result["Front Panel Control"] = "none"
    elif buttons is not None:
        for bit, label in enumerate(["Power", "Reset", "Diag", "Sleep"]):
            result[label + " Button Disable"] = "allowed" if buttons & (16 << bit) else "not allowed"
            result[label + " Button Disabled"] = str(bool(buttons & (1 << bit))).lower()
    return result


def cli_main(args, ipmitool, reference):
    from lan_cli_check import execute_cli
    from lan_print_cli_check import COMPACT

    executions, leaves = [], []

    def run(model, moon, command, *, options=None, timezone="UTC"):
        result, trace, elapsed = execute_cli(args.moon_client if moon else ipmitool, model, command,
                                             options=options, timezone=timezone)
        allowed = {(6, 0x3b), (6, 0x3c), (0x0a, 0x10), (0x0a, 0x11),
                   (0x0a, 0x40), (0x0a, 0x41), (0x0a, 0x42), (0x0a, 0x43)}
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
        leaves.append({"id": name, "status": status, "executions": ids, **details})
        print(status, name, flush=True)

    def compare(name, command, *, word=False, fault=None, configure=None, options=None,
                timezone="UTC", exit_code=0, family="C12.fru-cli.",
                acquisition="bounded whole-inventory and strict validation; reference area reads are not claimed identical"):
        models = [fixture.Diagnostics(fault, word), fixture.Diagnostics(fault, word)]
        if configure is not None:
            for model in models:
                configure(model)
        moon, mid = run(models[0], True, command, options=options, timezone=timezone)
        ref, rid = run(models[1], False, command, options=options, timezone=timezone)
        assert moon.returncode == ref.returncode == exit_code, (moon.returncode, ref.returncode, moon.stdout, moon.stderr, ref.stdout, ref.stderr)
        assert moon.stdout == ref.stdout and moon.stderr == ref.stderr, (moon.stdout, ref.stdout, moon.stderr, ref.stderr)
        assert executions[mid]["trace"]["closed"] and executions[rid]["trace"]["closed"]
        record(family + name, "PASS_STDOUT_STDERR_EXIT", [mid, rid], acquisition=acquisition)

    def finish(scope):
        assert len({leaf["id"] for leaf in leaves}) == len(leaves)
        summary = {status: sum(leaf["status"] == status for leaf in leaves) for status in sorted({leaf["status"] for leaf in leaves})}
        if args.output:
            with open(args.output, "w") as output:
                json.dump({"scope": scope,
                           "reference": reference, "implementation": reference_profile.implementation(args.moon_client),
                           "summary": summary, "leaves": leaves, "executions": executions}, output, indent=2)
                output.write("\n")
        print(f"PASS: {len(executions)} executions / {len(leaves)} leaves; {summary}")

    if args.fru_fields:
        for encoding, image in [("bcd-plus", fixture.fru_with_bcd_plus()),
                                ("binary", fixture.fru_with_binary())]:
            for word, alias in [(False, "print"), (True, "list")]:
                compare(encoding + "." + alias, ["fru", alias, "0"], word=word,
                        configure=lambda model: setattr(model, "fru", image))
        finish("BCD Plus and binary fields on synthetic byte- and word-access FRUs")
        return

    for word in (False, True):
        for alias in ("print", "list"):
            compare(("word" if word else "byte") + "." + alias, ["fru", alias, "0"], word=word)
    compare("csv-and-trailing", ["fru", "print", "0", "ignored"], options=COMPACT)

    def extra_fields(model):
        model.fru = fixture.fru_with_extras()

    compare("extra-fields", ["fru", "print", "0"], configure=extra_fields)
    compare("unknown-chassis", ["fru", "print", "0"],
            configure=lambda model: setattr(model, "fru", fixture.make_fru(chassis_type=255)))
    compare("manufacturing-non-utc", ["fru", "print", "0"],
            configure=lambda model: setattr(model, "fru", fixture.make_fru(manufacturing_minutes=14000000)),
            timezone="America/New_York")
    short_models = [fixture.Diagnostics("fru-short"), fixture.Diagnostics("fru-short")]
    short_moon, mid = run(short_models[0], True, ["fru", "print", "0"])
    short_ref, rid = run(short_models[1], False, ["fru", "print", "0"])
    assert short_moon.returncode == short_ref.returncode == 0
    assert b"Product Asset Tag     : LAB\n" in short_moon.stdout
    assert b"Product Manufacturer" not in short_ref.stdout
    assert b"Read FRU Area offset incorrect" in short_ref.stderr
    record("C12.fru-cli.short-positive-progress", "PASS_ACQUISITION_DIFFERENCE", [mid, rid],
           reason="MoonBit advances by valid short reads; the reference reports an offset error and retains partial output")

    for alias in ("print", "list"):
        compare("help." + alias, ["fru", alias, "help"])
    compare("invalid-id", ["fru", "print", "256"], exit_code=1)

    nonascii = fixture.Diagnostics()
    nonascii.fru = fixture.update_area(nonascii.fru, 2, lambda area: area.__setitem__(4, 0x80))
    result, mid = run(nonascii, True, ["fru", "print", "0"])
    assert result.returncode != 0 and not result.stdout
    assert b"unsupported FRU field encoding" in result.stderr
    record("C12.fru-cli.nonascii", "PASS_SAFE_LOCAL_BOUNDARY", [mid])

    for fault in ("fru-cli-limit", "fru-zero", "fru-count", "fru-checksum"):
        result, mid = run(fixture.Diagnostics(fault), True, ["fru", "print", "0"])
        assert result.returncode != 0 and not result.stdout
        record("C12.fru-cli." + fault, "PASS_NO_PARTIAL_INVENTORY", [mid])

    sel_family = "C14.sel-cli."
    sel_acquisition = "strict metadata; allocation failures are buffered without partial stdout"

    compare("info.default", ["sel"], family=sel_family, acquisition=sel_acquisition)
    compare("info.explicit", ["sel", "info"], family=sel_family, acquisition=sel_acquisition)
    compare("info.csv-trailing", ["sel", "info", "ignored"], options=COMPACT,
            family=sel_family, acquisition=sel_acquisition)
    compare("info.version-2", ["sel", "info"], fault="sel-version-2",
            family=sel_family, acquisition=sel_acquisition)

    def configure_sel_info(model, version=0x51, entries=3, free_space=0xffff,
                           added=1700000000, erased=0xffffffff, operations=2):
        model.sel_info_response = struct.pack("<BHHIIB", version, entries, free_space,
                                              added, erased, operations)

    compare("info.unknown-version", ["sel", "info"],
            configure=lambda model: configure_sel_info(model, version=0x10),
            family=sel_family, acquisition=sel_acquisition)
    compare("info.finite-percent", ["sel", "info"],
            configure=lambda model: configure_sel_info(model, free_space=4000, erased=0, operations=0),
            family=sel_family, acquisition=sel_acquisition)
    compare("info.unknown-percent", ["sel", "info"],
            configure=lambda model: configure_sel_info(model, free_space=65500),
            family=sel_family, acquisition=sel_acquisition)
    compare("info.relative-times", ["sel", "info"],
            configure=lambda model: configure_sel_info(model, added=86400, erased=42),
            family=sel_family, acquisition=sel_acquisition)
    compare("info.non-utc", ["sel", "info"], timezone="America/New_York",
            family=sel_family, acquisition=sel_acquisition)
    compare("info.allocation", ["sel", "info"],
            configure=lambda model: configure_sel_info(model, operations=0x8f),
            family=sel_family, acquisition=sel_acquisition)

    allocation_failure = [fixture.Diagnostics(), fixture.Diagnostics()]
    for model in allocation_failure:
        configure_sel_info(model, operations=1)
        model.sel_allocation_response = (b"", 0xc1)
    moon, mid = run(allocation_failure[0], True, ["sel", "info"])
    ref, rid = run(allocation_failure[1], False, ["sel", "info"])
    assert moon.returncode != 0 and ref.returncode != 0 and not moon.stdout
    assert b"SEL Information" in ref.stdout
    assert b"Get SEL Allocation Info command failed" in ref.stderr
    record(sel_family + "info.allocation-completion", "PASS_ACQUISITION_DIFFERENCE", [mid, rid],
           reason="the reference prints base info before the allocation failure; MoonBit buffers all output")

    short_info = fixture.Diagnostics()
    short_info.sel_info_response = bytes(13)
    result, mid = run(short_info, True, ["sel", "info"])
    assert result.returncode != 0 and not result.stdout
    assert b"SEL Info must contain 14 bytes" in result.stderr
    record(sel_family + "info.short", "PASS_SAFE_LOCAL_BOUNDARY", [mid])

    short_allocation = fixture.Diagnostics()
    configure_sel_info(short_allocation, operations=1)
    short_allocation.sel_allocation_response = (bytes(8), 0)
    result, mid = run(short_allocation, True, ["sel", "info"])
    assert result.returncode != 0 and not result.stdout
    assert b"SEL Allocation Info must contain 9 bytes" in result.stderr
    record(sel_family + "info.allocation-short", "PASS_SAFE_LOCAL_BOUNDARY", [mid])

    list_acquisition = "bounded traversal with final repository consistency check; reference read order is not claimed identical"
    compare("list.default", ["sel", "list"], family=sel_family, acquisition=list_acquisition)
    compare("list.csv", ["sel", "list"], options=COMPACT,
            family=sel_family, acquisition=list_acquisition)
    compare("list.non-utc", ["sel", "list"], timezone="America/New_York",
            family=sel_family, acquisition=list_acquisition)
    compare("list.empty", ["sel", "list"], fault="sel-empty",
            family=sel_family, acquisition=list_acquisition)

    def standard_event(record_id, timestamp, offset, *, deassert=False, sensor_type=1,
                       sensor_number=0x30, revision=4, event_type=1, data1=0, data2=0):
        return struct.pack("<HBIHBBBBBBB", record_id, 2, timestamp, 0x20, revision,
                           sensor_type, sensor_number, event_type | (0x80 if deassert else 0),
                           offset, data1, data2)

    def threshold_records(model):
        model.sel_records = [standard_event(index + 1, 1700000000, offset,
                                            deassert=offset % 2 == 1)
                             for index, offset in enumerate(range(12))]

    compare("list.threshold-transitions", ["sel", "list"], configure=threshold_records,
            family=sel_family, acquisition=list_acquisition)
    compare("list.threshold-transitions-csv", ["sel", "list"], configure=threshold_records,
            options=COMPACT, family=sel_family, acquisition=list_acquisition)

    def intrusion_records(model):
        model.sel_records = [standard_event(index + 1, 0xffffffff, offset,
                                            deassert=offset % 2 == 1, sensor_type=5,
                                            sensor_number=0x3a, event_type=0x6f)
                             for index, offset in enumerate(range(7))]

    compare("list.physical-security-offsets", ["sel", "list"], configure=intrusion_records,
            family=sel_family, acquisition=list_acquisition)
    compare("list.unknown-sensor-zero-number", ["sel", "list"],
            configure=lambda model: setattr(model, "sel_records", [
                standard_event(1, 1700000000, 9, sensor_type=45, sensor_number=0)]),
            family=sel_family, acquisition=list_acquisition)
    compare("list.standard-pre-init", ["sel", "list"],
            configure=lambda model: setattr(model, "sel_records", [standard_event(7, 42, 9)]),
            family=sel_family, acquisition=list_acquisition)

    def oem_without_timestamp(model):
        model.sel_records = [struct.pack("<HBI", 0x1234, 0xe0, 0) + bytes(range(9))]

    compare("list.oem-without-timestamp", ["sel", "list"], configure=oem_without_timestamp,
            family=sel_family, acquisition=list_acquisition)
    compare("list.oem-without-timestamp-csv", ["sel", "list"], configure=oem_without_timestamp,
            options=COMPACT, family=sel_family, acquisition=list_acquisition)
    compare("list.oem-absolute-time", ["sel", "list"],
            configure=lambda model: setattr(model, "sel_records", [
                struct.pack("<HBI", 0x1235, 0xc0, 1700000000) + bytes.fromhex("570100010203040506")]),
            family=sel_family, acquisition=list_acquisition)

    unsupported_records = [
        ("threshold-auxiliary", standard_event(1, 1700000000, 9, data1=1)),
        ("revision", standard_event(1, 1700000000, 9, revision=3)),
        ("reserved-psu-offset", standard_event(1, 1700000000, 8, sensor_type=8, event_type=0x6f)),
        ("kernel-panic", struct.pack("<HBI", 1, 0xf0, 0) + bytes(range(9))),
    ]
    for name, raw in unsupported_records:
        model = fixture.Diagnostics()
        model.sel_records = [raw]
        result, mid = run(model, True, ["sel", "list"])
        assert result.returncode != 0 and not result.stdout
        record(sel_family + "list.unsupported-" + name, "PASS_SAFE_LOCAL_BOUNDARY", [mid])

    for fault in ("sel-cli-limit", "sel-cycle", "sel-early", "sel-id", "sel-short",
                  "sel-changed", "sel-completion"):
        result, mid = run(fixture.Diagnostics(fault), True, ["sel", "list"])
        assert result.returncode != 0 and not result.stdout
        record(sel_family + "list." + fault, "PASS_NO_PARTIAL_INVENTORY", [mid])

    finish("Actual read-only FRU/SEL CLIs against fixed ipmitool; acquisition differences separately retained; no hardware contacted")



def sel_time_main(args, ipmitool, reference):
    from lan_cli_check import execute_cli

    command = ["sel", "time", "get"]
    cases = [
        ("clock-utc", 1700000000, "UTC", b"11/14/23 22:13:20 UTC\n"),
        ("clock-local", 1700000000, "America/New_York", b"11/14/23 17:13:20 EST\n"),
        ("relative", 65, "America/New_York", b"S+ 00:01:05\n"),
        ("unspecified", 0xffffffff, "UTC", b"Unspecified\n"),
    ]
    executions = []
    for name, stamp, timezone, expected in cases:
        for label, binary in (("moonipmi", args.moon_client), ("ipmitool", ipmitool)):
            model = fixture.Diagnostics()
            model.sel_clock_time = stamp
            result, trace, elapsed = execute_cli(binary, model, command, timezone=timezone,
                                                 max_exchanges=24)
            assert result.returncode == 0 and result.stdout == expected and not result.stderr, (
                name, label, result.returncode, result.stdout, result.stderr)
            assert trace["authenticated"] and trace["closed"], (name, label)
            assert trace["open_privilege"] == trace["rakp_role"] == 2, (name, label)
            allowed = {(6, 0x3b), (6, 0x3c), (0x0a, 0x48)}
            if label == "ipmitool":
                allowed |= {(6, 1), (0x2c, 0), (0x2c, 0x3e)}
            assert all((row["netfn"], row["command"]) in allowed for row in trace["commands"])
            reads = [row["request_data"] for row in trace["commands"]
                     if (row["netfn"], row["command"]) == (0x0a, 0x48)]
            assert reads == [""], (name, label, reads)
            executions.append({"case": name, "client": label, "stamp": stamp, "timezone": timezone,
                               "exit_code": result.returncode, "stdout_hex": result.stdout.hex(),
                               "stderr_hex": result.stderr.hex(), "trace": trace, "elapsed_seconds": elapsed})
        print(f"PASS {name}: {expected.decode().strip()}", flush=True)
    if args.output:
        with open(args.output, "w") as output:
            json.dump({"scope": "SEL clock read on a synthetic loopback BMC",
                       "reference": reference, "implementation": reference_profile.implementation(args.moon_client),
                       "executions": executions}, output, indent=2)
            output.write("\n")
    print(f"PASS: {len(executions)} executions / {len(cases)} SEL clock cases")


def dcmi_main(args, ipmitool, reference):
    from lan_cli_check import execute_cli
    from lan_print_cli_check import COMPACT

    executions, leaves = [], []

    def run(model, moon, command, *, options=None):
        result, trace, elapsed = execute_cli(args.moon_client if moon else ipmitool, model, command,
                                             options=options)
        allowed = {(6, 0x3b), (6, 0x3c), (0x2c, 1), (0x2c, 0x10)}
        if not moon:
            allowed |= {(6, 1), (0x2c, 0), (0x2c, 0x3e), (0x2c, 0x40)}
        assert all((row["netfn"], row["command"]) in allowed for row in trace["commands"])
        assert trace["open_privilege"] == 2 and trace["rakp_role"] == 2
        requests = [(row["command"], row["request_data"]) for row in trace["commands"]
                    if row["netfn"] == 0x2c and row["command"] in (1, 0x10)]
        assert requests == model.requests
        index = len(executions)
        executions.append({"id": index, "client": "moonipmi" if moon else "ipmitool", "argv": result.args,
                           "stdout_hex": result.stdout.hex(), "stderr_hex": result.stderr.hex(),
                           "exit_code": result.returncode, "trace": trace, "elapsed_seconds": elapsed})
        return result, index, requests

    def record(name, status, ids, **details):
        leaves.append({"id": "C22.dcmi." + name, "status": status, "executions": ids, **details})
        print(status + ": C22.dcmi." + name, flush=True)

    def compare(name, command, *, fault=None, configure=None, options=None, expected=None):
        if isinstance(expected, str):
            expected = expected.encode()
        models = [fixture.Dcmi(fault=fault), fixture.Dcmi(fault=fault)]
        if configure is not None:
            for model in models:
                configure(model)
        moon, mid, moon_requests = run(models[0], True, command, options=options)
        ref, rid, ref_requests = run(models[1], False, command, options=options)
        assert moon.returncode == ref.returncode == 0, (moon.returncode, ref.returncode, moon.stdout, ref.stdout, moon.stderr, ref.stderr)
        assert moon.stdout == ref.stdout and moon.stderr == ref.stderr, (moon.stdout, ref.stdout, moon.stderr, ref.stderr)
        if fault is None:
            assert moon.stderr == b""
        assert moon_requests == ref_requests
        if expected is not None:
            assert moon.stdout == expected, (moon.stdout, expected)
        record(name, "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])

    for command in (["dcmi", "discover"], ["dcmi", "get_temp_reading"]):
        compare(command[-1], command)
        compare(command[-1] + ".csv", command, options=COMPACT)

    def conformance_11(model):
        raw = bytearray(model.capabilities[1])
        raw[1], raw[2], raw[3] = 1, 1, 1
        model.capabilities[1] = bytes(raw)

    compare("discover.conformance-1.1", ["dcmi", "discover"], configure=conformance_11)

    def empty_masks(model):
        for selector in range(1, 5):
            raw = bytearray(model.capabilities[selector])
            raw[4:7] = bytes(3)
            model.capabilities[selector] = bytes(raw)

    compare("discover.empty-masks", ["dcmi", "discover"], configure=empty_masks)

    for fault in ("capability-error", "capability-conformance", "capability-revision"):
        models = [fixture.Dcmi(fault=fault), fixture.Dcmi(fault=fault)]
        moon, mid, _ = run(models[0], True, ["dcmi", "discover"])
        ref, rid, _ = run(models[1], False, ["dcmi", "discover"])
        assert moon.returncode != 0 and ref.returncode != 0 and not moon.stdout
        assert b"Mandatory platform capabilities" in ref.stdout
        if fault == "capability-revision":
            assert b"unsupported DCMI capabilities revision" in moon.stderr
            assert b"not compatible with this version" in ref.stderr
        record("discover." + fault, "DIVERGENT_PARTIAL_OUTPUT", [mid, rid],
               reference_prefix_hex=ref.stdout.hex())

    for fault in ("capability-short", "capability-extra"):
        models = [fixture.Dcmi(fault=fault), fixture.Dcmi(fault=fault)]
        moon, mid, _ = run(models[0], True, ["dcmi", "discover"])
        ref, rid, _ = run(models[1], False, ["dcmi", "discover"])
        assert moon.returncode != 0 and not moon.stdout and ref.returncode == 0
        record("discover." + fault, "DIVERGENT_RESPONSE_LENGTH", [mid, rid])

    compare("temperature.entity-completion-skipped", ["dcmi", "get_temp_reading"], fault="temperature-error")

    def empty_temperatures(model):
        model.temperatures = {0x40: [], 0x41: [], 0x42: []}

    compare("temperature.empty", ["dcmi", "get_temp_reading"], configure=empty_temperatures)

    def paged_temperatures(model):
        model.temperatures[0x40] = [(index, 20 + index) for index in range(1, 11)]

    compare("temperature.two-pages", ["dcmi", "get_temp_reading"], configure=paged_temperatures)

    for fault in ("temperature-short", "temperature-count", "temperature-count-change"):
        models = [fixture.Dcmi(fault=fault), fixture.Dcmi(fault=fault)]
        if fault == "temperature-count-change":
            for model in models:
                model.temperatures[0x40] = [(index, 20 + index) for index in range(1, 11)]
        moon, mid, _ = run(models[0], True, ["dcmi", "get_temp_reading"])
        ref, rid, _ = run(models[1], False, ["dcmi", "get_temp_reading"])
        assert moon.returncode != 0 and not moon.stdout
        if fault == "temperature-count-change":
            record("temperature." + fault, "DIVERGENT_PARTIAL_OUTPUT", [mid, rid],
                   reference_prefix_hex=ref.stdout.hex())
        else:
            record("temperature." + fault, "DIVERGENT_RESPONSE_LENGTH", [mid, rid],
                   reference_prefix_hex=ref.stdout.hex())

    assert len({leaf["id"] for leaf in leaves}) == len(leaves)
    summary = {status: sum(leaf["status"] == status for leaf in leaves) for status in sorted({leaf["status"] for leaf in leaves})}
    if args.output:
        with open(args.output, "w") as output:
            json.dump({"scope": "Actual DCMI discover/get_temp_reading CLIs against fixed ipmitool; strict layouts and completion-only entity skip; no hardware contacted",
                       "reference": reference, "implementation": reference_profile.implementation(args.moon_client),
                       "summary": summary, "leaves": leaves, "executions": executions}, output, indent=2)
            output.write("\n")
    print(f"PASS: {len(executions)} executions / {len(leaves)} leaves; {summary}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cli", action="store_true", help="compare cmd/moonipmi FRU/SEL CLIs instead of the SDK example")
    parser.add_argument("--fru-fields", action="store_true", help="compare BCD Plus and binary FRU fields")
    parser.add_argument("--sel-time", action="store_true", help="compare the read-only SEL clock CLI")
    parser.add_argument("--dcmi", action="store_true", help="compare cmd/moonipmi DCMI discover/get_temp_reading instead of the SDK example")
    parser.add_argument("--moon-client", required=True)
    parser.add_argument("--output")
    reference_profile.add_arguments(parser)
    args = parser.parse_args()
    ipmitool, reference = reference_profile.resolve(args)
    if args.dcmi:
        dcmi_main(args, ipmitool, reference)
        return
    if args.sel_time:
        sel_time_main(args, ipmitool, reference)
        return
    if args.cli or args.fru_fields:
        cli_main(args, ipmitool, reference)
        return
    version = reference["version"]
    results = []
    comparisons = []

    def compare(case_id, actual, expected, scope):
        assert actual == expected, (case_id, actual, expected)
        comparisons.append({"id": case_id, "status": "PASS_PROJECTION", "scope": scope,
                            "actual": actual.hex() if isinstance(actual, bytes) else actual,
                            "expected": expected.hex() if isinstance(expected, bytes) else expected})

    def success(mode, *, moon=False, word=False, fault=None):
        result, trace, elapsed = execute(args.moon_client if moon else ipmitool, mode,
                                        moon=moon, word=word, fault=fault)
        assert result.returncode == 0 and trace["closed"], (mode, result.stdout, result.stderr)
        if moon:
            allowed = {(6, 0x3b), (6, 0x3c), (0, 0), (0, 1), (0, 7), (10, 0x10), (10, 0x11), (10, 0x40), (10, 0x43)}
            assert all((c["netfn"], c["command"]) in allowed for c in trace["commands"])
            fru_reads = [bytes.fromhex(c["request_data"]) for c in trace["commands"] if (c["netfn"], c["command"]) == (10, 0x11)]
            assert all(0 < read[3] <= 16 for read in fru_reads)
        results.append({"client": "moonipmi" if moon else "ipmitool", "mode": mode, "word_access": word,
                        "fault": fault, "argv": result.args, "exit_code": result.returncode,
                        "output": result.stdout, "stderr": result.stderr, "trace": trace, "elapsed_seconds": elapsed})
        print(f"PASS: {'moonipmi' if moon else 'ipmitool'} {mode} word={word} fault={fault}")
        return result

    for variant in fixture.CHASSIS_VARIANTS:
        chassis = parsed(success("chassis", moon=True, fault=variant))[0]
        compare("C05.status." + variant, chassis_fields(chassis),
                fields(success("chassis status", fault=variant).stdout), "all printed chassis status fields; typed API projection")
    capabilities = bytes.fromhex(success("raw 0x00 0x00").stdout)
    compare("C05.capabilities.raw", [chassis[key] for key in ("flags", "fru_address", "sdr_address", "sel_address",
            "system_management_address", "bridge_address")], list(capabilities), "all six capability bytes via reference raw")
    for cause in range(12):
        variant = f"restart-{cause}"
        value = parsed(success("chassis", moon=True, fault=variant))[0]
        assert value["restart_cause"] == cause and value["restart_channel"] == 1
        compare(f"C05.restart-cause.{cause}", "System restart cause: " + value["restart_description"] + "\n",
                success("chassis restart_cause", fault=variant).stdout, "complete reference stdout versus documented description projection")
    for word in (False, True):
        inventory = parsed(success("fru", moon=True, word=word))
        assert [r["fields"] for r in inventory] == [fixture.CHASSIS_FIELDS, fixture.BOARD_FIELDS, fixture.PRODUCT_FIELDS]
        assert all(r["size_bytes"] == len(fixture.FRU) for r in inventory)
        assert inventory[0]["chassis_type"] == 23 and inventory[1]["manufacturing_minutes"] == 0
        output = success("fru print 0", word=word).stdout
        expected = {"Chassis Type": "Rack Mount Chassis", "Chassis Part Number": inventory[0]["fields"][0],
                    "Chassis Serial": inventory[0]["fields"][1], "Board Mfg Date": "Unspecified"}
        expected.update(zip(["Board Mfg", "Board Product", "Board Serial", "Board Part Number"], inventory[1]["fields"][:4]))
        expected.update(zip(["Product Manufacturer", "Product Name", "Product Part Number", "Product Version",
                             "Product Serial", "Product Asset Tag"], inventory[2]["fields"][:6]))
        compare("C12.print." + ("word" if word else "byte"), fields(output), expected,
                "all printed labels and values for the basic ASCII inventory; raw size and manufacturing epoch checked separately")
    for word in (False, True):
        assert parsed(success("fru", moon=True, word=word, fault="fru-short"))[2]["fields"] == fixture.PRODUCT_FIELDS
    records = parsed(success("sel", moon=True))
    assert records[0] == {"id": 1, "type": 2, "timestamp": 1700000000, "generator_id": 32,
        "revision": 4, "sensor_type": 1, "sensor_number": 48, "event_type": 1, "deassertion": False,
        "event_data": [9, 0, 0], "threshold": "Upper Critical going high"}
    assert records[1]["timestamp"] == 0xffffffff and records[1]["deassertion"] is True and records[1]["threshold"] is None
    assert bytes(records[2]["raw"]) == fixture.SEL_RECORDS[2]
    info = parsed(success("sel-info", moon=True))[0]
    assert info == {"version": 81, "entries": 3, "free_space": 65535, "last_addition": 1700000000,
                    "last_erase": 4294967295, "operations": 2}
    reference_info = fields(success("sel info").stdout)
    compare("C14.info.basic", reference_info, {
        "Version": "1.5 (v1.5, v2 compliant)", "Entries": str(info["entries"]),
        "Free Space": str(info["free_space"]) + " bytes or more", "Percent Used": "unknown",
        "Last Add Time": "11/14/23 22:13:20 UTC", "Last Del Time": "Not Available", "Overflow": "false", "Supported Cmds": "'Reserve'"},
        "all printed SEL info fields for fixed UTC fixture")
    info2 = parsed(success("sel-info", moon=True, fault="sel-version-2"))[0]
    assert info2 == {**info, "version": 2}
    compare("C14.info.version-2", fields(success("sel info", fault="sel-version-2").stdout), {
        **reference_info, "Version": "2.0 (v1.5, v2 compliant)"},
        "both accepted reference SEL version encodings; all other info fields unchanged")
    listing = success("sel list").stdout
    assert listing == (
        "   1 | 11/14/23 | 22:13:20 UTC | Temperature #0x30 | Upper Critical going high | Asserted\n"
        "   3 | Unspecified | Unspecified | Physical Security #0x3a | General Chassis intrusion | Deasserted\n"
        "   5 |  Pre-Init  |0000000000| OEM record c0 | 000157 | 010203040506\n")
    assert len(records) == len(fixture.SEL_RECORDS)
    for decoded, record in zip(records, fixture.SEL_RECORDS):
        if "raw" in decoded:
            moon_record = bytes(decoded["raw"])
        else:
            moon_record = struct.pack("<HBIHBBBBBBB", decoded["id"], decoded["type"], decoded["timestamp"],
                decoded["generator_id"], decoded["revision"], decoded["sensor_type"], decoded["sensor_number"],
                decoded["event_type"] | (0x80 if decoded["deassertion"] else 0), *decoded["event_data"])
        assert moon_record == record, "every typed field must preserve the independent fixture's bytes"
        response = bytes.fromhex(success(f"raw 0x0a 0x43 0 0 {record[0]} 0 0 255").stdout)
        compare(f"C14.get.raw.{record[0]}", response[2:], moon_record,
                "complete reference raw record versus bytes reconstructed from all moonipmi fields; independent fixture also checked")
    assert parsed(success("sel", moon=True, fault="sel-empty")) == []
    faults = {
        "fru-limit": "FRU inventory exceeds byte limit", "fru-zero": "FRU returned count",
        "fru-count": "FRU returned count", "fru-checksum": "FRU area checksum",
        "sel-limit": "SEL repository exceeds record limit", "sel-cycle": "SEL record identity",
        "sel-early": "SEL chain ended", "sel-id": "SEL record identity", "sel-short": "complete record",
        "sel-changed": "SEL repository changed", "sel-completion": "Get SEL Entry failed",
        "fru-timeout": "operation did not complete", "sel-timeout": "operation did not complete",
    }
    for fault, expected in faults.items():
        mode = fault if fault.endswith("timeout") else fault.split("-")[0]
        result, trace, elapsed = execute(args.moon_client, mode, moon=True, fault=fault)
        assert result.returncode != 0 and expected in result.stdout + result.stderr, (fault, result.stdout, result.stderr)
        assert not any(line.startswith("{") for line in result.stdout.splitlines()), "no partial inventory"
        if fault.endswith("limit"):
            assert not any((c["netfn"], c["command"]) in ((10, 0x11), (10, 0x43)) for c in trace["commands"])
        if fault.endswith("timeout"):
            assert elapsed < 1.5 and len(trace["commands"]) < 7, "overall deadline must stop traversal"
        results.append({"fault": fault, "result": "rejected", "argv": result.args, "exit_code": result.returncode,
                        "output": result.stdout, "stderr": result.stderr, "trace": trace, "elapsed_seconds": elapsed})
        print(f"PASS: {fault}: rejected without partial inventory")
    if args.output:
        with open(args.output, "w") as out:
            json.dump({"scope": "synthetic suite-17 loopback only; semantic projections are not full CLI/wire parity; no hardware validation",
                       "implementation": reference_profile.implementation(args.moon_client), "reference": reference, "baseline": version, "comparisons": comparisons, "results": results}, out, indent=2)
            out.write("\n")
    print(f"PASS: {len(comparisons)} differential projections; {len(results)} total executions including moon-only boundaries; no hardware contacted")


if __name__ == "__main__":
    main()
