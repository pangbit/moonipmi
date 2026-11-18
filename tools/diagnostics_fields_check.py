#!/usr/bin/env python3
"""Direct chassis/SEL field comparisons at boundary values, on localhost only."""
import argparse
import json
import re
import struct

from diagnostics_check import execute, fields, parsed
import diagnostics_fixture as fixture
import reference_profile
from management_check import Management, selftest_projection


EXPECTED_THRESHOLDS = {0x1234: "Upper Non-recoverable going high"}
EXPECTED_LEAF_IDS = {
    "C05.capabilities.0000000000", "C05.capabilities.ff01234567",
    "C05.capabilities.80fe80c020aa", "C05.capabilities.ffffffffffff",
    "C05.restart.fields.f0ff", "C05.restart.description.f0ff",
    "C05.restart.fields.f4fe", "C05.restart.description.f4fe",
    "C05.restart.fields.fbf0", "C05.restart.description.fbf0",
    "C05.restart.fields.fcf1", "C05.restart.fields.ffff",
    "C14.info.raw.version-51", "C14.info.print.version-51",
    "C14.info.raw.version-00", "C14.info.print.version-00",
    "C14.info.raw.version-50", "C14.info.print.version-50",
    "C14.info.raw.version-ff", "C14.info.print.version-ff",
    "C14.record.verbose.0101", "C14.record.raw.0101",
    "C14.record.verbose.1234", "C14.record.threshold.1234", "C14.record.raw.1234",
    "C14.record.verbose.8001", "C14.record.raw.8001",
    "C14.record.verbose.fff0", "C14.record.raw.fff0",
    "C14.record.raw.fff1", "C14.record.raw.fffe",
}


def check_fixture_threshold(event):
    expected = EXPECTED_THRESHOLDS.get(event["id"])
    assert event["threshold"] == expected, f"SEL fixture 0x{event['id']:04x} threshold mismatch: {event['threshold']!r} != {expected!r}"
    return expected


def check_fixture_leaves(leaves):
    actual = [leaf["id"] for leaf in leaves]
    assert len(actual) == len(EXPECTED_LEAF_IDS) and set(actual) == EXPECTED_LEAF_IDS, (
        "diagnostics fixture leaf set mismatch", EXPECTED_LEAF_IDS - set(actual), set(actual) - EXPECTED_LEAF_IDS)


class Fields(fixture.Diagnostics):
    def __init__(self, *, capabilities=fixture.CAPABILITIES, restart=b"\x04\x01", info=None, records=None):
        super().__init__()
        self.capabilities, self.restart = capabilities, restart
        self.records = fixture.SEL_RECORDS if records is None else records
        self.info = info if info is not None else struct.pack("<BHHIIB", 0x51, len(self.records), 0xffff, 1700000000, 0xffffffff, 2)

    def command(self, netfn, command, data):
        if (netfn, command) in ((0, 0), (0, 7), (10, 0x40)):
            assert not data
            return {(0, 0): self.capabilities, (0, 7): self.restart, (10, 0x40): self.info}[netfn, command], 0
        if (netfn, command) == (10, 0x43):
            reservation, record_id, offset, count = struct.unpack("<HHBB", data)
            assert reservation == 0 and offset == 0 and count == 255
            ids = [int.from_bytes(r[:2], "little") for r in self.records]
            index = ids.index(ids[0] if record_id == 0 else record_id)
            next_id = ids[index+1] if index+1 < len(ids) else 0xffff
            return struct.pack("<H", next_id) + self.records[index], 0
        return super().command(netfn, command, data)


def verbose_records(output):
    records, current = [], None
    for line in output.splitlines():
        if ":" not in line:
            continue
        key, value = [x.strip() for x in line.split(":", 1)]
        if key == "SEL Record ID":
            current = {}
            records.append(current)
        if current is not None:
            assert key not in current
            current[key] = value
    return records


class BootOptions:
    def __init__(self, request, raw, completion=0):
        self.request, self.raw, self.completion = request, raw, completion

    def command(self, netfn, command, request):
        if (netfn, command) == (0, 9):
            assert request == self.request
            return self.raw, self.completion
        return None


