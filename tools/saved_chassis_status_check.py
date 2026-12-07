"""Verify saved chassis status and compare the full view to ipmitool in memory."""

import argparse
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile


def check_saved_chassis_status(cli, fixtures, work):
    def run(path):
        result = subprocess.run([cli, "chassis", "decode-status", path],
                                capture_output=True, text=True, timeout=10)
        return result.returncode, result.stdout, result.stderr

    def check(path, power, past, policy):
        expected = (f"Saved Get Chassis Status\nPower when captured: {power}\n"
                    f"Last power event flags: {past}\nReported policy on AC return: {policy}\n")
        observed = run(path)
        if observed != (0, expected, ""):
            raise SystemExit(f"Unexpected saved chassis power report: {observed!r}")

    check(fixtures / "on-after-loss.rsp", "on", "AC failed", "previous")
    check(fixtures / "off-after-fault.rsp", "off", "power-down due to power fault", "always-on")
    reply = work / "status.rsp"
    for data, power, past, policy in (
        ("04 01 00 21 01 00 00", "on", "AC failed", "previous"),
        ("04 01 00 60 00 00", "off", "none reported", "unknown"),
        ("04 01 00 01 0b 00", "on", "AC failed, power-down due to overload, power-down due to power fault", "always-off"),
        ("04 01 00 00 10 00", "off", "other reported event", "always-off"),
    ):
        reply.write_bytes(bytes.fromhex(data))
        check(reply, power, past, policy)
    reply.write_bytes(bytes.fromhex("04 01 c1"))
    expected_error = "moonipmi: Get Chassis Status failed (completion code 193)\n"
    if run(reply) != (1, "", expected_error):
        raise SystemExit("Expected the saved completion code and empty stdout")


def chassis_report(power, policy, events, *, faults=False, buttons=()):
    fault = "true" if faults else "false"
    active = "active" if faults else "inactive"
    fields = [
        ("System Power", power), ("Power Overload", fault), ("Power Interlock", active),
        ("Main Power Fault", fault), ("Power Control Fault", fault),
        ("Power Restore Policy", policy), ("Last Power Event", events),
        ("Chassis Intrusion", active), ("Front-Panel Lockout", active),
        ("Drive Fault", fault), ("Cooling/Fan Fault", fault), *buttons,
    ]
    return "".join(f"{label:<21}: {value}\n" for label, value in fields)


def check_full_reference(profile, work, cases):
    example = Path(__file__).resolve().parents[1] / "examples/power_supply_replacement"
    sys.path.insert(0, str(example))
    from reference import build_reference
    from replay import repository_info

    base = json.loads((example / "snapshots.json").read_text())
    info = repository_info(len(base["sdr_records"]))
    env = {"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC"}
    for name, reply, expected in cases:
        case_dir = work / name
        case_dir.mkdir()
        fixture = {**base, "chassis_status": reply[3:].hex()}
        adapter = build_reference(profile, case_dir, fixture, info, require_bound_archives=True)
        result = subprocess.run([adapter, "chassis", "status"], env=env,
                                capture_output=True, text=True, timeout=10)
        if (result.returncode, result.stdout, result.stderr) != (0, expected, ""):
            raise SystemExit(f"ipmitool 1.8.19 / {name}: {result!r}")
    print(f"Passed {len(cases)} in-memory ipmitool 1.8.19 chassis status cases.", flush=True)


def check_saved_full_status(cli, fixtures, work, reference_profile):
    cases = (
        ("no-panel-byte", (fixtures / "on-after-loss.rsp").read_bytes(),
         chassis_report("on", "previous", "ac-failed ")),
        ("zero-panel-byte", (fixtures / "off-after-fault.rsp").read_bytes(),
         chassis_report("off", "always-on", "fault ", buttons=(("Front Panel Control", "none"),))),
        ("faults-and-buttons", bytes.fromhex("04 01 00 3f 1f 0f a8"),
         chassis_report("on", "previous", "ac-failed overload interlock fault command", faults=True, buttons=(
             ("Sleep Button Disable", "allowed"), ("Diag Button Disable", "not allowed"),
             ("Reset Button Disable", "allowed"), ("Power Button Disable", "not allowed"),
             ("Sleep Button Disabled", "true"), ("Diag Button Disabled", "false"),
             ("Reset Button Disabled", "false"), ("Power Button Disabled", "false"),
         ))),
    )
    if reference_profile is not None:
        check_full_reference(reference_profile, work, cases)

    path = work / "full status.rsp"

    def run(*args, options=()):
        result = subprocess.run([cli, *options, "chassis", "decode-status", path, *args],
                                capture_output=True, text=True, timeout=10)
        return result.returncode, result.stdout, result.stderr

    for name, reply, expected in cases:
        path.write_bytes(reply)
        observed = run("full")
        if observed != (0, "Saved Get Chassis Status\n" + expected, ""):
            raise SystemExit(f"MoonIPMI full status / {name}: {observed!r}")

    for reply, error in (
        ("04 01 c1", "Get Chassis Status failed (completion code 193)"),
        ("04 01 00 21 01", "Get Chassis Status payload must contain 3 or 4 bytes"),
        ("04 07 00 21 01 00", "expected a saved direct LUN-0 Get Chassis Status reply"),
    ):
        path.write_bytes(bytes.fromhex(reply))
        if run("full") != (1, "", f"moonipmi: {error}\n"):
            raise SystemExit(f"Unexpected full status error for {reply}")
    for flag in ("-E", "-c"):
        if run("full", options=(flag,)) != (1, "", "moonipmi: chassis decode-status accepts no BMC or CSV options\n"):
            raise SystemExit(f"The saved full status command must reject {flag}")
    if run("other") != (1, "", "moonipmi: expected chassis decode-status <status-reply> [full]\n"):
        raise SystemExit("The saved full status command must reject an unknown mode")
    print(f"Passed {len(cases)} saved full chassis reports and six rejection cases.")


