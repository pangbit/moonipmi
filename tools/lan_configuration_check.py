#!/usr/bin/env python3
"""Compare complete lan-print parameter acquisition using synthetic localhost peers."""
import argparse
import json

from diagnostics_check import execute
from lan_ipv4_check import DATA, PRINT_ORDER, LanIpv4, config_value, projection, requests, selected_output
from network_status_check import channel_info
import reference_profile


def entries(model):
    result = []
    for p in PRINT_ORDER:
        raw, code = model.response(p)
        field = {"parameter": p, "revision": raw[0], "data": list(raw[1:]), "raw": list(raw)} if not code else None
        result.append({"parameter": p, "completion": code, "field": field, "raw": list(raw)})
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--moon-client", required=True)
    parser.add_argument("--output", required=True)
    reference_profile.add_arguments(parser)
    args = parser.parse_args()
    ipmitool, reference = reference_profile.resolve(args)
    executions, leaves = [], []

    def run(model, moon, *, parameter=None, ipv4=False, timeout=10000, csv=False, alias=False):
        if moon:
            mode = f"lan-parameter:{model.channel}:{parameter}" if parameter is not None else f"lan-{'ipv4' if ipv4 else 'configuration'}:{model.channel}:{timeout}"
        else:
            mode = f"raw 12 2 {model.channel} {parameter} 0 0" if parameter is not None else f"{'-c ' if csv else ''}lan {'printconf' if alias else 'print'} {model.channel}"
        result, trace, elapsed = execute(args.moon_client if moon else ipmitool, mode, moon=moon, model=model, binary=True)
        allowed = {(6, 0x3b), (6, 0x3c), (6, 0x42), (12, 2)}
        if not moon:
            allowed |= {(6, 1), (0x2c, 0), (0x2c, 0x3e)}
        assert all((r["netfn"], r["command"]) in allowed for r in trace["commands"])
        actual = [(r["netfn"], r["command"], r["request_data"]) for r in trace["commands"] if (r["netfn"], r["command"]) in ((6, 0x42), (12, 2))]
        assert actual == model.requests
        # Both clients continue using the existing suite 17 / User session.
        assert trace["open_privilege"] == 2 and trace["rakp_role"] in (2, 0x12)
        index = len(executions)
        executions.append({"id": index, "client": "moonipmi" if moon else "ipmitool", "argv": result.args,
                           "stdout_hex": result.stdout.hex(), "stderr_hex": result.stderr.hex(), "exit_code": result.returncode,
                           "trace": trace, "elapsed_seconds": elapsed})
        if result.returncode == 0:
            assert trace["closed"] and not result.stderr, (mode, result.stderr)
        return result, index

    def record(name, status, ids, **detail):
        leaves.append({"id": name, "status": status, "executions": ids, **detail})
        print(status, name, flush=True)

    # Every acquired byte is independently observed through the actual reference
    # raw command. The combined request order is compared with named lan print.
    for name, kwargs in [
        ("basic", {}),
        ("mixed-revisions", {"responses": {p: (bytes([p]) + DATA[p], 0) for p in PRINT_ORDER}}),
        ("channel-1", {"channel": 1}),
        ("other-lan", {"infos": [(channel_info(14, 6), 0)]}),
    ]:
        model = LanIpv4(**kwargs)
        moon, mid = run(model, True)
        assert moon.returncode == 0 and json.loads(moon.stdout) == entries(model)
        assert model.requests == requests(model.channel, PRINT_ORDER)
        for csv, alias in ([(False, False), (True, False), (False, True)] if name == "basic" else [(False, False)]):
            reference_model = LanIpv4(**kwargs)
            ref, rid = run(reference_model, False, csv=csv, alias=alias)
            assert ref.returncode == 0 and model.requests == reference_model.requests
            record(f"C04.configuration.{name}.{'csv' if csv else 'alias' if alias else 'text'}", "PASS_READ_SEQUENCE", [mid, rid],
                   scope="all 21 lan-print parameter reads and both preflights; not CLI output equivalence")
        if name == "basic":
            for p, acquired in zip(PRINT_ORDER, json.loads(moon.stdout)):
                raw, rid = run(LanIpv4(), False, parameter=p)
                assert raw.returncode == 0 and bytes.fromhex(raw.stdout.decode()) == bytes(acquired["raw"])
                single, sid = run(LanIpv4(), True, parameter=p)
                assert single.returncode == 0 and json.loads(single.stdout) == acquired["field"]
                record(f"C04.configuration.parameter-{p}.raw", "PASS_RAW_PROJECTION", [mid, sid, rid])

    for p in (0, 16, 22):
        for code in (0x80, 0xd4):
            kwargs = {"responses": {p: (b"", code)}}
            models = [LanIpv4(**kwargs), LanIpv4(**kwargs)]
            moon, mid = run(models[0], True)
            ref, rid = run(models[1], False)
            assert moon.returncode > 0 and ref.returncode > 0 and f"completion code {code}".encode() in moon.stdout + moon.stderr
            assert models[0].requests == models[1].requests == requests(14, PRINT_ORDER[:PRINT_ORDER.index(p)+1])
            assert not moon.stdout.startswith(b"[") and (bool(ref.stdout) == (p != 0))
            record(f"C04.configuration.parameter-{p}.completion-{code:02x}", "PASS_REJECTION_AND_READ_SEQUENCE", [mid, rid],
                   retained_difference="reference may retain partial text; API returns no partial configuration")

    for p in (20, 21):
        for code in (0x80, 0xd4):
            kwargs = {"responses": {p: (b"\xaa\xbb", code)}}
            models = [LanIpv4(**kwargs), LanIpv4(**kwargs)]
            moon, mid = run(models[0], True)
            ref, rid = run(models[1], False)
            assert moon.returncode == ref.returncode == 0 and json.loads(moon.stdout) == entries(models[0])
            assert models[0].requests == models[1].requests == requests(14, PRINT_ORDER)
            assert selected_output(ref.stdout) == projection(config_value(models[0]))
            record(f"C04.configuration.optional-{p}.completion-{code:02x}", "PASS_OPTIONAL_COMPLETION", [mid, rid])

    # Revisit exactly the four fixed differences and eight prior observations,
    # without repeating the unrelated 278-execution IPv4 matrix.
    for p in (3, 5, 20, 21):
        normal = bytes([17]) + DATA[p]
        for size in (0, len(normal)-1, len(normal)+1):
            kwargs = {"responses": {p: ((normal + b"\xaa")[:size], 0)}}
            model = LanIpv4(**kwargs)
            moon, mid = run(model, True, ipv4=True)
            ref, rid = run(LanIpv4(**kwargs), False)
            assert ref.returncode == 0
            if size > len(normal):
                assert moon.returncode == 0 and json.loads(moon.stdout) == config_value(model)
                assert selected_output(ref.stdout) == projection(json.loads(moon.stdout))
                status = "PASS_SELECTED_FIELD_PROJECTION"
            else:
                assert moon.returncode > 0 and b"invalid response length" in moon.stdout + moon.stderr
                status = "OBSERVED_REFERENCE_SHORT_RESPONSE"
            record(f"C04.ipv4.configuration.parameter-{p}.length-{size}", status, [mid, rid],
                   scope="extra bytes retained raw; short response tail values are not assumed stable")

    for p in (0, 2, 7, 16, 23, 24, 26):
        # New raw-valued API keeps all bytes, including a valid empty cipher
        # list (reserved byte only) and extra bytes in otherwise complete data.
        payloads = [bytes([255]) + DATA[p] + b"\xaa"]
        if p == 23:
            payloads += [b"\x00\x00"]
        for raw in payloads:
            model = LanIpv4(responses={p: (raw, 0)})
            moon, mid = run(model, True, parameter=p)
            ref, rid = run(LanIpv4(responses={p: (raw, 0)}), False, parameter=p)
            assert moon.returncode == ref.returncode == 0
            assert json.loads(moon.stdout) == {"parameter": p, "revision": raw[0], "data": list(raw[1:]), "raw": list(raw)}
            assert bytes.fromhex(ref.stdout.decode()) == raw
            record(f"C04.configuration.parameter-{p}.length-{len(raw)}", "PASS_RAW_PROJECTION", [mid, rid])

    for name, infos, count in [
        ("first-non-lan", [(channel_info(14, 5), 0)], 1),
        ("second-non-lan", [(channel_info(14), 0), (channel_info(14, 1), 0)], 2),
        ("info-denied", [(b"", 0xd4)], 1),
    ]:
        models = [LanIpv4(infos=infos), LanIpv4(infos=infos)]
        moon, mid = run(models[0], True)
        ref, rid = run(models[1], False)
        assert moon.returncode > 0 and ref.returncode > 0 and not ref.stdout
        assert models[0].requests == models[1].requests and len(models[0].requests) == count
        record("C04.configuration.preflight." + name, "PASS_REJECTION_AND_READ_SEQUENCE", [mid, rid])

    for p in (0, 2, 7, 16, 23, 24, 26):
        model = LanIpv4(responses={p: (b"\x11", 0)})
        moon, mid = run(model, True)
        assert moon.returncode > 0 and b"invalid response length" in moon.stdout + moon.stderr
        assert model.requests == requests(14, PRINT_ORDER[:PRINT_ORDER.index(p)+1])
        record(f"C04.configuration.parameter-{p}.incomplete", "PASS_MOON_BOUNDARY_ONLY", [mid])
    for channel, timeout in [(0, 10000), (15, 10000), (14, 0), (14, 60001)]:
        model = LanIpv4(channel=channel)
        moon, mid = run(model, True, timeout=timeout)
        assert moon.returncode > 0 and not model.requests
        record(f"C04.configuration.boundary.{channel}-{timeout}", "PASS_MOON_BOUNDARY_ONLY", [mid])
    model = LanIpv4(delay=0.12)
    moon, mid = run(model, True, timeout=400)
    assert moon.returncode > 0 and b"operation did not complete" in moon.stdout + moon.stderr
    assert 1 <= len(model.requests) < 23 and model.requests == requests(14, PRINT_ORDER)[:len(model.requests)]
    assert not executions[mid]["trace"]["closed"] and executions[mid]["elapsed_seconds"] < 2
    record("C04.configuration.boundary.deadline", "PASS_MOON_BOUNDARY_ONLY", [mid])

    assert len({r["id"] for r in leaves}) == len(leaves)
    summary = {s: sum(r["status"] == s for r in leaves) for s in sorted({r["status"] for r in leaves})}
    with open(args.output, "w") as out:
        json.dump({"scope": "complete 21-field lan-print acquisition, not CLI parity; prior IPv4 length regressions; synthetic suite17/User localhost only",
                   "reference": reference, "implementation": reference_profile.implementation(args.moon_client),
                   "summary": summary, "leaves": leaves, "executions": executions}, out, indent=2)
        out.write("\n")
    print(f"PASS: {len(executions)} executions / {len(leaves)} leaves; {summary}")


if __name__ == "__main__":
    main()
