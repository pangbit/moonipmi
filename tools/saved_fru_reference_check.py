"""Compare complete synthetic FRU images to a pinned in-memory read handler."""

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


def saved_pairs(image, completion):
    def pair(request, reply):
        return request + struct.pack("<H", len(reply)) + reply

    info = bytes([completion])
    if completion == 0:
        info += struct.pack("<HB", len(image), 0)
    result = b"MFI1" + pair(b"\x0a", info)
    for offset in range(0, len(image), 16):
        data = image[offset:offset + 16]
        result += pair(struct.pack("<BHB", 10, offset, len(data)), b"\x00" + bytes([len(data)]) + data)
    return result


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
    factory = json.loads((EXAMPLE / "snapshots.json").read_text())
    environments = {"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC"}
    profile = {}
    results = []
    with tempfile.TemporaryDirectory(prefix="moonipmi-fru-reference-") as temp:
        work = Path(temp).resolve()
        adapter = build_reference(args.reference_profile, work, factory, repository_info(len(factory["sdr_records"])),
                                  require_bound_archives=True, evidence_out=profile)
        for index, (name, snapshot) in enumerate(factory["snapshots"].items()):
            completion = snapshot["fru_info_completion"]
            expected = bytes.fromhex(snapshot["fru_image"] or "")
            if (completion, bool(expected)) not in ((0, True), (0xCB, False)):
                raise SystemExit("The reference comparison only allows complete images and Area Info 0xCB.")
            out = work / f"{name}-reference.bin"
            if out.exists() or out.is_symlink():
                raise SystemExit("Reference output must be a new temporary file.")
            capture = work / f"{name}.mfi1"
            encoded = saved_pairs(expected, completion)
            capture.write_bytes(encoded)
            moon = subprocess.run([cli, "fru", "reassemble", capture, "raw"],
                                  env=environments, capture_output=True, timeout=10)
            moon_expected = ((0, expected, b"") if completion == 0 else
                             (1, b"", b"moonipmi: Get FRU Inventory Area Info failed (completion code 203)\n"))
            if (moon.returncode, moon.stdout, moon.stderr) != moon_expected:
                raise SystemExit(f"Saved FRU exchange does not match the fixture: {name}.")
            reference = subprocess.run([adapter, str(index), "fru", "read", "10", out],
                                       env=environments, capture_output=True, timeout=10)
            if capture.read_bytes() != encoded:
                raise SystemExit("A saved FRU exchange changed during comparison.")
            if completion == 0:
                expected_output = f"Fru Size         : {len(expected)} bytes\nDone\n".encode("ascii")
                if ((reference.returncode, reference.stdout, reference.stderr) != (0, expected_output, b"") or
                        not out.is_file() or out.read_bytes() != expected):
                    raise SystemExit(f"Complete FRU bytes differed: {name}.")
                status = "matched_complete_image"
                digest = hashlib.sha256(expected).hexdigest()
            else:
                if ((reference.returncode, reference.stdout, reference.stderr) != (0, b"", b"") or out.exists()):
                    raise SystemExit(f"Review changed no-image behavior: {name}.")
                status = "different_no_image_diagnostic_and_exit"
                digest = None
            results.append({
                "id": name, "classification": status, "area_info_completion": completion,
                "image_size": len(expected) if expected else None, "image_sha256": digest,
                "reference": {"exit": reference.returncode, "wrote_file": out.is_file(),
                              "stdout": reference.stdout.decode("ascii"), "stderr": reference.stderr.decode("ascii")},
                "moonipmi": {"exit": moon.returncode, "emitted_bytes": len(moon.stdout),
                             "stderr": moon.stderr.decode("ascii")},
            })
    if args.output is not None:
        with args.output.open("x", encoding="utf-8") as output:
            json.dump({
                "schema": "moonipmi.saved-fru-reference/v1",
                "implementation": {"source_commit": args.expect_commit, "binary_sha256": cli_info["sha256"]},
                "reference": profile, "reference_entry": "ipmi_fru_main/read (complete synthetic reads only)",
                "scope": "byte_access_complete_images_or_area_info_0xcb",
                "byte_for_byte_cli_parity": False, "cases": results,
            }, output, indent=2, sort_keys=True)
            output.write("\n")
    print("PASS: both complete synthetic FRU images match the pinned handler byte for byte.")
    print("DIFFERENT: Area Info 0xcb yields no image on either side; only MoonIPMI reports failure.")


if __name__ == "__main__":
    main()