def boot_flags_projection(value):
    """Render library fields as the complete reference parameter-5 output."""
    f = value["flags"]
    data = bytes(value["data"])
    assert bytes(value["raw"]) == bytes([value["version"], value["parameter"] | (128 if value["invalid"] else 0)]) + data
    assert f["raw"] == value["data"] and f["device_instance"] == data[4] & 31
    text = (f"Boot parameter version: {value['version']}\n"
            f"Boot parameter {value['parameter']} is {'invalid/locked' if value['invalid'] else 'valid/unlocked'}\n"
            f"Boot parameter data: {data.hex()}\n Boot Flags :\n")
    text += f"   - Boot Flag {'Valid' if f['valid'] else 'Invalid'}\n"
    text += "   - Options apply to " + ("all future boots\n" if f["persistent"] else "only next boot\n")
    text += "   - BIOS " + ("EFI boot \n" if f["efi"] else "PC Compatible (legacy) boot \n")
    for key, label in [("clear_cmos", "CMOS Clear"), ("keyboard_locked", "Lock Keyboard")]:
        if f[key]:
            text += f"   - {label}\n"
    devices = {0: "No override", 1: "Force PXE", 2: "Force Boot from default Hard-Drive",
               3: "Force Boot from default Hard-Drive, request Safe-Mode", 4: "Force Boot from Diagnostic Partition",
               5: "Force Boot from CD/DVD", 6: "Force Boot into BIOS Setup",
               7: "Force Boot from remotely connected Floppy/primary removable media",
               8: "Force Boot from remotely connected CD/DVD", 9: "Force Boot from primary remote media",
               11: "Force Boot from remotely connected Hard-Drive", 15: "Force Boot from Floppy/primary removable media"}
    text += "   - Boot Device Selector : " + devices.get(f["boot_device"], "Flag error") + "\n"
    for key, label in [("screen_blank", "Screen blank"), ("reset_locked", "Lock out Reset buttons"),
                       ("power_button_locked", "Lock out (power off/sleep request) via Power Button")]:
        if f[key]:
            text += f"   - {label}\n"
    text += "   - BIOS verbosity : " + ["System Default", "Request Quiet Display", "Request Verbose Display", "Flag error"][f["bios_verbosity"]] + "\n"
    for key, label in [("force_progress_event_traps", "Force progress event traps"),
                       ("bypass_user_password", "User password bypass"), ("sleep_button_locked", "Lock Out Sleep Button")]:
        if f[key]:
            text += f"   - {label}\n"
    text += "   - Console Redirection control : " + [
        "Console redirection occurs per BIOS configuration setting (default)",
        "Suppress (skip) console redirection if enabled", "Request console redirection be enabled", "Flag error"][f["console_redirection"]] + "\n"
    if f["bios_shared_mode"]:
        text += "   - BIOS Shared Mode Override\n"
    text += "   - BIOS Mux Control Override : " + {
        0: "BIOS uses recommended setting of the mux at the end of POST",
        1: "Requests BIOS to force mux to BMC at conclusion of POST/start of OS boot",
        2: "Requests BIOS to force mux to system at conclusion of POST/start of OS boot"}.get(f["bios_mux_override"], "Flag error") + "\n"
    return text


