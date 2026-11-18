#!/usr/bin/env python3
"""Compare the real lan print CLI with fixed ipmitool on synthetic localhost peers."""
import argparse
import json

from lan_cli_check import execute_cli
from lan_discovery_check import Discovery, expected_requests
from lan_ipv4_check import DATA, PRINT_ORDER, LanIpv4, requests
import reference_profile


COMPACT = ["-cE", "-Ilanplus", "-C17", "-LUSER+", "-Utester", "-H127.0.0.1", "-p{port}", "-N1", "-R1"]


def expected_print_requests(model):
    result = requests(model.channel, [])[:2]
    for parameter in PRINT_ORDER:
        result.append((12, 2, bytes([model.channel, parameter, 0, 0]).hex()))
        _, code = model.response(parameter)
        if code and parameter not in (20, 21):
            break
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--moon-client", required=True)
    parser.add_argument("--output", required=True)
    reference_profile.add_arguments(parser)
    args = parser.parse_args()
    ipmitool, reference = reference_profile.resolve(args)
    executions, leaves = [], []

    def run(model, moon, command, *, options=None):
        result, trace, elapsed = execute_cli(args.moon_client if moon else ipmitool,
                                             model, command, options=options)
        allowed = {(6, 0x3b), (6, 0x3c), (6, 0x42), (12, 2)}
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
        leaves.append({"id": "C04.lan-print-cli." + name, "status": status, "executions": ids, **details})
        print(status, name, flush=True)

    def compare(name, factory, command, *, expected=expected_print_requests, options=None, code=0):
        models = [factory(), factory()]
        moon, mid = run(models[0], True, command, options=options)
        ref, rid = run(models[1], False, command, options=options)
        assert moon.returncode == ref.returncode == code, (name, moon.stdout, moon.stderr, ref.stdout, ref.stderr)
        assert moon.stdout == ref.stdout, name
        assert moon.stderr == ref.stderr, name
        assert models[0].requests == models[1].requests == expected(models[0]), name
        assert executions[mid]["trace"]["closed"] and executions[rid]["trace"]["closed"], name
        record(name, "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])

    compare("explicit", LanIpv4, ["lan", "print", "14"])
    compare("printconf-alias", LanIpv4, ["lan", "printconf", "14"])
    compare("csv-ignored", LanIpv4, ["lan", "print", "14"], options=COMPACT)
    compare("reserved-lan-channel", lambda: LanIpv4(channel=13), ["lan", "print", "13"])

    def automatic():
        return Discovery("configuration", target=3)

    compare("automatic-discovery", automatic, ["lan", "print"],
            expected=lambda model: expected_requests(model)[0])

    snmp = b"A\xff\x80\x00hidden".ljust(18, b"\x00")
    compare("snmp-c-string-bytes", lambda: LanIpv4(responses={16: (b"\x11" + snmp, 0)}),
            ["lan", "print", "14"])

    for parameter, code in [(20, 0x80), (21, 0xcc), (20, 0xd4)]:
        compare(f"optional-vlan-{parameter}-{code:02x}",
                lambda p=parameter, c=code: LanIpv4(responses={p: (b"", c)}),
                ["lan", "print", "14"])

    for parameter, code in [(0, 0x80), (16, 0xc9), (22, 0xcc)]:
        compare(f"fatal-{parameter}-{code:02x}",
                lambda p=parameter, c=code: LanIpv4(responses={p: (b"", c)}),
                ["lan", "print", "14"], code=1)

    for parameter in (0, 16, 22, 24, 26):
        compare(f"fatal-{parameter}-d4",
                lambda p=parameter: LanIpv4(responses={p: (b"", 0xd4)}),
                ["lan", "print", "14"], code=1)

    for parameter, size in [(23, 18), (24, 10), (26, 7)]:
        compare(f"layout-{parameter}-{size}",
                lambda p=parameter, s=size: LanIpv4(responses={p: (b"\x11" + bytes(s), 0)}),
                ["lan", "print", "14"])

    model = LanIpv4(responses={3: (b"\x11", 0)})
    result, mid = run(model, True, ["lan", "print", "14"])
    assert result.returncode == 1 and b"returned only 0 data bytes" in result.stderr
    assert model.requests == requests(14, PRINT_ORDER[:PRINT_ORDER.index(3) + 1])
    record("short-required-field-safe-error", "PASS_SAFE_LOCAL_BOUNDARY", [mid])

    model = LanIpv4(responses={22: (b"\x11\x04", 0), 23: (b"\x11\x00\x01", 0)})
    result, mid = run(model, True, ["lan", "print", "14"])
    assert result.returncode == 1 and b"shorter than the advertised count" in result.stderr
    assert model.requests == requests(14, PRINT_ORDER[:PRINT_ORDER.index(23) + 1])
    record("short-counted-ciphers-safe-error", "PASS_SAFE_LOCAL_BOUNDARY", [mid])

    assert len({leaf["id"] for leaf in leaves}) == len(leaves)
    summary = {status: sum(leaf["status"] == status for leaf in leaves) for status in sorted({leaf["status"] for leaf in leaves})}
    with open(args.output, "w") as output:
        json.dump({"scope": "Actual moonipmi/ipmitool lan print CLI, synthetic suite17/User+ loopback only; unsafe short-response reads are safe local boundaries",
                   "reference": reference, "implementation": reference_profile.implementation(args.moon_client),
                   "summary": summary, "leaves": leaves, "executions": executions}, output, indent=2)
        output.write("\n")
    print(f"PASS: {len(executions)} executions / {len(leaves)} leaves; {summary}")


if __name__ == "__main__":
    main()
