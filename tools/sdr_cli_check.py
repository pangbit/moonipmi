#!/usr/bin/env python3
"""Compare actual sdr/sensor list CLI behavior with fixed ipmitool."""
import argparse
import json

from lan_cli_check import execute_cli
from lan_print_cli_check import COMPACT
import reference_profile
import sdr_fixture
from sdr_check import FAULTS, verify_trace


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--moon-client", required=True)
    parser.add_argument("--output", required=True)
    reference_profile.add_arguments(parser)
    args = parser.parse_args()
    ipmitool, reference = reference_profile.resolve(args)
    executions, leaves = [], []

    def run(model, moon, command):
        result, trace, elapsed = execute_cli(args.moon_client if moon else ipmitool, model, command,
                                             options=COMPACT)
        allowed = {(0x0a, 0x20), (0x0a, 0x22), (0x0a, 0x23), (4, 0x27), (4, 0x2d), (6, 0x3b), (6, 0x3c)}
        if not moon:
            allowed |= {(6, 1), (0x2c, 0), (0x2c, 0x3e)}
        assert all((row["netfn"], row["command"]) in allowed for row in trace["commands"])
        assert trace["open_privilege"] == 2 and trace["rakp_role"] == 2
        index = len(executions)
        executions.append({"id": index, "client": "moonipmi" if moon else "ipmitool", "argv": result.args,
                           "stdout_hex": result.stdout.hex(), "stderr_hex": result.stderr.hex(),
                           "exit_code": result.returncode, "trace": trace, "elapsed_seconds": elapsed})
        return result, index

    def record(name, status, ids, **details):
        family = "C11.sensor-cli." if name.startswith("sensor list") else "C10.sdr-cli."
        leaves.append({"id": family + name, "status": status, "executions": ids, **details})
        print(status, name, flush=True)

    for mode, command in [("sdr list all", ["sdr", "list", "all"]), ("sensor list", ["sensor", "list"])]:
        model = sdr_fixture.Repository()
        moon, mid = run(model, True, command)
        assert moon.returncode == 0
        verify_trace(executions[mid]["trace"], model, "moonipmi")
        reference_model = sdr_fixture.Repository()
        ref, rid = run(reference_model, False, command)
        assert ref.returncode == 0
        verify_trace(executions[rid]["trace"], reference_model, mode)
        assert moon.stdout == ref.stdout and moon.stderr == ref.stderr == b"", (moon.stdout, ref.stdout, moon.stderr, ref.stderr)
        record(mode, "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])

    model = sdr_fixture.Repository()
    model.records[23] = sdr_fixture.full(23, 0x3b, "Decimal", exp=0xf0)
    model.ids.append(23)
    model.readings[0x3b] = bytes([42, 0xc0, 0, 0])
    for mode, command in [("sdr list all", ["sdr", "list", "all"]), ("sensor list", ["sensor", "list"])]:
        moon, mid = run(model, True, command)
        reference_model = sdr_fixture.Repository()
        reference_model.records[23] = sdr_fixture.full(23, 0x3b, "Decimal", exp=0xf0)
        reference_model.ids.append(23)
        reference_model.readings[0x3b] = bytes([42, 0xc0, 0, 0])
        ref, rid = run(reference_model, False, command)
        assert moon.returncode == ref.returncode == 0
        assert moon.stdout == ref.stdout and moon.stderr == ref.stderr == b"", (moon.stdout, ref.stdout, moon.stderr, ref.stderr)
        record(mode + ".decimal", "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])

    for mode, command in [("sdr list all", ["sdr", "list", "all"]), ("sensor list", ["sensor", "list"])]:
        model = sdr_fixture.Repository("empty")
        moon, mid = run(model, True, command)
        assert moon.returncode == 0 and moon.stdout == moon.stderr == b""
        assert all(row["netfn"] != 0x0a or row["command"] == 0x20
                   for row in executions[mid]["trace"]["commands"])
        record(mode + ".empty", "PASS_NO_REFERENCE_REBUILD", [mid],
               reason="ipmitool attempts to rebuild an empty SDR repository; this read-only CLI does not")

    for fault, expected_error in FAULTS.items():
        model = sdr_fixture.Repository(fault)
        result, mid = run(model, True, ["sdr", "list", "all"])
        assert result.returncode != 0 and expected_error.encode() in result.stdout + result.stderr
        assert not result.stdout
        assert not any((row["netfn"], row["command"]) == (4, 0x2d)
                       for row in executions[mid]["trace"]["commands"])
        record("fault." + fault, "PASS_NO_PARTIAL_INVENTORY", [mid])

    def local_unsupported(name, repository):
        result, mid = run(repository, True, ["sdr", "list", "all"])
        assert result.returncode != 0 and not result.stdout
        assert not any((row["netfn"], row["command"]) == (4, 0x2d)
                       for row in executions[mid]["trace"]["commands"])
        record("unsupported." + name, "PASS_SAFE_LOCAL_BOUNDARY", [mid])

    nonlinear_repo = sdr_fixture.Repository()
    nonlinear_repo.records = {1: sdr_fixture.full(1, 0x30, "Nonlinear", linear=1)}
    nonlinear_repo.ids = [1]
    nonlinear_repo.readings = {0x30: bytes([42, 0xc0, 0, 0])}
    local_unsupported("nonlinear", nonlinear_repo)
    owner_record = bytearray(sdr_fixture.full(1, 0x30, "Temp"))
    owner_record[5] = 0x22
    owner_repo = sdr_fixture.Repository()
    owner_repo.records = {1: bytes(owner_record)}
    owner_repo.ids = [1]
    local_unsupported("owner", owner_repo)
    shared_record = bytearray(sdr_fixture.compact(1, 0x30))
    shared_record[23] = 2
    shared_repo = sdr_fixture.Repository()
    shared_repo.records = {1: bytes(shared_record)}
    shared_repo.ids = [1]
    local_unsupported("shared", shared_repo)
    unknown_repo = sdr_fixture.Repository()
    unknown_repo.records = {1: b"\x01\x00\x51\xc0\x01\xff"}
    unknown_repo.ids = [1]
    local_unsupported("record-type", unknown_repo)

    assert len({leaf["id"] for leaf in leaves}) == len(leaves)
    summary = {status: sum(leaf["status"] == status for leaf in leaves) for status in sorted({leaf["status"] for leaf in leaves})}
    with open(args.output, "w") as output:
        json.dump({"scope": "Actual sdr/sensor list CLI against fixed ipmitool; supported local linear Full/Compact sensors only; no hardware contacted",
                   "reference": reference, "implementation": reference_profile.implementation(args.moon_client),
                   "summary": summary, "leaves": leaves, "executions": executions}, output, indent=2)
        output.write("\n")
    print(f"PASS: {len(executions)} executions / {len(leaves)} leaves; {summary}")


if __name__ == "__main__":
    main()
