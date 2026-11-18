#!/usr/bin/env python3
"""Compare typed IPv4 header and ARP reads with selected ipmitool lan print lines."""

import argparse
from collections import Counter
import json
from pathlib import Path

from diagnostics_check import execute
from lan_ipv4_check import LanIpv4, PRINT_ORDER, requests
import reference_profile


SELECTORS = [7, 10, 11]
LABELS = [b"IP Header", b"BMC ARP Control", b"Gratituous ARP Intrvl"]
CASES = [
    # Wire responses include revisions. The last case also includes trailing bytes.
    ("half-second", 14, ("fe001f01", "11fc", "ff00"), 500, 0),
    ("one-second", 14, ("11013f21", "11fd", "1101"), 1000, 1),
    ("one-and-a-half", 1, ("11405f17", "11fe", "1102"), 1500, 1),
    ("two-seconds", 14, ("117f7f70", "1103", "1103"), 2000, 2),
    ("largest-half-second", 14, ("11debeed", "1100", "11fe"), 127500, 127),
    ("maximum", 14, ("11ffffff", "11ff", "11ff"), 128000, 128),
    ("revisions-and-trailing-bytes", 1, ("00809f9eaa", "01febc", "ff80df"), 64500, 64),
]


def selected_lines(stdout):
    return [line for line in stdout.splitlines(keepends=True)
            if line.split(b":", 1)[0].rstrip() in LABELS]


