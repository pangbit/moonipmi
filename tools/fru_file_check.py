"""Exercise the normal native CLI on synthetic local FRU files."""

import argparse
import json
import os
from pathlib import Path
import struct
import subprocess
import sys
import tempfile

from fru_power_check import image, payload, rail, record

EXAMPLE = Path(__file__).resolve().parents[1] / "examples/power_supply_replacement"


def file_id_inventory(board_id, product_id):
    header = bytearray([1, 0, 0, 0, 0, 0, 0, 0])
    body = bytearray()

    def add_area(index, start, fields):
        area = bytearray(start)
        for value in fields:
            text = value.encode("ascii")
            area.extend(bytes([0xc0 | len(text)]) + text)
        area.append(0xc1)
        area.extend(bytes((-len(area) - 1) % 8))
        area[1] = (len(area) + 1) // 8
        area.append(-sum(area) % 256)
        header[index] = 1 + len(body) // 8
        body.extend(area)

    if board_id is not None:
        add_area(3, b"\x01\x00\x00\x00\x00\x00", ["LabCo", "Board", "BSN-001", "BOARD-PN", board_id])
    if product_id is not None:
        add_area(4, b"\x01\x00\x00", ["LabCo", "Shelf", "SHELF-PN", "v1", "PSN-002", "AT-SHELF", product_id])
    header[7] = -sum(header) % 256
    return bytes(header + body)


def compare_reference_file_ids(profile, cases, work):
    sys.path.insert(0, str(EXAMPLE))
    from reference import build_reference
    from replay import repository_info

    fixture = json.loads((EXAMPLE / "snapshots.json").read_text())
    fixture["snapshots"] = {
        name: {"sensor_reading": "", "fru_image": image.hex(), "fru_info_completion": 0}
        for name, image, _ in cases
    }
    adapter = build_reference(profile, work, fixture, repository_info(len(fixture["sdr_records"])),
                              require_bound_archives=True)
    env = {"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC"}
    labels = (" Board FRU ID ", " Product FRU ID ")
    defaults = {}
    for index, (name, _, expected) in enumerate(cases):
        for flags in ([], ["-v"]):
            result = subprocess.run([adapter, str(index), "fru", "print", "10", *flags],
                                    env=env, capture_output=True, text=True, timeout=10)
            file_ids = "".join(line for line in result.stdout.splitlines(keepends=True) if line.startswith(labels))
            if (result.returncode, result.stderr, file_ids) != (0, "", expected if flags else ""):
                raise SystemExit(f"ipmitool 1.8.19 / FRU file IDs / {name}: {result!r}")
            if not flags:
                defaults[name] = result.stdout
    print(f"Passed {len(cases)} normal and {len(cases)} verbose in-memory ipmitool 1.8.19 FRU cases.", flush=True)
    return defaults


def check_file_ids(cli, work, profile):
    cases = (
        ("both-file-ids", file_id_inventory("BOARD-R5", "SHELF-R2"),
         " Board FRU ID          : BOARD-R5\n Product FRU ID        : SHELF-R2\n"),
        ("empty-board-id", file_id_inventory("", "SHELF-R2"), " Product FRU ID        : SHELF-R2\n"),
        ("empty-board-no-product-area", file_id_inventory("", None), ""),
    )
    env = {"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC"}
    defaults = compare_reference_file_ids(profile, cases, work) if profile else {}
    for name, image, expected in cases:
        path = work / f"{name}.fru"
        path.write_bytes(image)
        result = subprocess.run([cli, "fru", "decode", path, "file-ids"],
                                env=env, capture_output=True, text=True, timeout=10)
        if (result.returncode, result.stdout, result.stderr) != (0, expected, ""):
            raise SystemExit(f"MoonIPMI / FRU file IDs / {name}: {result!r}")
        if name in defaults:
            plain = subprocess.run([cli, "fru", "decode", path],
                                   env=env, capture_output=True, text=True, timeout=10)
            if (plain.returncode, plain.stdout, plain.stderr) != (0, defaults[name], ""):
                raise SystemExit(f"MoonIPMI / default FRU inventory / {name}: {plain!r}")

    invalid = bytearray(cases[0][1])
    invalid[-1] ^= 1
    invalid_path = work / "invalid-file-id-area-checksum.fru"
    invalid_path.write_bytes(invalid)
    result = subprocess.run([cli, "fru", "decode", invalid_path, "file-ids"],
                            env=env, capture_output=True, text=True, timeout=10)
    if (result.returncode, result.stdout, result.stderr) != (1, "", "moonipmi: invalid FRU area checksum\n"):
        raise SystemExit(f"FRU file IDs must validate all areas before output: {result!r}")
    print(f"Passed {len(cases)} saved FRU file-ID cases and invalid-image rejection.")


