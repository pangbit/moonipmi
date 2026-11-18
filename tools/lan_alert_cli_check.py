#!/usr/bin/env python3
"""Compare actual lan alert print argv/text/reads with ipmitool on localhost."""
import argparse
import json

from lan_alert_check import destination, expected_requests as alert_requests, projection
from lan_cli_check import execute_cli
from lan_discovery_check import Discovery, expected_requests as discovery_requests
from network_status_check import STATS, channel_info, stats_projection, stats_value
import reference_profile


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
        allowed = {(6, 0x3b), (6, 0x3c), (6, 0x42), (12, 2), (12, 4)}
        if not moon:
            allowed |= {(6, 1), (0x2c, 0), (0x2c, 0x3e)}
        assert all((r["netfn"], r["command"]) in allowed for r in trace["commands"])
        for row in trace["commands"]:
            raw = bytes.fromhex(row["request_data"])
            if (row["netfn"], row["command"]) == (12, 2):
                assert len(raw) == 4 and raw[1] in (17, 18, 19) and raw[3] == 0
            if (row["netfn"], row["command"]) == (12, 4):
                assert raw == bytes([model.target, 0])
        reads = [(r["netfn"], r["command"], r["request_data"]) for r in trace["commands"]
                 if (r["netfn"], r["command"]) in ((6, 0x42), (12, 2), (12, 4))]
        assert reads == model.requests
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
        leaves.append({"id": "C04.cli.alert." + name, "status": status, "executions": ids, **details})
        print(status, name, flush=True)

    def expected(model, explicit, selector=None):
        reads = alert_requests(model.data, selector)
        if not explicit:
            discovery = discovery_requests(Discovery("discover", target=model.target, infos=model.infos))[0]
            reads = discovery + reads
        return reads

    def model(channel=14, count=0xf2, responses=None, medium=4):
        result = Discovery("alerts", target=channel, infos={channel: [(channel_info(channel, medium), 0)]}, responses=responses)
        result.data.count = count
        return result

    compact = ["-cE", "-Ilanplus", "-C17", "-LUSER+", "-Utester", "-H127.0.0.1", "-p{port}", "-N1", "-R1", "--"]
    special = {(18, 0): (bytes.fromhex("11ff82ffffaa"), 0),
               (19, 0): (bytes.fromhex("11fef001c00002010200000000ffaa"), 0),
               (18, 1): (bytes.fromhex("11fe7fffffaa"), 0),
               (19, 1): (bytes.fromhex("11fd0f01ffffffffffffffffffffaa"), 0)}
    cases = [("automatic", [], {"channel": 3}, None, None),
             ("automatic-last", [], {"channel": 13, "count": 0xf0}, None, None),
             ("explicit-first-medium6", ["1"], {"channel": 1, "medium": 6}, None, None),
             ("single-hex", ["0x0e", "0x1"], {}, 1, None),
             ("single-zero-octal", ["014", "00"], {"channel": 12}, 0, None),
             ("zero-range", ["14"], {"count": 0xf0}, None, None),
             ("maximum-range", ["14"], {"count": 0xff}, None, None),
             ("unknown-and-non-echoed-fields", ["14"], {"count": 0xf1, "responses": special}, None, None),
             ("csv-attached-signed", [" +0x0e", "+00"], {}, 0, compact)]
    for name, channel_args, kwargs, selector, options in cases:
        models = [model(**kwargs), model(**kwargs)]
        command = ["lan", "alert", "PrInT" if options else "print"] + channel_args
        moon, mid = run(models[0], True, command, options=options)
        ref, rid = run(models[1], False, command, options=options)
        assert moon.returncode == ref.returncode == 0 and moon.stderr == ref.stderr == b""
        selected = range((models[0].data.count & 15) + 1) if selector is None else [selector]
        output = b"".join(projection(destination(models[0].data, dest)) for dest in selected)
        assert moon.stdout == ref.stdout == output, (name, moon.stdout, ref.stdout)
        assert models[0].requests == models[1].requests == expected(models[0], bool(channel_args), selector)
        record(name, "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])

    # The shared connection/argument branch still serves both statistics paths.
    for explicit in (False, True):
        models = [Discovery("stats"), Discovery("stats")]
        command = ["lan", "stats", "get"] + (["3"] if explicit else [])
        moon, mid = run(models[0], True, command)
        ref, rid = run(models[1], False, command)
        assert moon.returncode == ref.returncode == 0 and moon.stdout == ref.stdout == stats_projection(stats_value(STATS))
        assert moon.stderr == ref.stderr == b""
        assert models[0].requests == models[1].requests == discovery_requests(models[0], explicit=explicit)[0]
        record("statistics-regression." + str(explicit).lower(), "PASS_STDOUT_STDERR_EXIT_AND_READS", [mid, rid])

    for name, response, selector in [("type-denied-all", {(18, 1): (b"", 0xd4)}, None),
                                      ("short-address-all", {(19, 1): (bytes(13), 0)}, None),
                                      ("type-denied-single", {(18, 1): (b"", 0xd4)}, 1),
                                      ("selector-out-of-range", {}, 255)]:
        models = [model(responses=response), model(responses=response)]
        command = ["lan", "alert", "print", "14"] + ([] if selector is None else [str(selector)])
        moon, mid = run(models[0], True, command)
        ref, rid = run(models[1], False, command)
        assert models[0].requests == models[1].requests == expected(models[0], True, selector)
        if selector is None:
            assert moon.returncode == ref.returncode == 0
            assert moon.stdout == ref.stdout == b"".join(projection(destination(models[0].data, n)) for n in (0, 2))
        else:
            assert moon.returncode == ref.returncode == 1 and moon.stdout == ref.stdout == b""
        assert moon.stderr.startswith(b"moonipmi: ") and moon.stderr != ref.stderr
        record(name, "DIFFERENCE_RETAINED", [mid, rid], reason="per-entry output/exit/read continuation matches; diagnostic text and single-failure abort/close remain distinct; K03/K10 pending")

    for name, command in [("set-rejected", ["lan", "alert", "set", "14", "0", "ipaddr", "192.0.2.1"]),
                          ("invalid-channel", ["lan", "alert", "print", "15"]),
                          ("invalid-selector", ["lan", "alert", "print", "14", "256"]),
                          ("extra-argument", ["lan", "alert", "print", "14", "0", "extra"])]:
        current = model()
        moon, mid = run(current, True, command)
        assert moon.returncode == 1 and not moon.stdout and moon.stderr.startswith(b"moonipmi: ")
        assert not current.requests and not executions[mid]["trace"]["authenticated"] and not executions[mid]["trace"]["commands"]
        assert b"synthetic-password" not in moon.stdout + moon.stderr
        record(name, "PASS_MOON_LOCAL_BOUNDARY_ONLY", [mid])

    assert len({leaf["id"] for leaf in leaves}) == len(leaves)
    summary = {status: sum(leaf["status"] == status for leaf in leaves) for status in sorted({leaf["status"] for leaf in leaves})}
    with open(args.output, "w") as output:
        json.dump({"scope": "Actual read-only lan alert print argv/text/exits/reads and two affected statistics flows; synthetic suite17/User+ localhost, not full LAN/CLI parity",
                   "reference": reference, "implementation": reference_profile.implementation(args.moon_client),
                   "summary": summary, "leaves": leaves, "executions": executions}, output, indent=2)
        output.write("\n")
    print(f"PASS: {len(executions)} executions / {len(leaves)} leaves; {summary}")


if __name__ == "__main__":
    main()
