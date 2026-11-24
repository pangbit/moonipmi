"""Exercise the SEL replay entry point with local archives and saved capture files."""

import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from zipfile import ZipFile


VERIFIER = Path(__file__).with_name("sel_replay_check.py")


class ReplayZipInputs(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.kit = Path(directory.name)
        self.sdk = self.kit / "sdk.zip"
        self.source = self.kit / "source.zip"
        for path, member in [(self.sdk, "moon.mod"), (self.source, "source/moon.mod")]:
            with ZipFile(path, "w") as archive:
                archive.writestr(member, 'version = "0.2.0"\n')
        self.sdk_hash = hashlib.sha256(self.sdk.read_bytes()).hexdigest()
        self.source_hash = hashlib.sha256(self.source.read_bytes()).hexdigest()
        self.captures = self.kit / "captures"
        fingerprints = {}
        for role, serial in [("original", b"part A"), ("replacement", b"part B")]:
            folder = self.captures / role
            folder.mkdir(parents=True)
            files = {"fru.bin": serial, "sel.bin": role.encode(), "controller.txt": b"fixture"}
            for name, contents in files.items():
                (folder / name).write_bytes(contents)
            fingerprints[role] = {k: hashlib.sha256(v).hexdigest() for k, v in files.items()}
        (self.kit / "manifest.json").write_text(json.dumps({
            "sdk_zip_sha256": self.sdk_hash,
            "source_archive_sha256": self.source_hash,
            "captures": fingerprints,
        }))

    def reject(self, sdk, source, *messages, flags=(), optimize=""):
        result = subprocess.run(
            [sys.executable, *flags, VERIFIER, "--kit-dir", self.kit, sdk, source,
             self.kit / "unused-cache"],
            env={**os.environ, "PYTHONOPTIMIZE": optimize},
            capture_output=True, text=True, check=False,
        )
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertEqual(result.stdout, "")
        self.assertNotIn("Traceback", result.stderr)
        for message in messages:
            self.assertIn(message, result.stderr)
        self.assertFalse(any(self.kit.glob("*-results.json")))
        self.assertFalse(any(self.kit.glob("*-cli.log")))
        return result.stderr

    def test_archives_in_reverse_order(self):
        self.reject(self.source, self.sdk, "SDK ZIP SHA-256 mismatch for source.zip",
                    f"expected {self.sdk_hash}", f"received {self.source_hash}")

    def test_duplicate_sdk_in_source_position(self):
        for flags, optimize in [((), ""), (("-O",), ""), ((), "1")]:
            with self.subTest(flags=flags, optimize=optimize):
                self.reject(self.sdk, self.sdk, "Source ZIP SHA-256 mismatch for sdk.zip",
                            f"expected {self.source_hash}", f"received {self.sdk_hash}",
                            flags=flags, optimize=optimize)

    def test_matching_archives_with_assertions_disabled(self):
        self.reject(self.sdk, self.source, "Remove -O/-OO and unset PYTHONOPTIMIZE",
                    flags=("-OO",))

    def exchange_captures(self):
        original, replacement = self.captures / "original", self.captures / "replacement"
        original.rename(self.captures / "holding")
        replacement.rename(original)
        (self.captures / "holding").rename(replacement)

    def test_complete_captures_exchanged(self):
        self.exchange_captures()
        for flags in [(), ("-O",)]:
            with self.subTest(flags=flags):
                self.reject(self.sdk, self.source, "captures/original and captures/replacement are swapped",
                            "Exchange these two directories", flags=flags)

    def test_one_capture_copied_over_the_other(self):
        shutil.copytree(self.captures / "original", self.captures / "replacement", dirs_exist_ok=True)
        message = self.reject(self.sdk, self.source, "differ from manifest.json in captures/replacement")
        self.assertNotIn("swapped", message)

    def test_partial_exchange(self):
        original, replacement = self.captures / "original", self.captures / "replacement"
        old_fru = (original / "fru.bin").read_bytes()
        (original / "fru.bin").write_bytes((replacement / "fru.bin").read_bytes())
        (replacement / "fru.bin").write_bytes(old_fru)
        message = self.reject(self.sdk, self.source, "differ from manifest.json",
                              "captures/original", "captures/replacement")
        self.assertNotIn("swapped", message)

    def test_opposite_hashes_with_an_extra_file(self):
        self.exchange_captures()
        (self.captures / "replacement" / "extra.txt").write_text("additional capture note")
        message = self.reject(self.sdk, self.source, "differ from manifest.json",
                              "captures/original", "captures/replacement")
        self.assertNotIn("swapped", message)


if __name__ == "__main__":
    unittest.main()