def localized_product(language, manufacturer, serial, asset):
    def text(data):
        return bytes([0xc0 | len(data)]) + data

    area = bytearray(bytes([1, 0, language]) + text(manufacturer) + b"\xc0\xc0\xc0" +
                     text(serial) + text(asset) + b"\xc0\xc1")
    area.extend(bytes((-len(area) - 1) % 8))
    area[1] = (len(area) + 1) // 8
    area.append(-sum(area) % 256)
    return b"\x01\x00\x00\x00\x01\x00\x00\xfe" + area


def check_fru_image_length(cli, fixtures, work):
    base = [cli, "fru", "compare-image-length"]
    declared = "--same-record-and-capture"
    report, image = fixtures / "eight.rsp", fixtures / "eight.fru"
    raw = image.read_bytes()
    for name, data, relation in (("shorter", raw[:-1], "shorter"), ("packaged", raw, "equal"),
                                 ("longer", raw + b"\0", "longer"), ("empty", b"", "shorter")):
        path = image if name == "packaged" else work / f"{name}.fru"
        if path != image:
            path.write_bytes(data)
        result = subprocess.run([*base, declared, report, path],
                                capture_output=True, text=True, timeout=10)
        expected = ("Saved FRU lengths (same record and capture declared by caller)\n"
                    "Reported area size (bytes): 8\n"
                    f"Saved image length (bytes): {len(data)}\n"
                    f"Image length relative to reported size: {relation}\n")
        if (result.returncode, result.stdout, result.stderr) != (0, expected, ""):
            raise SystemExit(f"Unexpected saved FRU image length: {result!r}")
    usage = "expected fru compare-image-length --same-record-and-capture <info-reply> <image-file>"
    for args, error in (([report, image], usage),
                        ([declared, report, work / "not-supplied.fru"], "could not measure saved FRU image length")):
        result = subprocess.run([*base, *args], capture_output=True, text=True, timeout=10)
        if (result.returncode, result.stdout, result.stderr) != (1, "", f"moonipmi: {error}\n"):
            raise SystemExit(f"Unexpected comparison without both declared inputs: {result!r}")


def check_saved_fru_area_info(cli, fixtures, work):
    zero = work / "zero-size.rsp"
    zero.write_bytes(bytes.fromhex("2c 10 00 00 00 01"))
    for path, size, mode in ((fixtures / "byte.rsp", 4660, "byte"),
                             (fixtures / "word.rsp", 4660, "word"),
                             (zero, 0, "word")):
        result = subprocess.run([cli, "fru", "decode-info", path],
                                capture_output=True, text=True, timeout=10, check=True)
        expected = (f"Saved Get FRU Inventory Area Info\n  Size in bytes : {size}\n"
                    f"  Access mode   : {mode}\n")
        if result.stdout != expected or result.stderr:
            raise SystemExit(f"Unexpected saved FRU area information: {result!r}")

    unavailable = work / "area-unavailable.rsp"
    unavailable.write_bytes(bytes.fromhex("2c 10 cb"))
    result = subprocess.run([cli, "fru", "decode-info", unavailable],
                            capture_output=True, text=True, timeout=10)
    expected = "moonipmi: Get FRU Inventory Area Info failed (completion code 203)\n"
    if (result.returncode, result.stdout, result.stderr) != (1, "", expected):
        raise SystemExit(f"Unexpected saved FRU completion: {result!r}")


