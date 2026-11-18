#!/usr/bin/env python3
"""Compare LAN channel discovery and read acquisition on a fixed localhost peer."""
import argparse
import json
import time

from diagnostics_check import execute
from lan_alert_check import Alerts, destination, projection as alert_projection
from lan_configuration_check import entries
from lan_ipv4_check import PRINT_ORDER, LanIpv4, config_value, projection, selected_output
from network_status_check import NetworkStatus, STATS, channel_info, stats_value, stats_projection
import reference_profile


class Discovery:
    def __init__(self, operation, *, target=3, infos=None, responses=None, delay=0):
        self.operation, self.target, self.delay = operation, target, delay
        self.infos = infos if infos is not None else {target: [(channel_info(14), 0)]}
        self.requests, self.info_indices = [], {}
        if operation == "configuration":
            self.data = LanIpv4(channel=target, responses=responses)
        elif operation == "alerts":
            self.data = Alerts(channel=target, count=0xf0, responses=responses)
        else:
            self.data = NetworkStatus(channel=target)

    def info(self, channel, index):
        replies = self.infos.get(channel, [(channel_info(channel, 5), 0)])
        return replies[min(index, len(replies) - 1)]

    def command(self, netfn, command, request):
        if (netfn, command) not in ((6, 0x42), (12, 2), (12, 4)):
            return None
        self.requests.append((netfn, command, request.hex()))
        if self.delay:
            time.sleep(self.delay)
        if (netfn, command) == (6, 0x42):
            assert len(request) == 1 and 1 <= request[0] <= 14
            index = self.info_indices.get(request[0], 0)
            self.info_indices[request[0]] = index + 1
            return self.info(request[0], index)
        return self.data.command(netfn, command, request)


def is_lan(reply):
    raw, code = reply
    return code == 0 and len(raw) == 9 and raw[1] & 127 in (4, 6)


