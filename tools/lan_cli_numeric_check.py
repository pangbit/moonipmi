#!/usr/bin/env python3
"""Check LAN CLI numeric syntax through local version display, without a BMC."""
import argparse
import json
import subprocess

import reference_profile


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--moon-client", required=True)
    parser.add_argument("--output", required=True)
    reference_profile.add_arguments(parser)
    args = parser.parse_args()
    ipmitool, reference = reference_profile.resolve(args)
    executions, leaves = [], []
    cases = [
        ("reject-underscore", ["-C1_7", "-V"], 1),
        ("reject-repeated-prefix", ["-p0x0x26f", "-V"], 1),
        ("decimal", ["-C17", "-p623", "-N1", "-R1", "-V"], 0),
        ("hexadecimal", ["-C0x11", "-p0x26f", "-N0x1", "-R0X1", "-V"], 0),
        ("octal", ["-C021", "-p01157", "-N01", "-R01", "-V"], 0),
        ("leading-space-plus-uppercase", ["-C", " \t+0X11", "-p", " +623", "-N", "+1", "-R", "+1", "-V"], 0),
    ]
    for name, options, expected_exit in cases:
        ids = []
        for client, executable in [("moonipmi", args.moon_client), ("ipmitool", ipmitool)]:
            result = subprocess.run([executable, *options], stdin=subprocess.DEVNULL,
                                    capture_output=True, env=reference_profile.environment(), timeout=5)
            assert result.returncode == expected_exit, (name, client, result.returncode)
            if expected_exit:
                assert not result.stdout and result.stderr
            else:
                expected = (b"moonipmi 0.2.0 (unreleased management CLI)\n" if client == "moonipmi"
                            else b"ipmitool version 1.8.19\n")
                assert result.stdout == expected and not result.stderr
            ids.append(len(executions))
            executions.append({"id": ids[-1], "client": client, "argv": result.args,
                               "stdout_hex": result.stdout.hex(), "stderr_hex": result.stderr.hex(),
                               "exit_code": result.returncode})
        leaves.append({"id": "CLI.numeric." + name, "status": "PASS_NUMERIC_ACCEPTANCE",
                       "executions": ids, "expected_exit": expected_exit})
    with open(args.output, "w") as output:
        json.dump({"scope": "Two numeric syntax regressions and four legal forms via version display; no connection/credentials; program identity and error text remain different",
                   "reference": reference, "implementation": reference_profile.implementation(args.moon_client),
                   "leaves": leaves, "executions": executions}, output, indent=2)
        output.write("\n")
    print(f"PASS: {len(executions)} local executions / {len(leaves)} numeric leaves")


if __name__ == "__main__":
    main()