def projection(value):
    header = value["header"]
    control = value["arp_control"]
    responses = "Enabled" if control["arp_responses_enabled"] else "Disabled"
    gratuitous = "Enabled" if control["gratuitous_arp_enabled"] else "Disabled"
    seconds = value["gratuitous_arp_interval"]["ipmitool_print_seconds"]
    values = [
        f"TTL=0x{header['ttl']:02x} Flags=0x{header['flags']:02x} "
        f"Precedence=0x{header['precedence']:02x} TOS=0x{header['type_of_service']:02x}",
        f"ARP Responses {responses}, Gratuitous ARP {gratuitous}",
        f"{seconds}.0 seconds",
    ]
    return [f"{label.decode():<24}: {text}\n".encode() for label, text in zip(LABELS, values)]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--moon-client", required=True)
    parser.add_argument("--output", type=Path, required=True)
    reference_profile.add_arguments(parser)
    args = parser.parse_args()
    ipmitool, reference = reference_profile.resolve(args)
    executions, leaves = [], []

    def run(model, moon, timeout=10000):
        if moon:
            binary = args.moon_client
            mode = f"lan-ipv4-header-arp:{model.channel}:{timeout}"
        else:
            binary = ipmitool
            mode = f"lan print {model.channel}"
        result, trace, elapsed = execute(binary, mode, moon=moon, model=model, binary=True)
        allowed = {(6, 0x3b), (6, 0x3c), (12, 2)}
        if not moon:
            allowed |= {(6, 0x42), (6, 1), (0x2c, 0), (0x2c, 0x3e)}
        assert all((row["netfn"], row["command"]) in allowed for row in trace["commands"])
        reads = [(row["netfn"], row["command"], row["request_data"]) for row in trace["commands"]
                 if (row["netfn"], row["command"]) in ((6, 0x42), (12, 2))]
        assert reads == model.requests
        if moon:
            assert reads == requests(model.channel, SELECTORS[:len(reads)], preflight=False)
        assert trace["open_privilege"] == 2 and trace["rakp_role"] == (2 if moon else 0x12)
        if result.returncode == 0:
            assert trace["closed"] and not result.stderr
        index = len(executions)
        executions.append({
            "id": index, "client": "moonipmi" if moon else "ipmitool", "argv": result.args,
            "stdout_hex": result.stdout.hex(), "stderr_hex": result.stderr.hex(),
            "exit_code": result.returncode, "trace": trace, "elapsed_seconds": elapsed,
        })
        return result, index

    def record(name, status, *indices):
        leaves.append({"id": f"C04.ipv4-header-arp.{name}", "status": status, "executions": indices})
        print(status, name, flush=True)

    for name, channel, responses, milliseconds, displayed_seconds in CASES:
        raw = [bytes.fromhex(response) for response in responses]
        overrides = {p: (value, 0) for p, value in zip(SELECTORS, raw)}
        moon_model = LanIpv4(channel=channel, responses=overrides)
        ref_model = LanIpv4(channel=channel, responses=overrides)
        moon, mid = run(moon_model, True)
        ref, rid = run(ref_model, False)
        assert moon.returncode == ref.returncode == 0
        assert moon_model.requests == requests(channel, SELECTORS, preflight=False)
        assert ref_model.requests == requests(channel, PRINT_ORDER)
        value = json.loads(moon.stdout)
        header, control, interval = value["header"], value["arp_control"], value["gratuitous_arp_interval"]
        assert header["ttl"] == raw[0][1]
        assert control["arp_responses_enabled"] is bool(raw[1][1] & 2)
        assert control["gratuitous_arp_enabled"] is bool(raw[1][1] & 1)
        assert interval["milliseconds"] == milliseconds
        assert interval["ipmitool_print_seconds"] == displayed_seconds
        for p, wire, section in zip(SELECTORS, raw, (header, control, interval)):
            assert section["field"] == {"parameter": p, "revision": wire[0],
                                        "data": list(wire[1:]), "raw": list(wire)}
            for index in (mid, rid):
                rows = executions[index]["trace"]["commands"]
                request = bytes([channel, p, 0, 0]).hex()
                row, = [r for r in rows if (r["netfn"], r["command"], r["request_data"]) == (12, 2, request)]
                assert row["completion"] == 0 and bytes.fromhex(row["response_data"]) == wire
        assert selected_lines(ref.stdout) == projection(value)
        record(name, "PASS_TYPED_FIELD_AND_TEXT_PROJECTION", mid, rid)

    for failed, code in ((7, 0xd4), (10, 0x80), (11, 0x80)):
        overrides = {failed: (b"", code)}
        moon_model, ref_model = (LanIpv4(responses=overrides) for _ in range(2))
        moon, mid = run(moon_model, True)
        ref, rid = run(ref_model, False)
        assert moon.returncode != 0 and f"completion code {code}".encode() in moon.stdout
        assert ref.returncode != 0 and ref.stdout and not moon.stdout.startswith(b"{")
        assert moon_model.requests == requests(14, SELECTORS[:SELECTORS.index(failed) + 1], preflight=False)
        assert ref_model.requests == requests(14, PRINT_ORDER[:PRINT_ORDER.index(failed) + 1])
        prefix_labels = [line.split(b":", 1)[0].rstrip() for line in selected_lines(ref.stdout)]
        assert prefix_labels == LABELS[:SELECTORS.index(failed)]
        assert not executions[mid]["trace"]["closed"] and executions[rid]["trace"]["closed"]
        record(f"completion-{failed}-{code:02x}", "DIFFERENCE_RETAINED", mid, rid)

    for p, wire in ((7, b"\x11\x40\xa0"), (10, b"\x11"), (11, b"\x11")):
        model = LanIpv4(responses={p: (wire, 0)})
        moon, mid = run(model, True)
        assert moon.returncode != 0 and b"invalid response length" in moon.stdout
        assert model.requests == requests(14, SELECTORS[:SELECTORS.index(p) + 1], preflight=False)
        assert not executions[mid]["trace"]["closed"]
        record(f"short-{p}", "PASS_MOON_LOCAL_BOUNDARY_ONLY", mid)

    for name, channel, timeout, message in (
        ("channel-15", 15, 10000, b"channel must be in 1..14"),
        ("deadline-zero", 14, 0, b"overall timeout must be in 1..60000 ms"),
    ):
        model = LanIpv4(channel=channel)
        moon, mid = run(model, True, timeout=timeout)
        assert moon.returncode != 0 and message in moon.stdout and not model.requests
        record(name, "PASS_MOON_LOCAL_BOUNDARY_ONLY", mid)

    model = LanIpv4(delay=0.25)
    moon, mid = run(model, True, timeout=400)
    assert moon.returncode != 0 and b"operation did not complete" in moon.stdout
    assert 1 <= len(model.requests) <= 2 and executions[mid]["elapsed_seconds"] < 2
    assert not executions[mid]["trace"]["closed"]
    record("shared-deadline", "PASS_MOON_LOCAL_BOUNDARY_ONLY", mid)

    report = {
        "scope": "Typed LAN parameters 7/10/11 and three projected reference text lines, synthetic loopback only",
        "reference": reference, "implementation": reference_profile.implementation(args.moon_client),
        "summary": dict(Counter(leaf["status"] for leaf in leaves)),
        "executions": executions, "leaves": leaves,
    }
    args.output.write_text(json.dumps(report, indent=2) + "\n")
    print(f"PASS: {len(executions)} executions / {len(leaves)} leaves; {report['summary']}")


if __name__ == "__main__":
    main()
