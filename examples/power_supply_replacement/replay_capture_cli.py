"""Review separate synthetic SDR, SEL and FRU snapshots using the normal CLI."""

import argparse
import json
import os
from pathlib import Path
import struct
import subprocess
import tempfile

from replay_saved_inventory import write_saved_inputs

EXAMPLE = Path(__file__).resolve().parent
SEL_DESCRIPTIONS = {
    "original": ["Present"],
    "empty-slot": ["Present", "Absent"],
    "replacement": ["Present", "Absent", "Present"],
    "original-fru-unreadable": ["Present"],
}
SLOT_OBSERVATIONS = {
    "original": ("Present", "image supplied", '"SN-010"', '"AT-ORIGINAL"'),
    "empty-slot": ("Absent", "Area Info completion 0xcb; no FRU image", "unknown", "unknown"),
    "replacement": ("Present", "image supplied", '"SN-020"', '"AT-NEW"'),
    "original-fru-unreadable": ("Present", "Area Info completion 0xcb; no FRU image", "unknown", "unknown"),
}


def required_rows(output, text_prefix):
    return [line.split(":", 1)[1].strip() for line in output.splitlines() if line.startswith(text_prefix)]


def product_image(serial_field, tag_field):
    # Other Product Area fields are present but empty. The provided type/length
    # bytes let the test distinguish binary or empty fields from usable text.
    area = bytearray(b"\x01\0\0\xc0\xc0\xc0\xc0" + serial_field + tag_field + b"\xc0\xc1")
    area.extend(bytes((-len(area) - 1) % 8))
    area[1] = (len(area) + 1) // 8
    area.append(-sum(area) % 256)
    return b"\x01\x00\x00\x00\x01\x00\x00\xfe" + area


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("moonipmi", type=Path, help="path to the native MoonIPMI executable just built")
    cli = parser.parse_args().moonipmi.resolve(strict=True)
    inventory = json.loads((EXAMPLE / "snapshots.json").read_text())
    sel_snapshots = json.loads((EXAMPLE / "saved_inventory_sel.json").read_text())
    sdr_records = [bytes.fromhex(raw) for raw in inventory["sdr_records"]]
    sdr_rows = [f"0x{int.from_bytes(r[:2], 'little'):04x},0x{r[3]:02x},{r[5:].hex()}" for r in sdr_records]
    assert set(inventory["snapshots"]) == set(sel_snapshots) == set(SEL_DESCRIPTIONS)

    def invoke(*args):
        return invoke_cli(*args, text=True)

    def invoke_cli(*args, text):
        return subprocess.run([str(cli), *map(str, args)], capture_output=True, text=text,
                              env={"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC"}, timeout=10)

    def run(*args):
        result = invoke(*args)
        if result.returncode or result.stderr:
            raise SystemExit(f"{' '.join(map(str, args))}: {result.stderr.strip() or result.returncode}")
        return result.stdout

    def require(condition, detail):
        if not condition:
            raise SystemExit(detail)

    verdicts = []
    with tempfile.TemporaryDirectory(prefix="moonipmi-saved-cli-") as temp:
        base = Path(temp)
        write_saved_inputs(base)
        slot_command = ("fru", "inspect-slot")
        slot_json = (*slot_command, "--json")

        def slot_args(directory):
            return tuple(directory / name for name in (
                "sdr.bin", "sensor-request.bin", "sensor-reply.bin",
                "fru-request.bin", "fru-reply.bin",
            ))

        for name, snapshot in inventory["snapshots"].items():
            directory = base / name
            sdr = directory / "sdr.bin"
            require(run("-c", "sdr", "readraw", sdr).splitlines() == sdr_rows, name + ": SDR bytes changed")
            locator_text = run("sdr", "readraw", sdr)
            require(required_rows(locator_text, "Local FRU ID") == ["0x0a", "0x0a"],
                    name + ": expected two locator records for local FRU 0x0a")

            sel = directory / "sel.bin"
            sel_entries = [bytes.fromhex(value) for value in sel_snapshots[name]]
            sel_rows = [f"0x{int.from_bytes(e[:2], 'little'):04x},0x{e[2]:02x},{e.hex()}" for e in sel_entries]
            require(run("-c", "sel", "readraw", sel).splitlines() == sel_rows, name + ": raw SEL rows changed")
            sel_text = run("sel", "readraw", sel)
            descriptions = required_rows(sel_text, "Description")
            require(descriptions == SEL_DESCRIPTIONS[name], name + ": recorded transitions changed")
            require(not any(text in sel_text for text in ("PSU 1 presence", "Product Serial", "Product Asset Tag")),
                    name + ": SEL result inferred a link to other capture files")
            projected_log = json.loads(run("sel", "readraw", "--json", sel))
            require(projected_log["schema"] == "moonipmi.saved-sel/v1" and
                    projected_log["record_count"] == len(sel_entries) and
                    [row["raw_hex"] for row in projected_log["records"]] == [entry.hex() for entry in sel_entries] and
                    [row["event"]["description"] for row in projected_log["records"]] == descriptions and
                    not any(token in json.dumps(projected_log).lower() for token in ("asset", "serial", "slot", "fru")),
                    name + ": structured SEL captures changed rows or introduced identity")

            if snapshot["fru_image"]:
                fru = directory / "fru.bin"
                decoded = run("fru", "decode", fru)
                expected = snapshot["expected"]["fru print"]["stdout"]
                labels = (" Product Serial ", " Product Asset Tag ")
                values = []
                for label in labels:
                    want = sorted(set(required_rows("\n".join(expected), label)))
                    got = required_rows(decoded, label)
                    require(len(want) == 1 and got == want, name + ": FRU " + label.strip() + " differs")
                    values.extend(got)
                identity = " / ".join(values)
            else:
                identity = "unknown (no saved FRU image)"
            supplied = (directory / "fru.bin",) if snapshot["fru_image"] else ()
            view = run(*slot_command, *slot_args(directory), *supplied)
            fields = tuple(required_rows(view, "  " + label + ":")[0] for label in (
                "Recorded Presence", "Saved FRU Evidence", "Saved FRU Product Serial", "Saved FRU Product Asset Tag",
            ))
            require(fields == SLOT_OBSERVATIONS[name] and
                    required_rows(view, "  SDR Entity:") == ["10.1"] and
                    required_rows(view, "  Local FRU ID:") == ["0x0a"] and
                    required_rows(view, "  FRU Locator:") ==
                    ['"PSU inventory" (SDR 0x0001)', '"PSU slot alias" (SDR 0x0003)'] and
                    "not current state or verified origin" in view and "SEL" not in view,
                    name + ": slot snapshot lost metadata, invents identity, or links SEL")
            encoded = run(*slot_json, *slot_args(directory), *supplied)
            serial, tag = (json.loads(field) if field != "unknown" else None
                           for field in SLOT_OBSERVATIONS[name][2:])
            require(encoded.count("\n") == 1 and json.loads(encoded) == {
                "schema": "moonipmi.saved-slot/v1",
                "scope": "saved_inputs_origin_unverified",
                "entity_id": 10, "entity_instance": 1, "sensor_number": 49, "sensor_record_id": 2,
                "local_fru_id": 10,
                "locators": [
                    {"sdr_record_id": 1, "name": "PSU inventory", "raw_name_hex": b"PSU inventory".hex()},
                    {"sdr_record_id": 3, "name": "PSU slot alias", "raw_name_hex": b"PSU slot alias".hex()},
                ],
                "presence": {"status": SLOT_OBSERVATIONS[name][0].lower(), "completion_code": 0, "mask": None},
                "fru": {
                    "status": "image_supplied" if supplied else "area_info_failed",
                    "area_info_completion_code": 0 if supplied else 0xCB,
                    "declared_size_bytes": len(bytes.fromhex(snapshot["fru_image"])) if supplied else None,
                    "word_access": False if supplied else None,
                    "product_serial": serial, "product_asset_tag": tag,
                },
            }, name + ": machine output lost an independent presence or inventory value")
            verdicts.append(f"{name}: recorded SEL {', '.join(descriptions)}; separately saved FRU {identity}")

        prior_slot = slot_args(base / "original")
        no_image = run(*slot_command, *prior_slot)
        require("no image supplied (Area Info declares " in no_image and
                required_rows(no_image, "  Saved FRU Product Serial:") == ["unknown"],
                "successful Area Info without a saved image was treated as readable identity")
        missing_json = json.loads(run(*slot_json, *prior_slot))["fru"]
        require(missing_json["status"] == "image_not_supplied" and
                missing_json["area_info_completion_code"] == 0 and
                missing_json["declared_size_bytes"] > 0 and missing_json["word_access"] is False and
                missing_json["product_serial"] is None and missing_json["product_asset_tag"] is None,
                "JSON confused missing image and a failed Area Info query")
        no_sensor = base / "sensor failure.bin"
        no_sensor.write_bytes(b"\x14\x2d\xcb")
        fru_image = base / "original/fru.bin"
        no_reading = run(*slot_command, *prior_slot[:2], no_sensor, *prior_slot[3:], fru_image)
        require(required_rows(no_reading, "  Recorded Presence:") ==
                ["Unknown (Get Sensor Reading completion 0xcb)"] and
                required_rows(no_reading, "  Saved FRU Product Serial:") == ['"SN-010"'],
                "unavailable presence hid evidence or was treated as physical absence")
        no_reading_json = json.loads(run(*slot_json, *prior_slot[:2], no_sensor, *prior_slot[3:], fru_image))
        require(no_reading_json["presence"] == {"status": "completion_failed", "completion_code": 0xCB, "mask": None}
                and no_reading_json["fru"]["product_serial"] == "SN-010",
                "JSON inferred absence from a completion or hid the independently supplied image")
        conflict_file = base / "conflicting presence.bin"
        conflict_file.write_bytes(b"\x14\x2d\x00\x00\xc0\x03")
        conflict = json.loads(run(*slot_json, *prior_slot[:2], conflict_file, *prior_slot[3:]))
        require(conflict["presence"] == {"status": "conflicting_states", "completion_code": 0, "mask": 3},
                "JSON normalized a conflicting presence mask to a yes/no value")
        ambiguous = base / "ambiguous presence.bin"
        ambiguous.write_bytes(prior_slot[0].read_bytes() + next(row for row in sdr_records if row[3] == 0x02))
        for args, diagnostic in (
            ((*slot_command, ambiguous, *prior_slot[1:], fru_image), "multiple direct SDRs"),
            ((*slot_command, *slot_args(base / "empty-slot"), fru_image), "unexpected data or image"),
            (("-c", *slot_command, *prior_slot), "no BMC or CSV options"),
            (("-E", *slot_command, *prior_slot), "no BMC or CSV options"),
            ((*slot_json, ambiguous, *prior_slot[1:]), "multiple direct SDRs"),
            (("-E", *slot_json, *prior_slot), "no BMC or CSV options"),
        ):
            result = invoke(*args)
            require(result.returncode == 1 and not result.stdout and diagnostic in result.stderr,
                    "invalid slot selection accepted or produced partial output")

        def write(name, data):
            path = base / name
            path.write_bytes(data)
            return path

        def exact_raw(args, wanted):
            result = invoke_cli(*args, "raw", text=False)
            require((result.returncode, result.stderr, result.stdout) == (0, b"", wanted),
                    "validated raw output changed bytes or included text: " + " ".join(map(str, args)))
            return result.stdout

        def framed_pair(request, reply):
            return request + struct.pack("<H", len(reply)) + reply

        assembled_sdr = b""
        for index, record in enumerate(sdr_records):
            record_id = int.from_bytes(record[:2], "little")
            next_id = sdr_records[index + 1][:2] if index + 1 < len(sdr_records) else b"\xff\xff"
            payload = b"MRS1"
            for offset, chunk in ((0, record[:5]), (5, record[5:])):
                payload += framed_pair(struct.pack("<HHBB", 0xabcd, record_id, offset, len(chunk)),
                                       b"\x00" + next_id + chunk)
            assembled_sdr += exact_raw(("sdr", "reassemble-repository-record", write("record pair.capture", payload)),
                                       record)
        exported_sdr = write("reassembled SDR.bin", assembled_sdr)
        require(assembled_sdr == prior_slot[0].read_bytes(), "reassembled SDR file differs from the original")
        raw_fru = fru_image.read_bytes()
        fru_pairs = b"MFI1" + framed_pair(b"\x0a", prior_slot[-1].read_bytes()[2:])
        for offset in range(0, len(raw_fru), 9):
            chunk = raw_fru[offset:offset + 9]
            fru_pairs += framed_pair(struct.pack("<BHB", 10, offset, len(chunk)),
                                     b"\x00" + bytes([len(chunk)]) + chunk)
        exported_fru = write("reassembled FRU.bin", exact_raw(
            ("fru", "reassemble", write("inventory pairs.capture", fru_pairs)), raw_fru))
        require(run(*slot_command, exported_sdr, *prior_slot[1:], exported_fru) ==
                run(*slot_command, *prior_slot, fru_image),
                "slot workflow differed after reassembling the saved SDR and FRU data")

        recorded_sel = (base / "original/sel.bin").read_bytes()
        selected_sel = write("selected SEL request.bin", b"\x28\x43\x00\x00" + recorded_sel[:2] + b"\x00\xff")
        sel_reply = b"\x2c\x43\x00\xff\xff" + recorded_sel
        exported_sel = write("reassembled SEL.bin", exact_raw(
            ("sel", "decode-entry", selected_sel, write("selected SEL reply.bin", sel_reply)), recorded_sel))
        require(run("sel", "readraw", exported_sel) == run("sel", "readraw", base / "original/sel.bin"),
                "the reassembled SEL record differed in standalone replay")
        for args in (
            ("sdr", "reassemble-repository-record", write("broken SDR.capture", payload[:-1])),
            ("fru", "reassemble", write("broken FRU.capture", fru_pairs[:-1])),
            ("sel", "decode-entry", selected_sel, write("broken SEL reply.bin", sel_reply[:-1])),
        ):
            malformed = invoke_cli(*args, "raw", text=False)
            require(malformed.returncode == 1 and not malformed.stdout and malformed.stderr,
                    "incomplete saved exchange emitted binary output")

        template = next(record for record in sdr_records if record[3] == 0x11)
        probes = []
        for index, (at, value) in enumerate(((7, 0), (8, 0x10), (9, 0x80), (15, 0xff)), start=10):
            data = bytearray(template)
            data[:2] = index.to_bytes(2, "little")
            data[at] = value
            probes.append(bytes(data))
        locator_cases = base / "locator probes.bin"
        locator_cases.write_bytes(template + b"".join(probes))
        rows = run("sdr", "readraw", locator_cases)
        require(required_rows(rows, "Local FRU ID") == ["0x0a"] and
                required_rows(rows, "FRU Entity") == ["10.1"] * 4,
                "raw locator view mislabeled a physical, routed or malformed ID as local")
        raw_rows = run("-c", "sdr", "readraw", locator_cases)
        require(raw_rows.splitlines() ==
                [f"0x{int.from_bytes(r[:2], 'little'):04x},0x11,{r[5:].hex()}"
                 for r in (template, *probes)],
                "raw CSV no longer preserves invalid/routed locator bytes")

        def framed_sdr(record_id, kind, body):
            return record_id.to_bytes(2, "little") + bytes([0x51, kind, len(body)]) + body

        groups = (
            framed_sdr(20, 0x08, bytes.fromhex("2581600a01081a00000000")),
            framed_sdr(21, 0x08, bytes.fromhex("1301800a070a081d001d00")),
            framed_sdr(22, 0x08, bytes.fromhex("2501800a010b0200000000")),
            framed_sdr(23, 0x09, bytes.fromhex("2501800a010a0200000000")),
            framed_sdr(24, 0x09, bytes.fromhex("2581200040731f0a6174200a61") + bytes(14)),
            framed_sdr(25, 0x09, bytes.fromhex("13012410a000000a6474300a66") + bytes(14)),
        )
        group_file = base / "entity groups.bin"
        group_file.write_bytes(b"".join(groups))
        view = run("sdr", "readraw", group_file)
        require(required_rows(view, "SDR Group Container") == ["37.1 (logical)", "19.1"] and
                required_rows(view, "Stored Member") == ["10.1", "8.26"] and
                required_rows(view, "Stored Range") == ["10.7 .. 10.8", "29.0 .. 29.0"] and
                required_rows(view, "Record Link Flag") == ["true", "false"] and
                required_rows(view, "Presence Policy Flag") == ["true", "false"],
                "system group viewer inferred an invalid/device-relative group or lost a recorded flag")
        require(required_rows(view, "SDR Addressed Container") ==
                ["37.1 (logical) [address-byte=0x20, channel-byte=0x00]",
                 "19.1 [address-byte=0x24, channel-byte=0x10]"] and
                required_rows(view, "Stored Addressed Member") ==
                ["10.97 [address-byte=0x73, channel-byte=0x1f]",
                 "10.97 [address-byte=0x74, channel-byte=0x20]"] and
                required_rows(view, "Stored Addressed Range") ==
                ["10.100 [address-byte=0x00, channel-byte=0x00] .. "
                 "10.102 [address-byte=0x74, channel-byte=0x30]"] and
                required_rows(view, "Addressed Link Flag") == ["true", "false"] and
                required_rows(view, "Addressed Presence Policy Flag") == ["false", "true"],
                "device-relative view collapsed scopes, normalized bytes or interpreted a malformed record")
        raw_groups = run("-c", "sdr", "readraw", group_file)
        require(raw_groups.splitlines() ==
                [f"0x{int.from_bytes(r[:2], 'little'):04x},0x{r[3]:02x},{r[5:].hex()}" for r in groups],
                "group annotations altered raw CSV")

        controllers = (
            framed_sdr(30, 0x12, bytes.fromhex("23a3e59f101112078255c4") + b"BMC2"),
            framed_sdr(31, 0x12, bytes.fromhex("20000000000000000000c280ff")),
            framed_sdr(32, 0x12, bytes.fromhex("20000080000000000000c4") + b"BMC"),
        )
        controllers_file = base / "controller locator bins.bin"
        controllers_file.write_bytes(b"".join(controllers))
        view = run("sdr", "readraw", controllers_file)
        require(required_rows(view, "MC Locator Address Byte") == ["0x23", "0x20"] and
                required_rows(view, "MC Locator Channel") == ["3 (raw 0xa3)", "0 (raw 0x00)"] and
                required_rows(view, "MC Locator Entity") == ["7.2 (logical)", "unspecified"] and
                required_rows(view, "MC Power/Init Flags") == ["0xe5", "0x00"] and
                required_rows(view, "MC Declared Capabilities") ==
                ["sensor device, SDR access, SEL device, FRU inventory, IPMB event receiver, chassis device",
                 "none declared"] and required_rows(view, "Stored Name") == ["BMC2"],
                "controller locator lost raw address, invented a name, or inferred a malformed record")
        require(run("-c", "sdr", "readraw", controllers_file).splitlines() ==
                [f"0x{int.from_bytes(r[:2], 'little'):04x},0x12,{r[5:].hex()}" for r in controllers],
                "controller locator view altered raw CSV")

        generic_devices = (
            framed_sdr(40, 0x10, bytes.fromhex("24a3b983770902088355c4") + b"CTRL"),
            framed_sdr(41, 0x10, bytes.fromhex("00a20000000a00000000c280ff")),
            framed_sdr(42, 0x10, bytes.fromhex("24a3b983770902088355c4") + b"CTR"),
        )
        generic_file = base / "other locators.bin"
        generic_file.write_bytes(b"".join(generic_devices))
        view = run("sdr", "readraw", generic_file)
        require(required_rows(view, "Generic Access Address Byte") == ["0x24", "0x00"] and
                required_rows(view, "Generic Device 7-bit Address") == ["0x51 (raw 0xa3)", "0x51 (raw 0xa2)"] and
                required_rows(view, "Generic Channel") == ["13", "0"] and
                required_rows(view, "Generic Access LUN") == ["3", "0"] and
                required_rows(view, "Generic Private Bus Field") == ["1", "0"] and
                required_rows(view, "Generic Extra Addresses") == ["3", "0"] and
                required_rows(view, "Generic Entity") == ["8.3 (logical)", "unspecified"] and
                required_rows(view, "Generic Type/Modifier") == ["0x09/0x02", "0x0a/0x00"] and
                required_rows(view, "Stored Name") == ["CTRL"],
                "generic locator mixed channel/address, expanded span or inferred invalid data")
        require(run("-c", "sdr", "readraw", generic_file).splitlines() ==
                [f"0x{int.from_bytes(r[:2], 'little'):04x},0x10,{r[5:].hex()}" for r in generic_devices],
                "generic locator view altered raw CSV")

        event_sensors = (
            framed_sdr(50, 0x03, bytes.fromhex("203e310a81256f538600bcc5") + b"Event"),
            framed_sdr(51, 0x03, bytes.fromhex("6b00fe0702076f00000000c280ff")),
            framed_sdr(52, 0x03, bytes.fromhex("2000ff0a01256f0000000000")),
        )
        events_file = base / "event-only records.bin"
        events_file.write_bytes(b"".join(event_sensors))
        view = run("sdr", "readraw", events_file)
        require(required_rows(view, "Event-Only Sensor Number") == ["0x31", "0xfe"] and
                required_rows(view, "Event-Only Owner") ==
                ["IPMB 7-bit address 0x10 (raw 0x20)", "system software ID 0x35 (raw 0x6b)"] and
                required_rows(view, "Event-Only Channel/LUNs") ==
                ["3 / 2 / 3 (channel/sensor/FRU)", "0 / 0 / 0 (channel/sensor/FRU)"] and
                required_rows(view, "Event-Only Entity") == ["10.1 (logical)", "7.2"] and
                required_rows(view, "Event-Only Type Codes") == ["0x25/0x6f", "0x07/0x6f"] and
                required_rows(view, "Event-Only Share Field") == ["3 (raw 0x53/0x86)", "0 (raw 0x00/0x00)"] and
                required_rows(view, "Stored Name") == ["Event"],
                "Event-Only viewer conflated owners, expanded sharing, or inferred reserved data")
        require(run("-c", "sdr", "readraw", events_file).splitlines() ==
                [f"0x{int.from_bytes(r[:2], 'little'):04x},0x03,{r[5:].hex()}" for r in event_sensors],
                "Event-Only labels altered raw CSV")

        confirmations = (
            framed_sdr(60, 0x13, bytes.fromhex("2317349f09023412a59a78") + bytes(range(16))),
            framed_sdr(61, 0x13, bytes.fromhex("20000080fa00ffffffffff") + bytes(16)),
            framed_sdr(62, 0x13, bytes.fromhex("2000008001510000000000") + bytes(16)),
            framed_sdr(63, 0x13, bytes(26)),
        )
        confirmations_file = base / "recorded controllers.bin"
        confirmations_file.write_bytes(b"".join(confirmations))
        view = run("sdr", "readraw", confirmations_file)
        require(required_rows(view, "MC Confirmation Address Byte") == ["0x23", "0x20", "0x20"] and
                required_rows(view, "MC Confirmation Channel") == ["3", "0", "0"] and
                required_rows(view, "MC Confirmation Device ID") == ["0x17", "unspecified", "unspecified"] and
                required_rows(view, "MC Confirmation Revision") == ["4", "0", "0"] and
                required_rows(view, "MC Confirmation Firmware") ==
                ["31.09", "0 / minor BCD unrecognized (raw 0xfa)", "0.01"] and
                required_rows(view, "MC Confirmation IPMI Version") ==
                ["2.0", "unrecognized (raw 0x00)", "1.5"] and
                required_rows(view, "MC Confirmation Manufacturer") ==
                ["0x51234", "ignore for comparison", "0x00000"] and
                required_rows(view, "MC Confirmation Product") ==
                ["0x789a", "ignore for comparison", "unspecified"] and
                required_rows(view, "MC Confirmation GUID (raw)") ==
                [bytes(range(16)).hex(), "unspecified", "unspecified"],
                "stored confirmation lost sentinel differences, GUID bytes or BCD fields")
        require(run("-c", "sdr", "readraw", confirmations_file).splitlines() ==
                [f"0x{int.from_bytes(r[:2], 'little'):04x},0x13,{r[5:].hex()}" for r in confirmations],
                "controller confirmation view altered raw CSV")

        sdr_compare = ("sdr", "compare-captures")
        def compare_records(kind, before, after, matches, old, current):
            def record(row):
                return {"record_id": int.from_bytes(row[:2], "little"),
                        "record_type": row[3] if kind == "sdr" else row[2], "raw_hex": row.hex()}

            result = run(kind, "compare-captures", "--json", before, after)
            require(result.count("\n") == 1 and json.loads(result) == {
                "schema": "moonipmi.saved-record-diff/v1", "scope": "exact_record_bytes_only",
                "capture_kind": kind, "exact_matches": matches,
                "only_before": [record(row) for row in old], "only_after": [record(row) for row in current],
            }, f"{kind} JSON diff lost rows, duplicates, or scope")

        require(run(*sdr_compare, base / "original/sdr.bin", base / "replacement/sdr.bin") ==
                f"Exact matching rows: {len(sdr_records)}\nOnly in before capture: 0\nOnly in after capture: 0\n",
                "recorded SDR aliases should remain unchanged, irrespective of separate FRU identity")
        compare_records("sdr", base / "original/sdr.bin", base / "replacement/sdr.bin", len(sdr_records), [], [])
        before_sdr = base / "before inventory.bin"
        after_sdr = base / "after inventory.bin"
        locator, alias = [row for row in sdr_records if row[3] == 0x11]
        changed = alias[:-1] + bytes([alias[-1] ^ 1])
        opaque = framed_sdr(200, 0xf1, bytes(range(255)))
        before_sdr.write_bytes(locator + alias + opaque + locator)
        after_sdr.write_bytes(changed + locator + opaque + changed)
        sdr_select = (*sdr_compare, before_sdr, after_sdr)

        def raw_sdr_line(row):
            return f"  0x{int.from_bytes(row[:2], 'little'):04x} 0x{row[3]:02x} {row.hex()}\n"

        require(run(*sdr_select) ==
                "Exact matching rows: 2\nOnly in before capture: 2\n" +
                raw_sdr_line(alias) + raw_sdr_line(locator) +
                "Only in after capture: 2\n" + raw_sdr_line(changed) * 2,
                "SDR comparison lost a duplicate, framing, or treated record ID as identity")
        compare_records("sdr", before_sdr, after_sdr, 2, [alias, locator], [changed, changed])
        require(before_sdr.read_bytes() == locator + alias + opaque + locator and
                after_sdr.read_bytes() == changed + locator + opaque + changed,
                "comparison changed an input file")
        after_sdr.write_bytes(locator + locator + opaque + alias)
        require(run(*sdr_select) == "Exact matching rows: 4\nOnly in before capture: 0\nOnly in after capture: 0\n",
                "SDR comparison depends on matching-row order")
        after_sdr.write_bytes(opaque[:-1])
        result = invoke(*sdr_select)
        require(result.returncode == 1 and not result.stdout and
                "after SDR capture: SDR capture has an incomplete record body" in result.stderr,
                "truncated SDR capture produced a partial result")
        result = invoke("-E", *sdr_select)
        require(result.returncode == 1 and not result.stdout and "no BMC" in result.stderr,
                "SDR capture comparison accepted a BMC option")

        before_log = base / "before log.bin"
        after_log = base / "after log.bin"
        a = bytes.fromhex(sel_snapshots["original"][0])
        b = bytes.fromhex(sel_snapshots["empty-slot"][-1])
        # Same ID as b, other raw data. The CLI must not pair them by ID.
        c = b[:-1] + bytes([b[-1] ^ 1])
        later = bytes.fromhex(sel_snapshots["replacement"][-1])
        compare_records("sel", base / "original-fru-unreadable/sel.bin", base / "replacement/sel.bin",
                        1, [], [b, later])
        before_log.write_bytes(a + b + a)
        after_log.write_bytes(c + a + c)
        select = ("sel", "compare-captures", before_log, after_log)

        def raw_log_line(row):
            return f"  0x{int.from_bytes(row[:2], 'little'):04x} 0x{row[2]:02x} {row.hex()}\n"

        require(run(*select) ==
                "Exact matching rows: 1\nOnly in before capture: 2\n" + raw_log_line(b) + raw_log_line(a) +
                "Only in after capture: 2\n" + raw_log_line(c) * 2,
                "capture difference collapsed duplicates or paired by record ID")
        compare_records("sel", before_log, after_log, 1, [b, a], [c, c])
        after_log.write_bytes(a + a + b)
        require(run(*select) == "Exact matching rows: 3\nOnly in before capture: 0\nOnly in after capture: 0\n",
                "capture difference is sensitive to reordering identical rows")
        before_log.write_bytes(b"")
        after_log.write_bytes(b"")
        require(run(*select) == "Exact matching rows: 0\nOnly in before capture: 0\nOnly in after capture: 0\n",
                "two empty captures did not compare")
        compare_records("sel", before_log, after_log, 0, [], [])
        after_log.write_bytes(c[:-1])
        result = invoke(*select)
        require(result.returncode == 1 and not result.stdout and "incomplete 16-byte record" in result.stderr,
                "truncated SEL capture produced output")
        result = invoke("-E", *select)
        require(result.returncode == 1 and not result.stdout and "no BMC" in result.stderr,
                "SEL capture comparison accepted a BMC option")

        original = base / "original/fru.bin"
        replacement = base / "replacement/fru.bin"
        absent_area = base / "no-product.bin"
        absent_area.write_bytes(b"\x01\0\0\0\0\0\0\xff")
        unreadable = base / "unreadable-fields.bin"
        unreadable.write_bytes(product_image(b"\x02AB", b"\xc0"))
        escaped = base / "separators in identity.bin"
        identity = b'SN-"\\'
        escaped.write_bytes(product_image(bytes([0xc0 + len(identity)]) + identity, b"\xc0"))
        compare = ("fru", "compare-identity")
        for before, after, expected in (
            (original, replacement,
             'Product Serial: "SN-010" -> "SN-020" (changed)\n'
             'Product Asset Tag: "AT-ORIGINAL" -> "AT-NEW" (changed)\n'),
            (original, original,
             'Product Serial: "SN-010" -> "SN-010" (unchanged)\n'
             'Product Asset Tag: "AT-ORIGINAL" -> "AT-ORIGINAL" (unchanged)\n'),
            (absent_area, replacement,
             'Product Serial: unavailable -> "SN-020" (not comparable)\n'
             'Product Asset Tag: unavailable -> "AT-NEW" (not comparable)\n'),
            (unreadable, unreadable,
             'Product Serial: unavailable -> unavailable (not comparable)\n'
             'Product Asset Tag: unavailable -> unavailable (not comparable)\n'),
            (escaped, replacement,
             f'Product Serial: {json.dumps(identity.decode())} -> "SN-020" (changed)\n'
             'Product Asset Tag: unavailable -> "AT-NEW" (not comparable)\n'),
        ):
            require(run(*compare, before, after) == expected, f"wrong FRU comparison: {before}, {after}")
        def field(status, before, after):
            return {"status": status, "before": before, "after": after}

        for earlier, current, serial, asset in (
            (original, replacement, field("changed", "SN-010", "SN-020"), field("changed", "AT-ORIGINAL", "AT-NEW")),
            (absent_area, replacement, field("not_comparable", None, "SN-020"), field("not_comparable", None, "AT-NEW")),
            (escaped, replacement, field("changed", identity.decode(), "SN-020"), field("not_comparable", None, "AT-NEW")),
        ):
            result = run(*compare, "--json", earlier, current)
            require(result.count("\n") == 1 and json.loads(result) == {
                "schema": "moonipmi.saved-fru-identity-diff/v1", "scope": "saved_product_fields_only",
                "product_serial": serial, "product_asset_tag": asset,
            }, "FRU JSON differences were merged or filled in")
        broken = base / "invalid.bin"
        broken.write_bytes(b"\x01\0")
        for args, message in (
            ((*compare, original, broken), "FRU"),
            (("-Hfixture.invalid", *compare, original, replacement), "no BMC"),
        ):
            result = invoke(*args)
            require(result.returncode == 1 and not result.stdout and message in result.stderr,
                    "invalid comparison produced output or accepted BMC options")
        for args, diagnostic in (
            ((*sdr_compare, "--json", before_sdr, after_sdr), "incomplete record body"),
            (("sel", "compare-captures", "--json", before_log, after_log), "incomplete 16-byte record"),
            ((*compare, "--json", original, broken), "FRU"),
        ):
            failed = invoke(*args)
            require(failed.returncode == 1 and not failed.stdout and diagnostic in failed.stderr,
                    "a malformed input produced JSON comparison evidence")

    for text in verdicts:
        print(text)
    print("PASS: four synthetic snapshots, three local capture readers, no identity inferred from SEL.")
    print("PASS: four structured SEL snapshots match saved rows without an identity join.")
    print("PASS: ten saved slot inspection cases; presence and inventory remain independent.")
    print("PASS: nine machine-readable slot cases; missing fields stay null and failed inputs emit no JSON.")
    print("PASS: reassembled FRU/SDR/SEL bytes feed the normal local readers; incomplete inputs emit no bytes.")
    print("PASS: seven saved FRU identity comparison cases; no inferred location or replacement.")
    print("PASS: eleven structured comparisons preserve exact records and independent product fields.")
    print("PASS: five saved FRU locator cases; raw CSV and conservative local ID labels.")
    print("PASS: five saved SEL capture comparison cases; no inferred event or asset identity.")
    print("PASS: five saved SDR capture comparison cases; no record ID joined across captures.")
    print("PASS: six saved SDR association records; no endpoints were resolved or used for routing.")
    print("PASS: three saved management controller locators; capabilities are declarations only.")
    print("PASS: three saved generic device locators; no addresses were expanded or contacted.")
    print("PASS: three saved Event-Only records; no measurements or associations were inferred.")
    print("PASS: four saved controller confirmation records; no controller was contacted or verified.")


if __name__ == "__main__":
    main()
