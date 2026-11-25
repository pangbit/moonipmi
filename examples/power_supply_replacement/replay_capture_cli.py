"""Review separate synthetic SDR, SEL and FRU snapshots using the normal CLI."""

import argparse
import json
import os
from pathlib import Path
import subprocess
import tempfile

EXAMPLE = Path(__file__).resolve().parent
SEL_DESCRIPTIONS = {
    "original": ["Present"],
    "empty-slot": ["Present", "Absent"],
    "replacement": ["Present", "Absent", "Present"],
    "original-fru-unreadable": ["Present"],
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
        return subprocess.run([str(cli), *map(str, args)], capture_output=True, text=True,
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
        for name, snapshot in inventory["snapshots"].items():
            directory = Path(temp) / name
            directory.mkdir()
            sdr = directory / "sdr.bin"
            sdr.write_bytes(b"".join(sdr_records))
            require(run("-c", "sdr", "readraw", sdr).splitlines() == sdr_rows, name + ": SDR bytes changed")
            locator_text = run("sdr", "readraw", sdr)
            require(required_rows(locator_text, "Local FRU ID") == ["0x0a", "0x0a"],
                    name + ": expected two locator records for local FRU 0x0a")

            sel = directory / "sel.bin"
            sel_entries = [bytes.fromhex(value) for value in sel_snapshots[name]]
            sel.write_bytes(b"".join(sel_entries))
            sel_rows = [f"0x{int.from_bytes(e[:2], 'little'):04x},0x{e[2]:02x},{e.hex()}" for e in sel_entries]
            require(run("-c", "sel", "readraw", sel).splitlines() == sel_rows, name + ": raw SEL rows changed")
            sel_text = run("sel", "readraw", sel)
            descriptions = required_rows(sel_text, "Description")
            require(descriptions == SEL_DESCRIPTIONS[name], name + ": recorded transitions changed")
            require(not any(text in sel_text for text in ("PSU 1 presence", "Product Serial", "Product Asset Tag")),
                    name + ": SEL result inferred a link to other capture files")

            if snapshot["fru_image"]:
                fru = directory / "fru.bin"
                fru.write_bytes(bytes.fromhex(snapshot["fru_image"]))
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
            verdicts.append(f"{name}: recorded SEL {', '.join(descriptions)}; separately saved FRU {identity}")

        base = Path(temp)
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
        require(run(*sdr_compare, base / "original/sdr.bin", base / "replacement/sdr.bin") ==
                f"Exact matching rows: {len(sdr_records)}\nOnly in before capture: 0\nOnly in after capture: 0\n",
                "recorded SDR aliases should remain unchanged, irrespective of separate FRU identity")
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
        before_log.write_bytes(a + b + a)
        after_log.write_bytes(c + a + c)
        select = ("sel", "compare-captures", before_log, after_log)

        def raw_log_line(row):
            return f"  0x{int.from_bytes(row[:2], 'little'):04x} 0x{row[2]:02x} {row.hex()}\n"

        require(run(*select) ==
                "Exact matching rows: 1\nOnly in before capture: 2\n" + raw_log_line(b) + raw_log_line(a) +
                "Only in after capture: 2\n" + raw_log_line(c) * 2,
                "capture difference collapsed duplicates or paired by record ID")
        after_log.write_bytes(a + a + b)
        require(run(*select) == "Exact matching rows: 3\nOnly in before capture: 0\nOnly in after capture: 0\n",
                "capture difference is sensitive to reordering identical rows")
        before_log.write_bytes(b"")
        after_log.write_bytes(b"")
        require(run(*select) == "Exact matching rows: 0\nOnly in before capture: 0\nOnly in after capture: 0\n",
                "two empty captures did not compare")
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
        broken = base / "invalid.bin"
        broken.write_bytes(b"\x01\0")
        for args, message in (
            ((*compare, original, broken), "FRU"),
            (("-Hfixture.invalid", *compare, original, replacement), "no BMC"),
        ):
            result = invoke(*args)
            require(result.returncode == 1 and not result.stdout and message in result.stderr,
                    "invalid comparison produced output or accepted BMC options")

    for text in verdicts:
        print(text)
    print("PASS: four synthetic snapshots, three local capture readers, no identity inferred from SEL.")
    print("PASS: seven saved FRU identity comparison cases; no inferred location or replacement.")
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
