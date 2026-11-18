#!/usr/bin/env python3
"""Compare selected IPv4 LAN reads against fixed ipmitool print/raw on localhost."""
import argparse
import json
import time

from diagnostics_check import execute
from network_status_check import channel_info
import reference_profile

SELECTED = [4, 3, 6, 5, 12, 13, 14, 15, 20, 21]
PRINT_ORDER = [0, 1, 2, 4, 3, 6, 5, 16, 7, 10, 11, 12, 13, 14, 15, 20, 21, 22, 23, 24, 26]
DATA = {0: b"\x00", 1: b"\x3f", 2: bytes([1, 2, 4, 16, 32]), 4: b"\xf2", 3: bytes([192, 0, 2, 10]),
        6: bytes([255, 255, 255, 0]), 5: bytes.fromhex("020000000010"),
        16: b"fixture-public".ljust(18, b"\0"), 7: bytes.fromhex("40a05e"), 10: b"\x03", 11: b"\x03",
        12: bytes([192, 0, 2, 1]), 13: bytes.fromhex("020000000001"),
        14: bytes([198, 51, 100, 1]), 15: bytes.fromhex("020000000002"),
        20: bytes.fromhex("3492"), 21: b"\xfd", 22: b"\x00", 23: bytes(17), 24: bytes(9), 26: bytes(6)}
LABELS = ["IP Address Source", "IP Address", "Subnet Mask", "MAC Address", "Default Gateway IP",
          "Default Gateway MAC", "Backup Gateway IP", "Backup Gateway MAC", "802.1q VLAN ID", "802.1q VLAN Priority"]


class LanIpv4:
    def __init__(self, *, channel=14, responses=None, revision=0x11, infos=None, delay=0):
        self.channel, self.responses, self.revision = channel, responses or {}, revision
        self.infos = infos if infos is not None else [(channel_info(channel & 15), 0)]
        self.delay, self.requests, self.info_index = delay, [], 0

    def response(self, p):
        return self.responses.get(p, (bytes([self.revision]) + DATA[p], 0))

    def command(self, netfn, command, request):
        if (netfn, command) not in ((6, 0x42), (12, 2)):
            return None
        self.requests.append((netfn, command, request.hex()))
        if self.delay:
            time.sleep(self.delay)
        if netfn == 6:
            assert request == bytes([self.channel])
            result = self.infos[min(self.info_index, len(self.infos)-1)]
            self.info_index += 1
            return result
        assert len(request) == 4 and request[0] == self.channel and request[2:] == b"\0\0"
        assert request[1] in PRINT_ORDER
        return self.response(request[1])


def field(p, raw):
    return {"parameter": p, "revision": raw[0], "data": list(raw[1:1+len(DATA[p])]), "raw": list(raw)}


def config_value(model):
    entries = []
    for p in SELECTED:
        raw, code = model.response(p)
        entries.append({"parameter": p, "completion": code, "field": field(p, raw) if code == 0 else None, "raw": list(raw)})
    d = {e["parameter"]: bytes(e["field"]["data"]) for e in entries if e["field"] is not None}
    return {"source": d[4][0] & 15, "address": list(d[3]), "subnet": list(d[6]), "mac": list(d[5]),
            "gateway": list(d[12]), "gateway_mac": list(d[13]), "backup_gateway": list(d[14]), "backup_gateway_mac": list(d[15]),
            "vlan": {"enabled": bool(d[20][1] & 128), "id": int.from_bytes(d[20], "little") & 4095} if 20 in d else None,
            "priority": d[21][0] & 7 if 21 in d else None, "parameters": entries}


def projection(c):
    ip = lambda d: ".".join(map(str, d))
    mac = lambda d: ":".join(f"{b:02x}" for b in d)
    values = [(["Unspecified", "Static Address", "DHCP Address", "BIOS Assigned Address"][c["source"]] if c["source"] < 4 else "Other"),
              ip(c["address"]), ip(c["subnet"]), mac(c["mac"]), ip(c["gateway"]), mac(c["gateway_mac"]),
              ip(c["backup_gateway"]), mac(c["backup_gateway_mac"])]
    values += [None if c["vlan"] is None else str(c["vlan"]["id"]) if c["vlan"]["enabled"] else "Disabled",
               None if c["priority"] is None else str(c["priority"])]
    return "".join(f"{label:24}: {value}\n" for label, value in zip(LABELS, values) if value is not None).encode()


