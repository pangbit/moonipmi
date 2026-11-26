"""Exercise the regular native CLI on saved synthetic host-capability payloads."""

import os
from pathlib import Path
import struct
import subprocess
import sys
import tempfile


def main():
    if len(sys.argv) != 2:
        raise SystemExit("Usage: python3 tools/host_capabilities_file_check.py <normal native CLI>")
    cli = Path(sys.argv[1]).resolve(strict=True)
    command = ("host", "decode-capabilities")
    with tempfile.TemporaryDirectory(prefix="moonipmi-host-capability-file-") as tmp:
        fixture = Path(tmp) / "stored payload.bin"
        query_path = Path(tmp) / "stored request.bin"

        def run(kind, data, *options):
            fixture.write_bytes(data)
            if kind is None:
                action = ("host", "decode-message-flags")
            elif kind == "event-buffer":
                action = ("host", "decode-event-buffer")
            elif kind == "spmi":
                action = ("host", "decode-spmi")
            elif kind == "smbios":
                action = ("host", "decode-smbios-ipmi")
            else:
                action = (*command, kind)
            result = subprocess.run([str(cli), *options, *action, str(fixture)],
                                    env={"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC"},
                                    capture_output=True, text=True, timeout=8)
            assert fixture.read_bytes() == data
            return result

        def run_device_id(kind, query, reply, *options):
            query_path.write_bytes(query)
            fixture.write_bytes(reply)
            result = subprocess.run([str(cli), *options, "host", "decode-device-id", kind, str(query_path), str(fixture)],
                                    env={"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC"},
                                    capture_output=True, text=True, timeout=8)
            assert query_path.read_bytes() == query and fixture.read_bytes() == reply
            return result

        def run_status(kind, data, *options):
            fixture.write_bytes(data)
            result = subprocess.run([str(cli), *options, "host", "decode-interface-status", kind, str(fixture)],
                                    env={"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC"},
                                    capture_output=True, text=True, timeout=8)
            assert fixture.read_bytes() == data
            return result

        for kind, value, rows in (
            ("kcs", 0x00, ("Reported phase: idle", "Last register class: input-data register", "SMS attention: clear",
                           "Input buffer full: clear", "Output buffer full: clear")),
            ("kcs", 0x4b, ("Reported phase: read", "Last register class: command register", "SMS attention: clear",
                           "Input buffer full: set", "Output buffer full: set")),
            ("kcs", 0x85, ("Reported phase: write", "Last register class: input-data register", "SMS attention: set",
                           "Input buffer full: clear", "Output buffer full: set")),
            ("kcs", 0xf0, ("Reported phase: error", "Last register class: input-data register", "SMS attention: clear",
                           "Input buffer full: clear", "Output buffer full: clear")),
            ("smic", 0x9f, ("Receive data ready: set", "Transmit data ready: clear", "SMI indicated: set",
                            "Event attention: set", "SMS attention: set", "Busy: set")),
            ("smic", 0x62, ("Receive data ready: clear", "Transmit data ready: set", "SMI indicated: clear",
                            "Event attention: clear", "SMS attention: clear", "Busy: clear")),
            ("bt", 0x94, ("BMC busy: set", "Host busy: clear", "SMS attention: set",
                          "BMC-to-host attention: clear", "Host-to-BMC attention: set", "Unexpected readback bits: 0x00")),
            ("bt", 0x6b, ("BMC busy: clear", "Host busy: set", "SMS attention: clear",
                          "BMC-to-host attention: set", "Host-to-BMC attention: clear", "Unexpected readback bits: 0x03")),
        ):
            prefix = {"kcs": "KCS status byte", "smic": "SMIC flags byte", "bt": "BT control readback"}[kind]
            caption = {"kcs": "Status", "smic": "Flags", "bt": "Control"}[kind]
            expected = [f"Saved {prefix} (not current interface state)", f"  {caption} (raw): 0x{value:02x}"]
            expected.extend(f"  {row}" for row in rows)
            seen = run_status(kind, bytes([value]))
            if (seen.returncode, seen.stderr, seen.stdout.splitlines()) != (0, "", expected):
                raise SystemExit(str(seen))
        for kind, raw, options, message in (
            ("kcs", b"", (), "saved host interface status must contain one byte"),
            ("smic", b"\x00\x01", (), "saved host interface status exceeds the 1-byte limit"),
            ("ssif", b"\x80", (), "host status byte layout must be kcs, smic or bt"),
            ("bt", b"\x00", ("-c",), "host decode-interface-status accepts no BMC or CSV options"),
            ("kcs", b"\x00", ("-Hfixture.invalid",), "host decode-interface-status accepts no BMC or CSV options"),
        ):
            seen = run_status(kind, raw, *options)
            if seen.returncode != 1 or seen.stdout or message not in seen.stderr:
                raise SystemExit(str(seen))

        def saved_ssif_blocks(message):
            start = b"\x03\x20\x00\x01" + message[:30]
            tail = message[30:]
            index = 0
            while len(tail) > 31:
                start += bytes([0x09, 32, index]) + tail[:31]
                tail = tail[31:]
                index += 1
            return start + bytes([0x09, len(tail) + 1, 0xff]) + tail

        def run_ssif_sdr(request, reply, *options):
            query_path.write_bytes(request)
            fixture.write_bytes(reply)
            result = subprocess.run([str(cli), *options, "host", "decode-ssif-sdr", str(query_path), str(fixture)],
                                    env={"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC"},
                                    capture_output=True, text=True, timeout=8)
            assert query_path.read_bytes() == request and fixture.read_bytes() == reply
            return result

        request = bytes.fromhex("020828230000000000ff")
        last_record_request = bytes.fromhex("020828230000ffff00ff")
        # A complete short local FRU locator fits in one SSIF read block.
        locator = bytes.fromhex("01 00 51 11 0d 20 0a 80 00 00 10 00 0a 01 00 c2 50 53")
        result = run_ssif_sdr(request, bytes.fromhex("03 17 2c 23 00 ff ff") + locator)
        if (result.returncode, result.stderr, result.stdout.splitlines()) != (0, "", [
            "Saved SSIF Get SDR record (locally reassembled, source not verified)",
            "  Request Selector: first (0x0000)", "  Record ID       : 0x0001",
            "  Next Record ID  : end marker (0xffff)", "  Record Type     : 0x11",
            f"  Raw Payload     : {locator[5:].hex()}",
        ]):
            raise SystemExit(str(result))
        for size, selected, selector, next_bytes, next_label in (
            (23, request, "first (0x0000)", b"\x86\x12", "0x1286"),
            (51, last_record_request, "last (0xffff)", b"\xff\xff", "end marker (0xffff)"),
            (52, request, "first (0x0000)", b"\x86\x12", "0x1286"),
            (245, request, "first (0x0000)", b"\x86\x12", "0x1286"),
        ):
            body = bytes([0x52]) * size
            logical = b"\x2c\x23\x00" + next_bytes + b"\x34\x12\x51\xc1" + bytes([size]) + body
            result = run_ssif_sdr(selected, saved_ssif_blocks(logical))
            expected = [
                "Saved SSIF Get SDR record (locally reassembled, source not verified)",
                f"  Request Selector: {selector}", "  Record ID       : 0x1234",
                f"  Next Record ID  : {next_label}", "  Record Type     : 0xc1", f"  Raw Payload     : {body.hex()}",
            ]
            if (result.returncode, result.stderr, result.stdout.splitlines()) != (0, "", expected):
                raise SystemExit(str(result))
        complete = saved_ssif_blocks(bytes.fromhex("2c23008612341251c134") + b"\x52" * 52)
        for query, blocks, options, message in (
            (request, bytes.fromhex("03 03 2c 23 c0"), (), "Get SDR failed (completion code 192)"),
            (request, bytes.fromhex("03 06 2c 23 cb 34 12 51"), (), "Get SDR failed (completion code 203)"),
            (request, b"\x03\x20\x01\x00" + complete[4:], (), "invalid saved SSIF multipart read start"),
            (request, complete[:36] + b"\x01" + complete[37:], (), "middle block has wrong size or sequence"),
            (request, complete[:68], (), "saved SSIF multipart read is incomplete"),
            (request, complete[:-1], (), "invalid saved SSIF read block length"),
            (last_record_request, complete, (), "record selector does not match"),
            (request, complete, ("-Hfixture.invalid",), "host decode-ssif-sdr accepts no BMC or CSV options"),
        ):
            result = run_ssif_sdr(query, blocks, *options)
            if result.returncode != 1 or result.stdout or message not in result.stderr:
                raise SystemExit(str(result))

        def run_saved_selftest(request, reply, *options):
            query_path.write_bytes(request)
            fixture.write_bytes(reply)
            result = subprocess.run([str(cli), *options, "host", "decode-selftest", str(query_path), str(fixture)],
                                    env={"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC"},
                                    capture_output=True, text=True, timeout=8)
            assert query_path.read_bytes() == request and fixture.read_bytes() == reply
            return result

        self_test_request = bytes.fromhex("1804")
        for code, detail, name, flags in (
            (0x55, 0x00, "passed", ()),
            (0x56, 0xff, "not implemented", ()),
            (0x57, 0x81, "device error", ("Controller firmware corruption", "SEL device inaccessible")),
            (0x58, 0xff, "fatal error", ()),
            (0xff, 0xaa, "reserved", ()),
            (0x62, 0x81, "device specific", ()),
        ):
            result = run_saved_selftest(self_test_request, bytes([0x1c, 4, 0, code, detail]))
            expected = ["Saved Get Self Test Results (not a test or verified current health)",
                        f"  Reported Result: {name}", f"  Code (raw)  : 0x{code:02x}",
                        f"  Detail (raw): 0x{detail:02x}"]
            expected.extend(f"  Reported: {label}" for label in flags)
            if (result.returncode, result.stderr, result.stdout.splitlines()) != (0, "", expected):
                raise SystemExit(str(result))
        for request, reply, options, message in (
            (bytes.fromhex("1904"), bytes.fromhex("1c04005500"), (), "expected a saved direct LUN-0"),
            (self_test_request, bytes.fromhex("1c04c1"), (), "Get Self Test Results failed (completion code 193)"),
            (self_test_request, bytes.fromhex("1c040055"), (), "Self Test Results must contain 2 bytes"),
            (self_test_request, bytes.fromhex("1c04005500"), ("-E",), "host decode-selftest accepts no BMC or CSV options"),
        ):
            result = run_saved_selftest(request, reply, *options)
            if result.returncode != 1 or result.stdout or message not in result.stderr:
                raise SystemExit(str(result))

        for kind, raw, details in (
            ("ssif", b"\x00\x88\x41\x3f",
             ("Interface Version: 1 (code 0)", "Transactions     : multipart start, middle and end",
              "PEC              : advertised", "Input Bytes      : 65", "Output Bytes     : 63")),
            ("ssif", b"\xa5\xc7\x20\x20",
             ("Interface Version: unrecognized (code 7)", "Transactions     : unrecognized",
              "PEC              : not advertised", "Input Bytes      : 32", "Output Bytes     : 32")),
            ("kcs", b"\x88\xf0\xff", ("Interface Version: 1 (code 0)", "Input Byte Limit : 255 or more")),
            ("smic", b"\x00\x02\x20", ("Interface Version: unrecognized (code 2)", "Input Byte Limit : 32")),
            ("bt", b"\x02\xff\x80\x1e\x03",
             ("Outstanding      : 2", "Input Length Max : 255", "Output Length Max: 128",
              "Response Seconds : 30", "Reported Retries : 3")),
        ):
            result = run(kind, raw)
            title = f"Saved {kind.upper()} host interface capabilities (reported, not verified)\n"
            expected = title + f"  Raw Payload      : {raw.hex()}\n" + "".join("  " + row + "\n" for row in details)
            if (result.returncode, result.stderr, result.stdout) != (0, "", expected):
                raise SystemExit(str(result))
        for kind, raw, error, options in (
            ("ssif", b"\x00\x00\x20", "SSIF capability payload must contain 4 bytes", ()),
            ("kcs", b"\x00\x00\x00", "KCS or SMIC reported a zero input limit", ()),
            ("bt", b"\x02\xff\x80\x1f\x03", "BT capability payload contains an invalid count, size or timeout", ()),
            ("bt", b"\0" * 6, "host capability payload exceeds the 5-byte limit", ()),
            ("smic", b"\x00\x02\x20", "host decode-capabilities accepts no BMC or CSV options", ("-E",)),
        ):
            result = run(kind, raw, *options)
            if result.returncode != 1 or result.stdout or error not in result.stderr:
                raise SystemExit(str(result))
        labels = ("Receive Message Available", "Event Message Buffer Full", "Watchdog Pre-timeout")
        for value, expected in (
            (0xf4, ("not reported", "not reported", "not reported")),
            (0x03, ("reported", "reported", "not reported")),
            (0x08, ("not reported", "not reported", "reported")),
        ):
            result = run(None, bytes([value]))
            lines = result.stdout.splitlines()
            if (result.returncode or result.stderr or not lines or
                    lines[0] != "Saved host message flags (reported, no queue was read)" or
                    [tuple(part.strip() for part in line.split(":", 1)) for line in lines[1:]] !=
                    [("Flags (raw)", f"0x{value:02x}"), *zip(labels, expected)]):
                raise SystemExit(str(result))
        for raw, message, options in (
            (b"", "Get Message Flags payload must contain 1 byte", ()),
            (b"\x01\x02", "host message flags payload exceeds the 1-byte limit", ()),
            (b"\x01", "host decode-message-flags accepts no BMC or CSV options", ("-E",)),
        ):
            result = run(None, raw, *options)
            if result.returncode != 1 or result.stdout or message not in result.stderr:
                raise SystemExit(str(result))
        event = b"\x02\x00\x00\x00\x20\x20\x00\x04\x25\x31\x6f\x00\xff\xff"
        for prefix, label in (
            (b"\xff\xff", "not established (reserved raw record ID)"),
            (b"\x00\x00", "not established (reserved raw record ID)"),
            (b"\xfe\xff", "0xfffe (reported, not verified)"),
        ):
            raw = prefix + event
            result = run("event-buffer", raw)
            if (result.returncode or result.stderr or
                    "Saved host event buffer record (no queue was read)" not in result.stdout or
                    f"Reported SEL ID  : {label}\n" not in result.stdout or raw.hex() not in result.stdout or
                    "Description      : Present" not in result.stdout or "Product Serial" in result.stdout):
                raise SystemExit(str(result))
        for raw, message, options in (
            (event, "SEL record must contain 16 bytes", ()),
            (b"\0" * 17, "host event buffer payload exceeds the 16-byte limit", ()),
            (b"\xff\xff" + event, "host decode-event-buffer accepts no BMC or CSV options", ("-E",)),
        ):
            result = run("event-buffer", raw, *options)
            if result.returncode != 1 or result.stdout or message not in result.stderr:
                raise SystemExit(str(result))

        def spmi(interface, interrupt, pci, space, *, length=65, revision=5, signature=b"SPMI",
                 specification=(0x01, 0x50),
                 compatibility=(0xa1, 0x22, 0x44), gsi=0xfedcba98):
            table = bytearray(65)
            struct.pack_into("<4sIB", table, 0, signature, length, revision)
            table[36:44] = bytes((interface, compatibility[0], *specification, interrupt, 0x2a, compatibility[1], pci))
            struct.pack_into("<I", table, 44, gsi)
            table[48:64] = bytes((space, 8, 0, 1)) + bytes.fromhex("0022114433665588") + b"\x01\x02\x03\x04"
            table[64] = compatibility[2]
            table[9] = -sum(table) % 256
            return bytes(table)

        normal = spmi(1, 0x83, 0x81, 1)
        for raw, details in (
            (spmi(1, 0x01, 0, 1, compatibility=(1, 0, 0), gsi=0), (
                "Interface          : KCS (raw 0x01)", "SCI GPE            : 0x2a (raw 0x2a)",
                "Global Interrupt   : not declared (raw 0x00000000)", "ACPI _UID bytes: 01020304",
                "Compatibility bytes (raw): 01/00/00",
            )),
            (normal, (
                "Interface          : KCS (raw 0x01)", "IPMI Revision Raw  : 0150",
                "Interrupt Flags    : 0x83", "SCI GPE            : 0x2a (raw 0x2a)",
                "Global Interrupt   : 4275878552 (raw 0xfedcba98)", "GAS Space          : system I/O (raw 0x01)",
                "GAS Raw            : 010800010022114433665588", "PCI Flags (raw)    : 0x81",
                "PCI locator bytes: 01020304", "Compatibility bytes (raw): a1/22/44",
            )),
            (spmi(4, 0x01, 0, 4), (
                "Interface          : SSIF (raw 0x04)", "SCI GPE            : not applicable or not declared (raw 0x2a)",
                "Global Interrupt   : not declared (raw 0xfedcba98)", "GAS Space          : SMBus (raw 0x04)",
                "ACPI _UID bytes: 01020304",
            )),
            (spmi(0xff, 0, 1, 0xfe), (
                "Interface          : unrecognized (raw 0xff)", "GAS Space          : unrecognized or inconsistent (raw 0xfe)",
                "Locator bytes (uninterpreted): 01020304",
            )),
            (spmi(4, 0, 1, 1), (
                "Interface          : SSIF (raw 0x04)", "GAS Space          : unrecognized or inconsistent (raw 0x01)",
                "Locator bytes (uninterpreted): 01020304",
            )),
        ):
            result = run("spmi", raw)
            if (result.returncode, result.stderr) != (0, "") or not (
                set(details) <= {line.strip() for line in result.stdout.splitlines()} and
                "not current resources" in result.stdout
            ):
                raise SystemExit(str(result))
        for raw, message, options in (
            (normal[:-1], "SPMI table must contain 65 bytes", ()),
            (normal + b"\x00", "SPMI table exceeds the 65-byte limit", ()),
            (spmi(1, 0, 0, 1, signature=b"NOPE"), "expected ACPI SPMI signature", ()),
            (spmi(1, 0, 0, 1, length=64), "incorrect SPMI declared length", ()),
            (spmi(1, 0, 0, 1, revision=4), "expected ACPI SPMI revision 5", ()),
            (normal[:-1] + b"\x00", "invalid SPMI table checksum", ()),
            (normal, "host decode-spmi accepts no BMC or CSV options", ("-E",)),
        ):
            result = run("spmi", raw, *options)
            if result.returncode != 1 or result.stdout or message not in result.stderr:
                raise SystemExit(str(result))

        payload = bytes.fromhex("2081010202005701003412")
        aux = b"\x00\x12\xfe\xff"
        simple_query = b"\x18\x01"
        bt_query = b"\x03\x18\xfd\x01"
        ssif_query = b"\x02\x02\x18\x01"
        for kind, query, reply, sequence, data in (
            ("kcs", simple_query, b"\x1c\x01\x00" + payload, "not on wire", payload),
            ("smic", simple_query, b"\x1c\x01\x00" + payload + aux, "not on wire", payload + aux),
            ("bt", bt_query, b"\x0f\x1c\xfd\x01\x00" + payload, "0xfd", payload),
            ("ssif", ssif_query, b"\x03\x0e\x1c\x01\x00" + payload, "not on wire", payload),
        ):
            result = run_device_id(kind, query, reply)
            expected = [
                f"Saved {kind.upper()} Get Device ID frames (matching fields, not verified hardware)",
                f"  Sequence (recorded): {sequence}",
                "  Device ID          : 0x20", "  IPMI Version       : 2.0",
                "  Manufacturer ID    : 343", "  Product ID         : 0x1234",
                f"  Reply Data (raw)   : {data.hex()}",
            ]
            if (result.returncode, result.stderr, result.stdout.splitlines()) != (0, "", expected):
                raise SystemExit(str(result))
        for kind, query, reply, message, options in (
            ("kcs", b"\x1a\x01", b"", "expected a saved LUN-0 Get Device ID request", ()),
            ("smic", simple_query, b"\x1c\x02\x00", "host Get Device ID response header does not match", ()),
            ("bt", bt_query, b"\x10\x1c\xfd\x01\x00" + payload, "invalid BT Get Device ID response length", ()),
            ("bt", bt_query, b"\x0f\x1c\x7d\x01\x00" + payload, "BT Get Device ID response sequence does not match", ()),
            ("bt", bt_query, b"\x04\x1c\xfd\x01\xc1", "Get Device ID failed (completion code 193)", ()),
            ("bt", bt_query, b"\x05\x1c\xfd\x01\x00\x80", "Get Device ID payload must contain 11 or 15 bytes", ()),
            ("unknown", simple_query, b"", "host Device ID framing must be kcs, smic, bt or ssif", ()),
            ("kcs", simple_query, b"", "host decode-device-id accepts no BMC or CSV options", ("-Hfixture.invalid",)),
            ("ssif", b"\x06" + ssif_query[1:], b"", "expected a saved single-part SSIF LUN-0 Get Device ID request", ()),
            ("ssif", ssif_query, b"\x03\x0f\x1c\x01\x00" + payload, "invalid SSIF Get Device ID block count", ()),
            ("ssif", ssif_query, b"\x03\x0e\x1c\x01\x00" + payload + b"\x00", "invalid SSIF Get Device ID block count", ()),
            ("ssif", ssif_query, b"\x03\x20\x00\x01" + bytes(30), "expected a single-part SSIF Get Device ID reply block", ()),
        ):
            result = run_device_id(kind, query, reply, *options)
            if result.returncode != 1 or result.stdout or message not in result.stderr:
                raise SystemExit(str(result))

        def type38(interface, revision, optional=b"", *, terminator=False, type_=38, length=None):
            header = struct.pack("<BBHBBBB", type_, 16 + len(optional) if length is None else length,
                                 0x1234, interface, revision, 0x42, 0xff)
            return header + bytes.fromhex("011032547698badc") + optional + (b"\x00\x00" if terminator else b"")

        base = type38(1, 0x20)
        for raw, lines in (
            (base, (
                "Handle             : 0x1234", "Interface          : KCS (raw 0x01)", "IPMI Revision      : 2.0 (raw 0x20)",
                "NV Storage         : none indicated (raw 0xff)", "Base Address Space : I/O",
                "Modifier (raw)     : not in formatted area",
            )),
            (type38(2, 0x15, b"\x89", terminator=True), (
                "Register Spacing   : 2 byte(s)", "Interrupt Flags    : level, active low",
                "Interrupt Number   : not specified or not interpreted (raw not in formatted area)",
            )),
            (type38(3, 0x21, b"\x4b\x0e\xde\xad", terminator=True), (
                "Interface          : BT (raw 0x03)", "Register Spacing   : 4 byte(s)",
                "Interrupt Flags    : level, active high", "Interrupt Number   : 14 (raw 0x0e)",
                "Extension (raw)    : dead",
            )),
            (type38(4, 0x20, b"\x4b\x00"), (
                "Interface          : SSIF (raw 0x04)", "Base Address Space : not interpreted",
                "Modifier (raw)     : 0x4b", "Register Spacing   : not interpreted",
                "Interrupt Number   : not specified or not interpreted (raw 0x00)",
            )),
            (type38(0xff, 0xa5, b"\x00\x07"), (
                "Interface          : unrecognized (raw 0xff)", "IPMI Revision      : unrecognized (raw 0xa5)",
                "Base Address (raw) : 011032547698badc", "Interrupt Number   : not specified or not interpreted (raw 0x07)",
            )),
        ):
            result = run("smbios", raw)
            if (result.returncode, result.stderr) != (0, "") or not (
                set(lines) <= {line.strip() for line in result.stdout.splitlines()} and
                "not current resources" in result.stdout
            ):
                raise SystemExit(str(result))
        for raw, message, options in (
            (base[:-1], "SMBIOS IPMI record must contain 16..257 bytes", ()),
            (type38(1, 0x20, type_=42), "expected SMBIOS IPMI Device Information type 38", ()),
            (type38(1, 0x20, length=15), "invalid SMBIOS IPMI formatted length", ()),
            (type38(1, 0x20, length=18), "invalid SMBIOS IPMI formatted length", ()),
            (base + b"\x00", "unexpected data after the SMBIOS IPMI formatted area", ()),
            (base + b"\x00\x01", "unexpected data after the SMBIOS IPMI formatted area", ()),
            (base + b"\x00\x00" + base, "unexpected data after the SMBIOS IPMI formatted area", ()),
            (base, "host decode-smbios-ipmi accepts no BMC or CSV options", ("-Hfixture.invalid",)),
        ):
            result = run("smbios", raw, *options)
            if result.returncode != 1 or result.stdout or message not in result.stderr:
                raise SystemExit(str(result))
        def compare_declarations(acpi, smbios, *options):
            query_path.write_bytes(acpi)
            fixture.write_bytes(smbios)
            result = subprocess.run([str(cli), *options, "host", "compare-declarations", str(query_path), str(fixture)],
                                    env={"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC"},
                                    capture_output=True, text=True, timeout=8)
            assert query_path.read_bytes() == acpi and fixture.read_bytes() == smbios
            return result

        for acpi, smbios, matches in (
            (normal, type38(1, 0x15), ("KCS (raw 0x01)", "KCS (raw 0x01)", "same", "1.5 (raw 0150)", "1.5 (raw 15)", "same")),
            (normal, type38(3, 0x20), ("KCS (raw 0x01)", "BT (raw 0x03)", "different", "1.5 (raw 0150)", "2.0 (raw 20)", "different")),
            (spmi(0xff, 0, 0, 1), type38(0xff, 0x15),
             ("not interpreted (raw 0xff)", "not interpreted (raw 0xff)", "not comparable", "1.5 (raw 0150)", "1.5 (raw 15)", "same")),
            (spmi(1, 0, 0, 1, specification=(0x01, 0x51)), type38(1, 0x15),
             ("KCS (raw 0x01)", "KCS (raw 0x01)", "same", "not comparable in common format (raw 0151)", "1.5 (raw 15)", "not comparable")),
        ):
            prefixes = ("SPMI interface    ", "Type 38 interface ", "Interface fields  ",
                        "SPMI revision     ", "Type 38 revision  ", "Revision fields   ")
            expected = ["Saved host declarations (not identity, a route or current resources)"]
            expected += [f"  {label}: {value}" for label, value in zip(prefixes, matches)]
            result = compare_declarations(acpi, smbios)
            if (result.returncode, result.stderr, result.stdout.splitlines()) != (0, "", expected):
                raise SystemExit(str(result))
        for acpi, smbios, options, message in (
            (normal[:-1] + bytes([normal[-1] ^ 1]), base, (), "invalid SPMI table checksum"),
            (normal, type38(1, 0x20, type_=42), (), "expected SMBIOS IPMI Device Information type 38"),
            (normal, base, ("-c",), "host compare-declarations accepts no BMC or CSV options"),
            (normal, base, ("-Hfixture.invalid",), "host compare-declarations accepts no BMC or CSV options"),
        ):
            result = compare_declarations(acpi, smbios, *options)
            if result.returncode != 1 or result.stdout or message not in result.stderr:
                raise SystemExit(str(result))
    print("Passed 10 native host capability file cases; no host interface or network was opened.")
    print("Passed 6 native host message flags file cases; no queue was read or changed.")
    print("Passed 6 native saved host event buffer cases; no log or queue was contacted.")
    print("Passed 12 native saved ACPI SPMI cases; no firmware, host interface, or route was accessed.")
    print("Passed 16 native saved host Device ID frame and block cases; no driver, queue, or device was opened.")
    print("Passed 13 native saved SMBIOS IPMI cases; no firmware or address was accessed.")
    print("Passed 13 native saved register-status file cases; no interface opened or state changed.")
    print("Passed 13 native saved SSIF repository block cases; no SMBus transaction or retry was issued.")
    print("Passed 10 native saved self-test file cases; no test, device or transport was started.")
    print("Passed 8 native saved firmware declaration comparisons; no route or hardware identity was inferred.")


if __name__ == "__main__":
    main()
