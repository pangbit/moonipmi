#!/usr/bin/env python3
"""Compare stored self-test CLI text, exits and reads on synthetic loopback."""
import argparse
import json

from lan_alert_check import destination, expected_requests as alert_requests, projection as alert_text
from lan_cli_check import execute_cli
from lan_discovery_check import Discovery, expected_requests as discovery_requests
from management_check import selftest_projection
from mc_cli_check import Status, expected_output as mc_text
from network_status_check import STATS, stats_projection, stats_value
import reference_profile


def expected(raw, chassis):
    code, detail = raw
    return selftest_projection({"code": code, "detail": detail,
        "status": {0x55: "passed", 0x56: "not-implemented", 0x57: "corrupted", 0x58: "fatal", 0xff: "reserved"}.get(code, "device-specific"),
        "corruption_flags": detail if code == 0x57 else None}, chassis=chassis)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--moon-client", required=True)
    parser.add_argument("--output", required=True)
    reference_profile.add_arguments(parser)
    args = parser.parse_args()
    ipmitool, reference = reference_profile.resolve(args)
    executions, leaves = [], []

    def run(model, moon, command, *, options=None):
        result, trace, elapsed = execute_cli(args.moon_client if moon else ipmitool, model, command, options=options)
        targets = {(6, 4), (6, 0x2f), (6, 0x25), (6, 0x42), (12, 2), (12, 4)}
        allowed = targets | {(6, 0x3b), (6, 0x3c)}
        if not moon:
            allowed |= {(6, 1), (0x2c, 0), (0x2c, 0x3e)}
        assert all((r["netfn"], r["command"]) in allowed for r in trace["commands"])
        reads = [(r["netfn"], r["command"], r["request_data"]) for r in trace["commands"]
                 if (r["netfn"], r["command"]) in targets]
        assert reads == model.requests
        assert all(r["request_data"] == "" for r in trace["commands"] if (r["netfn"], r["command"]) in ((6, 4), (6, 0x2f), (6, 0x25)))
        assert all(r["request_data"] == bytes([model.target, 0]).hex() for r in trace["commands"] if (r["netfn"], r["command"]) == (12, 4))
        if trace["authenticated"]:
            assert trace["open_privilege"] == trace["rakp_role"] == 2
        assert b"synthetic-password" not in result.stdout + result.stderr
        index = len(executions)
        executions.append({"id": index, "client": "moonipmi" if moon else "ipmitool", "argv": result.args,
                           "stdout_hex": result.stdout.hex(), "stderr_hex": result.stderr.hex(), "exit_code": result.returncode,
                           "trace": trace, "elapsed_seconds": elapsed})
        return result, trace, index

    def record(name, status, ids, **details):
        leaves.append({"id": name, "status": status, "executions": ids, **details})
        print(status, name, flush=True)

    cases = [(0x55, 0xa5), (0x56, 0xa5), (0x58, 0xa5), (0xff, 0xa5), (0x0a, 0xbc)]
    cases += [(0x57, flags) for flags in [0, *[1 << bit for bit in range(8)], 255]]
    compact = ["-cE", "-Ilanplus", "-C17", "-LUSER+", "-Utester", "-H127.0.0.1", "-p{port}", "-N1", "-R1", "--"]

    def compare(name, raw, command, *, options=None):
        chassis = command[0] == "chassis"
        output, exit_code = expected(raw, chassis)
        models = [Status("self-test", raw), Status("self-test", raw)]
        moon, mt, mid = run(models[0], True, command, options=options)
        ref, rt, rid = run(models[1], False, command, options=options)
        assert moon.returncode == ref.returncode == exit_code
        assert moon.stdout == ref.stdout == output.encode() and moon.stderr == ref.stderr == b""
        assert mt["authenticated"] and rt["authenticated"] and mt["closed"] and rt["closed"]
        assert models[0].requests == models[1].requests == [(6, 4, "")]
        record(name, "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])

    for command in (["mc", "selftest"], ["chassis", "selftest"]):
        for code, detail in cases:
            compare(f"{'C05' if command[0] == 'chassis' else 'C08'}.cli.selftest.{code:02x}-{detail:02x}", bytes([code, detail]), command)
    compare("C09.cli.selftest.alias-csv-trailing", b"\x56\xa5", ["bmc", "selftest", "reset", "cold"], options=compact)
    compare("C05.cli.selftest.csv-trailing", b"\xff\xa5", ["chassis", "selftest", "power", "off"], options=compact)

    for mode, raw, command in [("enables", b"\xa5", ["mc", "getenables"]),
                               ("watchdog", bytes(8), ["mc", "watchdog", "get"])]:
        models = [Status(mode, raw), Status(mode, raw)]
        moon, mt, mid = run(models[0], True, command)
        ref, rt, rid = run(models[1], False, command)
        assert moon.returncode == ref.returncode == 0 and mt["closed"] and rt["closed"]
        assert moon.stdout == ref.stdout == mc_text(mode, raw) and moon.stderr == ref.stderr == b""
        assert models[0].requests == models[1].requests
        record("C08.cli.selftest.regression." + mode, "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])

    for operation, command in [("stats", ["lan", "stats", "get"]), ("alerts", ["lan", "alert", "print", "3", "0"])]:
        models = [Discovery(operation), Discovery(operation)]
        moon, mt, mid = run(models[0], True, command)
        ref, rt, rid = run(models[1], False, command)
        output = stats_projection(stats_value(STATS)) if operation == "stats" else alert_text(destination(models[0].data, 0))
        assert moon.returncode == ref.returncode == 0 and mt["closed"] and rt["closed"]
        assert moon.stdout == ref.stdout == output and moon.stderr == ref.stderr == b""
        reads = discovery_requests(models[0])[0] if operation == "stats" else alert_requests(models[0].data, 0)
        assert models[0].requests == models[1].requests == reads
        record("C04.cli.selftest.regression." + operation, "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])

    for name in ("mc", "chassis"):
        command = [name, "selftest"]
        for fault, raw, completion in [("denied", b"", 0xd4), ("extra-byte", b"\x55\x00\xaa", 0)]:
            models = [Status("self-test", raw, completion), Status("self-test", raw, completion)]
            moon, mt, mid = run(models[0], True, command)
            ref, rt, rid = run(models[1], False, command)
            assert moon.returncode == 1 and not moon.stdout and moon.stderr.startswith(b"moonipmi: ") and not mt["closed"]
            assert models[0].requests == models[1].requests == [(6, 4, "")] and rt["closed"]
            if completion:
                assert ref.returncode == 1 and not ref.stdout and ref.stderr
            else:
                output, status = expected(raw[:2], name == "chassis")
                assert ref.returncode == status and ref.stdout == output.encode() and not ref.stderr
            record(f"{'C05' if name == 'chassis' else 'C08'}.cli.selftest.{fault}", "DIFFERENCE_RETAINED", [mid, rid],
                   reason="Existing strict layout / diagnostic / local abort versus remote close policy is retained")
        for size in (0, 1):
            model = Status("self-test", b"\x55"[:size])
            moon, trace, mid = run(model, True, command)
            assert moon.returncode == 1 and not moon.stdout and moon.stderr.startswith(b"moonipmi: ")
            assert model.requests == [(6, 4, "")] and not trace["closed"]
            record(f"{'C05' if name == 'chassis' else 'C08'}.cli.selftest.short-{size}", "PASS_MOON_LOCAL_BOUNDARY_ONLY", [mid],
                   reason="No unchecked reference short-layout tail values assumed")

    for name, command in [("mc-reset", ["mc", "reset", "cold"]), ("bmc-reset", ["bmc", "reset", "warm"]),
                          ("chassis-off", ["chassis", "power", "off"]), ("chassis-identify", ["chassis", "identify"]),
                          ("case-sensitive", ["mc", "SELFTEST"])]:
        model = Status("self-test", b"\x55\x00")
        moon, trace, mid = run(model, True, command)
        assert moon.returncode == 1 and not moon.stdout and moon.stderr.startswith(b"moonipmi: ")
        assert not trace["commands"] and not trace["authenticated"] and not model.requests
        record("selftest.cli.rejected." + name, "PASS_MOON_LOCAL_BOUNDARY_ONLY", [mid])

    assert len(executions) == 89 and len(leaves) == len({row["id"] for row in leaves}) == 49
    summary = {status: sum(leaf["status"] == status for leaf in leaves) for status in sorted({leaf["status"] for leaf in leaves})}
    with open(args.output, "w") as output:
        json.dump({"scope": "Actual mc/bmc/chassis selftest stored-status text/exits/reads, plus four affected MC/LAN regressions; synthetic suite17/User+ loopback only; not full CLI/MC/chassis parity",
                   "reference": reference, "implementation": reference_profile.implementation(args.moon_client),
                   "summary": summary, "leaves": leaves, "executions": executions}, output, indent=2)
        output.write("\n")
    print(f"PASS: {len(executions)} executions / {len(leaves)} leaves; {summary}")


if __name__ == "__main__":
    main()
