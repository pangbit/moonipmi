#!/usr/bin/env python3
"""Compare actual mc info CLI output and reads with fixed ipmitool on loopback."""
import argparse
from collections import Counter
import json
from pathlib import Path
import re

from chassis_cli_check import BootParameter
from lan_cli_check import execute_cli
from mc_cli_check import Status, expected_output as management_output
import reference_profile
import shared_bmc


REGISTRY = (b"343\n  Synthetic fixture vendor\n193\n  Fixture Ericsson\n4413\n  Fixture Broadcom\n"
            b"10297\n  Fixture Advantech\n15000\n  Fixture Kontron\n24339\n  Fixture ADLINK\n"
            b"10876\n  Fixture Supermicro\n49769\n  Fixture YADRO\n66051\n  Byte \xff\x80\x00ignored\n")
NAMES = {343: b"Synthetic fixture vendor", 193: b"Fixture Ericsson", 4413: b"Fixture Broadcom",
         10297: b"Fixture Advantech", 15000: b"Fixture Kontron", 24339: b"Fixture ADLINK",
         10876: b"Fixture Supermicro", 49769: b"Fixture YADRO", 66051: b"Byte \xff\x80",
         0: b"Unknown", 0x0fffff: b"Unspecified", 0xfffffe: b"A Debug Assisting Company, Ltd."}
SUPPORT = ["Sensor Device", "SDR Repository Device", "SEL Device", "FRU Inventory Device",
           "IPMB Event Receiver", "IPMB Event Generator", "Bridge", "Chassis Device"]
REFERENCE_PREFIX = [(0x2c, 0x3e, "0002"), (6, 1, ""), (0x2c, 0, "00"), (0x2c, 0, "03")]


def product_rows(source):
    """Check every adapted record against the fixed, locally available source."""
    path = source / "lib/ipmi_strings.c"
    assert reference_profile.sha256(path) == "b1ae9ac52c19877e3aa507dbf17d25304eceb530b4446653f4606cb0d6d01e5f"
    constants = {name: int(value, 0) for name, value in re.findall(
        r"\b(IPMI_OEM_\w+)\s*=\s*(0x[0-9A-Fa-f]+|\d+)", (source / "include/ipmitool/ipmi.h").read_text())}
    text = path.read_text().split("const struct oemvalstr ipmi_oem_product_info[] = {", 1)[1].split("\n};", 1)[0]
    original = re.findall(r'\{\s*(IPMI_OEM_\w+)\s*,\s*(0x[0-9a-fA-F]+|\d+)\s*,\s*("[^"\n]*")\s*\}', text)
    rows = [(constants[vendor], int(product, 0), json.loads(name)) for vendor, product, name in original]
    adapted = Path(__file__).resolve().parents[1] / "cmd/moonipmi/oem_products.mbt"
    actual = [(int(vendor), int(product, 0), json.loads(name)) for vendor, product, name in re.findall(
        r'\((\d+)U, (0x[0-9a-fA-F]+), ("[^"\n]*")\)', adapted.read_text())]
    assert actual == rows and len(rows) == 831
    assert all(vendor != 12634 for vendor, _, _ in rows), "review PICMG wildcard lookup if the source table changes"
    license_file = Path(__file__).resolve().parents[1] / "licenses/ipmitool-BSD.txt"
    assert license_file.read_bytes() == (source / "COPYING").read_bytes().rstrip(b"\n") + b"\n"
    return rows, {"source_commit": reference_profile.COMMIT, "source_file_sha256": reference_profile.sha256(path),
                  "adapted_table_sha256": reference_profile.sha256(adapted), "records": len(rows),
                  "license_sha256": reference_profile.sha256(license_file)}


class Identity:
    def __init__(self, raw, reference=False, completion=0):
        self.raw, self.reference, self.completion = raw, reference, completion
        self.requests = []

    def command(self, netfn, command, request):
        if (netfn, command) != (6, 1):
            return None
        assert not request
        self.requests.append((6, 1, ""))
        if self.reference and len(self.requests) == 1:
            # The normal reference login probes identity before the mc command.
            # Keep that bootstrap response stable; only the final read is varied.
            return shared_bmc.DEVICE, 0
        return self.raw, self.completion


