"""Verify native SOL status dispatch in memory, without any payload actions."""

import importlib.util
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
COMMAND = "sol status"


def main():
    spec = importlib.util.spec_from_file_location(
        "offline_replay", ROOT / "examples/power_supply_replacement/replay.py")
    replay = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(replay)

    def text(capacity, raw, active, mask, *, mismatch=False):
        return (
            "SOL payload activation status (reported, no session lookup)\n"
            f"  Simultaneous capacity : {capacity} (raw 0x{raw:02x})\n"
            f"  Active instance IDs   : {active}\n"
            f"  Activation bitmap     : 0x{mask:04x}\n" +
            ("  Reported active count exceeds reported capacity\n" if mismatch else "")
        )

    cases = {
        "inactive": (0, b"\x02\x00\x00", text(2, 2, "none reported", 0), ""),
        "both-bitmap-bytes": (0, b"\xa2\x01\x80", text(2, 0xa2, "1, 16", 0x8001), ""),
        "capacity-not-index": (0, b"\x01\x00\x40", text(1, 1, "15", 0x4000), ""),
        "zero-capacity-reserved": (0, b"\xf0\x00\x01", text("unrecognized", 0xf0, "9", 0x0100), ""),
        "reported-mismatch": (0, b"\x02\x03\x80", text(2, 2, "1, 2, 16", 0x8003, mismatch=True), ""),
        "no-bitmap-high-byte": (0, b"\x00\x00", "", "Get SOL Payload Activation Status payload must contain 3 bytes"),
        "too-long": (0, b"\x02\x00\x00\x00", "", "Get SOL Payload Activation Status payload must contain 3 bytes"),
        "unsupported": (0xc1, b"", "", "Get SOL Payload Activation Status failed (completion code 193)"),
    }

    def exchanges(_fixture, snapshot, _command):
        completion, data, *_ = cases[snapshot["state"]]
        yield 6, 0x4a, b"\x01", completion, data

    replay.COMMANDS = (COMMAND,)
    replay.exchanges = exchanges
    fixture = {"snapshots": {name: {"state": name} for name in cases}}
    with tempfile.TemporaryDirectory(prefix="moonipmi-sol-payload-status-") as work:
        cli = replay.build_replay(Path(work), fixture)
        args = [str(cli), "-E", "-H", "fixture.invalid", "-U", "fixture", *COMMAND.split()]
        for name, (_, _, stdout, error) in cases.items():
            env = {"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC", "PSU_REPLAY": f"{name}/{COMMAND}"}
            result = subprocess.run(args, env=env, capture_output=True, text=True, timeout=10)
            if (result.returncode, result.stdout) != (int(bool(error)), stdout) or (
                error not in result.stderr if error else bool(result.stderr)
            ):
                raise SystemExit(f"{name}: {result!r}")
    print("Passed 8 in-memory native SOL status cases; one read, no session lookup or payload action.")


if __name__ == "__main__":
    main()
