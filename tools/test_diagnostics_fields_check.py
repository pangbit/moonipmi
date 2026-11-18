"""Regression cases for the fixed diagnostic comparison fixture."""
import unittest

from diagnostics_fields_check import EXPECTED_LEAF_IDS, check_fixture_leaves, check_fixture_threshold


class DiagnosticsFieldsTests(unittest.TestCase):
    def test_supported_description_cannot_be_missing(self):
        expected = "Upper Non-recoverable going high"
        self.assertEqual(check_fixture_threshold({"id": 0x1234, "threshold": expected}), expected)
        with self.assertRaisesRegex(AssertionError, "0x1234 threshold mismatch"):
            check_fixture_threshold({"id": 0x1234, "threshold": None})

    def test_threshold_leaf_cannot_be_skipped(self):
        leaves = [{"id": name} for name in sorted(EXPECTED_LEAF_IDS)]
        check_fixture_leaves(leaves)
        with self.assertRaisesRegex(AssertionError, "fixture leaf set mismatch"):
            check_fixture_leaves([leaf for leaf in leaves if leaf["id"] != "C14.record.threshold.1234"])


if __name__ == "__main__":
    unittest.main()