def selected_output(stdout):
    labels = {label.encode() for label in LABELS}
    lines = [line for line in stdout.splitlines(keepends=True) if line.split(b":", 1)[0].strip() in labels]
    assert len({line.split(b":", 1)[0].strip() for line in lines}) == len(lines)
    return b"".join(lines)


def requests(channel, parameters, preflight=True):
    checks = [(6, 0x42, bytes([channel]).hex())] * 2 if preflight else []
    return checks + [(12, 2, bytes([channel, p, 0, 0]).hex()) for p in parameters]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--moon-client", required=True)
    parser.add_argument("--output", required=True)
    reference_profile.add_arguments(parser)
    args = parser.parse_args()
    ipmitool, reference = reference_profile.resolve(args)
    executions, leaves = [], []

    def run(model, moon, *, parameter=None, csv=False, alias=False, timeout=10000):
        if moon:
            command = f"lan-ipv4:{model.channel}:{timeout}" if parameter is None else f"lan-ipv4-parameter:{model.channel}:{parameter}"
        elif parameter is not None:
            command = f"raw 12 2 {model.channel} {parameter} 0 0"
        else:
            command = f"lan {'printconf' if alias else 'print'} {model.channel}"
        if not moon and csv:
            command = "-c " + command
        result, trace, elapsed = execute(args.moon_client if moon else ipmitool, command, moon=moon, model=model, binary=True)
        allowed = {(6, 0x3b), (6, 0x3c), (6, 0x42), (12, 2)}
        if not moon:
            allowed |= {(6, 1), (0x2c, 0), (0x2c, 0x3e)}
        assert all((r["netfn"], r["command"]) in allowed for r in trace["commands"])
        reads = [(r["netfn"], r["command"], r["request_data"]) for r in trace["commands"] if (r["netfn"], r["command"]) in ((6, 0x42), (12, 2))]
        assert reads == model.requests
        if moon:
            assert all(bytes.fromhex(r[2])[1] in SELECTED for r in reads if r[:2] == (12, 2)), "unselected parameter read"
        index = len(executions)
        executions.append({"id": index, "client": "moonipmi" if moon else "ipmitool", "argv": result.args,
                           "stdout_hex": result.stdout.hex(), "stderr_hex": result.stderr.hex(),
                           "stdout_utf8_escaped": result.stdout.decode("utf-8", "backslashreplace"),
                           "stderr_utf8_escaped": result.stderr.decode("utf-8", "backslashreplace"),
                           "exit_code": result.returncode, "trace": trace, "elapsed_seconds": elapsed})
        if result.returncode == 0:
            assert trace["closed"] and not result.stderr, (command, result.stderr)
        return result, index

    def record(name, status, ids, **detail):
        leaves.append({"id": "C04.ipv4." + name, "status": status, "executions": ids, **detail})
        print(status, name, flush=True)

    cases = [("basic", {}), ("revision-zero", {"revision": 0}), ("revision-max", {"revision": 255}),
             ("mixed-revisions", {"responses": {p: (bytes([p]) + DATA[p], 0) for p in SELECTED}}),
             ("other-lan", {"infos": [(channel_info(14, 6), 0)]}),
             ("reported-channel-mismatch", {"infos": [(channel_info(1), 0)]})]
    cases += [(f"source-{n}", {"responses": {4: (bytes([17, n | 0xf0]), 0)}}) for n in range(16)]
    cases += [(f"priority-{n}", {"responses": {21: (bytes([17, n | 0xf8]), 0)}}) for n in range(8)]
    cases += [(f"vlan-{enabled}-{n}", {"responses": {20: (bytes([17, n & 255, (n >> 8) | 0x70 | (128 if enabled else 0)]), 0)}})
              for enabled, n in ((False, 0), (False, 4095), (True, 0), (True, 1), (True, 4094), (True, 4095))]
    cases += [(f"address-byte-{b}", {"responses": {p: (bytes([17]) + bytes([b])*len(DATA[p]), 0) for p in (3, 5, 6, 12, 13, 14, 15)}}) for b in (0, 255)]
    cases += [(f"channel-{c}", {"channel": c}) for c in (1, 11, 12, 13)]
    for name, kwargs in cases:
        model = LanIpv4(**kwargs)
        moon, mid = run(model, True)
        assert moon.returncode == 0 and json.loads(moon.stdout) == config_value(model)
        assert model.requests == requests(model.channel, SELECTED)
        modes = [(False, False), (True, False), (False, True)] if name == "basic" else [(False, False)]
        for csv, alias in modes:
            model = LanIpv4(**kwargs)
            ref, rid = run(model, False, csv=csv, alias=alias)
            assert ref.returncode == 0 and selected_output(ref.stdout) == projection(json.loads(moon.stdout))
            assert model.requests == requests(model.channel, PRINT_ORDER)
            record(f"configuration.{name}.{'csv' if csv else 'alias' if alias else 'text'}", "PASS_SELECTED_FIELD_PROJECTION", [mid, rid],
                   scope="only ten address/gateway/VLAN fields; full reference stdout and extra requests retained; not full lan print equivalence")

    for p in SELECTED:
        for revision in (0, 17, 255):
            model = LanIpv4(revision=revision)
            moon, mid = run(model, True, parameter=p)
            assert moon.returncode == 0 and json.loads(moon.stdout) == field(p, model.response(p)[0])
            assert model.requests == requests(model.channel, [p], False)
            model = LanIpv4(revision=revision)
            ref, rid = run(model, False, parameter=p)
            assert ref.returncode == 0 and bytes.fromhex(ref.stdout.decode()) == bytes(json.loads(moon.stdout)["raw"])
            assert model.requests == requests(model.channel, [p], False)
            record(f"parameter-{p}.revision-{revision}", "PASS_RAW_PROJECTION", [mid, rid])

    for p in (20, 21):
        for code in (0x80, 0xc9, 0xcc, 0xd4, 255):
            kwargs = {"responses": {p: (b"\xaa\xbb", code)}}
            model = LanIpv4(**kwargs)
            moon, mid = run(model, True)
            assert moon.returncode == 0 and json.loads(moon.stdout) == config_value(model)
            for csv in (False, True):
                model = LanIpv4(**kwargs)
                ref, rid = run(model, False, csv=csv)
                assert ref.returncode == 0 and selected_output(ref.stdout) == projection(json.loads(moon.stdout))
                assert model.requests == requests(model.channel, PRINT_ORDER)
                record(f"optional-{p}.completion-{code:02x}.{'csv' if csv else 'text'}", "PASS_SELECTED_FIELD_PROJECTION", [mid, rid],
                       scope="named print omits failed optional field; API preserves exact completion/data and distinguishes unavailable from disabled")
            moon, mid = run(LanIpv4(**kwargs), True, parameter=p)
            ref, rid = run(LanIpv4(**kwargs), False, parameter=p)
            assert moon.returncode > 0 and ref.returncode > 0 and f"completion code {code}".encode() in moon.stdout + moon.stderr
            record(f"parameter-{p}.completion-{code:02x}", "PASS_REJECTION_PROJECTION", [mid, rid])

    for p in (4, 3, 13, 15):
        for code in (0x80, 0xc9, 0xcc, 0xd4):
            kwargs = {"responses": {p: (b"", code)}}
            models = [LanIpv4(**kwargs), LanIpv4(**kwargs)]
            moon, mid = run(models[0], True)
            ref, rid = run(models[1], False)
            assert moon.returncode > 0 and ref.returncode > 0 and f"completion code {code}".encode() in moon.stdout + moon.stderr
            assert not moon.stdout.startswith(b"{") and ref.stdout
            assert models[0].requests == requests(14, SELECTED[:SELECTED.index(p)+1])
            assert models[1].requests == requests(14, PRINT_ORDER[:PRINT_ORDER.index(p)+1])
            expected_prefix = projection(config_value(LanIpv4())).splitlines(keepends=True)[:SELECTED.index(p)]
            assert selected_output(ref.stdout) == b"".join(expected_prefix)
            record(f"configuration.parameter-{p}.completion-{code:02x}", "DIVERGENT_PARTIAL_OUTPUT", [mid, rid])

    for p in (3, 5, 20, 21):
        normal = bytes([17]) + DATA[p]
        for size in (0, len(normal)-1, len(normal)+1):
            raw = (normal + b"\xaa")[:size]
            kwargs = {"responses": {p: (raw, 0)}}
            moon, mid = run(LanIpv4(**kwargs), True)
            ref, rid = run(LanIpv4(**kwargs), False)
            assert ref.returncode == 0
            if size > len(normal):
                assert moon.returncode == 0 and json.loads(moon.stdout) == config_value(LanIpv4(**kwargs))
                assert selected_output(ref.stdout) == projection(json.loads(moon.stdout))
            else:
                assert moon.returncode > 0 and b"invalid response length" in moon.stdout + moon.stderr
            record(f"configuration.parameter-{p}.length-{size}", "PASS_SELECTED_FIELD_PROJECTION" if size > len(normal) else "OBSERVED_REFERENCE_SHORT_RESPONSE", [mid, rid],
                   scope="short-response values beyond supplied bytes are recorded without assuming stability")

    # A full print has additional failure points that the explicitly selected API
    # does not query. Keep this scope difference visible rather than count a pass.
    for p in (0, 16, 22):
        kwargs = {"responses": {p: (b"", 0xd4)}}
        model = LanIpv4(**kwargs)
        moon, mid = run(model, True)
        assert moon.returncode == 0 and model.requests == requests(14, SELECTED)
        model = LanIpv4(**kwargs)
        ref, rid = run(model, False)
        assert ref.returncode > 0 and model.requests == requests(14, PRINT_ORDER[:PRINT_ORDER.index(p)+1])
        record(f"full-print.unselected-{p}-denied", "DIVERGENT_READ_SCOPE", [mid, rid], scope="full lan print is still not implemented")

    for name, infos, count, message in [
        ("first-non-lan", [(channel_info(14, 5), 0)], 1, b"not a LAN channel"),
        ("second-non-lan", [(channel_info(14), 0), (channel_info(14, 1), 0)], 2, b"not a LAN channel"),
        ("info-short", [(bytes(8), 0)], 1, b"Channel Info must contain"),
        ("info-denied", [(b"", 0xd4)], 1, b"completion code 212"),
    ]:
        models = [LanIpv4(infos=infos), LanIpv4(infos=infos)]
        moon, mid = run(models[0], True)
        ref, rid = run(models[1], False)
        assert moon.returncode > 0 and ref.returncode > 0 and not ref.stdout
        assert message in moon.stdout + moon.stderr and models[0].requests == models[1].requests
        assert len(models[0].requests) == count
        record("preflight." + name, "PASS_REJECTION_PROJECTION", [mid, rid])

    for channel in (-1, 0, 15, 256):
        for parameter in (None, 3):
            model = LanIpv4(channel=channel)
            moon, mid = run(model, True, parameter=parameter)
            assert moon.returncode > 0 and b"LAN IPv4 channel" in moon.stdout + moon.stderr and not model.requests
            record(f"boundary.channel-{channel}.{'configuration' if parameter is None else 'parameter'}", "PASS_MOON_BOUNDARY_ONLY", [mid])
    for timeout in (0, 60001):
        model = LanIpv4()
        moon, mid = run(model, True, timeout=timeout)
        assert moon.returncode > 0 and b"overall timeout" in moon.stdout + moon.stderr and not model.requests
        record(f"boundary.timeout-{timeout}", "PASS_MOON_BOUNDARY_ONLY", [mid])
    for delay in (0.12, 0.22):
        model = LanIpv4(delay=delay)
        moon, mid = run(model, True, timeout=200)
        assert moon.returncode > 0 and b"operation did not complete" in moon.stdout + moon.stderr
        assert not moon.stdout.startswith(b"{") and not executions[mid]["trace"]["closed"]
        assert 1 <= len(model.requests) <= 2 and model.requests == requests(14, [])[:len(model.requests)]
        assert 0.15 <= executions[mid]["elapsed_seconds"] < 2
        record(f"boundary.deadline-{delay}", "PASS_MOON_BOUNDARY_ONLY", [mid])

    assert len({r["id"] for r in leaves}) == len(leaves)
    summary = {s: sum(r["status"] == s for r in leaves) for s in sorted({r["status"] for r in leaves})}
    with open(args.output, "w") as out:
        json.dump({"scope": "ten selected IPv4/gateway/VLAN reads; full lan print remains incomplete; synthetic suite17/User localhost only",
                   "reference": reference, "implementation": reference_profile.implementation(args.moon_client),
                   "summary": summary, "leaves": leaves, "executions": executions}, out, indent=2)
        out.write("\n")
    print(f"RESULT: {summary}; {len(executions)} executions; selected projections only; no real device contacted")


if __name__ == "__main__":
    main()
