#!/usr/bin/env python3
"""Compare actual chassis/power status CLI text, exits and reads on loopback."""
import argparse
import json
import os
from pathlib import Path
import struct

from lan_alert_check import destination, expected_requests as alert_requests, projection as alert_text
from lan_cli_check import execute_cli
from lan_discovery_check import Discovery, expected_requests as discovery_requests
from management_check import selftest_projection
from mc_cli_check import Status
from network_status_check import STATS, stats_projection, stats_value
import reference_profile


class Chassis:
    def __init__(self, raw, completion=0):
        self.raw, self.completion = raw, completion
        self.requests = []

    def command(self, netfn, command, request):
        if (netfn, command) == (0, 1):
            assert request == b""
            self.requests.append((netfn, command, ""))
            return self.raw, self.completion
        return None


class Policies:
    def __init__(self, raw, completion=0):
        self.raw, self.completion = raw, completion
        self.requests = []

    def command(self, netfn, command, request):
        if (netfn, command) == (0, 6):
            assert request == b"\x03", "only NO_CHANGE may be sent"
            self.requests.append((netfn, command, request.hex()))
            return self.raw, self.completion
        return None


class Restart:
    def __init__(self, raw, completion=0):
        self.raw, self.completion = raw, completion
        self.requests = []

    def command(self, netfn, command, request):
        if (netfn, command) == (0, 7):
            assert request == b""
            self.requests.append((netfn, command, ""))
            return self.raw, self.completion
        return None


class BootParameter:
    def __init__(self, raw, selector=0, completion=0, parameter=5):
        self.raw, self.selector, self.completion = raw, selector, completion
        self.parameter = parameter
        self.requests = []

    def command(self, netfn, command, request):
        if (netfn, command) == (0, 9):
            assert request == bytes([self.parameter, self.selector, 0])
            self.requests.append((netfn, command, request.hex()))
            return self.raw, self.completion
        return None


