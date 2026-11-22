#!/usr/bin/env python3
"""Verify the public read-only CLI demo against a synthetic loopback BMC."""
import argparse
import csv
import json
from pathlib import Path
from tempfile import TemporaryDirectory

from lan_cli_check import execute_cli
from lan_print_cli_check import COMPACT
import reference_profile
from sdr_check import normalize
from sdr_fixture import Repository


SESSION = {(6, 0x3b), (6, 0x3c)}
REFERENCE_SETUP = {(6, 1), (0x2c, 0), (0x2c, 0x3e)}
SDR_READS = {(0x0a, 0x20), (0x0a, 0x22), (0x0a, 0x23), (4, 0x2d)}
CASES = [
    (["mc", "info"], {(6, 1)}),
    (["chassis", "power", "status"], {(0, 1)}),
    (["sdr", "list", "all"], SDR_READS),
    (["sensor", "reading", "Temp"], SDR_READS),
]


def selected_output(family, output):
    text = output.decode("utf-8")
    if family == "mc":
        fields = {key.strip(): value.strip() for key, value in
                  (line.split(":", 1) for line in text.splitlines() if ":" in line)}
        labels = ("Device ID", "IPMI Version", "Manufacturer ID", "Product ID")
        identity = tuple(fields[label].split()[0] for label in labels)
        assert identity == ("18", "2.0", "343", "4660"), identity
        return ", ".join(f"{label} {value}" for label, value in zip(labels, identity))
    if family == "chassis":
        assert text == "Chassis Power is on\n", text
        return text.rstrip()
    if family == "sdr":
        rows = normalize("sdr list all", text)
        assert rows == {"Temp": {"value": 42.0, "unit": "degrees C", "status": "ok"}}, rows
        return "Temp, 42 degrees C, ok"
    rows = list(csv.reader(text.splitlines()))
    assert len(rows) == 1 and len(rows[0]) == 2, rows
    name, value = rows[0]
    assert name == "Temp" and float(value) == 42, rows
    return f"{name}, {float(value):g}"


def read(executable, command, expected_reads, *, reference=False, registry=None):
    repository = Repository()
    repository.records = {1: repository.records[1]}
    repository.ids = [1]
    repository.readings = {0x30: repository.readings[0x30]}
    result, trace, elapsed = execute_cli(
        executable, repository, command, iana_file=registry,
        options=COMPACT if command[0] in ("sdr", "sensor") else None, max_exchanges=24,
    )
    assert result.returncode == 0 and not result.stderr, (command, result.returncode, result.stderr)
    assert trace["authenticated"] and trace["closed"], command
    assert trace["open_privilege"] == trace["rakp_role"] == 2, command
    requests = [(row["netfn"], row["command"]) for row in trace["commands"]]
    setup = SESSION | (REFERENCE_SETUP if reference else set())
    assert expected_reads <= set(requests) <= expected_reads | setup, (command, requests)
    assert requests[-1] == (6, 0x3c), requests
    if command[0] == "mc":
        assert requests.count((6, 1)) == (2 if reference else 1), requests
    if (4, 0x2d) in expected_reads:
        sensors = [row["request_data"] for row in trace["commands"]
                   if (row["netfn"], row["command"]) == (4, 0x2d)]
        assert sensors == ["30"], sensors
    return {
        "client": "ipmitool" if reference else "moonipmi",
        "command": command,
        "projection": selected_output(command[0], result.stdout),
        "trace": trace,
        "elapsed_seconds": elapsed,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--moon-client", required=True, type=Path)
    parser.add_argument("--output", type=Path, help="optional JSON evidence path")
    reference_profile.add_arguments(parser)
    args = parser.parse_args()

    ipmitool, reference = (
        reference_profile.resolve(args) if args.reference_profile or args.ipmitool else (None, None)
    )
    runs = []
    with TemporaryDirectory(prefix="moonipmi-demo-") as directory:
        registry = Path(directory) / "enterprise-numbers"
        registry.write_bytes(b"343\n  Synthetic fixture vendor\n")
        for command, expected_reads in CASES:
            moon = read(str(args.moon_client.resolve()), command, expected_reads, registry=registry)
            runs.append(moon)
            if ipmitool:
                peer = read(ipmitool, command, expected_reads, reference=True)
                assert moon["projection"] == peer["projection"], command
                runs.append(peer)
            print(f"{' '.join(command)} -> {moon['projection']}")

    if args.output:
        report = {
            "scope": "Four selected read-only CLI cases on a synthetic IPv4 loopback BMC",
            "implementation": reference_profile.implementation(args.moon_client),
            "reference": reference,
            "cases": len(CASES),
            "executions": runs,
        }
        args.output.write_text(json.dumps(report, indent=2) + "\n")
    result = f"PASS: {len(CASES)} read-only cases, {len(runs)} loopback sessions"
    if reference is not None:
        result += f", ipmitool 1.8.19 ({reference['status']})"
    print(result)


if __name__ == "__main__":
    main()
