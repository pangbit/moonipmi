"""Check native dependency discovery without altering installed libraries."""

import importlib.util
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch


spec = importlib.util.spec_from_file_location("moonipmi_build", Path(__file__).resolve().parents[1] / "build.py")
build = importlib.util.module_from_spec(spec)
spec.loader.exec_module(build)
PKG_CONFIG = "/test/bin/pkg-config"
BREW = "/test/bin/brew"


class NativeDependenciesTests(unittest.TestCase):
    def setUp(self):
        self.env = {"PATH": "/test/bin", "PKG_CONFIG_PATH": "/original search"}

    def which(self, tool, path):
        self.assertEqual(path, self.env["PATH"])
        return {"pkg-config": PKG_CONFIG, "brew": BREW}[tool]

    def test_missing_pkg_config(self):
        with patch.object(build.shutil, "which", return_value=None):
            with self.assertRaisesRegex(SystemExit, "requires pkg-config and OpenSSL 3"):
                build.find_openssl(self.env, "Darwin")

    def test_failed_brew_lookup_gets_help_without_a_second_pkg_query(self):
        with patch.object(build.shutil, "which", side_effect=self.which):
            with patch.object(build, "read_metadata", side_effect=["", ""]) as metadata:
                with self.assertRaisesRegex(SystemExit, "OpenSSL major version 3.*openssl@3"):
                    build.find_openssl(self.env, "Darwin")
                self.assertEqual([call.args[0][0] for call in metadata.call_args_list], [PKG_CONFIG, BREW])

    def test_existing_prefix_without_openssl_3_gets_help(self):
        with patch.object(build.shutil, "which", side_effect=self.which):
            with patch.object(build, "read_metadata", side_effect=["1.1.1", "/empty prefix", ""]) as metadata:
                with self.assertRaisesRegex(SystemExit, "OpenSSL major version 3.*openssl@3"):
                    build.find_openssl(self.env, "Darwin")
                search = metadata.call_args_list[-1].args[1]
                self.assertEqual(search["PKG_CONFIG_PATH"], "/empty prefix/lib/pkgconfig" + os.pathsep + "/original search")
                self.assertEqual(self.env["PKG_CONFIG_PATH"], "/original search")

    def test_pkg_config_metadata_must_come_from_usable_paths(self):
        def configured(value, include, library):
            if value == "--modversion":
                return "3.6.3"
            return {"--variable=includedir": include, "--variable=libdir": library}[value]

        with tempfile.TemporaryDirectory() as temp:
            prefix = Path(temp)
            headers = prefix / "include/openssl"
            headers.mkdir(parents=True)
            (headers / "evp.h").touch()
            library = prefix / "lib"
            library.mkdir()
            with patch.object(build.shutil, "which", side_effect=self.which):
                for include, lib, diagnostic in (
                    ("", str(library), "development headers are missing"),
                    (str(headers.parent), "", "library directory reported by pkg-config is missing"),
                    (str(headers.parent), str(library), None),
                ):
                    with self.subTest(include=include, library=lib):
                        with patch.object(build, "read_metadata", side_effect=lambda cmd, _: configured(cmd[1], include, lib)):
                            if diagnostic is None:
                                self.assertEqual(build.find_openssl(self.env, "Linux"), (include, lib))
                            else:
                                with self.assertRaisesRegex(SystemExit, diagnostic):
                                    build.find_openssl(self.env, "Linux")

    def test_metadata_failures_do_not_escape_as_tool_errors(self):
        for error in (OSError(), subprocess.CalledProcessError(1, ["tool"]), subprocess.TimeoutExpired(["tool"], 15)):
            with self.subTest(error=type(error)):
                with patch.object(build.subprocess, "check_output", side_effect=error) as child:
                    self.assertEqual(build.read_metadata(["tool"], self.env), "")
                    self.assertEqual(child.call_args.kwargs["stderr"], subprocess.DEVNULL)


if __name__ == "__main__":
    unittest.main()
