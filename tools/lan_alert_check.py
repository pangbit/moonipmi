#!/usr/bin/env python3
"""Compare read-only LAN alert destinations with pinned ipmitool on localhost."""
import argparse
import json
import time

from diagnostics_check import execute
from network_status_check import channel_info
import reference_profile


class Alerts:
    def __init__(self, *, channel=14, count=0xf2, responses=None, info=None, delay=0):
        self.channel, self.count = channel, count
        self.responses, self.info = responses or {}, info or (channel_info(channel), 0)
        self.delay, self.requests = delay, []

    def response(self, parameter, selector):
        if (parameter, selector) in self.responses:
            return self.responses[parameter, selector]
        if parameter == 17:
            data = bytes([self.count])
        elif parameter == 18:
            data = bytes([selector, [0, 0xfe, 0x87][selector % 3], 255 - selector, 0xf8 | (selector & 7)])
        else:
            data = bytes([selector, 0x0f, 0xfe | (selector & 1), 192, 0, 2, selector, 2, 0, 0, 0, 0, selector])
        return b"\x11" + data, 0

    def command(self, netfn, command, request):
        if (netfn, command) not in ((6, 0x42), (12, 2)):
            return None
        self.requests.append((netfn, command, request.hex()))
        if self.delay:
            time.sleep(self.delay)
        assert request[0] == self.channel
        if netfn == 6:
            assert len(request) == 1
            return self.info
        assert len(request) == 4 and request[1] in (17, 18, 19) and request[3] == 0
        assert request[1] != 17 or request[2] == 0
        return self.response(request[1], request[2])


def destination(model, selector):
    kind, kc = model.response(18, selector)
    address, ac = model.response(19, selector)
    assert kc == ac == 0 and len(kind) >= 5 and len(address) >= 14
    k, a = kind[1:], address[1:]
    return {"selector": selector,
            "type": {"destination": k[0], "acknowledged": bool(k[1] & 128), "kind": k[1] & 7,
                     "description": {0: "PET Trap", 6: "OEM 1", 7: "OEM 2"}.get(k[1] & 7, "Unknown"),
                     "timeout_seconds": k[2], "retries": k[3] & 7, "revision": kind[0], "raw": list(kind)},
            "address": {"destination": a[0], "format": a[1] >> 4,
                        "ipv4": {"backup_gateway": bool(a[2] & 1), "address": list(a[3:7]), "mac_address": list(a[7:13])}
                        if a[1] & 0xf0 == 0 else None, "revision": address[0], "raw": list(address)}}


def projection(value):
    kind, address = value["type"], value["address"]["ipv4"]
    pairs = [("Alert Destination", kind["destination"]),
             ("Alert Acknowledge", "Acknowledged" if kind["acknowledged"] else "Unacknowledged"),
             ("Destination Type", kind["description"]),
             ("Acknowledge Timeout" if kind["acknowledged"] else "Retry Interval", kind["timeout_seconds"]),
             ("Number of Retries", kind["retries"])]
    if address is not None:
        pairs += [("Alert Gateway", "Backup" if address["backup_gateway"] else "Default"),
                  ("Alert IP Address", ".".join(map(str, address["address"]))),
                  ("Alert MAC Address", ":".join(f"{b:02x}" for b in address["mac_address"]))]
    return "".join(f"{key:24}: {value}\n" for key, value in pairs).encode() + b"\n"