def identity(manufacturer=343, product=12, *, device=32, revision=1, major=2,
             minor=3, version=0x51, support=0xbf, auxiliary=None):
    return (bytes([device, revision, major, minor, version, support]) + manufacturer.to_bytes(3, "little")
            + product.to_bytes(2, "little") + (auxiliary or b""))


def expected_output(raw, products):
    device, revision, major, minor, version, support = raw[:6]
    manufacturer, product = int.from_bytes(raw[6:9], "little"), int.from_bytes(raw[9:11], "little")
    name = NAMES.get(manufacturer, f"Unknown (0x{manufacturer:02X})".encode())
    product_name = next((name for vendor, number, name in products if (vendor, number) == (manufacturer, product)),
                        f"Unknown (0x{product:02X})")
    before = (f"Device ID                 : {device}\nDevice Revision           : {revision & 15}\n"
              f"Firmware Revision         : {major & 127}.{minor:02x}\nIPMI Version              : {version & 15:x}.{version >> 4:x}\n"
              f"Manufacturer ID           : {manufacturer}\nManufacturer Name         : ").encode()
    after = (f"\nProduct ID                : {product} (0x{product:04x})\nProduct Name              : {product_name}\n"
             f"Device Available          : {'no' if major & 128 else 'yes'}\n"
             f"Provides Device SDRs      : {'yes' if revision & 128 else 'no'}\nAdditional Device Support :\n")
    after += "".join(f"    {label}\n" for bit, label in enumerate(SUPPORT) if support & (1 << bit))
    if len(raw) == 15:
        after += "Aux Firmware Rev Info     : \n" + "".join(f"    0x{value:02x}\n" for value in raw[11:15])
    return before + name + after.encode()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--moon-client", required=True)
    parser.add_argument("--iana-file", type=Path, required=True)
    parser.add_argument("--iana-reference-variant", type=Path, required=True)
    parser.add_argument("--output", required=True)
    reference_profile.add_arguments(parser)
    args = parser.parse_args()
    _, base = reference_profile.resolve(args)
    args.iana_file = args.iana_file.resolve()
    assert args.iana_file.read_bytes() == REGISTRY, "only the authored synthetic registry is accepted"
    manifest = args.iana_reference_variant.resolve()
    variant = json.loads(manifest.read_text())
    assert variant["status"] == "IANA_PATH_CONFIGURATION_VARIANT" and variant["source_commit"] == reference_profile.COMMIT
    assert variant["IANADIR"] == str(args.iana_file.parent)
    ipmitool = str(manifest.parent / "ipmitool")
    for path, digest in [(ipmitool, variant["binary_sha256"]), (manifest.parent / "config.h", variant["config_sha256"]),
                         (manifest.parent / "ipmi_strings.o", variant["registry_object_sha256"])]:
        assert reference_profile.sha256(path) == digest
    source = Path(variant["base_source"])
    assert reference_profile.sha256(source / "config.h") == variant["base_config_sha256"]
    for row in variant["base_objects"] + variant["variant_archives"]:
        assert reference_profile.sha256(row["path"]) == row["sha256"]
    products, product_evidence = product_rows(source)
    executions, leaves = [], []

    def run(model, moon, command, *, selected=True, options=None):
        result, trace, elapsed = execute_cli(args.moon_client if moon else ipmitool, model, command, options=options,
                                           iana_file=args.iana_file if selected else None)
        requests = [(row["netfn"], row["command"], row["request_data"]) for row in trace["commands"]]
        if trace["authenticated"]:
            assert trace["open_privilege"] == trace["rakp_role"] == 2
            prefix = [(6, 0x3b, "02")] if moon else REFERENCE_PREFIX
            target = (6, 1, "") if isinstance(model, Identity) else model.requests[0]
            expected = prefix + [target] + ([(6, 0x3c, "88776655")] if trace["closed"] else [])
            assert requests == expected, requests
            assert not isinstance(model, Identity) or len(model.requests) == (1 if moon else 2)
        else:
            assert not requests and not model.requests
        index = len(executions)
        executions.append({"id": index, "client": "moonipmi" if moon else "ipmitool", "argv": result.args,
                           "iana_source": "explicit synthetic file" if moon and selected else "configured default",
                           "stdout_hex": result.stdout.hex(), "stderr_hex": result.stderr.hex(), "exit_code": result.returncode,
                           "trace": trace, "elapsed_seconds": elapsed})
        return result, index

    def record(name, status, ids, **details):
        leaves.append({"id": "C08.cli.info." + name, "status": status, "executions": ids, **details})
        print(status, name, flush=True)

    samples = [("debug", 0xfffffe, 0x1234), ("intel", 343, 12), ("kontron", 15000, 4000),
               ("broadcom", 4413, 5725), ("ericsson", 193, 0x54), ("advantech", 10297, 0x3393),
               ("adlink", 24339, 0x3100), ("supermicro", 10876, 1), ("yadro", 49769, 0x15),
               ("first-adlink-duplicate", 24339, 0x9700), ("first-supermicro-duplicate", 10876, 0x060c)]
    cases = [(name, identity(vendor, product), ["mc", "info"], None) for name, vendor, product in samples]
    cases += [(f"support-bit-{bit}", identity(343, 0xffff, revision=0xf0 | bit | (128 if bit % 2 else 0),
               major=(127 - bit) | (128 if bit % 2 else 0), minor=bit * 17, version=(bit << 4) | (7 - bit), support=1 << bit),
               ["mc", "info"], None) for bit in range(8)]
    cases += [(f"manufacturer-{vendor:06x}", identity(vendor, 0x8a), ["mc", "info"], None)
              for vendor in (0, 0x0fffff, 0xffffff, 66051)]
    compact = ["-cE", "-Ilanplus", "-C17", "-LUSER+", "-Utester", "-H127.0.0.1", "-p{port}", "-N1", "-R1", "--"]
    cases += [("all-zero", bytes(11), ["mc", "info"], None),
              ("all-maximum-aux", bytes([255]) * 15, ["mc", "info"], None),
              ("bmc-alias-csv-trailing", identity(343, 0x0028, device=254, revision=0x8f, major=0xbf, minor=0xab,
               version=0xaf, support=0xa5, auxiliary=b"\x00\x80\xab\xff"), ["bmc", "info", "ignored", "reset"], compact)]
    for name, raw, command, options in cases:
        models = [Identity(raw), Identity(raw, reference=True)]
        moon, mid = run(models[0], True, command, options=options)
        ref, rid = run(models[1], False, command, options=options)
        assert moon.returncode == ref.returncode == 0 and moon.stderr == ref.stderr == b""
        assert moon.stdout == ref.stdout == expected_output(raw, products)
        assert executions[mid]["trace"]["closed"] and executions[rid]["trace"]["closed"]
        record(name, "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])

    for mode, command, raw, output in [
        ("enables", ["mc", "getenables"], b"\xa5", management_output("enables", b"\xa5")),
        ("watchdog", ["mc", "watchdog", "get"], bytes(8), management_output("watchdog", bytes(8))),
        ("mailbox", ["chassis", "bootparam", "get", "7"], b"\x01\x07\x00\x57\x01\x00\x00\x80\xff",
         b"Boot parameter version: 1\nBoot parameter 7 is valid/unlocked\nBoot parameter data: 005701000080ff\n Selector       : 0\n IANA PEN       : 343 [Synthetic fixture vendor]\n Block Data     : 0080ff\n"),
    ]:
        models = [BootParameter(raw, parameter=7) if mode == "mailbox" else Status(mode, raw) for _ in range(2)]
        moon, mid = run(models[0], True, command)
        ref, rid = run(models[1], False, command)
        assert moon.returncode == ref.returncode == 0 and moon.stderr == ref.stderr == b"" and moon.stdout == ref.stdout == output
        record("regression-" + mode, "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])

    raw = identity(auxiliary=b"\x01\x02\x03\x04")
    for name, payload, code in [("extra-byte", raw + b"\xaa", 0), ("partial-aux-12", raw[:12], 0),
                                ("partial-aux-14", raw[:14], 0), ("completion-denied", b"", 0xd4)]:
        moon, mid = run(Identity(payload, completion=code), True, ["mc", "info"])
        ref, rid = run(Identity(payload, reference=True, completion=code), False, ["mc", "info"])
        assert moon.returncode == 1 and not moon.stdout and moon.stderr.startswith(b"moonipmi: ")
        assert not executions[mid]["trace"]["closed"] and executions[rid]["trace"]["closed"]
        if code:
            assert ref.returncode == 1 and not ref.stdout and ref.stderr
        else:
            assert ref.returncode == 0 and not ref.stderr and ref.stdout == expected_output(payload, products)
        record(name, "DIFFERENCE_RETAINED", [mid, rid], reason="existing exact 11/15-byte SDK layout, diagnostics and abort/remote-close behavior")

    moon, mid = run(Identity(identity()), True, ["mc", "info"], selected=False)
    ref, rid = run(Identity(identity(), reference=True), False, ["mc", "info"], selected=False)
    assert moon.returncode == ref.returncode == 0 and not moon.stderr and not ref.stderr
    assert moon.stdout.replace(b"Unknown (0x157)", b"Synthetic fixture vendor") == ref.stdout
    record("default-data-missing", "DIFFERENCE_RETAINED", [mid, rid],
           reason="Moon test build's default system registry is deliberately unavailable; reference variant has authored data; full default registry supply is unresolved")

    for name, payload in [("empty-response", b""), ("short-response", bytes(10))]:
        result, mid = run(Identity(payload), True, ["mc", "info"])
        assert result.returncode == 1 and not result.stdout and result.stderr.startswith(b"moonipmi: ")
        record(name, "PASS_MOON_LOCAL_BOUNDARY_ONLY", [mid], reason="no unchecked reference short-payload read")
    for name, command in [("reset-rejected", ["mc", "reset", "cold"]),
                          ("enable-write-rejected", ["mc", "setenables", "event_msg=on"]),
                          ("watchdog-write-rejected", ["bmc", "watchdog", "set", "timeout=60"]),
                          ("case-sensitive", ["mc", "INFO"])]:
        result, mid = run(Identity(identity()), True, command)
        assert result.returncode == 1 and not result.stdout and result.stderr.startswith(b"moonipmi: ")
        assert not executions[mid]["trace"]["authenticated"]
        record(name, "PASS_MOON_LOCAL_BOUNDARY_ONLY", [mid])
    model = Identity(identity())
    result, trace, elapsed = execute_cli(args.moon_client, model, ["mc", "info"], iana_file=str(args.iana_file) + ".missing")
    assert result.returncode == 1 and not result.stdout and result.stderr.startswith(b"moonipmi: ") and not trace["commands"] and not model.requests
    mid = len(executions)
    executions.append({"id": mid, "client": "moonipmi", "argv": result.args, "iana_source": "unreadable explicit file",
                       "stdout_hex": result.stdout.hex(), "stderr_hex": result.stderr.hex(), "exit_code": result.returncode,
                       "trace": trace, "elapsed_seconds": elapsed})
    record("unreadable-explicit-file", "PASS_MOON_LOCAL_BOUNDARY_ONLY", [mid])

    assert len(cases) == 26 and len(executions) == 75 and len(leaves) == len({leaf["id"] for leaf in leaves}) == 41
    assert args.iana_file.read_bytes() == REGISTRY
    summary = dict(Counter(leaf["status"] for leaf in leaves))
    report = {"scope": "Actual mc/bmc info complete normal text and one target read; stable reference bootstrap separately traced; explicit synthetic IANA source, full fixed product table; not global/default/hardware parity",
              "reference": {"status": variant["status"], "base_reference": base, "variant_manifest_sha256": reference_profile.sha256(manifest), "variant": variant},
              "implementation": reference_profile.implementation(args.moon_client), "product_table": product_evidence,
              "iana_registry": {"path": str(args.iana_file), "sha256": reference_profile.sha256(args.iana_file), "bytes_hex": REGISTRY.hex()},
              "summary": summary, "leaves": leaves, "executions": executions}
    Path(args.output).write_text(json.dumps(report, indent=2) + "\n")
    print(f"PASS: {len(executions)} executions / {len(leaves)} leaves; {summary}")


if __name__ == "__main__":
    main()
