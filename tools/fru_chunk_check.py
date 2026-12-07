"""Exercise bounded FRU chunk-size fallback through an in-memory transport."""

import argparse
import json
import os
from pathlib import Path
import struct
import subprocess
import sys
import tempfile

EXAMPLE = Path(__file__).resolve().parents[1] / "examples/power_supply_replacement"
PRINT_ONE = "fru print 10"
PRINT_ALL = "fru print"
SIZE_ERROR = 0xCA
INVENTORY = (
    " Product Manufacturer  : LabCo\n"
    " Product Name          : Lab PSU 550W\n"
    " Product Serial        : SN-010\n"
    " Product Asset Tag     : AT-ORIGINAL\n"
)


def info(image, *, word=False, completion=0):
    payload = b"" if completion else struct.pack("<HB", len(image), word)
    return 10, 0x10, b"\x0a", completion, payload


def read(image, offset, count, *, word=False, completion=0, reply=None):
    unit = 2 if word else 1
    chunk = image[offset:offset + count]
    if len(chunk) != count or offset % unit or count % unit:
        raise ValueError("FRU fixture request exceeds the image or access-unit boundary")
    request = struct.pack("<BHB", 10, offset // unit, count)
    if reply is None:
        reply = b"" if completion else bytes([count // unit]) + chunk
    return 10, 0x11, request, completion, reply


def small_reads(image, offset=0, *, word=False):
    return [read(image, at, min(8, len(image) - at), word=word)
            for at in range(offset, len(image), 8)]


def check_reference(profile, work, base, image, env):
    from reference import build_reference
    from replay import repository_info

    cases = (("byte", False), ("word", True))
    fixture = {**base, "snapshots": {
        name: {"sensor_reading": "", "fru_image": image.hex(), "fru_info_completion": 0,
               "fru_word_access": word, "fru_read_limit": 8}
        for name, word in cases
    }}
    adapter = build_reference(profile, work, fixture, repository_info(len(base["sdr_records"])),
                              require_bound_archives=True)
    for index, (name, _) in enumerate(cases):
        result = subprocess.run([adapter, str(index), "fru", "print", "10"], env=env,
                                capture_output=True, text=True, timeout=10)
        if (result.returncode, result.stdout, result.stderr) != (0, INVENTORY, ""):
            raise SystemExit(f"ipmitool 1.8.19 capped FRU / {name}: {result!r}")
    print("Passed 2 in-memory ipmitool 1.8.19 capped FRU cases after CAh.", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--reference-profile", type=Path, help="also run the pinned reference FRU handler")
    args = parser.parse_args()
    sys.path.insert(0, str(EXAMPLE))
    import replay

    base = json.loads((EXAMPLE / "snapshots.json").read_text())
    snapshot = base["snapshots"]["original"]
    image = bytes.fromhex(snapshot["fru_image"])
    need_smaller = read(image, 0, 16, completion=SIZE_ERROR)
    byte_reads = [info(image), need_smaller, *small_reads(image)]
    body = [bytes.fromhex(row) for row in base["sdr_records"]]
    inventory_reads = [(6, 1, b"", 0, bytes.fromhex(base["device_id"])),
                       *replay.repository_reads(body), *byte_reads, *byte_reads]
    inventory_out = "".join(snapshot["expected"][PRINT_ALL]["stdout"])
    cases = {
        "byte-capped": (PRINT_ONE, byte_reads, INVENTORY, ""),
        "word-capped": (PRINT_ONE, [info(image, word=True), read(image, 0, 16, word=True, completion=SIZE_ERROR),
                                    *small_reads(image, word=True)], INVENTORY, ""),
        "late-cap": (PRINT_ONE, [info(image), read(image, 0, 16), read(image, 16, 16, completion=SIZE_ERROR),
                                 *small_reads(image, 16)], INVENTORY, ""),
        "asset-inventory": (PRINT_ALL, inventory_reads, inventory_out, ""),
        "smaller-also-rejected": (PRINT_ONE, [info(image), need_smaller, read(image, 0, 8, completion=SIZE_ERROR)],
                                  "", "Read FRU Data failed (completion code 202)"),
        "info-failure": (PRINT_ONE, [info(image, completion=SIZE_ERROR)],
                         "", "Get FRU Inventory Area Info failed (completion code 202)"),
        "other-completion": (PRINT_ONE, [info(image), read(image, 0, 16, completion=0xc8)],
                             "", "Read FRU Data failed (completion code 200)"),
        "inconsistent-smaller-reply": (PRINT_ONE, [info(image), need_smaller, read(image, 0, 8, reply=b"\x08" + image[:7])],
                                       "", "FRU returned count or length mismatch"),
    }

    def exchanges(_fixture, case, command):
        selected, rows, _, _ = cases[case["name"]]
        if selected == command:
            yield from rows

    replay.COMMANDS = (PRINT_ONE, PRINT_ALL)
    replay.exchanges = exchanges
    env = {"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC"}
    with tempfile.TemporaryDirectory(prefix="moonipmi-fru-chunks-") as tmp:
        work = Path(tmp)
        if args.reference_profile:
            check_reference(args.reference_profile, work, base, image, env)
        exe = replay.build_replay(work, {"snapshots": {name: {"name": name} for name in cases}})
        for name, (command, _, output, error) in cases.items():
            result = subprocess.run([exe, "-E", "-H", "fixture.invalid", "-U", "fixture", *command.split()],
                                    env={**env, "PSU_REPLAY": name + "/" + command},
                                    capture_output=True, text=True, timeout=12)
            expected = (1, "", f"moonipmi: {error}\n") if error else (0, output, "")
            if (result.returncode, result.stdout, result.stderr) != expected:
                raise SystemExit(f"MoonIPMI FRU chunks / {name}: {result!r}")
    print(f"Passed {len(cases)} in-memory native FRU chunk cases.")


if __name__ == "__main__":
    main()
