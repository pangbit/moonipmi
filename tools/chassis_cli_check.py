#!/usr/bin/env python3
"""Compare actual chassis/power status CLI text, exits and reads on loopback."""
import argparse
import json

from lan_alert_check import destination, expected_requests as alert_requests, projection as alert_text
from lan_cli_check import execute_cli
from lan_discovery_check import Discovery, expected_requests as discovery_requests
from management_check import selftest_projection
from mc_cli_check import Status
from network_status_check import STATS, stats_projection, stats_value
import reference_profile


class Chassis:
    def __init__(self, raw, completion=0):
        self.raw, self.completion = raw, completion
        self.requests = []

    def command(self, netfn, command, request):
        if (netfn, command) == (0, 1):
            assert request == b""
            self.requests.append((netfn, command, ""))
            return self.raw, self.completion
        return None


class Policies:
    def __init__(self, raw, completion=0):
        self.raw, self.completion = raw, completion
        self.requests = []

    def command(self, netfn, command, request):
        if (netfn, command) == (0, 6):
            assert request == b"\x03", "only NO_CHANGE may be sent"
            self.requests.append((netfn, command, request.hex()))
            return self.raw, self.completion
        return None


class Restart:
    def __init__(self, raw, completion=0):
        self.raw, self.completion = raw, completion
        self.requests = []

    def command(self, netfn, command, request):
        if (netfn, command) == (0, 7):
            assert request == b""
            self.requests.append((netfn, command, ""))
            return self.raw, self.completion
        return None


def restart_expected(raw):
    labels = ["unknown", "chassis power control command", "reset via pushbutton", "power-up via pushbutton",
              "watchdog expired", "OEM", "power-up due to always-restore power policy",
              "power-up due to restore-previous power policy", "reset via PEF", "power-cycle via PEF",
              "soft reset", "power-up via RTC wakeup"]
    cause = raw[0] & 15
    return ("System restart cause: " + (labels[cause] if cause < len(labels) else f"Unknown (0x{cause:02X})") + "\n").encode()