def check_internal_use(cli, fixture, absent, work):
    # The next MultiRecord header starts at byte 16 in the packaged image.
    middle = bytes.fromhex("01 ab 00 00 00 00 00 00")
    tail = bytes.fromhex("01 01 03 05 07 09 00 00 0b 0d 0f 00 00 00 00 00")
    last = work / "internal-last.fru"
    last.write_bytes(bytes.fromhex("01 01 00 00 00 00 00 fe") + tail)
    for source, code, output, error in (
        (fixture, 0, middle, b""),
        (last, 0, tail, b""),
        (absent, 1, b"", b"moonipmi: FRU image has no Internal Use Area\n"),
    ):
        result = subprocess.run([str(cli), "fru", "decode", source, "internal-use", "raw"],
                                capture_output=True, timeout=10)
        if (result.returncode, result.stdout, result.stderr) != (code, output, error):
            raise SystemExit(str(result))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("executable", type=Path, help="native MoonIPMI CLI")
    parser.add_argument("--reference-profile", type=Path, help="also compare file IDs with the pinned reference")
    args = parser.parse_args()
    cli = args.executable.resolve(strict=True)
    snapshots = json.loads((EXAMPLE / "snapshots.json").read_text())["snapshots"]
    original = bytes.fromhex(snapshots["original"]["fru_image"])
    replacement = bytes.fromhex(snapshots["replacement"]["fru_image"])
    ratings = image(record(0, payload(750, 900, 0xa352, True), False),
                    record(9, rail(2, -1200, 20, 30, 200), True))
    def signal_record(flags, threshold, last=False):
        data = bytearray(payload(750, 900, 0xa352, True))
        data[17], data[23] = flags, threshold
        return record(0, data, last)

    signals = image(signal_record(0x96, 0xfe), record(0xc0, b"\x11\xff", False),
                    signal_record(0x01, 0), signal_record(0x11, 0),
                    signal_record(0x13, 0xff), signal_record(0x05, 1, True))

    with tempfile.TemporaryDirectory(prefix="moonipmi-fru-file-") as tmp:
        tmp = Path(tmp)
        check_file_ids(cli, tmp, args.reference_profile)

        def make(name, data):
            out = tmp / name
            out.write_bytes(data)
            return out

        def run(path, *views, options=()):
            return subprocess.run([str(cli), *options, "fru", "decode", str(path), *views],
                                  env={"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC"},
                                  capture_output=True, text=True, encoding="utf-8", timeout=10)

        def require(test, result):
            if not test:
                raise SystemExit(str(result))

        old_path = make("original inventory.bin", original)
        check_saved_fru_area_info(cli, EXAMPLE.parent / "fru_area_info", tmp)
        check_fru_image_length(cli, EXAMPLE.parent / "fru_area_info", tmp)
        check_internal_use(cli, EXAMPLE.parent / "fru_internal_use/with-multirecord.fru", old_path, tmp)
        new_path = make("replacement inventory.bin", replacement)
        for path, state in ((old_path, "original"), (new_path, "replacement")):
            expected = snapshots[state]["expected"]["fru print"]["stdout"]
            lines = {line.rstrip("\n") for line in expected if line.startswith((" Product Serial ", " Product Asset Tag "))}
            assert len(lines) == 2
            got = run(path, *(() if state == "original" else ("inventory",)))
            require((got.returncode, got.stderr) == (0, "") and lines <= set(got.stdout.splitlines()), got)

        def saved_info(device, total, word=False):
            return b"MFI1" + struct.pack("<BHBHB", device, 4, 0, total, word)

        def saved_read(device, offset, requested_bytes, reply):
            return struct.pack("<BHBH", device, offset, requested_bytes, len(reply)) + reply

        def saved_inventory(data, unit):
            result = saved_info(0x0a, len(data), word=unit == 2)
            offset = 0
            while offset < len(data):
                requested = min(16, len(data) - offset)
                received = unit if offset == 0 else requested
                result += saved_read(0x0a, offset // unit, requested,
                                     bytes([0, received // unit]) + data[offset:offset + received])
                offset += received
            return result

        def run_capture(data, options=()):
            source = make("saved inventory reply pairs.bin", data)
            result = subprocess.run([str(cli), *options, "fru", "reassemble", str(source)],
                                    env={"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC"},
                                    capture_output=True, text=True, encoding="utf-8", timeout=10)
            assert source.read_bytes() == data
            return result

        for state, data, unit in (("original", original, 1), ("replacement", replacement, 2)):
            captured = saved_inventory(data, unit)
            result = run_capture(captured)
            expected = snapshots[state]["expected"]["fru print"]["stdout"]
            lines = {line.rstrip("\n") for line in expected if line.startswith((" Product Serial ", " Product Asset Tag "))}
            require((result.returncode, result.stderr) == (0, "") and lines <= set(result.stdout.splitlines()) and
                    result.stdout.startswith("Saved FRU inventory (reassembled, source not verified)\n"
                                             f"  Local ID : 0x0a\n  Size     : {len(data)} bytes\n"
                                             f"  Access   : {('byte', 'word')[unit - 1]}\n"), result)
        empty_image = bytes.fromhex("01000000000000ff")
        empty_capture = saved_inventory(empty_image, 1)
        empty_saved = run_capture(empty_capture)
        require((empty_saved.returncode, empty_saved.stderr) == (0, "") and
                empty_saved.stdout.endswith("FRU image: no formatted chassis, board or product fields\n"), empty_saved)
        for data, options, reason in (
            (saved_info(0x0a, 8) + saved_read(0x0a, 0, 8, b"\x00\x02" + empty_image[:2]), (), "saved FRU inventory is incomplete"),
            (saved_info(0x0a, 8) + saved_read(0x0b, 0, 8, b"\x00\x08" + empty_image), (), "changed local device ID"),
            (saved_info(0x0a, 8, word=True) + saved_read(0x0a, 0, 8, b"\x00\x01\x01\x00") +
             saved_read(0x0a, 2, 6, b"\x00\x03" + empty_image[2:]), (), "offset does not continue"),
            (saved_info(0x0a, 8) + saved_read(0x0a, 0, 8, b"\x81"), (), "Read FRU Data failed (completion code 129)"),
            (saved_inventory(empty_image[:-1] + b"\x00", 1), (), "invalid FRU common header checksum"),
            (empty_capture + b"\x00", (), "unexpected data after the complete FRU inventory"),
            (original, (), "expected a bounded MFI1"),
            (empty_capture, ("-E",), "fru reassemble accepts no BMC or CSV options"),
        ):
            result = run_capture(data, options)
            require(result.returncode == 1 and not result.stdout and reason in result.stderr, result)

        data = make("ratings.bin", ratings)
        got = run(data, "power")
        require((got.returncode, got.stderr) == (0, "") and
                "FRU image Power Supply Information #1" in got.stdout and "750 W" in got.stdout, got)
        got = run(data, "rails")
        require((got.returncode, got.stderr) == (0, "") and
                "FRU image Extended DC Output (output 2)" in got.stdout and "-12000 mV" in got.stdout and
                "300..2000 mA" in got.stdout, got)
        absent = run(data)
        require((absent.returncode, absent.stderr, absent.stdout) ==
                (0, "", "FRU image: no formatted chassis, board or product fields\n"), absent)
        signal_path = make("power signals.bin", signals)
        signal_out = run(signal_path, "power-signals")
        rows = []
        for i, mode, autoswitch, pfc, raw in (
            (1, "not advertised", "advertised", "advertised", "0x96 / 0xfe"),
            (2, "digital, asserted indicates failure", "not advertised", "not advertised", "0x01 / 0x00"),
            (3, "digital, deasserted indicates failure", "not advertised", "not advertised", "0x11 / 0x00"),
            (4, "tachometer, 2 pulses/rotation, lower threshold 255 rotations/s",
             "not advertised", "advertised", "0x13 / 0xff"),
            (5, "tachometer, 1 pulse/rotation, lower threshold 1 rotations/s",
             "advertised", "not advertised", "0x05 / 0x01"),
        ):
            rows.extend((f"FRU image Power Supply Signals #{i} (recorded)",
                         f"  Predictive failure      : {mode}", f"  Autoswitch              : {autoswitch}",
                         f"  Power factor correction : {pfc}", f"  Raw flags/threshold     : {raw}"))
        require((signal_out.returncode, signal_out.stderr, signal_out.stdout.splitlines()) == (0, "", rows), signal_out)
        no_signal = run(old_path, "power-signals")
        require((no_signal.returncode, no_signal.stderr, no_signal.stdout) ==
                (0, "", "FRU image: no Power Supply Information records\n"), no_signal)
        guid = bytes.fromhex("33221100554477668899aabbccddeeff")
        usable = record(3, b"\x07" + guid, False)
        guid_image = image(usable, record(3, b"\x01https://not-a-target.invalid", False),
                           record(3, b"\x07" + bytes(16), False),
                           record(3, b"\x07" + b"\xff" * 16, False),
                           record(3, b"\x05NOT AN ASSET LABEL", False),
                           record(3, b"\x07" + guid, True))
        guid_path = make("system guid.bin", guid_image)
        guid_out = run(guid_path, "system-guid")
        require((guid_out.returncode, guid_out.stderr) == (0, "") and
                guid_out.stdout.splitlines() ==
                ["FRU image: SMBIOS System Unique ID declarations (not asset identity)",
                 f"  1: declared value (raw {guid.hex()})",
                 f"  2: not present placeholder (raw {'00' * 16})",
                 f"  3: unset placeholder (raw {'ff' * 16})",
                 f"  4: declared value (raw {guid.hex()})"], guid_out)
        no_guid = run(old_path, "system-guid")
        require((no_guid.returncode, no_guid.stderr, no_guid.stdout) ==
                (0, "", "FRU image: no SMBIOS System Unique ID records\n"), no_guid)
        system_name = record(3, b"\x02Caf\xe9 System", False)
        component_name = record(3, b'\x05Board "A"', False)
        undisplayable = b"line\nbreak"
        management_names = image(system_name, record(3, b"\x03ignored.example.invalid", False),
                                 component_name, record(3, b"\x04https://ignored.invalid/", False),
                                 record(3, b"\x05" + undisplayable, False),
                                 system_name, record(3, b"\x02", True))
        name_path = make("management names.bin", management_names)
        name_out = run(name_path, "management-names")
        require((name_out.returncode, name_out.stderr, name_out.stdout.splitlines()) == (0, "", [
            "FRU image: Management Access names (recorded, not asset identity)",
            '  1: System name: "Café System"',
            r'  2: Component name: "Board \"A\""',
            f"  3: Component name: undisplayable (raw {undisplayable.hex()})",
            '  4: System name: "Café System"',
            "  5: System name: undisplayable (raw empty)",
        ]), name_out)
        no_names = run(data, "management-names")
        require((no_names.returncode, no_names.stderr, no_names.stdout) ==
                (0, "", "FRU image: no Management Access name records\n"), no_names)
        declared = record(4, b"\x34\x12\x90\x0a\x55\x06\x81\x00\x80", False)
        extended = record(5, b"\x57\x01\x00\x0a\x55\x86\x82", True)
        compatibility = image(declared, declared, extended)
        compatibility_path = make("compatibility declarations.bin", compatibility)
        caps = run(compatibility_path, "compatibility")
        require((caps.returncode, caps.stderr) == (0, "") and
                [line.strip() for line in caps.stdout.splitlines() if line.startswith("  ")] ==
                ["1: Base", "Defining Vendor (raw): 341290", "Entity ID            : 0x0a",
                 "Compatibility Base   : 0x55", "Start Code           : 0x06", "Range Mask (raw)     : 810080",
                 "2: Base", "Defining Vendor (raw): 341290", "Entity ID            : 0x0a",
                 "Compatibility Base   : 0x55", "Start Code           : 0x06", "Range Mask (raw)     : 810080",
                 "3: Extended", "Defining Vendor (raw): 570100", "Entity ID            : 0x0a",
                 "Compatibility Base   : 0x55", "Start Code           : unrecognized (raw 0x86)",
                 "Range Mask (raw)     : 82"] and "not a compatibility check" in caps.stdout, caps)
        only_extended = run(make("extended only.bin", image(extended)), "compatibility")
        require((only_extended.returncode, only_extended.stderr) == (0, "") and
                "1: Extended" in only_extended.stdout and "1: Base" not in only_extended.stdout, only_extended)
        no_compat = run(guid_path, "compatibility")
        require((no_compat.returncode, no_compat.stderr, no_compat.stdout) ==
                (0, "", "FRU image: no Base or Extended compatibility declarations\n"), no_compat)
        localized_old = make("localized old.bin", localized_product(
            135, "电🔋".encode("utf-16-le"), b"SN-\xe9A", "旧资产".encode("utf-16-le")))
        localized_new = make("localized new.bin", localized_product(
            135, "电🔋".encode("utf-16-le"), b"SN-\xe9B", "新资产".encode("utf-16-le")))
        invalid_text = make("incomplete Unicode.bin", localized_product(
            135, "电".encode("utf-16-le"), b"SN-\xe9B", b"\x3d\xd8"))
        locale_english = make("english code 25.bin", localized_product(25, b"Caf\xe9", b"SN-25", b"Tag25"))
        for path, expected in (
            (localized_old, ("电🔋", "SN-éA", "旧资产")),
            (locale_english, ("Café", "SN-25", "Tag25")),
        ):
            got = run(path, "inventory")
            values = tuple(line.split(":", 1)[1].strip() for line in got.stdout.splitlines())
            require((got.returncode, got.stderr, values) == (0, "", expected), got)
        for path, expected in (
            (localized_new, (("SN-éA", "SN-éB", "changed"), ("旧资产", "新资产", "changed"))),
            (invalid_text, (("SN-éA", "SN-éB", "changed"), ("旧资产", None, "not comparable"))),
        ):
            got = subprocess.run([str(cli), "fru", "compare-identity", str(localized_old), str(path)],
                                 env={"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC"},
                                 capture_output=True, text=True, encoding="utf-8", timeout=10)
            actual = []
            for line in got.stdout.splitlines():
                fields, _, status = line.split(": ", 1)[1].rpartition(" (")
                left, right = fields.split(" -> ", 1)
                actual.append((json.loads(left), None if right == "unavailable" else json.loads(right), status[:-1]))
            require((got.returncode, got.stderr, tuple(actual)) == (0, "", expected), got)
        for path, views, options, error in (
            (make("short.bin", original[:7]), (), (), "truncated FRU common header"),
            (make("checksum.bin", original[:7] + bytes([original[7] ^ 1]) + original[8:]),
             (), (), "invalid FRU common header checksum"),
            (make("overlimit.bin", bytes(65536)), (), (), "FRU image exceeds the 65535-byte limit"),
            (tmp, (), (), "FRU image must be a regular file"),
            (data, ("power",), ("-E",), "fru decode accepts no BMC or CSV options"),
            (data, ("typo",), (), "expected fru decode"),
            (make("guid-short.bin", image(usable, record(3, b"\x07" + guid[:-1], True))),
             ("system-guid",), (), "FRU System Unique ID must contain exactly 16 bytes"),
            (make("guid-long.bin", image(record(3, b"\x07" + guid + b"\x00", True))),
             ("system-guid",), (), "FRU System Unique ID must contain exactly 16 bytes"),
            (make("missing-subtype.bin", image(record(3, b"", True))),
             ("system-guid",), (), "missing FRU Management Access subrecord type"),
            (make("name-missing-subtype.bin", image(system_name, record(3, b"", True))),
             ("management-names",), (), "missing FRU Management Access subrecord type"),
            (name_path, ("management-names",), ("-Hfixture.invalid",), "fru decode accepts no BMC or CSV options"),
            (make("truncated-compatibility.bin", image(declared, record(5, b"\x00" * 6, True))),
             ("compatibility",), (), "FRU compatibility record must contain at least 7 bytes"),
            (make("truncated-signal.bin", image(signal_record(0x11, 1), record(0, bytes(23), True))),
             ("power-signals",), (), "invalid FRU Power Supply Information record length"),
            (signal_path, ("power-signals",), ("-Hfixture.invalid",), "fru decode accepts no BMC or CSV options"),
            (invalid_text, ("inventory",), (), "unsupported FRU field encoding"),
        ):
            got = run(path, *views, options=options)
            require(got.returncode == 1 and not got.stdout and error in got.stderr, got)
        assert old_path.read_bytes() == original and new_path.read_bytes() == replacement and data.read_bytes() == ratings
        assert guid_path.read_bytes() == guid_image and compatibility_path.read_bytes() == compatibility
        assert signal_path.read_bytes() == signals
        assert name_path.read_bytes() == management_names
    print("Passed 44 native FRU file cases; no credentials, device, or input file modifications.")


if __name__ == "__main__":
    main()
