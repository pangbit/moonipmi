#!/usr/bin/env python3
"""Compare typed LAN cipher/policy reads with selected ipmitool lan-print fields."""
import argparse
from collections import Counter
import json
from pathlib import Path

from diagnostics_check import execute
from lan_ipv4_check import DATA, PRINT_ORDER, LanIpv4, requests
import reference_profile


LEGEND = ["    X=Cipher Suite Unused", "    c=CALLBACK", "    u=USER", "    o=OPERATOR", "    a=ADMIN", "    O=OEM"]


def field(model, selector):
    raw, code = model.response(selector)
    assert code == 0
    return {"parameter": selector, "revision": raw[0], "data": list(raw[1:]), "raw": list(raw)}


def expected(model, mode):
    if mode == "lan-ciphers":
        count, ids, privileges = [field(model, selector) for selector in (22, 23, 24)]
        n, data = count["data"][0], privileges["data"]
        levels = [(data[1 + index // 2] >> (4 * (index % 2))) & 15 for index in range(15)]
        return {"count_field": count, "advertised_count": n, "reserved": ids["data"][0], "ids": ids["data"][1:1 + min(n, 16)],
                "ids_field": ids, "privilege_reserved": data[0], "maximum_privileges": levels,
                "unused_high_nibble": data[8] >> 4, "symbols": "".join("XcuoaO"[v] if v < 6 else "X" for v in levels),
                "privileges_field": privileges}
    value = field(model, 26)
    data = value["data"]
    return {"threshold": data[1], "disable_on_invalid_password": bool(data[0] & 1),
            "attempt_count_reset_seconds": (data[2] | (data[3] << 8)) * 10,
            "user_lockout_seconds": (data[4] | (data[5] << 8)) * 10, "field": value}


def projection(value, mode):
    if mode == "lan-ciphers":
        lines = [("RMCP+ Cipher Suites", ",".join(map(str, value["ids"]))), ("Cipher Suite Priv Max", value["symbols"])]
        lines += [("", label) for label in LEGEND]
    else:
        lines = [("Bad Password Threshold", str(value["threshold"])),
                 ("Invalid password disable", "yes" if value["disable_on_invalid_password"] else "no"),
                 ("Attempt Count Reset Int.", str(value["attempt_count_reset_seconds"])),
                 ("User Lockout Interval", str(value["user_lockout_seconds"]))]
    return "".join(f"{label:<24}: {text}\n" for label, text in lines).encode()


def selected(stdout, mode):
    # Select the exact complete suffix section, not the secret-bearing prefix.
    start = b"RMCP+ Cipher Suites" if mode == "lan-ciphers" else b"Bad Password Threshold"
    section = stdout[stdout.index(start):]
    if mode == "lan-ciphers":
        section = section[:section.index(b"Bad Password Threshold")]
    return section


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--moon-client", required=True)
    parser.add_argument("--output", required=True)
    reference_profile.add_arguments(parser)
    args = parser.parse_args()
    ipmitool, reference = reference_profile.resolve(args)
    executions, leaves = [], []

    def run(model, moon, mode, *, timeout=10000, raw=None):
        command = (f"lan-parameter:{model.channel}:{raw}" if raw is not None else f"{mode}:{model.channel}:{timeout}") if moon else (
            f"raw 12 2 {model.channel} {raw} 0 0" if raw is not None else f"lan print {model.channel}")
        result, trace, elapsed = execute(args.moon_client if moon else ipmitool, command, moon=moon, model=model, binary=True)
        allowed = {(6, 0x3b), (6, 0x3c), (6, 0x42), (12, 2)}
        if not moon:
            allowed |= {(6, 1), (0x2c, 0), (0x2c, 0x3e)}
        assert all((row["netfn"], row["command"]) in allowed for row in trace["commands"])
        reads = [(row["netfn"], row["command"], row["request_data"]) for row in trace["commands"]
                 if (row["netfn"], row["command"]) in ((6, 0x42), (12, 2))]
        assert reads == model.requests
        if moon:
            selectors = [raw] if raw is not None else [22, 23, 24] if mode == "lan-ciphers" else [26]
            assert reads == requests(model.channel, selectors[:len(reads)], preflight=False)
            assert all(bytes.fromhex(row[2])[1] != 16 for row in reads), "new API must not read SNMP"
        assert trace["open_privilege"] == 2 and trace["rakp_role"] == (2 if moon else 0x12)
        if result.returncode == 0:
            assert trace["closed"] and not result.stderr
        index = len(executions)
        executions.append({"id": index, "client": "moonipmi" if moon else "ipmitool", "argv": result.args,
                           "stdout_hex": result.stdout.hex(), "stderr_hex": result.stderr.hex(), "exit_code": result.returncode,
                           "trace": trace, "elapsed_seconds": elapsed})
        return result, index

    def record(name, status, ids, **details):
        leaves.append({"id": "C04.lan-policy." + name, "status": status, "executions": ids, **details})
        print(status, name, flush=True)

    def responses(values, revisions=None):
        return {selector: (bytes([(revisions or {}).get(selector, 0xfe)]) + data, 0) for selector, data in values.items()}

    base = {22: b"\x04", 23: b"\xe7\x00\x01\x02\x03", 24: b"\xa5\x10\x32\x54\x76\x98\xba\xdc\xfe"}
    cases = [(f"count-{count}", "lan-ciphers", {**base, 22: bytes([count]), 23: b"\xe7" + bytes(range(min(count, 16)))}, 14, None)
             for count in (0, 1, 15, 16, 17, 255)]
    cases += [("unused-tail", "lan-ciphers", {**base, 22: b"\x01", 23: b"\x00\xff" + bytes(range(15))}, 14, None),
              ("duplicate-ids", "lan-ciphers", {**base, 23: b"\xff\xff\x80\xff\x00"}, 14, None),
              ("privileges-zero", "lan-ciphers", {**base, 24: bytes(9)}, 14, None),
              ("privileges-reserved", "lan-ciphers", {**base, 24: bytes([255]) * 9}, 14, None),
              ("privileges-mixed", "lan-ciphers", base, 14, None),
              ("channel-1-revisions", "lan-ciphers", base, 1, {22: 0, 23: 1, 24: 255})]
    cases += [(name, "lan-password-policy", {26: data}, channel, None) for name, data, channel in [
        ("password-zero", bytes(6), 14), ("password-max", bytes([255]) * 6, 14),
        ("password-reserved-flags", b"\xfe\xa5\x01\x80\xff\x7f", 14),
        ("password-threshold-only", b"\x01\x80\x00\x00\x00\x00", 14),
        ("password-byte-order", b"\x81\x01\x23\x01\x01\x80", 14),
        ("password-channel-1", b"\x01\x03\x01\x00\x00\x01", 1)]]
    for name, mode, values, channel, revisions in cases:
        models = [LanIpv4(channel=channel, responses=responses(values, revisions)) for _ in range(2)]
        moon, mid = run(models[0], True, mode)
        ref, rid = run(models[1], False, mode)
        assert moon.returncode == ref.returncode == 0
        value = json.loads(moon.stdout)
        assert value == expected(models[0], mode) and projection(value, mode) == selected(ref.stdout, mode)
        assert models[1].requests == requests(channel, PRINT_ORDER)
        # Every raw/revision byte in the typed result is also observed on the
        # reference wire; the text comparison remains a selected-field projection.
        selectors = [22, 23, 24] if mode == "lan-ciphers" else [26]
        ref_fields = {row["request_data"][2:4]: row["response_data"] for row in executions[rid]["trace"]["commands"] if (row["netfn"], row["command"]) == (12, 2)}
        for selector in selectors:
            assert bytes.fromhex(ref_fields[f"{selector:02x}"]) == models[0].response(selector)[0]
        record(name, "PASS_TYPED_FIELD_AND_TEXT_PROJECTION", [mid, rid], typed=value,
               scope="SDK fields versus selected reference suffix text; not actual lan-print CLI output or whole-session request parity")

    for selector in (24, 26):
        data = bytes([255]) + DATA[selector] + b"\xaa"
        models = [LanIpv4(responses={selector: (data, 0)}) for _ in range(2)]
        moon, mid = run(models[0], True, "lan-ciphers", raw=selector)
        ref, rid = run(models[1], False, "lan-ciphers", raw=selector)
        assert moon.returncode == ref.returncode == 0 and bytes.fromhex(ref.stdout.decode()) == data
        assert json.loads(moon.stdout) == field(models[0], selector)
        record(f"raw-regression-{selector}", "PASS_RAW_RESPONSE_AND_READS", [mid, rid])

    for name, mode, selector, data in [
        ("ids-extra", "lan-ciphers", 23, bytes(18)),
        ("privileges-extra", "lan-ciphers", 24, bytes(10)),
        ("password-extra", "lan-password-policy", 26, bytes(7))]:
        values = {**base, selector: data}
        models = [LanIpv4(responses=responses(values)) for _ in range(2)]
        moon, mid = run(models[0], True, mode)
        ref, rid = run(models[1], False, mode)
        assert moon.returncode != 0 and ref.returncode == 0
        assert b"invalid" in moon.stdout + moon.stderr or b"require" in moon.stdout + moon.stderr
        label = {23: "RMCP+ Cipher Suites", 24: "Cipher Suite Priv Max", 26: "Bad Password Threshold"}[selector]
        unavailable = "None" if selector == 23 else "Not Available"
        assert f"{label:<24}: {unavailable}\n".encode() in ref.stdout
        record(name, "DIFFERENCE_RETAINED", [mid, rid], reason="typed decoder rejects non-normal layout; reference prints None/Not Available and continues; raw API unchanged")
    for selector in (22, 23, 24, 26):
        mode = "lan-ciphers" if selector != 26 else "lan-password-policy"
        overrides = responses(base)
        overrides[selector] = (b"", 0xd4)
        models = [LanIpv4(responses=overrides) for _ in range(2)]
        moon, mid = run(models[0], True, mode)
        ref, rid = run(models[1], False, mode)
        assert moon.returncode != 0 and ref.returncode != 0 and ref.stdout
        assert b"completion code 212" in moon.stdout + moon.stderr
        assert models[1].requests == requests(14, PRINT_ORDER[:PRINT_ORDER.index(selector) + 1])
        assert not executions[mid]["trace"]["closed"] and executions[rid]["trace"]["closed"]
        record(f"completion-{selector}", "DIFFERENCE_RETAINED", [mid, rid], reason="SDK has no partial result; reference keeps earlier lan-print text and remotely closes; diagnostics differ")

    local = [("missing-counted-id", "lan-ciphers", responses({**base, 22: b"\x02", 23: b"\x00\x11"}), 14, 10000),
             ("missing-reserved", "lan-ciphers", responses({**base, 23: b""}), 14, 10000),
             ("missing-count", "lan-ciphers", responses({**base, 22: b""}), 14, 10000),
             ("short-privileges", "lan-ciphers", responses({**base, 24: bytes(8)}), 14, 10000),
             ("short-password-policy", "lan-password-policy", responses({26: bytes(5)}), 14, 10000),
             ("channel-zero", "lan-ciphers", responses(base), 0, 10000),
             ("channel-fifteen", "lan-ciphers", responses(base), 15, 10000),
             ("deadline-zero", "lan-ciphers", responses(base), 14, 0),
             ("deadline-too-large", "lan-ciphers", responses(base), 14, 60001),
             ("password-channel-zero", "lan-password-policy", responses({26: bytes(6)}), 0, 10000)]
    for name, mode, overrides, channel, timeout in local:
        model = LanIpv4(channel=channel, responses=overrides)
        result, mid = run(model, True, mode, timeout=timeout)
        assert result.returncode != 0 and not executions[mid]["trace"]["closed"]
        record(name, "PASS_MOON_LOCAL_BOUNDARY_ONLY", [mid], reason="no reference unchecked counted/short-tail values are assumed")
    model = LanIpv4(responses=responses(base), delay=0.12)
    result, mid = run(model, True, "lan-ciphers", timeout=150)
    assert result.returncode != 0 and b"operation did not complete" in result.stdout + result.stderr
    assert 1 <= len(model.requests) < 3 and executions[mid]["elapsed_seconds"] < 2
    assert not executions[mid]["trace"]["closed"]
    record("shared-deadline", "PASS_MOON_LOCAL_BOUNDARY_ONLY", [mid])

    assert len(cases) == 18 and len(executions) == 65 and len(leaves) == len({x["id"] for x in leaves}) == 38
    report = {"scope": "SDK LAN cipher IDs/privileges/bad-password policy plus selected reference suffix text; only synthetic loopback; not a lan-print CLI or secret/partial-output decision",
              "reference": reference, "implementation": reference_profile.implementation(args.moon_client),
              "summary": dict(Counter(x["status"] for x in leaves)), "leaves": leaves, "executions": executions}
    Path(args.output).write_text(json.dumps(report, indent=2) + "\n")
    print(f"PASS: {len(executions)} executions / {len(leaves)} leaves; {report['summary']}")


if __name__ == "__main__":
    main()
