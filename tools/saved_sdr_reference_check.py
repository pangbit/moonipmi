"""Compare one complete synthetic SDR repository to the in-memory reference."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import struct
import subprocess
import sys
import tempfile

EXAMPLE = Path(__file__).resolve().parents[1] / "examples/power_supply_replacement"
sys.path.insert(0, str(EXAMPLE))
from check_offline import verify_evidence
from reference import build_reference
from replay import repository_info


def pairs(data, selector, concrete, next_id):
    capture = b"MRS1"
    for offset, chunk in ((0, data[:5]), (5, data[5:])):
        query = struct.pack("<HHBB", 1, selector if offset == 0 else concrete, offset, len(chunk))
        reply = b"\x00" + struct.pack("<H", next_id) + chunk
        capture += query + struct.pack("<H", len(reply)) + reply
    return capture


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--evidence-dir", required=True, type=Path, help="verified local directory from --keep-evidence")
    parser.add_argument("--expect-commit", required=True, help="full commit expected in that local receipt")
    parser.add_argument("--reference-profile", required=True, type=Path, help="profile with hash-bound static archives")
    parser.add_argument("--output", type=Path, help="write comparison JSON to a new file only")
    args = parser.parse_args()
    retained = args.evidence_dir.resolve()
    cli_info = verify_evidence(retained, args.expect_commit)["native_cli"]
    cli = retained / cli_info["filename"]
    fixture = json.loads((EXAMPLE / "snapshots.json").read_text())
    env = {"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC"}
    records = [bytes.fromhex(line) for line in fixture["sdr_records"]]
    record_ids = [int.from_bytes(row[:2], "little") for row in records]
    if ([row[3] for row in records] != [0x11, 0x02, 0x11] or record_ids != [1, 2, 3] or
            any(row[2] != 0x51 or len(row) != 5 + row[4] or len(row) == 5 for row in records)):
        raise SystemExit("Expected the pinned three-record synthetic SDR repository.")
    if [row[6] for row in records if row[3] == 0x11] != [10, 10]:
        raise SystemExit("Expected two locator rows for the same local FRU ID.")
    profile = {}
    with tempfile.TemporaryDirectory(prefix="moonipmi-sdr-reference-") as temp:
        work = Path(temp).resolve()
        adapter = build_reference(args.reference_profile, work, fixture, repository_info(len(records)),
                                  require_bound_archives=True, evidence_out=profile)
        normalized = b""
        for index, row in enumerate(records):
            current = record_ids[index]
            following = record_ids[index + 1] if index + 1 < len(record_ids) else 0xFFFF
            capture = work / f"{index}.mrs1"
            framed = pairs(row, 0 if index == 0 else current, current, following)
            capture.write_bytes(framed)
            rebuilt = subprocess.run([cli, "sdr", "reassemble-repository-record", capture, "raw"],
                                     env=env, capture_output=True, timeout=10)
            if ((rebuilt.returncode, rebuilt.stdout, rebuilt.stderr) != (0, row, b"") or
                    capture.read_bytes() != framed):
                raise SystemExit(f"Reassembled SDR record differs from the fixture: {current}.")
            normalized += rebuilt.stdout
        output = work / "reference-sdr.bin"
        if output.exists() or output.is_symlink():
            raise SystemExit("Reference output must be a new temporary file.")
        received = subprocess.run([adapter, "0", "sdr", "dump", output],
                                  env=env, capture_output=True, timeout=10, text=True)
        if (received.returncode, received.stderr, received.stdout) != (
                0, "", f"Dumping Sensor Data Repository to '{output}'\n"):
            raise SystemExit(f"The in-memory SDR reference handler failed: {received.stderr.strip()}.")
        if not output.is_file() or output.read_bytes() != normalized or normalized != b"".join(records):
            raise SystemExit("Saved SDR bytes differ from the reference repository dump.")
        unpacked = subprocess.run([cli, "-c", "sdr", "readraw", output],
                                  env=env, capture_output=True, timeout=10, text=True)
        wanted = "".join(f"0x{id_:04x},0x{row[3]:02x},{row[5:].hex()}\n"
                         for id_, row in zip(record_ids, records))
        if (unpacked.returncode, unpacked.stderr, unpacked.stdout) != (0, "", wanted):
            raise SystemExit("The normal saved SDR reader did not consume the reference dump in order.")
    if args.output is not None:
        with args.output.open("x", encoding="utf-8") as result:
            json.dump({
                "schema": "moonipmi.saved-sdr-reference/v1",
                "implementation": {"source_commit": args.expect_commit, "binary_sha256": cli_info["sha256"]},
                "reference": profile, "reference_entry": "ipmi_sdr_main/dump (in-memory repository only)",
                "scope": "complete_synthetic_central_repository_records",
                "dump_sha256": hashlib.sha256(normalized).hexdigest(), "byte_count": len(normalized),
                "ordered_record_ids": record_ids, "local_fru_locator_ids": [10, 10],
                "exact_dump_bytes_match": True, "byte_for_byte_cli_parity": False,
            }, result, indent=2, sort_keys=True)
            result.write("\n")
    print(f"PASS: ordered SDR dump matches {len(records)} reassembled records ({len(normalized)} bytes); no device.")


if __name__ == "__main__":
    main()