def expected_requests(model, *, explicit=False, start=1):
    result, indices, found = [], {}, None

    def query(channel):
        result.append((6, 0x42, bytes([channel]).hex()))
        index = indices.get(channel, 0)
        indices[channel] = index + 1
        return is_lan(model.info(channel, index))

    if explicit:
        found = model.target
    else:
        for channel in range(max(1, start), 14):
            if query(channel):
                found = channel
                break
    if found is None or model.operation == "discover":
        return result, found
    for _ in range(1 if model.operation == "alerts" else 2):
        if not query(found):
            return result, found
    if model.operation == "configuration":
        for parameter in PRINT_ORDER:
            result.append((12, 2, bytes([found, parameter, 0, 0]).hex()))
            _, code = model.data.response(parameter)
            if code and parameter not in (20, 21):
                break
    elif model.operation == "stats":
        result.append((12, 4, bytes([found, 0]).hex()))
    else:
        result += [(12, 2, bytes([found, p, 0, 0]).hex()) for p in (17, 18, 19)]
    return result, found


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--moon-client", required=True)
    parser.add_argument("--output", required=True)
    reference_profile.add_arguments(parser)
    args = parser.parse_args()
    ipmitool, reference = reference_profile.resolve(args)
    executions, leaves = [], []

    def run(model, moon, *, timeout=10000, explicit=False, start=1, alias=False):
        operation = model.operation
        if moon:
            mode = (f"lan-discover:{timeout}:{start}" if operation == "discover" else
                    f"lan-{'configuration' if operation == 'configuration' else 'alerts' if operation == 'alerts' else 'stats'}:{model.target}:{timeout}"
                    if explicit else f"lan-auto-{operation}:{timeout}")
        else:
            mode = {"configuration": "lan printconf" if alias else "lan print", "alerts": "lan alert print", "stats": "lan stats get"}[operation]
        result, trace, elapsed = execute(args.moon_client if moon else ipmitool, mode, moon=moon, model=model, binary=True)
        allowed = {(6, 0x3b), (6, 0x3c), (6, 0x42), (12, 2), (12, 4)}
        if not moon:
            allowed |= {(6, 1), (0x2c, 0), (0x2c, 0x3e)}
        assert all((r["netfn"], r["command"]) in allowed for r in trace["commands"])
        reads = [(r["netfn"], r["command"], r["request_data"]) for r in trace["commands"]
                 if (r["netfn"], r["command"]) in ((6, 0x42), (12, 2), (12, 4))]
        assert reads == model.requests
        assert all(bytes.fromhex(r["request_data"])[1] == 0 for r in trace["commands"] if (r["netfn"], r["command"]) == (12, 4))
        assert trace["open_privilege"] == 2 and trace["rakp_role"] in (2, 0x12)
        if result.returncode == 0:
            assert trace["closed"]
        index = len(executions)
        executions.append({"id": index, "client": "moonipmi" if moon else "ipmitool", "argv": result.args,
                           "stdout_hex": result.stdout.hex(), "stderr_hex": result.stderr.hex(), "exit_code": result.returncode,
                           "trace": trace, "elapsed_seconds": elapsed})
        return result, index

    def record(name, status, ids, **detail):
        leaves.append({"id": "C04.discovery." + name, "status": status, "executions": ids, **detail})
        print(status, name, flush=True)

    def compare_success(model, moon, ref, ref_id):
        value = json.loads(moon.stdout)
        assert value["channel"] == model.target
        if model.operation == "configuration":
            assert value["configuration"] == entries(model.data)
            assert selected_output(ref.stdout) == projection(config_value(model.data))
            reference_reads = [r for r in executions[ref_id]["trace"]["commands"] if (r["netfn"], r["command"]) == (12, 2)]
            assert len(reference_reads) == len(PRINT_ORDER)
            for entry, response in zip(value["configuration"], reference_reads):
                assert response["completion"] == entry["completion"] == 0
                assert bytes.fromhex(response["response_data"]) == bytes(entry["raw"])
        elif model.operation == "stats":
            assert value["statistics"] == stats_value(STATS)
            assert ref.stdout == stats_projection(value["statistics"])
        else:
            alerts = value["alerts"]
            assert alerts["count"] == {"maximum_destination": 0, "revision": 17, "raw": [17, 240]}
            assert len(alerts["destinations"]) == 1 and alerts["destinations"][0]["error"] is None
            assert alerts["destinations"][0]["configuration"] == destination(model.data, 0)
            assert ref.stdout == alert_projection(alerts["destinations"][0]["configuration"])
        return value[model.operation if model.operation != "stats" else "statistics"]

    # All three read-only command paths, including unchanged explicit API output.
    for operation in ("configuration", "alerts", "stats"):
        models = [Discovery(operation), Discovery(operation)]
        moon, mid = run(models[0], True)
        ref, rid = run(models[1], False)
        assert moon.returncode == ref.returncode == 0 and not moon.stderr and not ref.stderr
        assert models[0].requests == models[1].requests == expected_requests(models[0])[0]
        value = compare_success(models[0], moon, ref, rid)
        record(operation, "PASS_DISCOVERY_AND_ACQUISITION", [mid, rid],
               scope="first LAN queried number and exact read order; selected values/raw projections, not full CLI")
        old_model = Discovery(operation)
        old, oid = run(old_model, True, explicit=True)
        assert old.returncode == 0 and json.loads(old.stdout) == value
        assert old_model.requests == expected_requests(old_model, explicit=True)[0]
        record("explicit." + operation, "PASS_EXISTING_EXPLICIT_API", [mid, oid])
        if operation == "configuration":
            alias_model = Discovery(operation)
            alias, aid = run(alias_model, False, alias=True)
            assert alias.returncode == 0 and alias.stdout == ref.stdout and alias_model.requests == models[1].requests
            record("printconf-alias", "PASS_REFERENCE_ALIAS", [mid, aid])

    mixed = {1: [(b"", 0x80)], 2: [(b"", 0xd4)], 3: [(bytes(8), 0)],
             4: [(bytes(10), 0)], 5: [(channel_info(14, 0x86), 0)]}
    for name, kwargs in [("first-match", {"target": 1, "infos": {1: [(channel_info(14), 0)], 3: [(channel_info(3), 0)]}}),
                         ("last-searchable", {"target": 13}), ("skip-failed-info", {"target": 5, "infos": mixed})]:
        models = [Discovery("configuration", **kwargs), Discovery("configuration", **kwargs)]
        moon, mid = run(models[0], True)
        ref, rid = run(models[1], False)
        assert moon.returncode == ref.returncode == 0 and not moon.stderr
        assert models[0].requests == models[1].requests == expected_requests(models[0])[0]
        compare_success(models[0], moon, ref, rid)
        record(name, "PASS_DISCOVERY_AND_ACQUISITION", [mid, rid],
               retained_difference="API does not render reference probe-error stderr" if name == "skip-failed-info" else None)

    for operation in ("configuration", "alerts", "stats"):
        # Channel 14 advertises LAN but is deliberately excluded by reference discovery.
        models = [Discovery(operation, target=14), Discovery(operation, target=14)]
        moon, mid = run(models[0], True)
        ref, rid = run(models[1], False)
        expected = [(6, 0x42, bytes([channel]).hex()) for channel in range(1, 14)]
        assert moon.returncode > 0 and ref.returncode > 0 and not ref.stdout
        assert models[0].requests == models[1].requests == expected
        record("no-match." + operation, "PASS_REJECTION_AND_SEQUENCE", [mid, rid])

    for name, kwargs in [
        ("medium-changed", {"infos": {3: [(channel_info(3), 0), (channel_info(3, 5), 0)]}}),
        ("second-check-denied", {"infos": {3: [(channel_info(3), 0), (channel_info(3), 0), (b"", 0xd4)]}}),
        ("parameter-denied", {"responses": {16: (b"", 0xd4)}}),
    ]:
        models = [Discovery("configuration", **kwargs), Discovery("configuration", **kwargs)]
        moon, mid = run(models[0], True)
        ref, rid = run(models[1], False)
        assert moon.returncode > 0 and ref.returncode > 0
        assert models[0].requests == models[1].requests == expected_requests(models[0])[0]
        assert bool(ref.stdout) == (name == "parameter-denied")
        record(name, "PASS_REJECTION_AND_SEQUENCE", [mid, rid],
               retained_difference="reference may retain partial text; API returns no partial configuration")

    for start, target, selected in [(0, 1, 1), (12, 13, 13), (14, 3, None), (255, 3, None), (1, 14, None)]:
        model = Discovery("discover", target=target)
        moon, mid = run(model, True, start=start)
        assert moon.returncode == 0 and json.loads(moon.stdout) == {"channel": selected}
        assert model.requests == expected_requests(model, start=start)[0]
        record(f"helper.start-{start}.target-{target}", "PASS_MOON_HELPER_ONLY", [mid])
    model = Discovery("configuration", delay=0.1)
    moon, mid = run(model, True, timeout=450)
    assert moon.returncode > 0 and b"operation did not complete" in moon.stdout + moon.stderr
    assert 3 <= len(model.requests) <= 5 and model.requests == expected_requests(model)[0][:len(model.requests)]
    assert not executions[mid]["trace"]["closed"] and executions[mid]["elapsed_seconds"] < 2
    record("shared-deadline", "PASS_MOON_BOUNDARY_ONLY", [mid], scope="deadline includes discovery; it does not reset before acquisition")
    for operation in ("configuration", "alerts", "stats", "discover"):
        model = Discovery(operation)
        moon, mid = run(model, True, timeout=0)
        assert moon.returncode > 0 and not model.requests
        record("invalid-deadline." + operation, "PASS_MOON_BOUNDARY_ONLY", [mid])

    assert len({leaf["id"] for leaf in leaves}) == len(leaves)
    summary = {status: sum(leaf["status"] == status for leaf in leaves) for status in sorted({leaf["status"] for leaf in leaves})}
    with open(args.output, "w") as output:
        json.dump({"scope": "LAN discovery on one synthetic suite17/User localhost peer and existing read acquisition; no network scanning or full CLI parity",
                   "reference": reference, "implementation": reference_profile.implementation(args.moon_client),
                   "summary": summary, "leaves": leaves, "executions": executions}, output, indent=2)
        output.write("\n")
    print(f"PASS: {len(executions)} executions / {len(leaves)} leaves; {summary}")


if __name__ == "__main__":
    main()
