#!/usr/bin/env python3
"""Direct chassis/SEL field comparisons at boundary values, on localhost only."""
import argparse
import json
import struct

from diagnostics_check import execute, fields, parsed
import diagnostics_fixture as fixture
import reference_profile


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


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--moon-client", required=True)
    parser.add_argument("--output", required=True)
    reference_profile.add_arguments(parser)
    args = parser.parse_args()
    ipmitool, reference = reference_profile.resolve(args)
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
