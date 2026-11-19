#!/usr/bin/env python3
"""Compare the real read-only LAN statistics CLI with ipmitool on localhost."""
import argparse
import json
import os
import socket
import subprocess
import threading
import time

from lan_discovery_check import Discovery, expected_requests
from network_status_check import STATS, channel_info, stats_projection, stats_value
import reference_profile
import shared_bmc


def execute_cli(executable, model, command, *, options=None, password="primary", timezone="UTC", iana_file=None, inherit_user_home=False, max_exchanges=96):
    """Run the actual CLI against one isolated synthetic loopback BMC."""
    trace = {"authenticated": False, "closed": False, "commands": []}
    stop, errors = threading.Event(), []
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as server:
        server.bind(("127.0.0.1", 0))
        server.settimeout(0.1)

        def worker():
            try:
                shared_bmc.serve(server, stop, trace, command_handler=model.command, max_exchanges=max_exchanges)
            except shared_bmc.Stopped:
                pass
            except Exception as error:
                errors.append(type(error).__name__)

        thread = threading.Thread(target=worker, daemon=True)
        thread.start()
        defaults = ["-I", "lanplus", "-C", "17", "-L", "USER+", "-U", "tester", "-E",
                    "-H", "127.0.0.1", "-p", "{port}", "-N", "1", "-R", "1"]
        options = defaults if options is None else options
        argv = [executable] + [v.replace("{port}", str(server.getsockname()[1])) for v in options] + command
        environment = reference_profile.environment()
        environment["TZ"] = timezone
        if inherit_user_home:
            # Preserve the real caller's value; fixtures live inside the project.
            environment["HOME"] = os.environ["HOME"]
        if iana_file is not None:
            environment["IPMI_IANA_FILE"] = str(iana_file)
        if password in ("primary", "precedence"):
            environment["IPMITOOL_PASSWORD"] = "synthetic-password"
        if password in ("fallback", "precedence"):
            environment["IPMI_PASSWORD"] = "synthetic-password" if password == "fallback" else "deliberately-not-the-password"
        if password == "empty-primary":
            environment.update(IPMITOOL_PASSWORD="", IPMI_PASSWORD="synthetic-password")
        started = time.monotonic()
        try:
            result = subprocess.run(argv, capture_output=True, stdin=subprocess.DEVNULL, env=environment, timeout=15)
        finally:
            stop.set()
            thread.join(timeout=2)
        elapsed = time.monotonic() - started
        assert not thread.is_alive() and not errors, errors
    return result, trace, elapsed


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--moon-client", required=True)
    parser.add_argument("--output", required=True)
    reference_profile.add_arguments(parser)
    args = parser.parse_args()
    ipmitool, reference = reference_profile.resolve(args)
    executions, leaves = [], []

    def run(model, moon, command, *, options=None, password="primary"):
        result, trace, elapsed = execute_cli(args.moon_client if moon else ipmitool, model, command,
                                           options=options, password=password)
        allowed = {(6, 0x3b), (6, 0x3c), (6, 0x42), (12, 4)}
        if not moon:
            allowed |= {(6, 1), (0x2c, 0), (0x2c, 0x3e)}
        assert all((r["netfn"], r["command"]) in allowed for r in trace["commands"])
        assert all(r["request_data"] == bytes([model.target, 0]).hex() for r in trace["commands"] if (r["netfn"], r["command"]) == (12, 4))
        reads = [(r["netfn"], r["command"], r["request_data"]) for r in trace["commands"]
                 if (r["netfn"], r["command"]) in ((6, 0x42), (12, 4))]
        assert reads == model.requests
        index = len(executions)
        executions.append({"id": index, "client": "moonipmi" if moon else "ipmitool", "argv": result.args,
                           "environment_case": password, "stdout_hex": result.stdout.hex(), "stderr_hex": result.stderr.hex(),
                           "exit_code": result.returncode, "trace": trace, "elapsed_seconds": elapsed})
        return result, index

    def record(name, status, ids, **details):
        leaves.append({"id": "C04.cli.statistics." + name, "status": status, "executions": ids, **details})
        print(status, name, flush=True)

    compact = ["-cE", "-Ilanplus", "-C0x11", "-LUSER+", "-Utester", "-H127.0.0.1", "-p{port}", "-N1", "-R1", "--"]
    cases = [("automatic", [], 3, STATS, None, "primary"),
             ("explicit-first", ["1"], 1, STATS, None, "primary"),
             ("explicit-last-hex", ["0x0e"], 14, STATS, None, "primary"),
             ("explicit-octal", ["014"], 12, STATS, None, "primary"),
             ("zero-counters", ["3"], 3, bytes(18), None, "primary"),
             ("max-counters", ["3"], 3, bytes([255]) * 18, None, "primary"),
             ("csv-cluster-attached", [], 3, STATS, compact, "primary"),
             ("environment-fallback", [], 3, STATS, None, "fallback"),
             ("environment-precedence", [], 3, STATS, None, "precedence"),
             ("repeated-options", [], 3, STATS,
              ["-E", "-Ilanplus", "-C17", "-LUSER+", "-Udiscarded", "-Utester", "-H127.0.0.1", "-p623", "-p{port}"], "primary")]
    for name, channel_arg, channel, raw, options, password in cases:
        models = [Discovery("stats", target=channel), Discovery("stats", target=channel)]
        for model in models:
            model.data.stats = (raw, 0)
        command = ["lan", "stats", "get"] + channel_arg
        moon, mid = run(models[0], True, command, options=options, password=password)
        ref, rid = run(models[1], False, command, options=options, password=password)
        assert moon.returncode == ref.returncode == 0 and moon.stderr == ref.stderr == b""
        assert moon.stdout == ref.stdout == stats_projection(stats_value(raw))
        assert models[0].requests == models[1].requests == expected_requests(models[0], explicit=bool(channel_arg))[0]
        assert all(executions[i]["trace"]["authenticated"] and executions[i]["trace"]["closed"]
                   and executions[i]["trace"]["open_privilege"] == executions[i]["trace"]["rakp_role"] == 2 for i in (mid, rid))
        record(name, "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])

    # Defaults remain the existing SDK policy; do not compare them as reference defaults.
    model = Discovery("stats")
    moon, mid = run(model, True, ["lan", "stats", "get"], options=["-E", "-Utester", "-H127.0.0.1", "-p{port}"])
    assert moon.returncode == 0 and not moon.stderr and moon.stdout == stats_projection(stats_value(STATS))
    assert model.requests == expected_requests(model)[0]
    assert executions[mid]["trace"]["rakp_role"] == 2 and executions[mid]["trace"]["closed"]
    record("sdk-defaults", "PASS_MOON_LOCAL_BOUNDARY_ONLY", [mid], reason="lanplus/17/User/no-retry defaults retained, not reference default parity")

    # Keep the ordinary reference lookup bit visible; accepting -L USER does not change the SDK role.
    user_options = ["-Ilanplus", "-C17", "-LUSER", "-Utester", "-E", "-H127.0.0.1", "-p{port}"]
    models = [Discovery("stats"), Discovery("stats")]
    moon, mid = run(models[0], True, ["lan", "stats", "get"], options=user_options)
    ref, rid = run(models[1], False, ["lan", "stats", "get"], options=user_options)
    assert moon.returncode == ref.returncode == 0 and moon.stdout == ref.stdout and not moon.stderr and not ref.stderr
    assert executions[mid]["trace"]["rakp_role"] == 2 and executions[rid]["trace"]["rakp_role"] == 0x12
    record("name-lookup-bit", "DIFFERENCE_RETAINED", [mid, rid], reason="-L USER uses existing role 0x02 rather than reference 0x12; K02 pending")

    for name in ("no-channel", "second-medium-changed", "completion-denied", "extra-statistics-byte"):
        models = [Discovery("stats", target=14 if name == "no-channel" else 3) for _ in range(2)]
        for model in models:
            if name == "second-medium-changed":
                model.infos = {3: [(channel_info(3), 0), (channel_info(3), 0), (channel_info(3, 5), 0)]}
            elif name == "completion-denied":
                model.data.stats = (b"", 0xd4)
            elif name == "extra-statistics-byte":
                model.data.stats = (STATS + b"\xaa", 0)
        moon, mid = run(models[0], True, ["lan", "stats", "get"])
        ref, rid = run(models[1], False, ["lan", "stats", "get"])
        assert moon.returncode == 1 and moon.stdout == b"" and moon.stderr.startswith(b"moonipmi: ")
        assert models[0].requests == models[1].requests == expected_requests(models[0])[0]
        if name == "extra-statistics-byte":
            assert ref.returncode == 0 and ref.stdout == stats_projection(stats_value(STATS))
        else:
            assert ref.returncode == 1 and ref.stdout == b"" and ref.stderr
        record(name, "DIFFERENCE_RETAINED", [mid, rid], reason="existing error text/abort or strict statistics length; K03/K04/K10 pending")

    # Unsupported policies and local input errors never start a session.
    for name, command, options, password in [
        ("clear-rejected", ["lan", "stats", "clear"], None, "primary"),
        ("retry-rejected", ["lan", "stats", "get"], ["-R2"], "primary"),
        ("cipher-rejected", ["lan", "stats", "get"], ["-C3"], "primary"),
        ("privilege-rejected", ["lan", "stats", "get"], ["-LADMINISTRATOR"], "primary"),
        ("argv-password-rejected", ["lan", "stats", "get"], ["-Psynthetic-password"], "primary"),
        ("missing-environment", ["lan", "stats", "get"], None, "missing"),
        ("empty-primary-environment", ["lan", "stats", "get"], None, "empty-primary"),
        ("invalid-channel", ["lan", "stats", "get", "15"], None, "primary"),
    ]:
        model = Discovery("stats")
        moon, mid = run(model, True, command, options=options, password=password)
        assert moon.returncode == 1 and not moon.stdout and moon.stderr.startswith(b"moonipmi: ")
        assert not model.requests and not executions[mid]["trace"]["authenticated"] and not executions[mid]["trace"]["commands"]
        assert b"synthetic-password" not in moon.stdout + moon.stderr
        record(name, "PASS_MOON_LOCAL_BOUNDARY_ONLY", [mid])

    for option, expected in [("-h", b"Usage: moonipmi"), ("-V", b"moonipmi 0.1.0")]:
        moon, mid = run(Discovery("stats"), True, [], options=[option], password="missing")
        assert moon.returncode == 0 and moon.stdout.startswith(expected) and not moon.stderr
        assert not executions[mid]["trace"]["authenticated"]
        record("local-" + option[1:], "PASS_MOON_LOCAL_BOUNDARY_ONLY", [mid])

    assert len({leaf["id"] for leaf in leaves}) == len(leaves)
    summary = {status: sum(leaf["status"] == status for leaf in leaves) for status in sorted({leaf["status"] for leaf in leaves})}
    with open(args.output, "w") as output:
        json.dump({"scope": "Actual CLI lan stats get normal invocation, explicit suite17/User+ environment-password localhost only; no full CLI or hardware claim",
                   "reference": reference, "implementation": reference_profile.implementation(args.moon_client),
                   "summary": summary, "leaves": leaves, "executions": executions}, output, indent=2)
        output.write("\n")
    print(f"PASS: {len(executions)} executions / {len(leaves)} leaves; {summary}")


if __name__ == "__main__":
    main()