def check_boot_mailbox(args, ipmitool, reference):
    executions, leaves = [], []

    def run(mode, moon, request, raw, completion=0):
        result, trace, elapsed = execute(args.moon_client if moon else ipmitool, mode, moon=moon,
                                         model=BootOptions(request, raw, completion))
        allowed = {(0, 9), (6, 0x3b), (6, 0x3c)}
        if not moon:
            allowed |= {(6, 1), (0x2c, 0), (0x2c, 0x3e)}
        assert all((c["netfn"], c["command"]) in allowed for c in trace["commands"])
        reads = [c for c in trace["commands"] if (c["netfn"], c["command"]) == (0, 9)]
        assert len(reads) == 1 and reads[0]["request_data"] == request.hex()
        assert trace["open_privilege"] == 2 and trace["rakp_role"] == (2 if moon else 0x12)
        assert "synthetic-password" not in result.stdout + result.stderr
        index = len(executions)
        executions.append({"id": index, "client": "moonipmi" if moon else "ipmitool", "argv": result.args,
                           "stdout_hex": result.stdout.encode().hex(), "stderr_hex": result.stderr.encode().hex(),
                           "exit_code": result.returncode, "trace": trace, "elapsed_seconds": elapsed})
        return result, trace, index

    def record(name, status, ids, scope):
        leaves.append({"id": "C05.mailbox." + name, "status": status, "executions": ids, "scope": scope})
        print(status, name, flush=True)

    cases = []
    for name, manufacturer, version, locked in [("zero", 0, 1, False), ("intel", 343, 255, True),
            ("little-endian", 0x010203, 254, False), ("unsigned-high", 0x800001, 0, True),
            ("manufacturer-max", 0xffffff, 128, False)]:
        content = b"\x00\xff\x80MOON\x00mock!"
        cases.append((name, 0, bytes([version, 7 | (128 if locked else 0), 0]) + manufacturer.to_bytes(3, "little") + content))
    cases += [("zero-no-content", 0, bytes.fromhex("010700570100")),
              ("zero-extra", 0, bytes.fromhex("fe8700570100") + bytes(range(18)))]
    cases += [(f"block-{block}", block, bytes([block, 0x87, block]) + bytes(range(16)))
              for block in (1, 127, 128, 254, 255)]
    cases += [("nonzero-no-content", 255, bytes.fromhex("0007ff")),
              ("nonzero-extra", 128, bytes.fromhex("ff8780") + bytes(range(20))),
              ("different-reported-block", 255, bytes.fromhex("fe0702") + bytes(range(16))),
              ("reported-zero", 1, bytes.fromhex("fe8700570100") + bytes(range(13)))]
    for name, selector, raw in cases:
        request = bytes([7, selector, 0])
        moon, mt, mid = run(f"boot-mailbox:{selector}", True, request, raw)
        ref, rt, rid = run(f"chassis bootparam get 7 {selector}", False, request, raw)
        alias, at, aid = run(f"chassis bootmbox get block {selector}", False, request, raw)
        assert moon.returncode == ref.returncode == alias.returncode == 0 and mt["closed"] and rt["closed"] and at["closed"]
        assert moon.stderr == ref.stderr == alias.stderr == "" and ref.stdout == alias.stdout
        value, = parsed(moon)
        block = raw[2]
        manufacturer = int.from_bytes(raw[3:6], "little") if block == 0 else None
        data = raw[6:] if block == 0 else raw[3:]
        assert value == {"version": raw[0], "invalid": bool(raw[1] & 128), "block": block,
                         "manufacturer_id": manufacturer, "data": list(data), "raw": list(raw)}
        prefix = (f"Boot parameter version: {value['version']}\nBoot parameter 7 is "
                  f"{'invalid/locked' if value['invalid'] else 'valid/unlocked'}\n"
                  f"Boot parameter data: {raw[2:].hex()}\n Selector       : {value['block']}\n")
        pattern = re.escape(prefix)
        if manufacturer is not None:
            pattern += re.escape(f" IANA PEN       : {value['manufacturer_id']} [") + r"[^\n]+" + re.escape("]\n")
        pattern += re.escape(f" Block Data     : {bytes(value['data']).hex()}\n")
        assert re.fullmatch(pattern, ref.stdout), (name, value, ref.stdout)
        record(name, "PASS_MAILBOX_FIELDS_AND_REFERENCE_HEX", [mid, rid, aid],
               "single-block SDK fields/raw versus both actual reference hex read commands; manufacturer-name text recorded but not implemented or certified; not a compatible CLI")

    for name, mode, command, request, raw in [
        ("flags", "boot-flags:5:255:0", "chassis bootparam get 5 255", b"\x05\xff\x00", bytes.fromhex("fe85a1d6bc0f90aa")),
        ("raw-initiator", "boot-parameter:6:128:0", "raw 0 9 6 128 0", b"\x06\x80\x00", bytes.fromhex("ff86feefcdab89ffffffffaa")),
    ]:
        moon, mt, mid = run(mode, True, request, raw)
        ref, rt, rid = run(command, False, request, raw)
        assert moon.returncode == ref.returncode == 0 and moon.stderr == ref.stderr == "" and mt["closed"] and rt["closed"]
        value, = parsed(moon)
        assert bytes(value["raw"]) == raw
        if name == "flags":
            assert boot_flags_projection(value) == ref.stdout
        else:
            assert bytes.fromhex(ref.stdout) == raw and value["flags"] is None
        record("regression." + name, "PASS_AFFECTED_REGRESSION", [mid, rid], "existing generic boot read and complete Boot Flags projection unchanged")

    for name, raw, completion in [("unsupported", b"", 0x80), ("denied", b"", 0xd4),
                                  ("other-layout", bytes.fromhex("0106000000000000000000"), 0)]:
        moon, mt, mid = run("boot-mailbox:0", True, b"\x07\x00\x00", raw, completion)
        ref, rt, rid = run("chassis bootparam get 7 0", False, b"\x07\x00\x00", raw, completion)
        assert moon.returncode != 0 and not mt["closed"] and not any(line.startswith("{") for line in moon.stdout.splitlines())
        assert rt["closed"] and ref.returncode == (1 if completion else 0)
        if completion:
            assert not ref.stdout and ref.stderr and f"completion code {completion}" in moon.stdout + moon.stderr
        else:
            assert ref.stdout and not ref.stderr and "requires parameter 7" in moon.stdout + moon.stderr
        record(name, "DIFFERENCE_RETAINED", [mid, rid], "existing required layout, exception diagnostics/local abort versus reference remote close; no Operator hardware permission claim")

    for name, raw in [("header-0", b""), ("header-1", b"\x01"), ("selector", b"\x01\x07")]+[
            (f"iana-{n}", b"\x01\x07\x00" + bytes(n)) for n in range(3)]:
        moon, mt, mid = run("boot-mailbox:0", True, b"\x07\x00\x00", raw)
        assert moon.returncode != 0 and not mt["closed"] and not any(line.startswith("{") for line in moon.stdout.splitlines())
        record("local." + name, "PASS_MOON_LOCAL_BOUNDARY_ONLY", [mid], "required header/block/IANA missing; no unchecked reference field reads executed")

    assert len(executions) == 64 and len(leaves) == len({row["id"] for row in leaves}) == 27
    summary = {status: sum(row["status"] == status for row in leaves) for status in sorted({row["status"] for row in leaves})}
    with open(args.output, "w") as out:
        json.dump({"scope": "Explicit single-block parameter-7 SDK reads/decoding versus reference bootparam/bootmbox hex commands; synthetic loopback only; no mailbox CLI, name/text/enumeration or hardware acceptance; lookup/Operator differences retained",
                   "reference": reference, "implementation": reference_profile.implementation(args.moon_client),
                   "summary": summary, "leaves": leaves, "executions": executions}, out, indent=2)
        out.write("\n")
    print(f"PASS: {len(executions)} executions / {len(leaves)} leaves; {summary}")


