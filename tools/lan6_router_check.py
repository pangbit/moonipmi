"""Exercise exactly one read per explicit LAN IPv6 router diagnostic in memory."""

import importlib.util
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
POLICY = "lan6 router-policy"
SLOTS = "lan6 router-slots"


def main():
    spec = importlib.util.spec_from_file_location(
        "offline_replay", ROOT / "examples/power_supply_replacement/replay.py")
    replay = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(replay)

    def policy_text(channel, revision, raw, static, dynamic, *, both=False):
        return (
            f"IPv6 router address policy on channel {channel} (reported, not active routes)\n"
            f"  Revision (raw)       : 0x{revision:02x}\n"
            f"  Static source        : {static}\n"
            f"  Dynamic source       : {dynamic}\n"
            f"  Flags (raw)          : 0x{raw:02x}\n" +
            ("  Specified preference : static first (not verified)\n" if both else "")
        )

    def slots_text(channel, revision, text):
        return (
            f"IPv6 dynamic router info on channel {channel} (not active router count)\n"
            f"  Revision (raw)       : 0x{revision:02x}\n"
            f"  Info set capacity    : {text}\n"
        )

    cases = {
        "policy-none": (POLICY, 1, 0, b"\x11\x00", policy_text(1, 0x11, 0, "disabled", "disabled"), ""),
        "policy-static": (POLICY, 14, 0, b"\x11\x81", policy_text(14, 0x11, 0x81, "enabled", "disabled"), ""),
        "policy-dynamic": (POLICY, 1, 0, b"\xff\x02", policy_text(1, 0xff, 2, "disabled", "enabled"), ""),
        "policy-both": (POLICY, 14, 0, b"\x21\xff", policy_text(14, 0x21, 0xff, "enabled", "enabled", both=True), ""),
        "slots-zero": (SLOTS, 1, 0, b"\x11\x00", slots_text(1, 0x11, "not supported (raw 0)"), ""),
        "slots-below-min": (SLOTS, 14, 0, b"\x11\x01", slots_text(14, 0x11, "1 (below the standard minimum)"), ""),
        "slots-min": (SLOTS, 1, 0, b"\x41\x02", slots_text(1, 0x41, "2 (reported capacity)"), ""),
        "slots-byte-max": (SLOTS, 14, 0, b"\x00\xff", slots_text(14, 0, "255 (reported capacity)"), ""),
        "policy-short": (POLICY, 1, 0, b"\x11", "", "IPv6 router address policy requires a revision and one data byte"),
        "slots-extra": (SLOTS, 14, 0, b"\x11\x00\x01", "", "IPv6 router info capacity requires a revision and one data byte"),
        "slots-unsupported": (SLOTS, 1, 0x80, b"", "", "Get IPv6 router info capacity failed (completion code 128)"),
        "policy-unsupported": (POLICY, 14, 0x80, b"", "", "Get IPv6 router address policy failed (completion code 128)"),
    }

    def exchanges(_fixture, snapshot, command):
        action, channel, completion, data, *_ = cases[snapshot["state"]]
        if action == command:
            yield 12, 2, bytes((channel, 64 if action == POLICY else 73, 0, 0)), completion, data

    replay.COMMANDS = (POLICY, SLOTS)
    replay.exchanges = exchanges
    fixture = {"snapshots": {name: {"state": name} for name in cases}}
    with tempfile.TemporaryDirectory(prefix="moonipmi-lan6-router-") as work:
        cli = replay.build_replay(Path(work), fixture)
        prefix = [str(cli), "-E", "-H", "fixture.invalid", "-U", "fixture"]
        clean_env = {"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC"}
        for name, (action, channel, _, _, stdout, error) in cases.items():
            args = prefix + action.split() + [str(channel)]
            env = {**clean_env, "PSU_REPLAY": f"{name}/{action}"}
            result = subprocess.run(args, env=env, capture_output=True, text=True, timeout=10)
            if (result.returncode, result.stdout) != (int(bool(error)), stdout) or (
                error not in result.stderr if error else bool(result.stderr)
            ):
                raise SystemExit(f"{name}: {result!r}")
    print("Passed 12 in-memory native LAN6 router cases; exactly one parameter read, no network or settings changes.")


if __name__ == "__main__":
    main()
