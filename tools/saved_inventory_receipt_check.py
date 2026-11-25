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
from check_offline import inventory_results


class SavedInventoryReceiptTests(unittest.TestCase):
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


if __name__ == "__main__":
    unittest.main()
