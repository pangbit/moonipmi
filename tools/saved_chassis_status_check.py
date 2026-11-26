"""Verify the saved Get Chassis Status power view with ordinary local files."""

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
    if len(sys.argv) != 2:
        raise SystemExit("Usage: python3 tools/saved_chassis_status_check.py <native-moonipmi-executable>")
    examples = Path(__file__).resolve().parents[1] / "examples/chassis_status"
    with tempfile.TemporaryDirectory(prefix="moonipmi-chassis-status-") as tmp:
        cli = Path(sys.argv[1]).resolve(strict=True)
        check_saved_chassis_status(cli, examples, Path(tmp))
        check_saved_restart_and_poh(cli, examples, Path(tmp))
        check_saved_poh_comparison(cli, examples, Path(tmp))
