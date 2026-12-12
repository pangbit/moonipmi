"""Check fixture export and scenario receipt boundaries without a Moon build."""

import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest


EXAMPLE = Path(__file__).resolve().parents[1] / "examples/power_supply_replacement"
sys.path.insert(0, str(EXAMPLE))
from check_offline import (ROOT, evidence_destination, file_sha256, inventory_results, keep_evidence,
                           moon_version_fields, moonc_version_field, verify_evidence)


class SavedInventoryReceiptTests(unittest.TestCase):
    def test_optimized_python_cannot_certify_skipped_assertions(self):
        tools = ROOT / "tools"
        for args in (
            [EXAMPLE / "check_offline.py", "--json-receipt"],
            [tools / "reference_build.py", "--help"],
            ["-c", "import reference_profile; reference_profile.resolve(None)"],
        ):
            with self.subTest(command=args[0]):
                result = subprocess.run([sys.executable, "-O", *args], cwd=tools,
                                        capture_output=True, text=True, timeout=10)
                self.assertNotEqual(result.returncode, 0)
                self.assertEqual(result.stdout, "")
                self.assertIn("require assertions", result.stderr)

    def test_compiler_and_build_tool_versions_are_separate_and_path_free(self):
        build = "moon 0.1.20261126 (ccd306a 2026-11-26)"
        compiler = "moonc v1.0.0-rc1+3c0520448 (2026-11-26)"
        runner = "moonc moonrun 0.1.20261126 (ccd306a 2026-11-26)"
        report = "\n".join((build, compiler, runner))
        self.assertEqual(moon_version_fields(report), {"version": "0.1.20261126", "revision": "ccd306a"})
        self.assertEqual(moonc_version_field(report), "v1.0.0-rc1+3c0520448")
        self.assertEqual(moonc_version_field("moonc v0.10.20"), "v0.10.20")
        self.assertIsNone(moonc_version_field("\n".join((build, runner))))
        self.assertIsNone(moonc_version_field("moonc v1.0.0-rc1 /private/build/path"))
        self.assertIsNone(moonc_version_field(""))

    def test_accepts_only_complete_passed_scenarios(self):
        rows = [
            {"id": "empty_slot_vs_present_unreadable", "status": "passed"},
            {"id": "one_local_fru_with_changed_identity", "status": "passed"},
            {"id": "no_backfill_for_earlier_sel", "status": "passed"},
        ]
        correct = {"schema": "moonipmi.saved-inventory-scenarios/v1", "scenarios": rows}
        self.assertEqual(inventory_results(json.dumps(correct).encode()), rows)
        for malformed in (
            b"",
            b"builder wrote to stdout\n{}",
            json.dumps({"schema": "unknown", "scenarios": rows}),
            json.dumps({"schema": correct["schema"], "scenarios": rows[:-1]}),
            json.dumps({"schema": correct["schema"], "scenarios": rows + [rows[0]]}),
            json.dumps({"schema": correct["schema"], "scenarios": rows[:2] + [dict(rows[-1], status="failed")]}),
        ):
            with self.subTest(receipt=malformed), self.assertRaises(SystemExit):
                inventory_results(malformed)

    def test_export_is_checkout_data_only_and_does_not_replace_existing_files(self):
        env = {"PATH": "/nonexistent", "PYTHONDONTWRITEBYTECODE": "1"}

        def invoke(*args):
            return subprocess.run([sys.executable, str(EXAMPLE / "replay_saved_inventory.py"), *map(str, args)],
                                  capture_output=True, env=env, text=True, timeout=10)

        with tempfile.TemporaryDirectory(prefix="moonipmi-public-fixture-files-") as temp:
            directory = Path(temp) / "new fixture files"
            first = invoke("--write-fixtures", directory)
            self.assertEqual(first.returncode, 0, first.stderr)
            self.assertFalse(first.stderr)
            self.assertEqual({p.name for p in directory.iterdir()},
                             {"original", "empty-slot", "replacement", "original-fru-unreadable"})
            for role, mask, completion, sel_bytes in (
                ("original", 1, 0, 16),
                ("empty-slot", 2, 0xCB, 32),
                ("replacement", 1, 0, 48),
                ("original-fru-unreadable", 1, 0xCB, 16),
            ):
                capture = directory / role
                files = {"controller.txt", "sdr.bin", "sensor-request.bin", "sensor-reply.bin",
                         "fru-request.bin", "fru-reply.bin", "sel.bin"}
                self.assertEqual((capture / "controller.txt").read_bytes(), b"fixture-controller")
                self.assertEqual((capture / "sensor-request.bin").read_bytes(), b"\x10\x2d\x31")
                self.assertEqual((capture / "sensor-reply.bin").read_bytes(), b"\x14\x2d\x00\x00\xc0" + bytes([mask, 0]))
                self.assertEqual((capture / "fru-request.bin").read_bytes(), b"\x28\x10\x0a")
                reply = b"\x2c\x10" + bytes([completion])
                if not completion:
                    files.add("fru.bin")
                    reply += os.stat(capture / "fru.bin").st_size.to_bytes(2, "little") + b"\x00"
                self.assertEqual((capture / "fru-reply.bin").read_bytes(), reply)
                self.assertEqual((capture / "sel.bin").stat().st_size, sel_bytes)
                self.assertEqual({p.name for p in capture.iterdir()}, files)
            marker = directory / "original/controller.txt"
            marker.write_bytes(b"Do not overwrite.")
            another = invoke("--write-fixtures", directory)
            self.assertNotEqual(another.returncode, 0)
            self.assertIn("will not be overwritten", another.stderr)
            self.assertEqual(marker.read_bytes(), b"Do not overwrite.")
            conflicting = Path(temp) / "not created"
            rejected = invoke("--write-fixtures", conflicting, "--json-result")
            self.assertNotEqual(rejected.returncode, 0)
            self.assertFalse(conflicting.exists())

    def test_retains_exact_checked_artifacts_and_refuses_overwrite(self):
        with tempfile.TemporaryDirectory(prefix="moonipmi-checked-artifacts-") as temp:
            root = Path(temp)
            sdk = root / "dependency.zip"
            sdk.write_bytes(b"synthetic SDK contents")
            cli = root / "moonipmi.exe"
            cli.write_bytes(b"synthetic native contents")
            cli.chmod(0o700)
            receipt = {"sdk_archive": {"filename": sdk.name, "sha256": file_sha256(sdk)},
                       "native_cli": {"filename": cli.name, "sha256": file_sha256(cli)}}
            kept = evidence_destination(root / "new result")
            keep_evidence(kept, sdk, cli, receipt)
            self.assertEqual({p.name for p in kept.iterdir()}, {"dependency.zip", "moonipmi.exe", "receipt.json"})
            self.assertEqual(file_sha256(kept / sdk.name), receipt["sdk_archive"]["sha256"])
            self.assertEqual(file_sha256(kept / cli.name), receipt["native_cli"]["sha256"])
            self.assertEqual((kept / cli.name).stat().st_mode & 0o700, 0o700)
            self.assertEqual(json.loads((kept / "receipt.json").read_text()), receipt)
            with self.assertRaisesRegex(SystemExit, "will be overwritten"):
                evidence_destination(kept)
            with self.assertRaises(FileExistsError):
                keep_evidence(kept, sdk, cli, receipt)
            self.assertEqual(json.loads((kept / "receipt.json").read_text()), receipt)
            link = root / "dangling link"
            link.symlink_to(root / "missing")
            with self.assertRaisesRegex(SystemExit, "will be overwritten"):
                evidence_destination(link)
            with self.assertRaisesRegex(SystemExit, "ignored _build"):
                evidence_destination(ROOT / "not-an-evidence-directory")

    def test_mismatched_retained_bytes_do_not_get_receipt(self):
        with tempfile.TemporaryDirectory(prefix="moonipmi-stale-artifacts-") as temp:
            root = Path(temp)
            sdk = root / "dependency.zip"
            sdk.write_bytes(b"initial bytes")
            cli = root / "moonipmi.exe"
            cli.write_bytes(b"native bytes")
            receipt = {"sdk_archive": {"filename": sdk.name, "sha256": file_sha256(sdk)},
                       "native_cli": {"filename": cli.name, "sha256": file_sha256(cli)}}
            sdk.write_bytes(b"unexpected bytes")
            kept = evidence_destination(root / "new result")
            with self.assertRaisesRegex(SystemExit, "no receipt was written"):
                keep_evidence(kept, sdk, cli, receipt)
            self.assertFalse((kept / "receipt.json").exists())

    def test_receipt_verification_is_portable_and_does_not_run_artifacts(self):
        with tempfile.TemporaryDirectory(prefix="moonipmi-receipt-transfer-") as temp:
            place = Path(temp)
            sdk = place / "pangbit-moonipmi-0.2.0.zip"
            sdk.write_bytes(b"synthetic SDK bytes")
            cli = place / "moonipmi.exe"
            cli.write_bytes(b"not an executable")
            commit = "0123456789ab" + "c" * 28
            receipt = {
                "schema": "moonipmi.offline-verification/v1", "scope": "offline_synthetic_only",
                "source": {"kind": "clean_commit", "head": commit, "exact_commit": commit, "required_commit": commit},
                "inventory_scenarios": [
                    {"id": "empty_slot_vs_present_unreadable", "status": "passed"},
                    {"id": "one_local_fru_with_changed_identity", "status": "passed"},
                    {"id": "no_backfill_for_earlier_sel", "status": "passed"},
                ],
                "sdk_archive": {"filename": sdk.name, "sha256": file_sha256(sdk)},
                "native_cli": {"filename": cli.name, "sha256": file_sha256(cli)},
            }
            retained = place / "retained"
            keep_evidence(retained, sdk, cli, receipt)
            result = subprocess.run(
                [sys.executable, str(EXAMPLE / "check_offline.py"),
                 "--verify-evidence", str(retained), "--expect-commit", commit],
                cwd=place, env={"PATH": "/nonexistent", "PYTHONDONTWRITEBYTECODE": "1"},
                capture_output=True, text=True, timeout=10,
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertIn("No checks were rerun", result.stdout)
            with self.assertRaisesRegex(SystemExit, "requested exact clean commit"):
                verify_evidence(retained, "a" * 40)
            (retained / sdk.name).write_bytes(b"unexpected ZIP bytes")
            with self.assertRaisesRegex(SystemExit, "Retained sdk_archive bytes do not match"):
                verify_evidence(retained, commit)
            (retained / sdk.name).unlink()
            (retained / sdk.name).symlink_to(sdk)
            with self.assertRaisesRegex(SystemExit, "bounded regular file"):
                verify_evidence(retained, commit)
            with self.assertRaisesRegex(SystemExit, "full lowercase Git object ID"):
                verify_evidence(retained, "not-a-commit")


if __name__ == "__main__":
    unittest.main()