def check_saved_restart_and_poh(cli, fixtures, work):
    def check(command, path, output="", error=""):
        result = subprocess.run([cli, "chassis", command, path],
                                capture_output=True, text=True, timeout=10)
        if (result.returncode, result.stdout, result.stderr) != (int(bool(error)), output, error):
            raise SystemExit(f"Unexpected {command} result: {result!r}")

    def cause(path, description, code):
        check("decode-restart-cause", path, f"Saved Get System Restart Cause\n"
              f"Reported restart cause: {description}\nCause code: 0x{code:02x}\n")

    def poh(path, count, unit, total):
        check("decode-poh", path, f"Saved Get POH Counter\nPower-on count: {count}\n"
              f"Minutes per count: {unit}\nCounted power-on minutes: {total}\n")

    cause(fixtures / "restart-cause.rsp", "watchdog expired", 4)
    poh(fixtures / "poh.rsp", 258, 15, 3870)
    reply = work / "chassis-counter-or-cause.rsp"
    for code, label in ((0, "unknown"), (5, "OEM"), (13, "reserved")):
        reply.write_bytes(bytes((4, 7, 0, code, 0)))
        cause(reply, label, code)
    for count, unit, total in ((0, 15, 0), (258, 0, 0), (0x80000001, 3, 6442450947)):
        reply.write_bytes(bytes((4, 15, 0, unit)) + count.to_bytes(4, "little"))
        poh(reply, count, unit, total)
    for command, value, label in (("decode-restart-cause", 7, "Get System Restart Cause"),
                                  ("decode-poh", 15, "Get Power-On Hours Counter")):
        reply.write_bytes(bytes((4, value, 0xc1)))
        check(command, reply, error=f"moonipmi: {label} failed (completion code 193)\n")


def check_saved_poh_comparison(cli, fixtures, work):
    first, second = fixtures / "poh.rsp", fixtures / "poh-later.rsp"

    def saved(name, count, unit):
        path = work / name
        path.write_bytes(bytes((4, 15, 0, unit)) + count.to_bytes(4, "little"))
        return path

    def check(a, b, declared, first_report, second_report, verdict):
        flag = ["--same-device-in-order"] if declared else []
        result = subprocess.run([cli, "chassis", "compare-poh", *flag, a, b],
                                capture_output=True, text=True, timeout=10)
        lines = ["Saved POH counter comparison"]
        for side, (count, unit) in (("First", first_report), ("Second", second_report)):
            lines.append(f"{side} supplied report: {count} counts, {unit} minutes per count")
        expected = "\n".join([*lines, verdict, ""])
        if (result.returncode, result.stdout, result.stderr) != (0, expected, ""):
            raise SystemExit(f"Unexpected saved POH comparison: {result!r}")

    check(first, second, True, (258, 15), (262, 15), "Count difference: 4\nCounted minute difference: 60")
    check(first, first, True, (258, 15), (258, 15), "Count difference: 0\nCounted minute difference: 0")
    check(first, second, False, (258, 15), (262, 15), "Not comparable: common device and acquisition order not declared")
    check(second, first, True, (262, 15), (258, 15), "Not comparable: second count is lower")
    zero = saved("zero-unit.rsp", 262, 0)
    check(first, zero, True, (258, 15), (262, 0), "Not comparable: zero minutes per count")
    check(zero, first, True, (262, 0), (258, 15), "Not comparable: zero minutes per count")
    changed = saved("changed-unit.rsp", 262, 30)
    check(first, changed, True, (258, 15), (262, 30), "Not comparable: minutes per count differ")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("executable", type=Path, help="native MoonIPMI CLI")
    parser.add_argument("--reference-profile", type=Path, help="pinned reference profile with hash-bound static archives")
    args = parser.parse_args()
    examples = Path(__file__).resolve().parents[1] / "examples/chassis_status"
    with tempfile.TemporaryDirectory(prefix="moonipmi-chassis-status-") as tmp:
        cli = args.executable.resolve(strict=True)
        check_saved_chassis_status(cli, examples, Path(tmp))
        check_saved_full_status(cli, examples, Path(tmp), args.reference_profile)
        check_saved_restart_and_poh(cli, examples, Path(tmp))
        check_saved_poh_comparison(cli, examples, Path(tmp))