def check_iana_defaults(run, record, root):
    root.mkdir(parents=True, exist_ok=False)
    user = root / "user"
    user.mkdir()
    system = root / "system"
    system.mkdir()
    user_file, system_file = user / "enterprise-numbers", system / "enterprise-numbers"
    explicit = root / "explicit"
    system_data = b"343\n  System fixture vendor\n66051\n  System-only fixture\n"
    user_data = (b"header\n343\n  User fixture vendor\n343\n  Later duplicate\n"
                 b"66051 suffix\n  Byte \xff\x80\x00ignored\n8\n   Wrong indentation\n9\n Wrong indentation\n"
                 b"10\n  CR fixture\r\n11\n  \n0\n  Replaced zero\n1048575\n  Replaced reserved\n"
                 b"16777214\n  Registry debug fixture\n16777215\n  Max fixture vendor\n")
    system_file.write_bytes(system_data)
    user_file.write_bytes(user_data)
    explicit.write_bytes(system_data)

    def files():
        return {str(p): {"sha256": reference_profile.sha256(p), "bytes_hex": p.read_bytes().hex()}
                for p in (user_file, system_file, explicit) if p.is_file()}

    def pair(name, number, label, *, inherit=True, selected=None):
        raw = b"\xfe\x87\x00" + number.to_bytes(3, "little") + b"\x00\xff\x80fixture\x00!"
        command = ["chassis", "bootmbox", "get", "block", "0"]
        models = [BootParameter(raw, parameter=7), BootParameter(raw, parameter=7)]
        moon, mt, mid = run(models[0], True, command, iana_file=selected, inherit_user_home=inherit)
        # For the extension-priority case the reference deliberately uses its
        # system file, containing exactly the same supplied bytes as explicit.
        ref, rt, rid = run(models[1], False, command, inherit_user_home=inherit and selected is None)
        expected = (b"Boot parameter version: 254\nBoot parameter 7 is invalid/locked\nBoot parameter data: "
                    + raw[2:].hex().encode() + b"\n Selector       : 0\n IANA PEN       : "
                    + str(number).encode() + b" [" + label + b"]\n Block Data     : "
                    + raw[6:].hex().encode() + b"\n")
        assert moon.returncode == ref.returncode == 0 and moon.stderr == ref.stderr == b""
        assert moon.stdout == ref.stdout == expected and mt["closed"] and rt["closed"]
        assert models[0].requests == models[1].requests == [(0, 9, "070000")]
        record("X07.iana." + name, "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid], fixture_files=files())

    pair("system-known-without-home", 343, b"System fixture vendor", inherit=False)
    pair("system-unknown-without-home", 0x800001, b"Unknown (0x800001)", inherit=False)
    for number, label in [(343, b"User fixture vendor"), (66051, b"Byte \xff\x80"),
                          (8, b"Unknown (0x08)"), (9, b"Unknown (0x09)"), (10, b"CR fixture\r"),
                          (11, b""), (0, b"Unknown"), (0x0fffff, b"Unspecified"),
                          (0xfffffe, b"Registry debug fixture"), (0xffffff, b"Max fixture vendor")]:
        pair(f"user-{number:06x}", number, label)
    pair("explicit-extension-over-user", 343, b"System fixture vendor", selected=explicit)
    user_file.unlink()
    pair("missing-user-falls-back", 343, b"System fixture vendor")
    user.rmdir()
    user.write_bytes(b"not a directory")
    pair("user-enotdir-falls-back", 343, b"System fixture vendor")
    user.unlink()
    user.mkdir()
    for name, data in [("empty-user", b""), ("malformed-user", b"no numeric registry entries\n")]:
        user_file.write_bytes(data)
        models = [BootParameter(b"\x01\x07\x00\x57\x01\x00", parameter=7) for _ in range(2)]
        command = ["chassis", "bootparam", "get", "7"]
        moon, mt, mid = run(models[0], True, command, inherit_user_home=True)
        ref, rt, rid = run(models[1], False, command, inherit_user_home=True)
        assert moon.returncode == 0 and not moon.stderr and mt["closed"]
        assert b"343 [Unknown (0x157)]" in moon.stdout and models[0].requests == [(0, 9, "070000")]
        assert ref.returncode == 1 and not ref.stdout and b"Failed to initialize the OEM info dictionary" in ref.stderr
        assert not rt["authenticated"] and not rt["commands"] and not models[1].requests
        record("X07.iana." + name, "DIFFERENCE_RETAINED", [mid, rid], fixture_files=files(),
               reason="opened empty/malformed user table does not fall back; reference fails initialization, Moon keeps fixed/unknown fallback")
    user_file.unlink()
    system_file.unlink()
    model = BootParameter(b"\x01\x07\x00\x57\x01\x00", parameter=7)
    moon, trace, mid = run(model, True, ["chassis", "bootparam", "get", "7"], inherit_user_home=True)
    assert moon.returncode == 0 and b"343 [Unknown (0x157)]" in moon.stdout and trace["closed"]
    record("X07.iana.no-files", "PASS_MOON_LOCAL_BOUNDARY_ONLY", [mid], fixture_files=files(),
           reason="missing-file diagnostics/failure behavior not aligned; do not invoke upstream's unchecked missing-registry allocation path")
    system_file.write_bytes(system_data)
    user_file.write_bytes(user_data)
    for name, command, selected in [
            ("explicit-unreadable", ["chassis", "bootparam", "get", "7"], root / "missing-explicit"),
            ("write-rejected", ["chassis", "bootmbox", "set", "block", "0"], None)]:
        model = BootParameter(b"\x01\x07\x01", parameter=7)
        moon, trace, mid = run(model, True, command, iana_file=selected, inherit_user_home=True)
        assert moon.returncode == 1 and not moon.stdout and not trace["commands"] and not trace["authenticated"]
        record("X07.iana." + name, "PASS_MOON_LOCAL_BOUNDARY_ONLY", [mid], fixture_files=files())
    for parameter, raw in [(0, b"\x01\x00\xfe"), (6, bytes.fromhex("ff86feefcdab89ffffffffaa"))]:
        models = [BootParameter(raw, parameter=parameter), BootParameter(raw, parameter=parameter)]
        command = ["chassis", "bootparam", "get", str(parameter)]
        moon, mt, mid = run(models[0], True, command)
        ref, rt, rid = run(models[1], False, command)
        assert moon.returncode == ref.returncode == 0 and moon.stdout == ref.stdout and moon.stderr == ref.stderr == b""
        assert mt["closed"] and rt["closed"] and models[0].requests == models[1].requests == [(0, 9, bytes([parameter, 0, 0]).hex())]
        record(f"X07.iana.regression-{parameter}", "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid], fixture_files=files())


def check_boot_mailbox(run, record, iana_file):
    assert iana_file.read_bytes() == b"343\n  Synthetic fixture vendor\n", "use the pinned synthetic registry"
    cases = []
    for number in (0, 343, 1, 0x010203, 0x0fffff, 0xfffffe, 0xffffff):
        raw = b"\xfe\x87\x00" + number.to_bytes(3, "little") + b"\x00\xff\x80MOON\x00mock!"
        for alias in (False, True):
            command = ["chassis", "bootmbox", "get", "block", "0"] if alias else ["chassis", "bootparam", "get", "7"]
            cases.append((f"iana-{number:06x}-{'alias' if alias else 'parameter'}", raw, command, 0, None, iana_file))
    for name, requested, reported, content in [
        ("first", 1, 1, bytes(range(16))), ("127", 127, 127, bytes(range(16))),
        ("128-extra", 128, 128, bytes(range(20))), ("255-empty", 255, 255, b""),
        ("reported-zero", 1, 0, b"\x57\x01\x00" + bytes(range(13))),
        ("reported-other", 0, 2, bytes(range(16))),
    ]:
        raw = bytes([0, 7, reported]) + content
        for alias in (False, True):
            command = (["chassis", "bootmbox", "get", "block", str(requested)] if alias
                       else ["chassis", "bootparam", "get", "7", str(requested)])
            cases.append((name + ("-alias" if alias else "-parameter"), raw, command, requested, None, iana_file))
    compact = ["-cE", "-Ilanplus", "-C17", "-LUSER+", "-Utester", "-H127.0.0.1", "-p{port}", "-N1", "-R1", "--"]
    for selector in (127, 128, 255):
        cases.append((f"masked-selector-{selector}", b"\xff\x87\x00\x57\x01\x00", ["chassis", "bootparam", "get",
                      " \t+0X87", f"0{selector:o}", "255", "set", "bootflag", "pxe"], selector, compact, iana_file))
    for value in (256, 32767):
        cases.append((f"alias-short-{value}", b"\x01\x07\xff\x00\x80\xff", ["chassis", "bootmbox", "get", "block",
                      str(value), "set", "power", "off"], value & 255, compact, iana_file))
    cases.append(("no-registry-unknown", b"\x01\x07\x00\x01\x00\x00", ["chassis", "bootparam", "get", "7"], 0, None, None))
    for name, raw, command, selector, options, registry in cases:
        models = [BootParameter(raw, selector, parameter=7), BootParameter(raw, selector, parameter=7)]
        moon, mt, mid = run(models[0], True, command, options=options, iana_file=registry)
        ref, rt, rid = run(models[1], False, command, options=options)
        assert moon.returncode == ref.returncode == 0 and moon.stdout == ref.stdout and moon.stderr == ref.stderr == b""
        assert mt["closed"] and rt["closed"] and models[0].requests == models[1].requests == [(0, 9, bytes([7, selector, 0]).hex())]
        block = raw[2]
        text = (f"Boot parameter version: {raw[0]}\nBoot parameter 7 is {'invalid/locked' if raw[1] & 128 else 'valid/unlocked'}\n"
                f"Boot parameter data: {raw[2:].hex()}\n Selector       : {block}\n")
        if block == 0:
            number = int.from_bytes(raw[3:6], "little")
            vendor = {0: "Unknown", 343: "Synthetic fixture vendor", 0x0fffff: "Unspecified",
                      0xfffffe: "A Debug Assisting Company, Ltd."}.get(number, f"Unknown (0x{number:02X})")
            text += f" IANA PEN       : {number} [{vendor}]\n"
        text += " Block Data     : " + (raw[6:] if block == 0 else raw[3:]).hex() + "\n"
        assert moon.stdout == text.encode()
        record("C05.cli.mailbox." + name, "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid],
               scope="actual complete explicit-single-block hex CLI including names under the selected synthetic registry; not earlier SDK projection or default discovery/text/enumeration acceptance")
    for parameter, raw in [(0, b"\x01\x00\xfe"), (5, bytes.fromhex("fe85a1d6bc0f90aa")),
                           (6, bytes.fromhex("ff86feefcdab89ffffffffaa"))]:
        models = [BootParameter(raw, parameter=parameter), BootParameter(raw, parameter=parameter)]
        command = ["chassis", "bootparam", "get", str(parameter)]
        moon, mt, mid = run(models[0], True, command)
        ref, rt, rid = run(models[1], False, command)
        assert moon.returncode == ref.returncode == 0 and moon.stdout == ref.stdout and moon.stderr == ref.stderr == b""
        assert mt["closed"] and rt["closed"] and models[0].requests == models[1].requests == [(0, 9, bytes([parameter, 0, 0]).hex())]
        record(f"C05.cli.mailbox.regression.parameter-{parameter}", "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])
    for name, raw, completion in [("unsupported", b"", 0x80), ("denied", b"", 0xd4),
                                  ("other-layout", bytes.fromhex("0106000000000000000000"), 0)]:
        models = [BootParameter(raw, completion=completion, parameter=7), BootParameter(raw, completion=completion, parameter=7)]
        command = ["chassis", "bootparam", "get", "7"]
        moon, mt, mid = run(models[0], True, command, iana_file=iana_file)
        ref, rt, rid = run(models[1], False, command)
        assert moon.returncode == 1 and not moon.stdout and moon.stderr.startswith(b"moonipmi: ") and not mt["closed"] and rt["closed"]
        assert models[0].requests == models[1].requests == [(0, 9, "070000")]
        assert ref.returncode == (1 if completion else 0) and bool(ref.stdout) == (not completion) and bool(ref.stderr) == bool(completion)
        record("C05.cli.mailbox." + name, "DIFFERENCE_RETAINED", [mid, rid],
               reason="existing required layout and completion diagnostics/local abort versus reference remote close")
    raw = b"\x01\x07\x00\x57\x01\x00"
    models = [BootParameter(raw, parameter=7), BootParameter(raw, parameter=7)]
    command = ["chassis", "bootparam", "get", "7"]
    moon, mt, mid = run(models[0], True, command)
    ref, rt, rid = run(models[1], False, command)
    assert moon.returncode == ref.returncode == 0 and moon.stderr == ref.stderr == b"" and mt["closed"] and rt["closed"]
    assert b" IANA PEN       : 343 [Unknown (0x157)]\n" in moon.stdout
    assert moon.stdout.replace(b"Unknown (0x157)", b"Synthetic fixture vendor") == ref.stdout
    assert models[0].requests == models[1].requests == [(0, 9, "070000")]
    record("C05.cli.mailbox.no-default-registry", "DIFFERENCE_RETAINED", [mid, rid],
           reason="without IPMI_IANA_FILE the minimal CLI uses fixed/unknown names; reference discovers its configured registry; default paths/data/failure behavior remain unimplemented")
    for name, raw in [("header-0", b""), ("header-1", b"\x01"), ("selector", b"\x01\x07")]+[
            (f"iana-{n}", b"\x01\x07\x00" + bytes(n)) for n in range(3)]:
        model = BootParameter(raw, parameter=7)
        moon, trace, mid = run(model, True, ["chassis", "bootparam", "get", "7"], iana_file=iana_file)
        assert moon.returncode == 1 and not moon.stdout and moon.stderr.startswith(b"moonipmi: ") and not trace["closed"]
        assert model.requests == [(0, 9, "070000")]
        record("C05.cli.mailbox.local." + name, "PASS_MOON_LOCAL_BOUNDARY_ONLY", [mid], reason="missing fields; no unchecked reference reads executed")
    for name, command in [
        ("enumeration", ["bootmbox", "get"]), ("text", ["bootmbox", "get", "text", "block", "0"]),
        ("negative", ["bootmbox", "get", "block", "-1"]), ("short-overflow", ["bootmbox", "get", "block", "32768"]),
        ("missing-block", ["bootmbox", "get", "block"]), ("mailbox-write", ["bootmbox", "set", "block", "0"]),
        ("reserved", ["bootparam", "get", "8"]), ("parameter-overflow", ["bootparam", "get", "256"]),
        ("selector-overflow", ["bootparam", "get", "7", "256"]), ("boot-write", ["bootparam", "set", "bootflag", "pxe"]),
        ("bootdev", ["bootdev", "pxe"]),
    ]:
        model = BootParameter(b"\x01\x07\x01", parameter=7)
        moon, trace, mid = run(model, True, ["chassis"] + command)
        assert moon.returncode == 1 and not moon.stdout and moon.stderr.startswith(b"moonipmi: ")
        assert not trace["commands"] and not trace["authenticated"] and not model.requests
        record("C05.cli.mailbox.rejected." + name, "PASS_MOON_LOCAL_BOUNDARY_ONLY", [mid])


def check_boot_initiator(run, record):
    command = ["chassis", "bootparam", "get"]
    stamps = [("zero", 0), ("one", 1), ("relative-day-end", 86399), ("relative-day", 86400),
              ("relative-max", 0x1fffffff), ("epoch-boundary", 0x20000000), ("epoch-after", 0x20000001),
              ("leap-day", 951827696), ("2020", 1577836800), ("signed-max", 0x7fffffff),
              ("signed-high", 0x80000000), ("unsigned-max-valid", 0xfffffffe), ("unspecified", 0xffffffff)]
    ids = (0, 1, 0x7fffffff, 0x80000000, 0xffffffff, 0x12345678, 0x89abcdef)
    cases = [(name, bytes([1, 6, (index * 19) & 255]) + struct.pack("<II", ids[index % len(ids)], stamp),
              ["6"], 0, None, "UTC") for index, (name, stamp) in enumerate(stamps)]
    compact = ["-cE", "-Ilanplus", "-C17", "-LUSER+", "-Utester", "-H127.0.0.1", "-p{port}", "-N1", "-R1", "--"]
    for selector in (127, 128, 255):
        raw = bytes([0xfe, 0x86, 0xff]) + struct.pack("<II", 0xfedcba98, 1577836800) + b"\xaa\x55"
        cases.append((f"selector-{selector}", raw, [" \t+0X86", f"0{selector:o}", "255", "set", "bootflag", "pxe"],
                      selector, compact, "UTC"))
    dst = "EST5EDT,M3.2.0/2,M11.1.0/2"
    for name, stamp, timezone in [("relative-local-zone", 0x1fffffff, "EST5"),
                                  ("boundary-local-zone", 0x20000000, "EST5"),
                                  ("epoch-local-zone", 0x20000001, "EST5"),
                                  ("positive-zone", 1577836800, "JST-9"),
                                  ("dst-winter", 1577836800, dst), ("dst-summer", 1593561600, dst)]:
        raw = b"\x01\x06\xf1" + struct.pack("<II", 0x80000001, stamp)
        cases.append((name, raw, ["0206", "0x11"], 17, None, timezone))
    for name, raw, argv, selector, options, timezone in cases:
        models = [BootParameter(raw, selector, parameter=6), BootParameter(raw, selector, parameter=6)]
        moon, mt, mid = run(models[0], True, command + argv, options=options, timezone=timezone)
        ref, rt, rid = run(models[1], False, command + argv, options=options, timezone=timezone)
        assert moon.returncode == ref.returncode == 0 and moon.stdout == ref.stdout
        assert moon.stderr == ref.stderr == b"" and mt["closed"] and rt["closed"]
        session, stamp = struct.unpack("<II", raw[3:11])
        header = (f"Boot parameter version: {raw[0]}\nBoot parameter 6 is "
                  f"{'invalid/locked' if raw[1] & 128 else 'valid/unlocked'}\nBoot parameter data: {raw[2:].hex()}\n"
                  f" Boot Initiator Info :\n    Channel Number : {raw[2] & 15}\n    Session Id     : {session:08X}h\n"
                  "    Timestamp      : ").encode()
        assert moon.stdout.startswith(header) and moon.stdout.endswith(b"\n")
        assert models[0].requests == models[1].requests == [(0, 9, bytes([6, selector, 0]).hex())]
        record("C05.cli.boot-initiator." + name, "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid],
               scope="actual parameter-6 CLI complete bytes/exit/single-read; C locale with explicit timezone, no protected hardware data")
    for parameter, raw in [(0, b"\x01\x00\xfe"), (4, b"\x01\x04\xff\x00"),
                            (5, bytes.fromhex("fe85a1d6bc0f90aabb"))]:
        models = [BootParameter(raw, parameter=parameter), BootParameter(raw, parameter=parameter)]
        moon, mt, mid = run(models[0], True, command + [str(parameter)])
        ref, rt, rid = run(models[1], False, command + [str(parameter)])
        assert moon.returncode == ref.returncode == 0 and moon.stdout == ref.stdout
        assert moon.stderr == ref.stderr == b"" and mt["closed"] and rt["closed"]
        assert models[0].requests == models[1].requests == [(0, 9, bytes([parameter, 0, 0]).hex())]
        record(f"C05.cli.boot-initiator.regression.parameter-{parameter}", "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])
    models = [Discovery("stats"), Discovery("stats")]
    moon, mt, mid = run(models[0], True, ["lan", "stats", "get"])
    ref, rt, rid = run(models[1], False, ["lan", "stats", "get"])
    assert moon.returncode == ref.returncode == 0 and mt["closed"] and rt["closed"]
    assert moon.stdout == ref.stdout == stats_projection(stats_value(STATS)) and moon.stderr == ref.stderr == b""
    assert models[0].requests == models[1].requests == discovery_requests(models[0])[0]
    record("C04.cli.boot-initiator.regression.stats", "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])

    for name, parameter, raw, completion in [("unsupported", 6, b"", 0x80), ("denied", 6, b"", 0xd4),
                                            ("other-reported-layout", 6, b"\x01\x00\x00", 0),
                                            ("flags-four-data-bytes", 5, b"\x01\x05" + bytes(4), 0),
                                            ("flags-other-layout", 5, b"\x01\x04\x00\x1f", 0)]:
        models = [BootParameter(raw, completion=completion, parameter=parameter),
                  BootParameter(raw, completion=completion, parameter=parameter)]
        moon, mt, mid = run(models[0], True, command + [str(parameter)])
        ref, rt, rid = run(models[1], False, command + [str(parameter)])
        assert moon.returncode == 1 and not moon.stdout and moon.stderr.startswith(b"moonipmi: ") and not mt["closed"]
        assert models[0].requests == models[1].requests == [(0, 9, bytes([parameter, 0, 0]).hex())] and rt["closed"]
        assert ref.returncode == (1 if completion else 0)
        assert bool(ref.stdout) == (not completion)
        assert bool(ref.stderr) == bool(completion)
        record("C05.cli.boot-initiator." + name, "DIFFERENCE_RETAINED", [mid, rid],
               reason="Existing length/reported-layout checks before stdout, completion diagnostics and local abort versus reference remote close; Operator hardware permission remains unverified")
    for name, raw in [("header-0", b""), ("header-1", b"\x01")] + [
            (f"data-{n}", b"\x01\x06" + bytes(n)) for n in range(9)]:
        model = BootParameter(raw, parameter=6)
        moon, trace, mid = run(model, True, command + ["6"])
        assert moon.returncode == 1 and not moon.stdout and moon.stderr.startswith(b"moonipmi: ") and not trace["closed"]
        assert model.requests == [(0, 9, "060000")]
        record("C05.cli.boot-initiator.local." + name, "PASS_MOON_LOCAL_BOUNDARY_ONLY", [mid],
               reason="Required header/nine data bytes missing; unchecked reference reads not executed")
    for name, argv in [("unsupported-parameter", command + ["9"]), ("reserved", command + ["8"]),
                       ("masked-reserved", command + ["255"]), ("parameter-overflow", command + ["256"]),
                       ("selector-overflow", command + ["6", "256"]), ("missing-parameter", command),
                       ("case-sensitive", ["chassis", "bootparam", "GET", "6"]),
                       ("set-control", ["chassis", "bootparam", "set", "bootflag", "pxe"]),
                       ("bootdev-control", ["chassis", "bootdev", "pxe"])]:
        model = BootParameter(b"\x01\x06" + bytes(9), parameter=6)
        moon, trace, mid = run(model, True, argv)
        assert moon.returncode == 1 and not moon.stdout and moon.stderr.startswith(b"moonipmi: ")
        assert not trace["commands"] and not trace["authenticated"] and not model.requests
        record("C05.cli.boot-initiator.rejected." + name, "PASS_MOON_LOCAL_BOUNDARY_ONLY", [mid])


def check_boot_state(run, record):
    command = ["chassis", "bootparam", "get"]
    compact = ["-cE", "-Ilanplus", "-C17", "-LUSER+", "-Utester", "-H127.0.0.1", "-p{port}", "-N1", "-R1", "--"]
    values = {0: [bytes([0xfc | value]) for value in range(4)],
              1: [bytes([value]) for value in (0, 1, 127, 128, 255)],
              2: [bytes([0xfc | value]) for value in range(4)],
              3: [bytes([value]) for value in (0, 1, 2, 4, 8, 16, 31, 0xe0, 0xff)],
              4: [bytes(pair) for pair in ((255, 0), (0, 1), (31, 2), (255, 4), (170, 8),
                                           (85, 16), (0, 31), (255, 0xe0), (18, 255))]}
    cases = [(f"parameter-{parameter}.{data.hex()}", parameter, bytes([1, parameter]) + data,
              [str(parameter)], 0, None) for parameter, rows in values.items() for data in rows]
    for parameter, selector in enumerate((0, 1, 127, 128, 255)):
        cases.append((f"parameter-{parameter}.masked-extra", parameter,
                      bytes([0xfe, 0x80 | parameter, 0xff, 0x15, 0xaa, 0x55]),
                      [f" \t+0X{parameter + 128:02X}", f"0{selector:o}", "255", "set", "bootflag", "pxe"], selector, compact))
    for name, parameter, raw, argv, selector, options in cases:
        models = [BootParameter(raw, selector, parameter=parameter), BootParameter(raw, selector, parameter=parameter)]
        moon, mt, mid = run(models[0], True, command + argv, options=options)
        ref, rt, rid = run(models[1], False, command + argv, options=options)
        assert moon.returncode == ref.returncode == 0 and moon.stdout == ref.stdout
        assert moon.stderr == ref.stderr == b"" and mt["closed"] and rt["closed"]
        header = (f"Boot parameter version: {raw[0]}\nBoot parameter {parameter} is "
                  f"{'invalid/locked' if raw[1] & 128 else 'valid/unlocked'}\nBoot parameter data: {raw[2:].hex()}\n").encode()
        assert moon.stdout.startswith(header) and moon.stdout.endswith(b"\n")
        assert models[0].requests == models[1].requests == [(0, 9, bytes([parameter, selector, 0]).hex())]
        record("C05.cli.boot-state." + name, "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid],
               scope="actual parameter 0..4 CLI, complete stdout/stderr/exit and one read; no state changes")

    for name, raw in [("zero", b"\x01\x05" + bytes(5)), ("extra", bytes.fromhex("fe85a1d6bc0f90aabb"))]:
        models = [BootParameter(raw), BootParameter(raw)]
        moon, mt, mid = run(models[0], True, command + ["5"])
        ref, rt, rid = run(models[1], False, command + ["5"])
        assert moon.returncode == ref.returncode == 0 and moon.stdout == ref.stdout
        assert moon.stderr == ref.stderr == b"" and mt["closed"] and rt["closed"]
        assert models[0].requests == models[1].requests == [(0, 9, "050000")]
        record("C05.cli.boot-state.regression.flags-" + name, "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])
    raw = b"\x6b\x06\x09\x5a"
    models = [Chassis(raw), Chassis(raw)]
    moon, mt, mid = run(models[0], True, ["chassis", "status"])
    ref, rt, rid = run(models[1], False, ["chassis", "status"])
    assert moon.returncode == ref.returncode == 0 and moon.stdout == ref.stdout == expected(raw)
    assert moon.stderr == ref.stderr == b"" and mt["closed"] and rt["closed"]
    assert models[0].requests == models[1].requests == [(0, 1, "")]
    record("C05.cli.boot-state.regression.status", "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])
    models = [Discovery("stats"), Discovery("stats")]
    moon, mt, mid = run(models[0], True, ["lan", "stats", "get"])
    ref, rt, rid = run(models[1], False, ["lan", "stats", "get"])
    assert moon.returncode == ref.returncode == 0 and mt["closed"] and rt["closed"]
    assert moon.stdout == ref.stdout == stats_projection(stats_value(STATS)) and moon.stderr == ref.stderr == b""
    assert models[0].requests == models[1].requests == discovery_requests(models[0])[0]
    record("C04.cli.boot-state.regression.stats", "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])

    for name, parameter, raw, completion in [("unsupported", 0, b"", 0x80), ("denied", 4, b"", 0xd4),
                                            ("flags-four-data-bytes", 5, b"\x01\x05" + bytes(4), 0),
                                            ("flags-other-layout", 5, b"\x01\x04\x00\x1f", 0),
                                            ("state-other-layout", 0, b"\x01\x01\x05", 0)]:
        models = [BootParameter(raw, completion=completion, parameter=parameter),
                  BootParameter(raw, completion=completion, parameter=parameter)]
        moon, mt, mid = run(models[0], True, command + [str(parameter)])
        ref, rt, rid = run(models[1], False, command + [str(parameter)])
        assert moon.returncode == 1 and not moon.stdout and moon.stderr.startswith(b"moonipmi: ") and not mt["closed"]
        assert models[0].requests == models[1].requests == [(0, 9, bytes([parameter, 0, 0]).hex())] and rt["closed"]
        if completion:
            assert ref.returncode == 1 and not ref.stdout and ref.stderr
            reason = "Existing completion diagnostics/local abort versus reference remote close; Operator hardware privilege remains unverified"
        else:
            assert ref.returncode == 0 and ref.stdout and not ref.stderr
            reason = "Required five-byte flags/requested layout differs from reference prefix/reported-layout interpretation; no partial-output/cleanup parity"
        record("C05.cli.boot-state." + name, "DIFFERENCE_RETAINED", [mid, rid], reason=reason)

    short = [("header-0", 0, b""), ("header-1", 0, b"\x01")]
    short += [(f"parameter-{parameter}.empty", parameter, bytes([1, parameter])) for parameter in range(5)]
    short.append(("parameter-4.one-byte", 4, b"\x01\x04\x1f"))
    for name, parameter, raw in short:
        model = BootParameter(raw, parameter=parameter)
        moon, trace, mid = run(model, True, command + [str(parameter)])
        assert moon.returncode == 1 and not moon.stdout and moon.stderr.startswith(b"moonipmi: ") and not trace["closed"]
        assert model.requests == [(0, 9, bytes([parameter, 0, 0]).hex())]
        record("C05.cli.boot-state.local." + name, "PASS_MOON_LOCAL_BOUNDARY_ONLY", [mid],
               reason="Required header/data missing; no unchecked reference reads executed")
    for name, argv in [("missing-parameter", command), ("unsupported-parameter", command + ["8"]), ("reserved-9", command + ["9"]),
                       ("reserved", command + ["127"]), ("masked-reserved", command + ["255"]),
                       ("parameter-overflow", command + ["256"]), ("selector-overflow", command + ["0", "256"]),
                       ("case-sensitive", ["chassis", "bootparam", "GET", "0"]),
                       ("set-control", ["chassis", "bootparam", "set", "bootflag", "pxe"]),
                       ("bootdev-control", ["chassis", "bootdev", "pxe"])]:
        model = BootParameter(b"\x01\x00\x00", parameter=0)
        moon, trace, mid = run(model, True, argv)
        assert moon.returncode == 1 and not moon.stdout and moon.stderr.startswith(b"moonipmi: ")
        assert not trace["commands"] and not trace["authenticated"] and not model.requests
        record("C05.cli.boot-state.rejected." + name, "PASS_MOON_LOCAL_BOUNDARY_ONLY", [mid])


def check_boot_flags(run, record):
    command = ["chassis", "bootparam", "get"]
    compact = ["-cE", "-Ilanplus", "-C17", "-LUSER+", "-Utester", "-H127.0.0.1", "-p{port}", "-N1", "-R1", "--"]
    cases = [(f"device-{device:02x}", bytes([1, 5, 0xe0, device << 2,
              ((device % 4) << 5) | (device % 4), (device % 8) | 8, device]), ["5"], 0, None)
             for device in range(16)]
    cases += [("zero", b"\x01\x05" + bytes(5), ["5"], 0, None),
              ("all-bits-locked", b"\xff\x85" + bytes([255]) * 5, ["5"], 0, None),
              ("extra-reserved", bytes.fromhex("fe85e0c7dc0a9faabb"), ["5"], 0, None),
              ("csv-masked-trailing", bytes.fromhex("00058004000100"), ["0x85", "0xff", "255", "power", "reset"], 255, compact),
              ("octal-selectors", b"\x01\x05" + bytes(5), ["0205", "0377"], 255, None),
              ("signed-space-selectors", bytes.fromhex("0105a1d6bc0f90"), [" \t+0x85", " \t+0XFF"], 255, None)]
    for name, raw, argv, selector, options in cases:
        models = [BootParameter(raw, selector), BootParameter(raw, selector)]
        moon, mt, mid = run(models[0], True, command + argv, options=options)
        ref, rt, rid = run(models[1], False, command + argv, options=options)
        assert moon.returncode == ref.returncode == 0 and moon.stdout == ref.stdout
        assert moon.stderr == ref.stderr == b"" and mt["closed"] and rt["closed"]
        header = (f"Boot parameter version: {raw[0]}\nBoot parameter 5 is "
                  f"{'invalid/locked' if raw[1] & 128 else 'valid/unlocked'}\nBoot parameter data: {raw[2:].hex()}\n Boot Flags :\n").encode()
        assert moon.stdout.startswith(header) and moon.stdout.endswith(b"\n")
        assert models[0].requests == models[1].requests == [(0, 9, bytes([5, selector, 0]).hex())]
        record("C05.cli.boot-flags." + name, "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid],
               scope="actual parameter-5 CLI, complete stdout/stderr/exit and single read; not the earlier library text projection")

    raw = b"\x6b\x06\x09\x5a"
    models = [Chassis(raw), Chassis(raw)]
    moon, mt, mid = run(models[0], True, ["chassis", "status"])
    ref, rt, rid = run(models[1], False, ["chassis", "status"])
    assert moon.returncode == ref.returncode == 0 and moon.stdout == ref.stdout == expected(raw)
    assert moon.stderr == ref.stderr == b"" and mt["closed"] and rt["closed"]
    assert models[0].requests == models[1].requests == [(0, 1, "")]
    record("C05.cli.boot-regression.status", "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])

    models = [Restart(b"\xfc\xff"), Restart(b"\xfc\xff")]
    moon, mt, mid = run(models[0], True, ["chassis", "restart_cause"])
    ref, rt, rid = run(models[1], False, ["chassis", "restart_cause"])
    assert moon.returncode == ref.returncode == 0 and moon.stdout == ref.stdout == restart_expected(b"\xfc\xff")
    assert moon.stderr == ref.stderr == b"" and mt["closed"] and rt["closed"]
    assert models[0].requests == models[1].requests == [(0, 7, "")]
    record("C05.cli.boot-regression.restart-cause", "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])

    models = [Status("self-test", b"\x57\xa5"), Status("self-test", b"\x57\xa5")]
    moon, mt, mid = run(models[0], True, ["mc", "selftest"])
    ref, rt, rid = run(models[1], False, ["mc", "selftest"])
    text, code = selftest_projection({"code": 0x57, "detail": 0xa5, "status": "corrupted", "corruption_flags": 0xa5})
    assert moon.returncode == ref.returncode == code == 1 and mt["closed"] and rt["closed"]
    assert moon.stdout == ref.stdout == text.encode() and moon.stderr == ref.stderr == b""
    assert models[0].requests == models[1].requests == [(6, 4, "")]
    record("C08.cli.boot-regression.selftest", "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])

    models = [Discovery("stats"), Discovery("stats")]
    moon, mt, mid = run(models[0], True, ["lan", "stats", "get"])
    ref, rt, rid = run(models[1], False, ["lan", "stats", "get"])
    assert moon.returncode == ref.returncode == 0 and mt["closed"] and rt["closed"]
    assert moon.stdout == ref.stdout == stats_projection(stats_value(STATS)) and moon.stderr == ref.stderr == b""
    assert models[0].requests == models[1].requests == discovery_requests(models[0])[0]
    record("C04.cli.boot-regression.stats", "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])

    for name, raw, completion in [("unsupported", b"", 0x80), ("denied", b"", 0xd4),
                                  ("four-data-bytes", b"\x01\x05" + bytes(4), 0),
                                  ("other-reported-layout", b"\x01\x04\x00\x1f", 0)]:
        models = [BootParameter(raw, completion=completion), BootParameter(raw, completion=completion)]
        moon, mt, mid = run(models[0], True, command + ["5"])
        ref, rt, rid = run(models[1], False, command + ["5"])
        assert moon.returncode == 1 and not moon.stdout and moon.stderr.startswith(b"moonipmi: ") and not mt["closed"]
        assert models[0].requests == models[1].requests == [(0, 9, "050000")] and rt["closed"]
        if completion:
            assert ref.returncode == 1 and not ref.stdout and ref.stderr
            reason = "Existing completion diagnostics and local abort differ from reference remote close; Operator hardware permission unverified"
        else:
            assert ref.returncode == 0 and ref.stdout.startswith(b"Boot parameter version: 1\n") and not ref.stderr
            reason = "Existing parameter-5/five-byte decoder rejects before stdout; reference prints four-byte flags or another reported layout; no partial output/cleanup parity"
        record("C05.cli.boot-flags." + name, "DIFFERENCE_RETAINED", [mid, rid], reason=reason)

    local = [("header-0", b""), ("header-1", b"\x01")]
    local += [(f"flags-{n}", b"\x01\x05" + bytes(n)) for n in range(4)]
    for name, raw in local:
        model = BootParameter(raw)
        moon, trace, mid = run(model, True, command + ["5"])
        assert moon.returncode == 1 and not moon.stdout and moon.stderr.startswith(b"moonipmi: ") and not trace["closed"]
        assert model.requests == [(0, 9, "050000")]
        record("C05.cli.boot-flags.local." + name, "PASS_MOON_LOCAL_BOUNDARY_ONLY", [mid],
               reason="Required fields missing; no unchecked reference reads executed")

    for name, argv in [("missing-parameter", command), ("unsupported-parameter", command + ["8"]), ("reserved-9", command + ["9"]),
                       ("parameter-overflow", command + ["261"]), ("selector-overflow", command + ["5", "256"]),
                       ("numeric-underscore", command + ["0x8_5"]), ("selector-prefix", command + ["5", "0x0xff"]),
                       ("case-sensitive", ["chassis", "bootparam", "GET", "5"]),
                       ("set-control", ["chassis", "bootparam", "set", "bootflag", "pxe"]),
                       ("bootdev-control", ["chassis", "bootdev", "pxe"])]:
        model = BootParameter(b"\x01\x05" + bytes(5))
        moon, trace, mid = run(model, True, argv)
        assert moon.returncode == 1 and not moon.stdout and moon.stderr.startswith(b"moonipmi: ")
        assert not trace["commands"] and not trace["authenticated"] and not model.requests
        record("C05.cli.boot-flags.rejected." + name, "PASS_MOON_LOCAL_BOUNDARY_ONLY", [mid])


def restart_expected(raw):
    labels = ["unknown", "chassis power control command", "reset via pushbutton", "power-up via pushbutton",
              "watchdog expired", "OEM", "power-up due to always-restore power policy",
              "power-up due to restore-previous power policy", "reset via PEF", "power-cycle via PEF",
              "soft reset", "power-up via RTC wakeup"]
    cause = raw[0] & 15
    return ("System restart cause: " + (labels[cause] if cause < len(labels) else f"Unknown (0x{cause:02X})") + "\n").encode()


def check_restart_cause(run, record):
    command = ["chassis", "restart_cause"]
    compact = ["-cE", "-Ilanplus", "-C17", "-LUSER+", "-Utester", "-H127.0.0.1", "-p{port}", "-N1", "-R1", "--"]
    cases = [(f"cause-{cause:02x}", bytes([cause, cause * 17]), command, None) for cause in range(16)]
    cases += [("masked-known", b"\xf4\xfe", command, None), ("masked-oem", b"\xf5\xff", command, None),
              ("masked-reserved", b"\xfc\x80", command, None),
              ("csv-trailing", b"\xfb\xf0", command + ["power", "reset", "not-a-channel"], compact)]
    for name, raw, argv, options in cases:
        models = [Restart(raw), Restart(raw)]
        moon, mt, mid = run(models[0], True, argv, options=options)
        ref, rt, rid = run(models[1], False, argv, options=options)
        assert moon.returncode == ref.returncode == 0 and moon.stdout == ref.stdout == restart_expected(raw)
        assert moon.stderr == ref.stderr == b"" and mt["closed"] and rt["closed"]
        assert mt["authenticated"] and rt["authenticated"]
        assert models[0].requests == models[1].requests == [(0, 7, "")]
        record("C05.cli.restart-cause." + name, "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])

    raw = b"\x6b\x06\x09\x5a"
    models = [Chassis(raw), Chassis(raw)]
    moon, mt, mid = run(models[0], True, ["chassis", "status"])
    ref, rt, rid = run(models[1], False, ["chassis", "status"])
    assert moon.returncode == ref.returncode == 0 and moon.stdout == ref.stdout == expected(raw)
    assert moon.stderr == ref.stderr == b"" and mt["closed"] and rt["closed"]
    assert models[0].requests == models[1].requests == [(0, 1, "")]
    record("C05.cli.restart-regression.status", "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])

    models = [Policies(b"\x05"), Policies(b"\x05")]
    moon, mt, mid = run(models[0], True, ["chassis", "policy", "list"])
    ref, rt, rid = run(models[1], False, ["chassis", "policy", "list"])
    assert moon.returncode == ref.returncode == 0 and moon.stdout == ref.stdout == policy_expected(b"\x05")
    assert moon.stderr == ref.stderr == b"" and mt["closed"] and rt["closed"]
    assert models[0].requests == models[1].requests == [(0, 6, "03")]
    record("C05.cli.restart-regression.policy-list", "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid],
           reason="User-level mock regression only; specification lists Operator and real-device permission remains unverified")

    models = [Status("self-test", b"\x57\xa5"), Status("self-test", b"\x57\xa5")]
    moon, mt, mid = run(models[0], True, ["mc", "selftest"])
    ref, rt, rid = run(models[1], False, ["mc", "selftest"])
    text, code = selftest_projection({"code": 0x57, "detail": 0xa5, "status": "corrupted", "corruption_flags": 0xa5})
    assert moon.returncode == ref.returncode == code == 1 and mt["closed"] and rt["closed"]
    assert moon.stdout == ref.stdout == text.encode() and moon.stderr == ref.stderr == b""
    assert models[0].requests == models[1].requests == [(6, 4, "")]
    record("C08.cli.restart-regression.selftest", "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])

    models = [Discovery("stats"), Discovery("stats")]
    moon, mt, mid = run(models[0], True, ["lan", "stats", "get"])
    ref, rt, rid = run(models[1], False, ["lan", "stats", "get"])
    assert moon.returncode == ref.returncode == 0 and mt["closed"] and rt["closed"]
    assert moon.stdout == ref.stdout == stats_projection(stats_value(STATS)) and moon.stderr == ref.stderr == b""
    assert models[0].requests == models[1].requests == discovery_requests(models[0])[0]
    record("C04.cli.restart-regression.stats", "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])

    for name, raw, completion in [("unsupported", b"", 0xc1), ("denied", b"", 0xd4),
                                  ("extra-byte", b"\xfc\xff\xaa", 0), ("one-byte", b"\x04", 0)]:
        models = [Restart(raw, completion), Restart(raw, completion)]
        moon, mt, mid = run(models[0], True, command)
        ref, rt, rid = run(models[1], False, command)
        assert moon.returncode == 1 and not moon.stdout and moon.stderr.startswith(b"moonipmi: ") and not mt["closed"]
        assert models[0].requests == models[1].requests == [(0, 7, "")] and rt["closed"]
        if completion:
            assert ref.returncode == 1 and not ref.stdout and ref.stderr
        else:
            assert ref.returncode == 0 and ref.stdout == restart_expected(raw) and not ref.stderr
        record("C05.cli.restart-cause." + name, "DIFFERENCE_RETAINED", [mid, rid],
               reason="Existing strict two-byte decoder / diagnostics / local abort versus reference byte-zero read and remote close")

    model = Restart(b"")
    moon, trace, mid = run(model, True, command)
    assert moon.returncode == 1 and not moon.stdout and moon.stderr.startswith(b"moonipmi: ") and not trace["closed"]
    assert model.requests == [(0, 7, "")]
    record("C05.cli.restart-cause.empty-response", "PASS_MOON_LOCAL_BOUNDARY_ONLY", [mid],
           reason="Required fields missing; no unchecked reference read assumed")
    for name, argv in [("case-sensitive", ["chassis", "RESTART_CAUSE"]), ("no-root-alias", ["restart_cause"]),
                       ("no-mc-alias", ["mc", "restart_cause"]), ("restart-control", ["chassis", "restart"]),
                       ("power-reset", ["chassis", "power", "reset"])]:
        model = Restart(b"\x04\x00")
        moon, trace, mid = run(model, True, argv)
        assert moon.returncode == 1 and not moon.stdout and moon.stderr.startswith(b"moonipmi: ")
        assert not trace["commands"] and not trace["authenticated"] and not model.requests
        record("C05.cli.restart-cause.rejected." + name, "PASS_MOON_LOCAL_BOUNDARY_ONLY", [mid])


def policy_expected(raw):
    text = "Supported chassis power policy:  "
    for mask, name in [(1, "always-off "), (4, "always-on "), (2, "previous")]:
        if raw[0] & mask:
            text += name
    return (text + "\n").encode()


def check_policy_list(run, record):
    command = ["chassis", "policy", "list"]
    compact = ["-cE", "-Ilanplus", "-C17", "-LUSER+", "-Utester", "-H127.0.0.1", "-p{port}", "-N1", "-R1", "--"]
    cases = [(f"mask-{mask}", bytes([mask]), command, None) for mask in range(8)]
    cases += [("reserved-only", b"\xf8", command, None), ("all-bits", b"\xff", command, None),
              ("extra-bytes", b"\x85\xaa\xbb", command, None),
              ("csv-trailing", b"\x05", command + ["always-on", "not-a-channel"], compact)]
    for name, raw, argv, options in cases:
        models = [Policies(raw), Policies(raw)]
        moon, mt, mid = run(models[0], True, argv, options=options)
        ref, rt, rid = run(models[1], False, argv, options=options)
        assert moon.returncode == ref.returncode == 0 and moon.stdout == ref.stdout == policy_expected(raw)
        assert moon.stderr == ref.stderr == b"" and mt["closed"] and rt["closed"]
        assert mt["authenticated"] and rt["authenticated"]
        assert models[0].requests == models[1].requests == [(0, 6, "03")]
        record("C05.cli.policy-list." + name, "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])

    for power_only, argv, raw in [(False, ["chassis", "status"], b"\x6b\x06\x09\x5a"),
                                 (True, ["power", "status"], b"\x00\xff\xff")]:
        models = [Chassis(raw), Chassis(raw)]
        moon, mt, mid = run(models[0], True, argv)
        ref, rt, rid = run(models[1], False, argv)
        assert moon.returncode == ref.returncode == 0 and moon.stdout == ref.stdout == expected(raw, power_only)
        assert moon.stderr == ref.stderr == b"" and mt["closed"] and rt["closed"]
        assert models[0].requests == models[1].requests == [(0, 1, "")]
        record("C05.cli.policy-regression." + ("power" if power_only else "status"), "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])

    models = [Status("self-test", b"\x57\xa5"), Status("self-test", b"\x57\xa5")]
    moon, mt, mid = run(models[0], True, ["mc", "selftest"])
    ref, rt, rid = run(models[1], False, ["mc", "selftest"])
    text, code = selftest_projection({"code": 0x57, "detail": 0xa5, "status": "corrupted", "corruption_flags": 0xa5})
    assert moon.returncode == ref.returncode == code == 1 and mt["closed"] and rt["closed"]
    assert moon.stdout == ref.stdout == text.encode() and moon.stderr == ref.stderr == b""
    assert models[0].requests == models[1].requests == [(6, 4, "")]
    record("C08.cli.policy-regression.selftest", "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])

    models = [Discovery("stats"), Discovery("stats")]
    moon, mt, mid = run(models[0], True, ["lan", "stats", "get"])
    ref, rt, rid = run(models[1], False, ["lan", "stats", "get"])
    assert moon.returncode == ref.returncode == 0 and mt["closed"] and rt["closed"]
    assert moon.stdout == ref.stdout == stats_projection(stats_value(STATS)) and moon.stderr == ref.stderr == b""
    assert models[0].requests == models[1].requests == discovery_requests(models[0])[0]
    record("C04.cli.policy-regression.stats", "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])

    for completion in (0xc1, 0xd4):
        models = [Policies(b"", completion), Policies(b"", completion)]
        moon, mt, mid = run(models[0], True, command)
        ref, rt, rid = run(models[1], False, command)
        assert moon.returncode == ref.returncode == 1 and moon.stdout == ref.stdout == b""
        assert moon.stderr.startswith(b"moonipmi: ") and ref.stderr and not mt["closed"] and rt["closed"]
        assert models[0].requests == models[1].requests == [(0, 6, "03")]
        record(f"C05.cli.policy-list.completion-{completion:02x}", "DIFFERENCE_RETAINED", [mid, rid],
               reason="Existing diagnostic / local abort versus reference remote close; no error-policy change")

    model = Policies(b"")
    moon, trace, mid = run(model, True, command)
    assert moon.returncode == 1 and not moon.stdout and moon.stderr.startswith(b"moonipmi: ") and not trace["closed"]
    assert model.requests == [(0, 6, "03")]
    record("C05.cli.policy-list.empty-response", "PASS_MOON_LOCAL_BOUNDARY_ONLY", [mid],
           reason="Required support byte missing; no unchecked reference read assumed")
    for name, argv in [("always-on", ["chassis", "policy", "always-on"]),
                       ("always-off", ["chassis", "policy", "always-off"]),
                       ("previous", ["chassis", "policy", "previous"]),
                       ("missing-state", ["chassis", "policy"]),
                       ("case-sensitive", ["chassis", "policy", "LIST"]),
                       ("boot-set", ["chassis", "bootparam", "set", "bootflag", "force_pxe"]),
                       ("power-reset", ["chassis", "power", "reset"])]:
        model = Policies(b"\x07")
        moon, trace, mid = run(model, True, argv)
        assert moon.returncode == 1 and not moon.stdout and moon.stderr.startswith(b"moonipmi: ")
        assert not trace["commands"] and not trace["authenticated"] and not model.requests
        record("C05.cli.policy-list.rejected." + name, "PASS_MOON_LOCAL_BOUNDARY_ONLY", [mid])


def expected(raw, power_only=False):
    if power_only:
        return f"Chassis Power is {'on' if raw[0] & 1 else 'off'}\n".encode()
    flags, events, misc = raw[:3]
    values = [("System Power", "on" if flags & 1 else "off"),
              ("Power Overload", str(bool(flags & 2)).lower()),
              ("Power Interlock", "active" if flags & 4 else "inactive"),
              ("Main Power Fault", str(bool(flags & 8)).lower()),
              ("Power Control Fault", str(bool(flags & 16)).lower()),
              ("Power Restore Policy", ["always-off", "previous", "always-on", "unknown"][(flags >> 5) & 3])]
    text = "".join(f"{name:<21}: {value}\n" for name, value in values)
    text += "Last Power Event     : " + "".join(label for bit, label in enumerate(
        ["ac-failed ", "overload ", "interlock ", "fault ", "command"]) if events & (1 << bit)) + "\n"
    for bit, name in enumerate(["Chassis Intrusion", "Front-Panel Lockout", "Drive Fault", "Cooling/Fan Fault"]):
        value = ("active" if misc & (1 << bit) else "inactive") if bit < 2 else str(bool(misc & (1 << bit))).lower()
        text += f"{name:<21}: {value}\n"
    if len(raw) > 3:
        buttons = raw[3]
        if buttons == 0:
            text += "Front Panel Control  : none\n"
        else:
            for bit, name in [(7, "Sleep"), (6, "Diag"), (5, "Reset"), (4, "Power")]:
                text += f"{name + ' Button Disable':<21}: {'allowed' if buttons & (1 << bit) else 'not allowed'}\n"
            for bit, name in [(3, "Sleep"), (2, "Diag"), (1, "Reset"), (0, "Power")]:
                text += f"{name + ' Button Disabled':<21}: {str(bool(buttons & (1 << bit))).lower()}\n"
    return text.encode()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--moon-client", required=True)
    parser.add_argument("--output", required=True)
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--policy-list", action="store_true", help="only the policy-list increment and four affected regressions")
    group.add_argument("--restart-cause", action="store_true", help="only the restart-cause increment and four affected regressions")
    group.add_argument("--boot-flags", action="store_true", help="only parameter-5 CLI reads and four affected regressions")
    group.add_argument("--boot-state", action="store_true", help="only parameter 0..4 CLI reads and affected regressions")
    group.add_argument("--boot-initiator", action="store_true", help="only parameter-6 CLI reads and affected regressions")
    group.add_argument("--boot-mailbox", action="store_true", help="only explicit-single-block parameter-7 hex CLI reads and affected regressions")
    group.add_argument("--iana-defaults", action="store_true", help="only configured user/system IANA lookup and affected regressions")
    parser.add_argument("--iana-file", type=Path, help="pinned synthetic enterprise-numbers file for the mailbox CLI")
    parser.add_argument("--iana-fixtures", type=Path, help="new project-local fixture directory, matching both compiled registry paths")
    parser.add_argument("--iana-reference-variant", type=Path, help="variant.json produced by reference_build.py")
    reference_profile.add_arguments(parser)
    args = parser.parse_args()
    if args.boot_mailbox and args.iana_file is None:
        parser.error("--boot-mailbox requires --iana-file")
    ipmitool, reference = reference_profile.resolve(args)
    if args.iana_defaults:
        if args.iana_fixtures is None or args.iana_reference_variant is None:
            parser.error("--iana-defaults requires fixture directory and reference variant")
        args.iana_fixtures = args.iana_fixtures.resolve()
        variant_path = args.iana_reference_variant.resolve()
        variant = json.loads(variant_path.read_text())
        assert variant["source_commit"] == reference_profile.COMMIT
        assert variant["status"] == "IANA_PATH_CONFIGURATION_VARIANT"
        assert variant["IANADIR"] == str(args.iana_fixtures / "system")
        assert variant["IANAUSERDIR"] == str((args.iana_fixtures / "user").relative_to(Path(os.environ["HOME"])))
        ipmitool = str(variant_path.parent / "ipmitool")
        assert reference_profile.sha256(ipmitool) == variant["binary_sha256"]
        assert reference_profile.sha256(variant_path.parent / "config.h") == variant["config_sha256"]
        assert reference_profile.sha256(variant_path.parent / "ipmi_strings.o") == variant["registry_object_sha256"]
        source = Path(variant["base_source"])
        assert reference_profile.sha256(source / "config.h") == variant["base_config_sha256"]
        assert reference_profile.sha256(source / "lib/ipmi_strings.c") == variant["source_file_sha256"]
        for row in variant["base_objects"]:
            assert reference_profile.sha256(row["path"]) == row["sha256"]
        for row in variant["variant_archives"]:
            assert reference_profile.sha256(row["path"]) == row["sha256"]
        reference = {"status": variant["status"], "base_reference": reference,
                     "binary_sha256": variant["binary_sha256"], "variant_manifest_sha256": reference_profile.sha256(variant_path),
                     "variant": variant}
    executions, leaves = [], []

    def run(model, moon, command, *, options=None, timezone="UTC", iana_file=None, inherit_user_home=False):
        result, trace, elapsed = execute_cli(args.moon_client if moon else ipmitool, model, command, options=options,
                                           timezone=timezone, iana_file=iana_file, inherit_user_home=inherit_user_home)
        targets = {(0, 1), (6, 4), (6, 0x42), (12, 2), (12, 4)}
        if args.policy_list or args.restart_cause:
            targets.add((0, 6))
        if args.restart_cause or args.boot_flags:
            targets.add((0, 7))
        if args.boot_flags or args.boot_state or args.boot_initiator or args.boot_mailbox or args.iana_defaults:
            targets.add((0, 9))
        allowed = targets | {(6, 0x3b), (6, 0x3c)}
        if not moon:
            allowed |= {(6, 1), (0x2c, 0), (0x2c, 0x3e)}
        assert all((r["netfn"], r["command"]) in allowed for r in trace["commands"])
        reads = [(r["netfn"], r["command"], r["request_data"]) for r in trace["commands"]
                 if (r["netfn"], r["command"]) in targets]
        assert reads == model.requests
        assert all(r["request_data"] == "" for r in trace["commands"] if (r["netfn"], r["command"]) in ((0, 1), (0, 7), (6, 4)))
        assert all(r["request_data"] == "03" for r in trace["commands"] if (r["netfn"], r["command"]) == (0, 6))
        assert all(r["request_data"] == bytes([model.target, 0]).hex() for r in trace["commands"] if (r["netfn"], r["command"]) == (12, 4))
        if trace["authenticated"]:
            assert trace["open_privilege"] == trace["rakp_role"] == 2
        assert b"synthetic-password" not in result.stdout + result.stderr
        index = len(executions)
        environment = {"LC_ALL": "C", "TZ": timezone}
        if inherit_user_home:
            environment["HOME"] = os.environ["HOME"]
        if iana_file is not None:
            environment["IPMI_IANA_FILE"] = str(iana_file)
        executions.append({"id": index, "client": "moonipmi" if moon else "ipmitool", "argv": result.args,
                           "environment": environment,
                           "stdout_hex": result.stdout.hex(), "stderr_hex": result.stderr.hex(), "exit_code": result.returncode,
                           "trace": trace, "elapsed_seconds": elapsed})
        return result, trace, index

    def record(name, status, ids, **details):
        leaves.append({"id": name, "status": status, "executions": ids, **details})
        print(status, name, flush=True)

    def finish(scope, count, leaf_count):
        assert len(executions) == count and len(leaves) == len({row["id"] for row in leaves}) == leaf_count
        summary = {status: sum(row["status"] == status for row in leaves) for status in sorted({row["status"] for row in leaves})}
        with open(args.output, "w") as output:
            report = {"scope": scope, "reference": reference, "implementation": reference_profile.implementation(args.moon_client),
                      "summary": summary, "leaves": leaves, "executions": executions}
            if args.boot_mailbox:
                report["iana_registry"] = {"path": str(args.iana_file), "sha256": reference_profile.sha256(args.iana_file),
                                           "scope": "selected synthetic file, not a complete authoritative registry"}
            json.dump(report, output, indent=2)
            output.write("\n")
        print(f"PASS: {len(executions)} executions / {len(leaves)} leaves; {summary}")

    if args.iana_defaults:
        check_iana_defaults(run, record, args.iana_fixtures)
        finish("Actual mailbox CLI default IANA user/system search and names using synthetic files under the unchanged real HOME; configured-directory reference variant, not a new frozen profile; data supply and failure differences remain", 41, 22)
        return

    if args.boot_mailbox:
        check_boot_mailbox(run, record, args.iana_file)
        finish("Actual parameter-7 and explicit bootmbox single-block hex CLI full bytes/names/exits/reads under the selected synthetic IANA file; suite17/User+ loopback only; SDK evidence separate; default paths/text/enumeration/Operator hardware and full family acceptance absent", 95, 56)
        return

    if args.policy_list:
        check_policy_list(run, record)
        finish("Actual chassis policy list complete normal text/exits/NO_CHANGE request plus four affected regressions; synthetic suite17/User+ localhost only; not complete chassis/power/CLI parity", 44, 26)
        return

    if args.restart_cause:
        check_restart_cause(run, record)
        finish("Actual chassis restart_cause full normal text/exits/read plus four affected regressions; synthetic suite17/User+ localhost only; not complete chassis/power/CLI parity or Operator permission evidence", 62, 34)
        return

    if args.boot_flags:
        check_boot_flags(run, record)
        finish("Actual chassis bootparam get parameter-5 CLI complete normal text/exits/read plus four affected regressions; synthetic suite17/User+ localhost only; not the earlier API projection or complete bootparam/Operator hardware acceptance", 76, 46)
        return

    if args.boot_state:
        check_boot_state(run, record)
        finish("Actual chassis bootparam get parameters 0..4 complete normal CLI text/exits/read plus four regressions; synthetic suite17/User+ localhost only; no state changes or complete bootparam/Operator hardware acceptance", 108, 63)
        return

    if args.boot_initiator:
        check_boot_initiator(run, record)
        finish("Actual parameter-6 Boot Initiator Info CLI complete normal bytes/exits/read, C locale and explicit timezones, plus four regressions; suite17/User+ loopback only; no mailbox, controls or Operator hardware acceptance", 82, 51)
        return

    compact = ["-cE", "-Ilanplus", "-C17", "-LUSER+", "-Utester", "-H127.0.0.1", "-p{port}", "-N1", "-R1", "--"]
    normal = [("empty-three", bytes(3)), ("empty-four", bytes(4)), ("all-bits", bytes([255]) * 4),
              ("policy-previous", b"\x20\x00\x00"), ("policy-always-on", b"\x40\x00\x00")]
    normal += [(f"flags-events-{bit}", bytes([1 << bit, 1 << bit, [1, 2, 4, 8, 15][bit]])) for bit in range(5)]
    normal += [("reserved-bits", b"\x80\xe0\xf0")]
    normal += [(f"button-{bit}", bytes([1, 0, 0, 1 << bit])) for bit in range(8)]
    cases = [("C05.cli.status." + name, raw, ["chassis", "status"], None, False) for name, raw in normal]
    cases += [("C05.cli.status.csv-trailing", b"\x3f\x03\x05\xa5", ["chassis", "status", "power", "off"], compact, False),
              ("C05.cli.power.status.on", b"\x01\x00\x00", ["chassis", "power", "status"], None, True),
              ("C05.cli.power.status.off-csv-trailing", b"\xfe\xff\xff\x00", ["chassis", "power", "status", "reset"], compact, True),
              ("C06.cli.status.on-csv-trailing", bytes([255]) * 4, ["power", "status", "off"], compact, True),
              ("C06.cli.status.off", b"\x00\xff\xff", ["power", "status"], None, True)]
    for name, raw, command, options, power_only in cases:
        models = [Chassis(raw), Chassis(raw)]
        moon, mt, mid = run(models[0], True, command, options=options)
        ref, rt, rid = run(models[1], False, command, options=options)
        assert moon.returncode == ref.returncode == 0 and moon.stdout == ref.stdout == expected(raw, power_only)
        assert moon.stderr == ref.stderr == b"" and mt["closed"] and rt["closed"]
        assert mt["authenticated"] and rt["authenticated"] and models[0].requests == models[1].requests == [(0, 1, "")]
        record(name, "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])

    models = [Status("self-test", b"\x57\xa5"), Status("self-test", b"\x57\xa5")]
    moon, mt, mid = run(models[0], True, ["mc", "selftest"])
    ref, rt, rid = run(models[1], False, ["mc", "selftest"])
    text, code = selftest_projection({"code": 0x57, "detail": 0xa5, "status": "corrupted", "corruption_flags": 0xa5})
    assert moon.returncode == ref.returncode == code == 1 and mt["closed"] and rt["closed"]
    assert moon.stdout == ref.stdout == text.encode() and moon.stderr == ref.stderr == b""
    record("C08.cli.chassis-regression.selftest", "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])
    for operation, command in [("stats", ["lan", "stats", "get"]), ("alerts", ["lan", "alert", "print", "3", "0"])]:
        models = [Discovery(operation), Discovery(operation)]
        moon, mt, mid = run(models[0], True, command)
        ref, rt, rid = run(models[1], False, command)
        text = stats_projection(stats_value(STATS)) if operation == "stats" else alert_text(destination(models[0].data, 0))
        reads = discovery_requests(models[0])[0] if operation == "stats" else alert_requests(models[0].data, 0)
        assert moon.returncode == ref.returncode == 0 and mt["closed"] and rt["closed"]
        assert moon.stdout == ref.stdout == text and moon.stderr == ref.stderr == b""
        assert models[0].requests == models[1].requests == reads
        record("C04.cli.chassis-regression." + operation, "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])

    for name, command, power_only in [("status", ["chassis", "status"], False), ("power", ["chassis", "power", "status"], True)]:
        for fault, raw, completion in [("denied", b"", 0xd4), ("extra-byte", b"\x01\x00\x00\x00\xaa", 0)] + (
                [("prefix-one", b"\x01", 0), ("prefix-two", b"\x00\xff", 0)] if power_only else []):
            models = [Chassis(raw, completion), Chassis(raw, completion)]
            moon, mt, mid = run(models[0], True, command)
            ref, rt, rid = run(models[1], False, command)
            assert moon.returncode == 1 and not moon.stdout and moon.stderr.startswith(b"moonipmi: ") and not mt["closed"]
            assert models[0].requests == models[1].requests == [(0, 1, "")] and rt["closed"]
            if completion:
                assert ref.returncode == 1 and not ref.stdout and ref.stderr
            else:
                assert ref.returncode == 0 and ref.stdout == expected(raw, power_only) and not ref.stderr
            record(f"C05.cli.{name}.{fault}", "DIFFERENCE_RETAINED", [mid, rid],
                   reason="Existing complete 3/4-byte decoder / diagnostic / local abort versus reference prefix/extra acceptance and remote close")
        for size in ([0] if power_only else [0, 1, 2]):
            model = Chassis(b"\x01\x00"[:size])
            moon, trace, mid = run(model, True, command)
            assert moon.returncode == 1 and not moon.stdout and moon.stderr.startswith(b"moonipmi: ")
            assert model.requests == [(0, 1, "")] and not trace["closed"]
            record(f"C05.cli.{name}.short-{size}", "PASS_MOON_LOCAL_BOUNDARY_ONLY", [mid], reason="No unchecked reference tail reads assumed")

    for name, command in [("chassis-power-on", ["chassis", "power", "on"]), ("power-off", ["power", "off"]),
                          ("power-reset", ["power", "reset"]), ("identify", ["chassis", "identify"]),
                          ("bootdev", ["chassis", "bootdev", "pxe"]), ("case-sensitive", ["chassis", "STATUS"])]:
        model = Chassis(bytes(3))
        moon, trace, mid = run(model, True, command)
        assert moon.returncode == 1 and not moon.stdout and moon.stderr.startswith(b"moonipmi: ")
        assert not trace["commands"] and not trace["authenticated"] and not model.requests
        record("chassis.cli.rejected." + name, "PASS_MOON_LOCAL_BOUNDARY_ONLY", [mid])

    finish("Actual chassis status/chassis power status/power status full normal text/exits/reads plus three MC/LAN regressions; synthetic suite17/User+ localhost only; not complete chassis/power/CLI parity", 76, 43)


if __name__ == "__main__":
    main()
