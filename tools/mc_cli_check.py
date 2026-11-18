#!/usr/bin/env python3
"""Compare actual read-only MC CLI text/exits/requests with ipmitool on loopback."""
import argparse
import json
import struct

from lan_alert_check import destination, expected_requests as alert_requests, projection as alert_text
from lan_cli_check import execute_cli
from lan_discovery_check import Discovery, expected_requests as discovery_requests
from management_check import COMMANDS, ENABLE_FIELDS, Management, USES, watchdog_projection
from network_status_check import STATS, stats_projection, stats_value
import reference_profile


class Status(Management):
    def __init__(self, mode, data, completion=0):
        super().__init__(mode, data, completion)
        self.requests = []

    def command(self, netfn, command, request):
        result = super().command(netfn, command, request)
        if result is not None:
            self.requests.append((netfn, command, request.hex()))
        return result


def expected_output(mode, raw):
    if mode == "enables":
        return "".join(f"{label:<40} : {'enabled' if raw[0] & (1 << bit) else 'disabled'}\n"
                       for bit, _, label in ENABLE_FIELDS).encode()
    use, action, interval, flags, initial, present = struct.unpack("<BBBBHH", raw)
    return watchdog_projection({"raw": list(raw), "timer_use": use & 7, "running": bool(use & 64),
        "logging_enabled": not bool(use & 128), "timeout_action": action & 7, "pre_timeout_interrupt": (action >> 4) & 7,
        "pre_timeout_seconds": interval, "expiration_flags": flags, "initial_countdown_tenths": initial,
        "present_countdown_tenths": present, "initial_countdown_seconds": initial / 10, "present_countdown_seconds": present / 10,
        "timer_use_description": USES[use & 7],
        "timeout_action_description": ["No action", "Hard Reset", "Power Down", "Power Cycle", *["Reserved"] * 4][action & 7],
        "pre_timeout_interrupt_description": ["None", "SMI", "NMI/Diagnostic", "Messaging", *["Reserved"] * 4][(action >> 4) & 7]}).encode()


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
        reads_allowed = {(6, 0x2f), (6, 0x25), (6, 0x42), (12, 2), (12, 4)}
        allowed = reads_allowed | {(6, 0x3b), (6, 0x3c)}
        if not moon:
            allowed |= {(6, 1), (0x2c, 0), (0x2c, 0x3e)}
        assert all((r["netfn"], r["command"]) in allowed for r in trace["commands"])
        reads = [(r["netfn"], r["command"], r["request_data"]) for r in trace["commands"]
                 if (r["netfn"], r["command"]) in reads_allowed]
        assert reads == model.requests
        assert all(r["request_data"] == "" for r in trace["commands"] if (r["netfn"], r["command"]) in ((6, 0x2f), (6, 0x25)))
        assert all(r["request_data"] == bytes([model.target, 0]).hex() for r in trace["commands"] if (r["netfn"], r["command"]) == (12, 4))
        if trace["authenticated"]:
            assert trace["open_privilege"] == trace["rakp_role"] == 2
        if result.returncode == 0:
            assert trace["closed"]
        index = len(executions)
        executions.append({"id": index, "client": "moonipmi" if moon else "ipmitool", "argv": result.args,
                           "stdout_hex": result.stdout.hex(), "stderr_hex": result.stderr.hex(), "exit_code": result.returncode,
                           "trace": trace, "elapsed_seconds": elapsed})
        return result, index

    def record(name, status, ids, **details):
        leaves.append({"id": "C08.cli." + name, "status": status, "executions": ids, **details})
        print(status, name, flush=True)

    compact = ["-cE", "-Ilanplus", "-C17", "-LUSER+", "-Utester", "-H127.0.0.1", "-p{port}", "-N1", "-R1", "--"]
    cases = [("enables", f"flags-{n:02x}", bytes([n]), None, None) for n in (0, 255, 16, 0xa5)]
    cases += [("watchdog", f"fields-{n}", struct.pack("<BBBBHH", n | (64 if n % 2 else 0) | (128 if n % 3 else 0),
               n | ((7 - n) << 4), n * 30, 1 << n, 1000 + n, 257 + n), None, None) for n in range(8)]
    cases += [("watchdog", "zero", bytes(8), None, None), ("watchdog", "maximum", bytes([255]) * 8, None, None),
              ("enables", "alias-csv-trailing", b"\xa5", ["bmc", "getenables", "ignored", "not-a-channel"], compact),
              ("watchdog", "alias-csv-trailing", bytes(8), ["bmc", "watchdog", "get", "ignored"], compact)]
    for mode, name, raw, command, options in cases:
        command = command or (["mc", "getenables"] if mode == "enables" else ["mc", "watchdog", "get"])
        models = [Status(mode, raw), Status(mode, raw)]
        moon, mid = run(models[0], True, command, options=options)
        ref, rid = run(models[1], False, command, options=options)
        assert moon.returncode == ref.returncode == 0 and moon.stdout == ref.stdout == expected_output(mode, raw)
        assert moon.stderr == ref.stderr == b""
        assert models[0].requests == models[1].requests == [(*COMMANDS[mode][:2], "")]
        record(mode + "." + name, "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])

    for operation, command in [("stats", ["lan", "stats", "get"]), ("alerts", ["lan", "alert", "print", "3", "0"])]:
        models = [Discovery(operation), Discovery(operation)]
        moon, mid = run(models[0], True, command)
        ref, rid = run(models[1], False, command)
        expected = stats_projection(stats_value(STATS)) if operation == "stats" else alert_text(destination(models[0].data, 0))
        assert moon.returncode == ref.returncode == 0 and moon.stdout == ref.stdout == expected and moon.stderr == ref.stderr == b""
        reads = discovery_requests(models[0])[0] if operation == "stats" else alert_requests(models[0].data, 0)
        assert models[0].requests == models[1].requests == reads
        record("regression.lan-" + operation, "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])

    for mode, raw in [("enables", b"\xa5"), ("watchdog", bytes(8))]:
        command = ["mc", "getenables"] if mode == "enables" else ["mc", "watchdog", "get"]
        for name, payload, code in [("denied", b"", 0xd4), ("extra-byte", raw + b"\xaa", 0)]:
            models = [Status(mode, payload, code), Status(mode, payload, code)]
            moon, mid = run(models[0], True, command)
            ref, rid = run(models[1], False, command)
            assert moon.returncode == 1 and not moon.stdout and moon.stderr.startswith(b"moonipmi: ")
            assert models[0].requests == models[1].requests == [(*COMMANDS[mode][:2], "")]
            if code:
                assert ref.returncode == 1 and not ref.stdout and ref.stderr
            else:
                assert ref.returncode == 0 and ref.stdout == expected_output(mode, raw) and not ref.stderr
            record(mode + "." + name, "DIFFERENCE_RETAINED", [mid, rid],
                   reason="existing strict response length / diagnostic / local abort versus remote close; no full error or malformed-response parity")
        current = Status(mode, raw[:-1])
        moon, mid = run(current, True, command)
        assert moon.returncode == 1 and not moon.stdout and moon.stderr.startswith(b"moonipmi: ")
        assert current.requests == [(*COMMANDS[mode][:2], "")]
        record(mode + ".short-response", "PASS_MOON_LOCAL_BOUNDARY_ONLY", [mid], reason="no unchecked reference tail reads assumed")

    for name, command in [("set-enables", ["mc", "setenables", "event_msg=on"]),
                          ("watchdog-set", ["mc", "watchdog", "set", "timeout=60"]),
                          ("watchdog-reset", ["mc", "watchdog", "reset"]),
                          ("watchdog-off", ["bmc", "watchdog", "off"]),
                          ("reset", ["mc", "reset", "cold"]),
                          ("case-sensitive", ["mc", "watchdog", "GET"])]:
        current = Status("enables", b"\x00")
        moon, mid = run(current, True, command)
        assert moon.returncode == 1 and not moon.stdout and moon.stderr.startswith(b"moonipmi: ")
        assert not current.requests and not executions[mid]["trace"]["authenticated"] and not executions[mid]["trace"]["commands"]
        assert b"synthetic-password" not in moon.stdout + moon.stderr
        record("rejected." + name, "PASS_MOON_LOCAL_BOUNDARY_ONLY", [mid])

    assert len({leaf["id"] for leaf in leaves}) == len(leaves)
    summary = {status: sum(leaf["status"] == status for leaf in leaves) for status in sorted({leaf["status"] for leaf in leaves})}
    with open(args.output, "w") as output:
        json.dump({"scope": "Actual MC getenables/watchdog get normal text/exits/reads, bmc alias and two LAN regressions; synthetic suite17/User+ localhost; not full MC/LAN/CLI parity",
                   "reference": reference, "implementation": reference_profile.implementation(args.moon_client),
                   "summary": summary, "leaves": leaves, "executions": executions}, output, indent=2)
        output.write("\n")
    print(f"PASS: {len(executions)} executions / {len(leaves)} leaves; {summary}")


if __name__ == "__main__":
    main()