def check_restart_cause(run, record):
    command = ["chassis", "restart_cause"]
    compact = ["-cE", "-Ilanplus", "-C17", "-LUSER+", "-Utester", "-H127.0.0.1", "-p{port}", "-N1", "-R1", "--"]
    cases = [(f"cause-{cause:02x}", bytes([cause, cause * 17]), command, None) for cause in range(16)]
    cases += [("masked-known", b"\xf4\xfe", command, None), ("masked-oem", b"\xf5\xff", command, None),
              ("masked-reserved", b"\xfc\x80", command, None),
              ("csv-trailing", b"\xfb\xf0", command + ["power", "reset", "not-a-channel"], compact)]
    for name, raw, argv, options in cases:
        models = [Restart(raw), Restart(raw)]
        moon, mt, mid = run(models[0], True, argv, options=options)
        ref, rt, rid = run(models[1], False, argv, options=options)
        assert moon.returncode == ref.returncode == 0 and moon.stdout == ref.stdout == restart_expected(raw)
        assert moon.stderr == ref.stderr == b"" and mt["closed"] and rt["closed"]
        assert mt["authenticated"] and rt["authenticated"]
        assert models[0].requests == models[1].requests == [(0, 7, "")]
        record("C05.cli.restart-cause." + name, "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])

    raw = b"\x6b\x06\x09\x5a"
    models = [Chassis(raw), Chassis(raw)]
    moon, mt, mid = run(models[0], True, ["chassis", "status"])
    ref, rt, rid = run(models[1], False, ["chassis", "status"])
    assert moon.returncode == ref.returncode == 0 and moon.stdout == ref.stdout == expected(raw)
    assert moon.stderr == ref.stderr == b"" and mt["closed"] and rt["closed"]
    assert models[0].requests == models[1].requests == [(0, 1, "")]
    record("C05.cli.restart-regression.status", "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])

    models = [Policies(b"\x05"), Policies(b"\x05")]
    moon, mt, mid = run(models[0], True, ["chassis", "policy", "list"])
    ref, rt, rid = run(models[1], False, ["chassis", "policy", "list"])
    assert moon.returncode == ref.returncode == 0 and moon.stdout == ref.stdout == policy_expected(b"\x05")
    assert moon.stderr == ref.stderr == b"" and mt["closed"] and rt["closed"]
    assert models[0].requests == models[1].requests == [(0, 6, "03")]
    record("C05.cli.restart-regression.policy-list", "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid],
           reason="User-level mock regression only; specification lists Operator and real-device permission remains unverified")

    models = [Status("self-test", b"\x57\xa5"), Status("self-test", b"\x57\xa5")]
    moon, mt, mid = run(models[0], True, ["mc", "selftest"])
    ref, rt, rid = run(models[1], False, ["mc", "selftest"])
    text, code = selftest_projection({"code": 0x57, "detail": 0xa5, "status": "corrupted", "corruption_flags": 0xa5})
    assert moon.returncode == ref.returncode == code == 1 and mt["closed"] and rt["closed"]
    assert moon.stdout == ref.stdout == text.encode() and moon.stderr == ref.stderr == b""
    assert models[0].requests == models[1].requests == [(6, 4, "")]
    record("C08.cli.restart-regression.selftest", "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])

    models = [Discovery("stats"), Discovery("stats")]
    moon, mt, mid = run(models[0], True, ["lan", "stats", "get"])
    ref, rt, rid = run(models[1], False, ["lan", "stats", "get"])
    assert moon.returncode == ref.returncode == 0 and mt["closed"] and rt["closed"]
    assert moon.stdout == ref.stdout == stats_projection(stats_value(STATS)) and moon.stderr == ref.stderr == b""
    assert models[0].requests == models[1].requests == discovery_requests(models[0])[0]
    record("C04.cli.restart-regression.stats", "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])

    for name, raw, completion in [("unsupported", b"", 0xc1), ("denied", b"", 0xd4),
                                  ("extra-byte", b"\xfc\xff\xaa", 0), ("one-byte", b"\x04", 0)]:
        models = [Restart(raw, completion), Restart(raw, completion)]
        moon, mt, mid = run(models[0], True, command)
        ref, rt, rid = run(models[1], False, command)
        assert moon.returncode == 1 and not moon.stdout and moon.stderr.startswith(b"moonipmi: ") and not mt["closed"]
        assert models[0].requests == models[1].requests == [(0, 7, "")] and rt["closed"]
        if completion:
            assert ref.returncode == 1 and not ref.stdout and ref.stderr
        else:
            assert ref.returncode == 0 and ref.stdout == restart_expected(raw) and not ref.stderr
        record("C05.cli.restart-cause." + name, "DIFFERENCE_RETAINED", [mid, rid],
               reason="Existing strict two-byte decoder / diagnostics / local abort versus reference byte-zero read and remote close")

    model = Restart(b"")
    moon, trace, mid = run(model, True, command)
    assert moon.returncode == 1 and not moon.stdout and moon.stderr.startswith(b"moonipmi: ") and not trace["closed"]
    assert model.requests == [(0, 7, "")]
    record("C05.cli.restart-cause.empty-response", "PASS_MOON_LOCAL_BOUNDARY_ONLY", [mid],
           reason="Required fields missing; no unchecked reference read assumed")
    for name, argv in [("case-sensitive", ["chassis", "RESTART_CAUSE"]), ("no-root-alias", ["restart_cause"]),
                       ("no-mc-alias", ["mc", "restart_cause"]), ("restart-control", ["chassis", "restart"]),
                       ("power-reset", ["chassis", "power", "reset"])]:
        model = Restart(b"\x04\x00")
        moon, trace, mid = run(model, True, argv)
        assert moon.returncode == 1 and not moon.stdout and moon.stderr.startswith(b"moonipmi: ")
        assert not trace["commands"] and not trace["authenticated"] and not model.requests
        record("C05.cli.restart-cause.rejected." + name, "PASS_MOON_LOCAL_BOUNDARY_ONLY", [mid])


def policy_expected(raw):
    text = "Supported chassis power policy:  "
    for mask, name in [(1, "always-off "), (4, "always-on "), (2, "previous")]:
        if raw[0] & mask:
            text += name
    return (text + "\n").encode()


def check_policy_list(run, record):
    command = ["chassis", "policy", "list"]
    compact = ["-cE", "-Ilanplus", "-C17", "-LUSER+", "-Utester", "-H127.0.0.1", "-p{port}", "-N1", "-R1", "--"]
    cases = [(f"mask-{mask}", bytes([mask]), command, None) for mask in range(8)]
    cases += [("reserved-only", b"\xf8", command, None), ("all-bits", b"\xff", command, None),
              ("extra-bytes", b"\x85\xaa\xbb", command, None),
              ("csv-trailing", b"\x05", command + ["always-on", "not-a-channel"], compact)]
    for name, raw, argv, options in cases:
        models = [Policies(raw), Policies(raw)]
        moon, mt, mid = run(models[0], True, argv, options=options)
        ref, rt, rid = run(models[1], False, argv, options=options)
        assert moon.returncode == ref.returncode == 0 and moon.stdout == ref.stdout == policy_expected(raw)
        assert moon.stderr == ref.stderr == b"" and mt["closed"] and rt["closed"]
        assert mt["authenticated"] and rt["authenticated"]
        assert models[0].requests == models[1].requests == [(0, 6, "03")]
        record("C05.cli.policy-list." + name, "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])

    for power_only, argv, raw in [(False, ["chassis", "status"], b"\x6b\x06\x09\x5a"),
                                 (True, ["power", "status"], b"\x00\xff\xff")]:
        models = [Chassis(raw), Chassis(raw)]
        moon, mt, mid = run(models[0], True, argv)
        ref, rt, rid = run(models[1], False, argv)
        assert moon.returncode == ref.returncode == 0 and moon.stdout == ref.stdout == expected(raw, power_only)
        assert moon.stderr == ref.stderr == b"" and mt["closed"] and rt["closed"]
        assert models[0].requests == models[1].requests == [(0, 1, "")]
        record("C05.cli.policy-regression." + ("power" if power_only else "status"), "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])

    models = [Status("self-test", b"\x57\xa5"), Status("self-test", b"\x57\xa5")]
    moon, mt, mid = run(models[0], True, ["mc", "selftest"])
    ref, rt, rid = run(models[1], False, ["mc", "selftest"])
    text, code = selftest_projection({"code": 0x57, "detail": 0xa5, "status": "corrupted", "corruption_flags": 0xa5})
    assert moon.returncode == ref.returncode == code == 1 and mt["closed"] and rt["closed"]
    assert moon.stdout == ref.stdout == text.encode() and moon.stderr == ref.stderr == b""
    assert models[0].requests == models[1].requests == [(6, 4, "")]
    record("C08.cli.policy-regression.selftest", "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])

    models = [Discovery("stats"), Discovery("stats")]
    moon, mt, mid = run(models[0], True, ["lan", "stats", "get"])
    ref, rt, rid = run(models[1], False, ["lan", "stats", "get"])
    assert moon.returncode == ref.returncode == 0 and mt["closed"] and rt["closed"]
    assert moon.stdout == ref.stdout == stats_projection(stats_value(STATS)) and moon.stderr == ref.stderr == b""
    assert models[0].requests == models[1].requests == discovery_requests(models[0])[0]
    record("C04.cli.policy-regression.stats", "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])

    for completion in (0xc1, 0xd4):
        models = [Policies(b"", completion), Policies(b"", completion)]
        moon, mt, mid = run(models[0], True, command)
        ref, rt, rid = run(models[1], False, command)
        assert moon.returncode == ref.returncode == 1 and moon.stdout == ref.stdout == b""
        assert moon.stderr.startswith(b"moonipmi: ") and ref.stderr and not mt["closed"] and rt["closed"]
        assert models[0].requests == models[1].requests == [(0, 6, "03")]
        record(f"C05.cli.policy-list.completion-{completion:02x}", "DIFFERENCE_RETAINED", [mid, rid],
               reason="Existing diagnostic / local abort versus reference remote close; no error-policy change")

    model = Policies(b"")
    moon, trace, mid = run(model, True, command)
    assert moon.returncode == 1 and not moon.stdout and moon.stderr.startswith(b"moonipmi: ") and not trace["closed"]
    assert model.requests == [(0, 6, "03")]
    record("C05.cli.policy-list.empty-response", "PASS_MOON_LOCAL_BOUNDARY_ONLY", [mid],
           reason="Required support byte missing; no unchecked reference read assumed")
    for name, argv in [("always-on", ["chassis", "policy", "always-on"]),
                       ("always-off", ["chassis", "policy", "always-off"]),
                       ("previous", ["chassis", "policy", "previous"]),
                       ("missing-state", ["chassis", "policy"]),
                       ("case-sensitive", ["chassis", "policy", "LIST"]),
                       ("boot-set", ["chassis", "bootparam", "set", "bootflag", "force_pxe"]),
                       ("power-reset", ["chassis", "power", "reset"])]:
        model = Policies(b"\x07")
        moon, trace, mid = run(model, True, argv)
        assert moon.returncode == 1 and not moon.stdout and moon.stderr.startswith(b"moonipmi: ")
        assert not trace["commands"] and not trace["authenticated"] and not model.requests
        record("C05.cli.policy-list.rejected." + name, "PASS_MOON_LOCAL_BOUNDARY_ONLY", [mid])


def expected(raw, power_only=False):
    if power_only:
        return f"Chassis Power is {'on' if raw[0] & 1 else 'off'}\n".encode()
    flags, events, misc = raw[:3]
    values = [("System Power", "on" if flags & 1 else "off"),
              ("Power Overload", str(bool(flags & 2)).lower()),
              ("Power Interlock", "active" if flags & 4 else "inactive"),
              ("Main Power Fault", str(bool(flags & 8)).lower()),
              ("Power Control Fault", str(bool(flags & 16)).lower()),
              ("Power Restore Policy", ["always-off", "previous", "always-on", "unknown"][(flags >> 5) & 3])]
    text = "".join(f"{name:<21}: {value}\n" for name, value in values)
    text += "Last Power Event     : " + "".join(label for bit, label in enumerate(
        ["ac-failed ", "overload ", "interlock ", "fault ", "command"]) if events & (1 << bit)) + "\n"
    for bit, name in enumerate(["Chassis Intrusion", "Front-Panel Lockout", "Drive Fault", "Cooling/Fan Fault"]):
        value = ("active" if misc & (1 << bit) else "inactive") if bit < 2 else str(bool(misc & (1 << bit))).lower()
        text += f"{name:<21}: {value}\n"
    if len(raw) > 3:
        buttons = raw[3]
        if buttons == 0:
            text += "Front Panel Control  : none\n"
        else:
            for bit, name in [(7, "Sleep"), (6, "Diag"), (5, "Reset"), (4, "Power")]:
                text += f"{name + ' Button Disable':<21}: {'allowed' if buttons & (1 << bit) else 'not allowed'}\n"
            for bit, name in [(3, "Sleep"), (2, "Diag"), (1, "Reset"), (0, "Power")]:
                text += f"{name + ' Button Disabled':<21}: {str(bool(buttons & (1 << bit))).lower()}\n"
    return text.encode()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--moon-client", required=True)
    parser.add_argument("--output", required=True)
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--policy-list", action="store_true", help="only the policy-list increment and four affected regressions")
    group.add_argument("--restart-cause", action="store_true", help="only the restart-cause increment and four affected regressions")
    reference_profile.add_arguments(parser)
    args = parser.parse_args()
    ipmitool, reference = reference_profile.resolve(args)
    executions, leaves = [], []

    def run(model, moon, command, *, options=None):
        result, trace, elapsed = execute_cli(args.moon_client if moon else ipmitool, model, command, options=options)
        targets = {(0, 1), (6, 4), (6, 0x42), (12, 2), (12, 4)}
        if args.policy_list or args.restart_cause:
            targets.add((0, 6))
        if args.restart_cause:
            targets.add((0, 7))
        allowed = targets | {(6, 0x3b), (6, 0x3c)}
        if not moon:
            allowed |= {(6, 1), (0x2c, 0), (0x2c, 0x3e)}
        assert all((r["netfn"], r["command"]) in allowed for r in trace["commands"])
        reads = [(r["netfn"], r["command"], r["request_data"]) for r in trace["commands"]
                 if (r["netfn"], r["command"]) in targets]
        assert reads == model.requests
        assert all(r["request_data"] == "" for r in trace["commands"] if (r["netfn"], r["command"]) in ((0, 1), (0, 7), (6, 4)))
        assert all(r["request_data"] == "03" for r in trace["commands"] if (r["netfn"], r["command"]) == (0, 6))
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

    def finish(scope, count, leaf_count):
        assert len(executions) == count and len(leaves) == len({row["id"] for row in leaves}) == leaf_count
        summary = {status: sum(row["status"] == status for row in leaves) for status in sorted({row["status"] for row in leaves})}
        with open(args.output, "w") as output:
            json.dump({"scope": scope, "reference": reference, "implementation": reference_profile.implementation(args.moon_client),
                       "summary": summary, "leaves": leaves, "executions": executions}, output, indent=2)
            output.write("\n")
        print(f"PASS: {len(executions)} executions / {len(leaves)} leaves; {summary}")

    if args.policy_list:
        check_policy_list(run, record)
        finish("Actual chassis policy list complete normal text/exits/NO_CHANGE request plus four affected regressions; synthetic suite17/User+ localhost only; not complete chassis/power/CLI parity", 44, 26)
        return

    if args.restart_cause:
        check_restart_cause(run, record)
        finish("Actual chassis restart_cause full normal text/exits/read plus four affected regressions; synthetic suite17/User+ localhost only; not complete chassis/power/CLI parity or Operator permission evidence", 62, 34)
        return

    compact = ["-cE", "-Ilanplus", "-C17", "-LUSER+", "-Utester", "-H127.0.0.1", "-p{port}", "-N1", "-R1", "--"]
    normal = [("empty-three", bytes(3)), ("empty-four", bytes(4)), ("all-bits", bytes([255]) * 4),
              ("policy-previous", b"\x20\x00\x00"), ("policy-always-on", b"\x40\x00\x00")]
    normal += [(f"flags-events-{bit}", bytes([1 << bit, 1 << bit, [1, 2, 4, 8, 15][bit]])) for bit in range(5)]
    normal += [("reserved-bits", b"\x80\xe0\xf0")]
    normal += [(f"button-{bit}", bytes([1, 0, 0, 1 << bit])) for bit in range(8)]
    cases = [("C05.cli.status." + name, raw, ["chassis", "status"], None, False) for name, raw in normal]
    cases += [("C05.cli.status.csv-trailing", b"\x3f\x03\x05\xa5", ["chassis", "status", "power", "off"], compact, False),
              ("C05.cli.power.status.on", b"\x01\x00\x00", ["chassis", "power", "status"], None, True),
              ("C05.cli.power.status.off-csv-trailing", b"\xfe\xff\xff\x00", ["chassis", "power", "status", "reset"], compact, True),
              ("C06.cli.status.on-csv-trailing", bytes([255]) * 4, ["power", "status", "off"], compact, True),
              ("C06.cli.status.off", b"\x00\xff\xff", ["power", "status"], None, True)]
    for name, raw, command, options, power_only in cases:
        models = [Chassis(raw), Chassis(raw)]
        moon, mt, mid = run(models[0], True, command, options=options)
        ref, rt, rid = run(models[1], False, command, options=options)
        assert moon.returncode == ref.returncode == 0 and moon.stdout == ref.stdout == expected(raw, power_only)
        assert moon.stderr == ref.stderr == b"" and mt["closed"] and rt["closed"]
        assert mt["authenticated"] and rt["authenticated"] and models[0].requests == models[1].requests == [(0, 1, "")]
        record(name, "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])

    models = [Status("self-test", b"\x57\xa5"), Status("self-test", b"\x57\xa5")]
    moon, mt, mid = run(models[0], True, ["mc", "selftest"])
    ref, rt, rid = run(models[1], False, ["mc", "selftest"])
    text, code = selftest_projection({"code": 0x57, "detail": 0xa5, "status": "corrupted", "corruption_flags": 0xa5})
    assert moon.returncode == ref.returncode == code == 1 and mt["closed"] and rt["closed"]
    assert moon.stdout == ref.stdout == text.encode() and moon.stderr == ref.stderr == b""
    record("C08.cli.chassis-regression.selftest", "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])
    for operation, command in [("stats", ["lan", "stats", "get"]), ("alerts", ["lan", "alert", "print", "3", "0"])]:
        models = [Discovery(operation), Discovery(operation)]
        moon, mt, mid = run(models[0], True, command)
        ref, rt, rid = run(models[1], False, command)
        text = stats_projection(stats_value(STATS)) if operation == "stats" else alert_text(destination(models[0].data, 0))
        reads = discovery_requests(models[0])[0] if operation == "stats" else alert_requests(models[0].data, 0)
        assert moon.returncode == ref.returncode == 0 and mt["closed"] and rt["closed"]
        assert moon.stdout == ref.stdout == text and moon.stderr == ref.stderr == b""
        assert models[0].requests == models[1].requests == reads
        record("C04.cli.chassis-regression." + operation, "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])

    for name, command, power_only in [("status", ["chassis", "status"], False), ("power", ["chassis", "power", "status"], True)]:
        for fault, raw, completion in [("denied", b"", 0xd4), ("extra-byte", b"\x01\x00\x00\x00\xaa", 0)] + (
                [("prefix-one", b"\x01", 0), ("prefix-two", b"\x00\xff", 0)] if power_only else []):
            models = [Chassis(raw, completion), Chassis(raw, completion)]
            moon, mt, mid = run(models[0], True, command)
            ref, rt, rid = run(models[1], False, command)
            assert moon.returncode == 1 and not moon.stdout and moon.stderr.startswith(b"moonipmi: ") and not mt["closed"]
            assert models[0].requests == models[1].requests == [(0, 1, "")] and rt["closed"]
            if completion:
                assert ref.returncode == 1 and not ref.stdout and ref.stderr
            else:
                assert ref.returncode == 0 and ref.stdout == expected(raw, power_only) and not ref.stderr
            record(f"C05.cli.{name}.{fault}", "DIFFERENCE_RETAINED", [mid, rid],
                   reason="Existing complete 3/4-byte decoder / diagnostic / local abort versus reference prefix/extra acceptance and remote close")
        for size in ([0] if power_only else [0, 1, 2]):
            model = Chassis(b"\x01\x00"[:size])
            moon, trace, mid = run(model, True, command)
            assert moon.returncode == 1 and not moon.stdout and moon.stderr.startswith(b"moonipmi: ")
            assert model.requests == [(0, 1, "")] and not trace["closed"]
            record(f"C05.cli.{name}.short-{size}", "PASS_MOON_LOCAL_BOUNDARY_ONLY", [mid], reason="No unchecked reference tail reads assumed")

    for name, command in [("chassis-power-on", ["chassis", "power", "on"]), ("power-off", ["power", "off"]),
                          ("power-reset", ["power", "reset"]), ("identify", ["chassis", "identify"]),
                          ("bootdev", ["chassis", "bootdev", "pxe"]), ("case-sensitive", ["chassis", "STATUS"])]:
        model = Chassis(bytes(3))
        moon, trace, mid = run(model, True, command)
        assert moon.returncode == 1 and not moon.stdout and moon.stderr.startswith(b"moonipmi: ")
        assert not trace["commands"] and not trace["authenticated"] and not model.requests
        record("chassis.cli.rejected." + name, "PASS_MOON_LOCAL_BOUNDARY_ONLY", [mid])

    finish("Actual chassis status/chassis power status/power status full normal text/exits/reads plus three MC/LAN regressions; synthetic suite17/User+ localhost only; not complete chassis/power/CLI parity", 76, 43)


if __name__ == "__main__":
    main()
