#!/usr/bin/env python3
"""Compare actual mc/bmc GUID and System Info CLI behavior with fixed ipmitool."""
import argparse
from datetime import datetime, timezone
import json

from identity_check import Identity, PARAMETERS, expected_guid, guid_cases, guid_projection
from lan_cli_check import execute_cli
import reference_profile


def target_reads(execution, command):
    return [(row["netfn"], row["command"], row["request_data"], row["completion"], row["response_data"])
            for row in execution["trace"]["commands"] if (row["netfn"], row["command"]) == command]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--moon-client", required=True)
    parser.add_argument("--output", required=True)
    reference_profile.add_arguments(parser)
    args = parser.parse_args()
    ipmitool, reference = reference_profile.resolve(args)
    year = datetime.now(timezone.utc).year
    executions, leaves = [], []

    def run(model, command, *, timezone_name="UTC"):
        result, trace, elapsed = execute_cli(args.moon_client if command[0] == "moon" else ipmitool,
                                             model, list(command[1:]), timezone=timezone_name)
        target = (6, 0x37) if model.kind == "guid" else (6, 0x59)
        allowed = {target, (6, 0x3b), (6, 0x3c)}
        if command[0] != "moon":
            allowed |= {(6, 1), (0x2c, 0), (0x2c, 0x3e)}
        assert all((row["netfn"], row["command"]) in allowed for row in trace["commands"])
        assert trace["open_privilege"] == 2 and trace["rakp_role"] == 2
        execution_id = len(executions)
        executions.append({"id": execution_id, "client": "moonipmi" if command[0] == "moon" else "ipmitool",
                           "argv": result.args, "stdout_hex": result.stdout.hex(), "stderr_hex": result.stderr.hex(),
                           "exit_code": result.returncode, "trace": trace, "elapsed_seconds": elapsed})
        return result, execution_id

    def record(name, status, ids, **details):
        leaves.append({"id": "C08.identity-cli." + name, "status": status, "executions": ids, **details})
        print(status, name, flush=True)

    for name, raw, mode in guid_cases(year):
        moon, mid = run(Identity("guid", raw), ("moon", "mc", "guid", mode))
        ref, rid = run(Identity("guid", raw), ("reference", "mc", "guid", mode))
        assert moon.returncode == ref.returncode == 0
        assert moon.stdout == ref.stdout and moon.stderr == ref.stderr == b"", (name, moon.stdout, moon.stderr, ref.stdout, ref.stderr)
        expected = guid_projection(expected_guid(raw, mode, year), mode == "auto")
        assert ref.stdout == expected.encode(), (name, ref.stdout, expected)
        assert executions[mid]["trace"]["closed"] and executions[rid]["trace"]["closed"]
        record("guid." + name, "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])

    for name, mode in [("default-auto", None), ("unknown-auto", "not-a-mode"), ("rfc4122-help-token", "rfc4122")]:
        command = ["mc", "guid"] + ([mode] if mode else [])
        moon, mid = run(Identity("guid", bytes(range(16))), ("moon", *command))
        ref, rid = run(Identity("guid", bytes(range(16))), ("reference", *command))
        assert moon.returncode == ref.returncode == 0 and moon.stdout == ref.stdout and moon.stderr == ref.stderr == b""
        record("guid." + name, "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])

    for alias in ("mc", "bmc"):
        for length in (0, 15, 17):
            moon, mid = run(Identity("guid", bytes(length)), ("moon", alias, "guid", "auto"))
            ref, rid = run(Identity("guid", bytes(length)), ("reference", alias, "guid", "auto"))
            assert moon.returncode == ref.returncode == 1 and moon.stdout == ref.stdout == b""
            assert moon.stderr == ref.stderr == b"Unexpected data length received.\n"
            assert executions[mid]["trace"]["closed"] and executions[rid]["trace"]["closed"]
            record(f"guid.{alias}.length-{length}", "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])

    for completion in (0x8a, 0xc1, 0xd4):
        moon, mid = run(Identity("guid", b"", completion=completion), ("moon", "mc", "guid", "auto"))
        ref, rid = run(Identity("guid", b"", completion=completion), ("reference", "mc", "guid", "auto"))
        assert moon.returncode == ref.returncode == 1 and moon.stdout == ref.stdout == b""
        assert moon.stderr == ref.stderr
        assert executions[mid]["trace"]["closed"] and executions[rid]["trace"]["closed"]
        record(f"guid.completion-{completion:02x}", "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])

    raw = bytes.fromhex("a747c0002c2911ea9abc123456789abc")
    moon, mid = run(Identity("guid", raw), ("moon", "mc", "guid", "rfc"), timezone_name="America/New_York")
    ref, rid = run(Identity("guid", raw), ("reference", "mc", "guid", "rfc"), timezone_name="America/New_York")
    assert moon.returncode == ref.returncode == 0 and moon.stdout == ref.stdout and moon.stderr == ref.stderr == b""
    record("guid.non-utc-timezone", "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])

    def compare_sysinfo(name, data, *, parameter=2, encoding=0, completion=0, fault=None, alias="mc"):
        kwargs = {"parameter": parameter, "encoding": encoding, "completion": completion, "fault": fault}
        command = (alias, "getsysinfo", PARAMETERS[parameter])
        moon, mid = run(Identity("sysinfo", data, **kwargs), ("moon", *command))
        ref, rid = run(Identity("sysinfo", data, **kwargs), ("reference", *command))
        assert moon.returncode == ref.returncode, (name, moon.stdout, moon.stderr, ref.stdout, ref.stderr)
        assert moon.stdout == ref.stdout and moon.stderr == ref.stderr, name
        assert target_reads(executions[mid], (6, 0x59)) == target_reads(executions[rid], (6, 0x59)), name
        assert executions[mid]["trace"]["closed"] and executions[rid]["trace"]["closed"]
        record("getsysinfo." + name, "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])

    for parameter in PARAMETERS:
        compare_sysinfo("parameter-" + str(parameter), b"synthetic-system-value", parameter=parameter)
    for length in (0, 1, 14, 15, 30, 31, 62, 63, 127):
        compare_sysinfo("length-" + str(length), bytes(65 + i % 26 for i in range(length)))
    compare_sysinfo("encoding-upper-bits", b"synthetic", encoding=0xf0)
    compare_sysinfo("embedded-nul", b"abc\0def")
    compare_sysinfo("nonzero-padding", b"abc", fault="padding")
    compare_sysinfo("encoding-1", b"synthetic", encoding=1)
    compare_sysinfo("encoding-2-url", b"synthetic", parameter=0xde, encoding=2)
    compare_sysinfo("non-ascii", b"\xff\x80")

    data128 = bytes(65 + i % 26 for i in range(128))
    moon, mid = run(Identity("sysinfo", data128), ("moon", "mc", "getsysinfo", "system_name"))
    ref, rid = run(Identity("sysinfo", data128), ("reference", "mc", "getsysinfo", "system_name"))
    assert moon.returncode == ref.returncode == 0 and moon.stderr == ref.stderr == b""
    assert moon.stdout == data128 + b"\n"
    assert ref.stdout in (data128 + b"\n", data128[:14] + b"\n")
    assert len(target_reads(executions[mid], (6, 0x59))) == 9
    assert len(target_reads(executions[rid], (6, 0x59))) in (1, 9)
    status = "PASS_STDOUT_STDERR_EXIT_AND_READS" if moon.stdout == ref.stdout else "DIFFERENCE_REFERENCE_CHAR_LENGTH"
    record("getsysinfo.length-128", status, [mid, rid], reference_read_count=len(target_reads(executions[rid], (6, 0x59))))

    data255 = b"X" * 255
    model = Identity("sysinfo", data255)
    moon, mid = run(model, ("moon", "mc", "getsysinfo", "system_name"))
    assert moon.returncode == 0 and moon.stdout == data255 + b"\n" and moon.stderr == b""
    assert model.reads == 17 and executions[mid]["trace"]["closed"]
    record("getsysinfo.maximum-255-safe", "PASS_SAFE_LOCAL_BOUNDARY", [mid],
           reason="reference fixed 256-byte output buffer is not overflowed for comparison")

    for completion in (0x80, 0x8a, 0xc1, 0xd4):
        compare_sysinfo(f"completion-{completion:02x}", b"", completion=completion)
    for fault in ("selector", "revision", "short", "extra", "second-error"):
        compare_sysinfo(fault, b"X" * 31, fault=fault)

    for name, alias in (("help", "mc"), ("help", "bmc"), ("invalid", "mc"), (None, "mc")):
        model = Identity("sysinfo", b"")
        command = [alias, "getsysinfo"] + ([name] if name is not None else [])
        moon, mid = run(model, ("moon", *command))
        ref, rid = run(Identity("sysinfo", b""), ("reference", *command))
        assert moon.returncode == ref.returncode and moon.stdout == ref.stdout and moon.stderr == ref.stderr, (name, moon.returncode, moon.stdout, moon.stderr, ref.returncode, ref.stdout, ref.stderr)
        assert executions[mid]["trace"]["closed"] and executions[rid]["trace"]["closed"]
        record("getsysinfo." + alias + "." + (name or "missing"), "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])

    assert datetime.now(timezone.utc).year == year, "UTC year changed; repeat to freeze inputs"
    assert len({leaf["id"] for leaf in leaves}) == len(leaves)
    summary = {status: sum(leaf["status"] == status for leaf in leaves) for status in sorted({leaf["status"] for leaf in leaves})}
    with open(args.output, "w") as output:
        json.dump({"scope": "Actual mc/bmc identity CLI against fixed ipmitool on synthetic loopback; no hardware contacted",
                   "reference": reference, "implementation": reference_profile.implementation(args.moon_client),
                   "guid_detection_utc_year": year, "summary": summary, "leaves": leaves, "executions": executions}, output, indent=2)
        output.write("\n")
    print(f"PASS: {len(executions)} executions / {len(leaves)} leaves; {summary}")


if __name__ == "__main__":
    main()