def check_boot_options(args, ipmitool, reference):
    executions, leaves = [], []

    def run(mode, moon, model):
        result, trace, elapsed = execute(args.moon_client if moon else ipmitool, mode, moon=moon, model=model)
        target = (0, 9) if isinstance(model, BootOptions) else model.command_id
        allowed = {target, (6, 0x3b), (6, 0x3c)}
        if not moon:
            allowed |= {(6, 1), (0x2c, 0), (0x2c, 0x3e)}
        assert all((c["netfn"], c["command"]) in allowed for c in trace["commands"])
        reads = [c for c in trace["commands"] if (c["netfn"], c["command"]) == target]
        assert len(reads) == 1
        assert reads[0]["request_data"] == (model.request.hex() if isinstance(model, BootOptions) else "")
        assert trace["open_privilege"] == 2 and trace["rakp_role"] == (2 if moon else 0x12)
        index = len(executions)
        executions.append({"id": index, "client": "moonipmi" if moon else "ipmitool", "argv": result.args,
                           "stdout_hex": result.stdout.encode().hex(), "stderr_hex": result.stderr.encode().hex(),
                           "exit_code": result.returncode, "trace": trace, "elapsed_seconds": elapsed})
        return result, trace, index

    def record(name, status, ids, scope):
        leaves.append({"id": name, "status": status, "executions": ids, "scope": scope})
        print(status, name, flush=True)

    cases = [(f"device-{device:02x}", bytes([1, 5, 0xe0, device << 2,
              ((device % 4) << 5) | (device % 4), (device % 8) | 8, device]), 5, 0)
             for device in range(16)]
    cases += [("zero", b"\x01\x05" + bytes(5), 5, 0),
              ("all-bits-locked", b"\xff\x85" + bytes([255]) * 5, 5, 0),
              ("extra-reserved", bytes.fromhex("fe85e0c7dc0a9faabb"), 5, 0),
              ("masked-selector", bytes.fromhex("00058004000100"), 0x85, 255)]
    for name, raw, parameter, selector in cases:
        request = bytes([parameter & 127, selector, 0])
        moon, mt, mid = run(f"boot-flags:{parameter}:{selector}:0", True, BootOptions(request, raw))
        ref, rt, rid = run(f"chassis bootparam get {parameter} {selector}", False, BootOptions(request, raw))
        assert moon.returncode == ref.returncode == 0 and mt["closed"] and rt["closed"]
        assert not moon.stderr and not ref.stderr
        value, = parsed(moon)
        assert bytes(value["raw"]) == raw and value["parameter"] == 5
        assert boot_flags_projection(value) == ref.stdout, (name, boot_flags_projection(value), ref.stdout)
        record("C05.boot.flags." + name, "PASS_BOOT_FLAGS_PROJECTION", [mid, rid],
               "complete reference stdout projected from library fields, headers/raw preserved; fifth-byte instance decoded but reference displays only its raw byte; not a compatible CLI")

    for name, parameter, selector, block, raw in [
        ("set-progress", 0, 0, 0, bytes.fromhex("010000")),
        ("masked-locked", 128, 255, 0, bytes.fromhex("f180a500")),
        ("mailbox-uninterpreted", 7, 254, 255, bytes.fromhex("ff87aabbccddeeff")),
        ("unknown-header-only", 255, 253, 254, bytes.fromhex("007f")),
    ]:
        request = bytes([parameter & 127, selector, block])
        moon, mt, mid = run(f"boot-parameter:{parameter}:{selector}:{block}", True, BootOptions(request, raw))
        ref, rt, rid = run("raw 0 9 " + " ".join(str(n) for n in request), False, BootOptions(request, raw))
        assert moon.returncode == ref.returncode == 0 and not moon.stderr and not ref.stderr and mt["closed"] and rt["closed"]
        value, = parsed(moon)
        wire = bytes.fromhex(ref.stdout)
        assert wire == raw == bytes(value["raw"]) and value["data"] == list(wire[2:]) and value["flags"] is None
        assert [value["version"], value["parameter"], value["invalid"]] == [wire[0], wire[1] & 127, bool(wire[1] & 128)]
        record("C05.boot.raw." + name, "PASS_RAW_PARAMETER_READS", [mid, rid],
               "single read; all request/response bytes and header fields; parameter-specific interpretation outside Boot Flags remains absent")

    for mode, raw, command in [("self-test", b"\x55\x00", "mc selftest"), ("enables", b"\xa5", "mc getenables")]:
        moon, mt, mid = run(mode, True, Management(mode, raw))
        ref, rt, rid = run(command, False, Management(mode, raw))
        assert moon.returncode == ref.returncode == 0 and not moon.stderr and not ref.stderr and mt["closed"] and rt["closed"]
        value, = parsed(moon)
        if mode == "self-test":
            text, code = selftest_projection(value)
            assert code == 0 and text == ref.stdout
        else:
            from management_check import ENABLE_FIELDS
            assert value["flags"] == raw[0]
            assert ref.stdout == "".join(f"{label:<40} : {'enabled' if value[key] else 'disabled'}\n" for _, key, label in ENABLE_FIELDS)
        record("C08.boot-regression." + mode, "PASS_AFFECTED_REGRESSION", [mid, rid], "existing SDK fields projected to complete normal reference output")

    for name, raw, completion in [("unsupported", b"", 0x80), ("denied", b"", 0xd4),
                                  ("four-data-bytes", b"\x01\x05" + bytes(4), 0)]:
        moon, mt, mid = run("boot-flags:5:0:0", True, BootOptions(b"\x05\x00\x00", raw, completion))
        ref, rt, rid = run("chassis bootparam get 5", False, BootOptions(b"\x05\x00\x00", raw, completion))
        assert moon.returncode != 0 and not any(line.startswith("{") for line in moon.stdout.splitlines()) and not mt["closed"]
        assert rt["closed"]
        if completion:
            assert ref.returncode == 1 and not ref.stdout and ref.stderr
            assert f"completion code {completion}" in moon.stdout + moon.stderr
        else:
            assert ref.returncode == 0 and ref.stdout.startswith("Boot parameter version: 1\n") and not ref.stderr
            assert "at least 5 bytes" in moon.stdout + moon.stderr
        record("C05.boot." + name, "DIFFERENCE_RETAINED", [mid, rid],
               "existing SDK exception diagnostics/local abort differ from reference CLI/remote close; five required flag bytes versus unchecked four-byte reference interpretation; Operator hardware permission is unverified")

    local = [("header-0", "boot-parameter", b""), ("header-1", "boot-parameter", b"\x01")]
    local += [(f"flags-{n}", "boot-flags", b"\x01\x05" + bytes(n)) for n in range(4)]
    local += [("wrong-layout", "boot-flags", b"\x01\x04" + bytes(5))]
    for name, mode, raw in local:
        moon, trace, mid = run(mode + ":5:0:0", True, BootOptions(b"\x05\x00\x00", raw))
        assert moon.returncode != 0 and not trace["closed"] and not any(line.startswith("{") for line in moon.stdout.splitlines())
        record("C05.boot.local." + name, "PASS_MOON_LOCAL_BOUNDARY_ONLY", [mid],
               "missing header/flag fields or wrong layout rejected; no unchecked reference reads executed")

    assert len(executions) == 65 and len(leaves) == len({r["id"] for r in leaves}) == 36
    summary = {status: sum(row["status"] == status for row in leaves) for status in sorted({row["status"] for row in leaves})}
    with open(args.output, "w") as out:
        json.dump({"scope": "Get System Boot Options raw API and Boot Flags projection; Operator command at existing User mock privilege; reference lookup-bit difference retained; no compatible bootparam CLI or hardware claim",
                   "reference": reference, "implementation": reference_profile.implementation(args.moon_client),
                   "summary": summary, "leaves": leaves, "executions": executions}, out, indent=2)
        out.write("\n")
    print(f"PASS: {len(executions)} executions / {len(leaves)} leaves; {summary}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--moon-client", required=True)
    parser.add_argument("--output", required=True)
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--boot-options", action="store_true", help="only boot parameter/flag reads and two affected SDK regressions")
    group.add_argument("--boot-mailbox", action="store_true", help="only explicit mailbox block SDK reads and two affected boot regressions")
    reference_profile.add_arguments(parser)
    args = parser.parse_args()
    ipmitool, reference = reference_profile.resolve(args)
    if args.boot_mailbox:
        check_boot_mailbox(args, ipmitool, reference)
        return
    if args.boot_options:
        check_boot_options(args, ipmitool, reference)
        return
    executions, leaves = [], []

    def run(mode, moon, **kwargs):
        result, trace, elapsed = execute(args.moon_client if moon else ipmitool, mode, moon=moon, model=Fields(**kwargs))
        allowed = {(6, 0x3b), (6, 0x3c), (0, 0), (0, 1), (0, 7), (10, 0x40), (10, 0x43)}
        if not moon:
            allowed |= {(6, 1), (0x2c, 0), (0x2c, 0x3e)}
        assert all((c["netfn"], c["command"]) in allowed for c in trace["commands"])
        assert result.returncode == 0 and trace["closed"], (mode, result.stdout, result.stderr)
        if moon:
            assert not result.stderr
        index = len(executions)
        executions.append({"id": index, "client": "moonipmi" if moon else "ipmitool", "argv": result.args,
                           "stdout_hex": result.stdout.encode().hex(), "stderr_hex": result.stderr.encode().hex(),
                           "exit_code": result.returncode, "trace": trace, "elapsed_seconds": elapsed})
        return result, index

    def compare(name, actual, expected, ids, scope):
        assert actual == expected, (name, actual, expected)
        leaves.append({"id": name, "status": "PASS_FIELD_PROJECTION", "executions": ids,
                       "actual": actual, "expected": expected, "scope": scope})
        print("PASS_FIELD_PROJECTION", name, flush=True)

    for raw in [bytes(5), bytes.fromhex("ff01234567"), bytes.fromhex("80fe80c020aa"), bytes([255])*6]:
        moon, mid = run("chassis", True, capabilities=raw)
        ref, rid = run("raw 0 0", False, capabilities=raw)
        c = parsed(moon)[0]
        actual = [c[k] for k in ("flags", "fru_address", "sdr_address", "sel_address", "system_management_address")]
        if len(raw) == 6:
            actual.append(c["bridge_address"])
        else:
            assert c["bridge_address"] is None
        compare(f"C05.capabilities.{raw.hex()}", actual, list(bytes.fromhex(ref.stdout)), [mid, rid],
                "all five or six bytes; address and reserved flag bits retained, optional bridge absent versus zero")

    for raw in [b"\xf0\xff", b"\xf4\xfe", b"\xfb\xf0", b"\xfc\xf1", b"\xff\xff"]:
        moon, mid = run("chassis", True, restart=raw)
        ref, rid = run("raw 0 7", False, restart=raw)
        c, response = parsed(moon)[0], bytes.fromhex(ref.stdout)
        compare(f"C05.restart.fields.{raw.hex()}", [c["restart_cause"], c["restart_channel"]],
                [response[0] & 15, response[1] & 15], [mid, rid], "cause and channel low nibbles; high bits independently supplied")
        if c["restart_cause"] <= 11:
            text, tid = run("chassis restart_cause", False, restart=raw)
            compare(f"C05.restart.description.{raw.hex()}", "System restart cause: " + c["restart_description"] + "\n",
                    text.stdout, [mid, tid], "complete known-cause reference stdout")
        else:
            assert c["restart_description"] is None

    for version, count, free, added, erased, operations in [
        (0x51, 0, 0, 0, 0xffffffff, 0),
        (0x00, 1, 16, 0x20000000, 1700000000, 4),
        (0x50, 6, 0x1234, 0x1fffffff, 0, 0x80),
        (0xff, 0xffff, 0xffff, 0xffffffff, 0xffffffff, 0x8e),
    ]:
        raw = struct.pack("<BHHIIB", version, count, free, added, erased, operations)
        moon, mid = run("sel-info", True, info=raw)
        ref, rid = run("raw 10 64", False, info=raw)
        info = parsed(moon)[0]
        compare(f"C14.info.raw.version-{version:02x}",
                [info[k] for k in ("version", "entries", "free_space", "last_addition", "last_erase", "operations")],
                list(struct.unpack("<BHHIIB", bytes.fromhex(ref.stdout))), [mid, rid],
                "all info fields including unknown version bytes, unsigned maxima, timestamps and operation flags")
        text, tid = run("sel info", False, info=raw)
        printed = fields(text.stdout)
        expected = {"Version": f"{version & 15}.{version >> 4} ({'v1.5, v2 compliant' if version in (0x51, 2) else 'Unknown'})",
                    "Entries": str(info["entries"]), "Free Space": f"{info['free_space']} bytes" + (" or more" if free == 0xffff else ""),
                    "Overflow": str(bool(info["operations"] & 128)).lower(),
                    "Supported Cmds": " ".join(label for bit, label in [(8, "'Delete'"), (4, "'Partial Add'"), (2, "'Reserve'")]
                                               if info["operations"] & bit) or "None"}
        compare(f"C14.info.print.version-{version:02x}", {k: printed[k] for k in expected}, expected, [mid, tid],
                "version, entries, free-space, overflow and supported-command fields; percent/time formatting not compared")

    records = [
        struct.pack("<HBIHBBBBBBB", 0x0101, 2, 0, 0, 0, 1, 0, 1, 0, 0, 0),
        struct.pack("<HBIHBBBBBBB", 0x1234, 2, 0x1fffffff, 0xffff, 4, 1, 255, 0x81, 11, 0x12, 0xfe),
        struct.pack("<HBIHBBBBBBB", 0x8001, 2, 0x20000000, 0x8123, 4, 5, 31, 0x6f, 0, 255, 0xaa),
        struct.pack("<HBIHBBBBBBB", 0xfff0, 2, 0xffffffff, 0x2031, 255, 1, 128, 0xff, 255, 0x55, 0xaa),
        struct.pack("<HBI", 0xfff1, 0xc0, 0x12345678) + bytes.fromhex("570100010203040506"),
        struct.pack("<HB", 0xfffe, 0xe0) + bytes.fromhex("00010203040506070809aabbcc"),
    ]
    moon, mid = run("sel", True, records=records)
    decoded = parsed(moon)
    verbose, vid = run("-v sel list", False, records=records)
    printed = verbose_records(verbose.stdout)
    assert len(decoded) == len(printed) == len(records)
    for raw, event, text in zip(records, decoded, printed):
        record_id = int.from_bytes(raw[:2], "little")
        ref, rid = run(f"raw 10 67 0 0 {record_id & 255} {record_id >> 8} 0 255", False, records=records)
        reference_raw = bytes.fromhex(ref.stdout)[2:]
        if raw[2] == 2:
            wire = struct.pack("<HBIHBBBBBBB", event["id"], event["type"], event["timestamp"], event["generator_id"],
                               event["revision"], event["sensor_type"], event["sensor_number"],
                               event["event_type"] | (128 if event["deassertion"] else 0), *event["event_data"])
            expected = {"SEL Record ID": f"{event['id']:04x}", "Record Type": f"{event['type']:02x}",
                        "Generator ID": f"{event['generator_id']:04x}", "EvM Revision": f"{event['revision']:02x}",
                        "Sensor Number": f"{event['sensor_number']:02x}",
                        "Event Direction": "Deassertion Event" if event["deassertion"] else "Assertion Event",
                        "Event Data": bytes(event["event_data"]).hex()}
            compare(f"C14.record.verbose.{record_id:04x}", {k: text[k] for k in expected}, expected, [mid, vid],
                    "named reference record/gen/revision/sensor/direction/event-data fields; timestamp/type/OEM bytes also compared raw")
            if check_fixture_threshold(event) is not None:
                compare(f"C14.record.threshold.{record_id:04x}", event["threshold"], text["Description"], [mid, vid],
                        "interpreted revision-4 threshold description")
        else:
            wire = bytes(event["raw"])
        assert wire == raw
        compare(f"C14.record.raw.{record_id:04x}", list(wire), list(reference_raw), [mid, rid],
                "all 16 record bytes, standard typed fields reconstructed; high-byte IDs and timestamped/non-timestamped OEM records")

    check_fixture_leaves(leaves)
    with open(args.output, "w") as out:
        json.dump({"scope": "focused chassis/SEL direct field projections; synthetic localhost only; not full CLI/family parity",
                   "reference": reference, "implementation": reference_profile.implementation(args.moon_client),
                   "leaves": leaves, "executions": executions}, out, indent=2)
        out.write("\n")
    print(f"PASS: {len(leaves)} direct field projections across {len(executions)} executions")


if __name__ == "__main__":
    main()