def expected_requests(model, selector=None, count_only=False):
    queries = [(12, 2, bytes([model.channel, 17, 0, 0]).hex())]
    if count_only:
        return queries
    queries.insert(0, (6, 0x42, bytes([model.channel]).hex()))
    if model.info[1] or model.info[0][1] not in (4, 6):
        return queries[:1]
    count, code = model.response(17, 0)
    if code or len(count) < 2 or (selector is not None and selector > (count[1] & 15)):
        return queries
    for dest in range((count[1] & 15) + 1) if selector is None else [selector]:
        queries.append((12, 2, bytes([model.channel, 18, dest, 0]).hex()))
        raw, code = model.response(18, dest)
        if code == 0 and len(raw) >= 5:
            queries.append((12, 2, bytes([model.channel, 19, dest, 0]).hex()))
    return queries


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--moon-client", required=True)
    parser.add_argument("--output", required=True)
    reference_profile.add_arguments(parser)
    args = parser.parse_args()
    ipmitool, reference = reference_profile.resolve(args)
    executions, leaves = [], []

    def run(model, moon, selector=None, *, count_only=False, timeout=10000):
        if moon:
            mode = (f"lan-alert-count:{model.channel}" if count_only else f"lan-alerts:{model.channel}:{timeout}"
                    if selector is None else f"lan-alert:{model.channel}:{selector}:{timeout}")
        else:
            mode = (f"raw 12 2 {model.channel} 17 0 0" if count_only else
                    f"lan alert print {model.channel}" + (f" {selector}" if selector is not None else ""))
        result, trace, elapsed = execute(args.moon_client if moon else ipmitool, mode, moon=moon, model=model, binary=True)
        allowed = {(6, 0x3b), (6, 0x3c), (6, 0x42), (12, 2)}
        if not moon:
            allowed |= {(6, 1), (0x2c, 0), (0x2c, 0x3e)}
        assert all((r["netfn"], r["command"]) in allowed for r in trace["commands"])
        reads = [(r["netfn"], r["command"], r["request_data"]) for r in trace["commands"]
                 if (r["netfn"], r["command"]) in ((6, 0x42), (12, 2))]
        assert reads == model.requests
        assert trace["open_privilege"] == 2 and trace["rakp_role"] in (2, 0x12)
        if result.returncode == 0:
            assert trace["closed"]
        index = len(executions)
        executions.append({"id": index, "client": "moonipmi" if moon else "ipmitool", "argv": result.args,
                           "stdout_hex": result.stdout.hex(), "stderr_hex": result.stderr.hex(), "exit_code": result.returncode,
                           "trace": trace, "elapsed_seconds": elapsed})
        return result, index

    def record(name, status, ids, **details):
        leaves.append({"id": "C04.alert." + name, "status": status, "executions": ids, **details})
        print(status, name, flush=True)

    for name, kwargs, selector in [
        ("all", {}, None), ("zero", {"count": 0xf0}, None), ("maximum", {"count": 0xff}, None),
        ("single", {"channel": 1, "info": (channel_info(1, 6), 0)}, 1),
        ("unknown-format", {"responses": {(18, 1): (bytes.fromhex("00ff7fffffaa"), 0),
                                          (19, 1): (bytes.fromhex("fffeff01c00002010200000000ffaa"), 0)}}, 1),
    ]:
        models = [Alerts(**kwargs), Alerts(**kwargs)]
        moon, mid = run(models[0], True, selector)
        ref, rid = run(models[1], False, selector)
        assert moon.returncode == ref.returncode == 0 and not moon.stderr and not ref.stderr
        assert models[0].requests == models[1].requests == expected_requests(models[0], selector)
        value = json.loads(moon.stdout)
        selected = [selector] if selector is not None else list(range((models[0].count & 15) + 1))
        values = [value] if selector is not None else [entry["configuration"] for entry in value["destinations"]]
        assert values == [destination(models[0], dest) for dest in selected]
        assert ref.stdout == b"".join(projection(entry) for entry in values)
        if selector is None:
            count, code = models[0].response(17, 0)
            assert value["count"] == {"maximum_destination": count[1] & 15, "revision": count[0], "raw": list(count)}
            assert len(value["destinations"]) == len(selected) and all(entry["error"] is None for entry in value["destinations"])
            reference_reads = {r["request_data"]: r for r in executions[rid]["trace"]["commands"] if (r["netfn"], r["command"]) == (12, 2)}
            for entry in value["destinations"]:
                for parameter, key in [(18, "type_response"), (19, "address_response")]:
                    response = reference_reads[bytes([models[0].channel, parameter, entry["selector"], 0]).hex()]
                    assert entry[key] == {"completion": response["completion"], "raw": list(bytes.fromhex(response["response_data"]))}
        record(name, "PASS_NAMED_FIELDS_AND_SEQUENCE", [mid, rid], scope="named reference output fields and read order; no general CLI parity")

    model = Alerts(responses={(17, 0): (b"\xff\xff\xaa", 0)})
    moon, mid = run(model, True, count_only=True)
    ref, rid = run(Alerts(responses=model.responses), False, count_only=True)
    assert moon.returncode == ref.returncode == 0 and model.requests == expected_requests(model, count_only=True)
    assert json.loads(moon.stdout) == {"maximum_destination": 15, "revision": 255, "raw": list(bytes.fromhex(ref.stdout.decode()))}
    record("count-raw", "PASS_RAW_PROJECTION", [mid, rid])

    for parameter, payload, code in [(18, b"\xaa", 0xd4), (19, b"\xaa\xbb", 0x80),
                                     (18, bytes(4), 0), (19, bytes(13), 0)]:
        kwargs = {"responses": {(parameter, 1): (payload, code)}}
        for selector in (1, None):
            models = [Alerts(**kwargs), Alerts(**kwargs)]
            moon, mid = run(models[0], True, selector)
            ref, rid = run(models[1], False, selector)
            assert models[0].requests == models[1].requests == expected_requests(models[0], selector)
            if selector is None:
                assert moon.returncode == ref.returncode == 0
                entries = json.loads(moon.stdout)["destinations"]
                assert [entry["selector"] for entry in entries] == [0, 1, 2]
                assert entries[1]["configuration"] is None and entries[1]["error"]
                failed = entries[1]["type_response" if parameter == 18 else "address_response"]
                assert failed == {"completion": code, "raw": list(payload)}
                assert (entries[1]["address_response"] is None) == (parameter == 18)
                assert [entries[n]["configuration"] for n in (0, 2)] == [destination(models[0], n) for n in (0, 2)]
                assert ref.stdout == b"".join(projection(entries[n]["configuration"]) for n in (0, 2))
            else:
                assert moon.returncode > 0 and ref.returncode > 0 and not ref.stdout
            record(f"parameter-{parameter}.code-{code:02x}.size-{len(payload)}.{'all' if selector is None else 'single'}",
                   "PASS_ENTRY_FAILURE_CONTINUATION" if selector is None else "PASS_REJECTION_AND_SEQUENCE", [mid, rid],
                   scope="all retains raw failed entries and continues; single raises; CLI partial text contract remains separate")

    for name, kwargs, selector in [("out-of-range", {}, 255),
                                  ("count-denied", {"responses": {(17, 0): (b"", 0xd4)}}, 0),
                                  ("non-lan", {"info": (channel_info(14, 5), 0)}, None)]:
        models = [Alerts(**kwargs), Alerts(**kwargs)]
        moon, mid = run(models[0], True, selector)
        ref, rid = run(models[1], False, selector)
        assert moon.returncode > 0 and ref.returncode > 0 and not ref.stdout
        assert models[0].requests == models[1].requests == expected_requests(models[0], selector)
        record(name, "PASS_REJECTION_AND_SEQUENCE", [mid, rid])

    for channel, selector, timeout in [(0, None, 10000), (15, None, 10000), (14, -1, 10000), (14, 256, 10000), (14, None, 0)]:
        model = Alerts(channel=channel)
        moon, mid = run(model, True, selector, timeout=timeout)
        assert moon.returncode > 0 and not model.requests
        record(f"boundary.{channel}-{selector}-{timeout}", "PASS_MOON_BOUNDARY_ONLY", [mid])
    model = Alerts(responses={(17, 0): (b"\x11", 0)})
    moon, mid = run(model, True)
    assert moon.returncode > 0 and b"invalid response length" in moon.stdout + moon.stderr and len(model.requests) == 2
    record("incomplete-count", "PASS_MOON_BOUNDARY_ONLY", [mid], scope="required count byte; no reference tail bytes assumed")
    model = Alerts(delay=0.12)
    moon, mid = run(model, True, timeout=350)
    assert moon.returncode > 0 and b"operation did not complete" in moon.stdout + moon.stderr
    assert 1 <= len(model.requests) < 8 and not executions[mid]["trace"]["closed"] and executions[mid]["elapsed_seconds"] < 2
    record("deadline", "PASS_MOON_BOUNDARY_ONLY", [mid])

    assert len({leaf["id"] for leaf in leaves}) == len(leaves)
    summary = {status: sum(leaf["status"] == status for leaf in leaves) for status in sorted({leaf["status"] for leaf in leaves})}
    with open(args.output, "w") as output:
        json.dump({"scope": "LAN alert destination reads and named projections; synthetic suite17/User localhost; not full LAN/CLI parity",
                   "reference": reference, "implementation": reference_profile.implementation(args.moon_client),
                   "summary": summary, "leaves": leaves, "executions": executions}, output, indent=2)
        output.write("\n")
    print(f"PASS: {len(executions)} executions / {len(leaves)} leaves; {summary}")


if __name__ == "__main__":
    main()
