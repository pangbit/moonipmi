"""Exercise exactly one read per explicit LAN IPv6 router diagnostic in memory."""

import importlib.util
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
POLICY = "lan6 router-policy"
SLOTS = "lan6 router-slots"
PREFIX = "lan6 router-prefix-status"
HOP = "lan6 router-hop-limit"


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

    def prefix_text(channel, index, revision, raw, text):
        return (
            f"IPv6 dynamic router prefix on channel {channel}, set {index} (reported)\n"
            f"  Revision (raw)       : 0x{revision:02x}\n"
            f"  Prefix Length        : {text} (raw 0x{raw:02x})\n"
        )

    def hop_text(channel, revision, raw, text):
        return (
            f"IPv6 router advertisement hop limit on channel {channel} (not tied to a router set)\n"
            f"  Revision (raw)       : 0x{revision:02x}\n"
            f"  Hop Limit            : {text} (raw 0x{raw:02x})\n"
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
        "prefix-zero": (PREFIX, 1, 0, b"\x11\x00\x00", prefix_text(1, 0, 0x11, 0, "0 bits"), ""),
        "prefix-max": (PREFIX, 14, 0, b"\x21\xfe\x80", prefix_text(14, 254, 0x21, 128, "128 bits"), ""),
        "prefix-unspecified": (PREFIX, 1, 0, b"\x00\x02\xff", prefix_text(1, 2, 0, 255, "unspecified dynamic address"), ""),
        "prefix-reserved": (PREFIX, 14, 0, b"\xff\x01\x81", prefix_text(14, 1, 0xff, 129, "unrecognized"), ""),
        "prefix-wrong-set": (PREFIX, 14, 0, b"\x11\x04\x40", "", "IPv6 router prefix selector does not match"),
        "prefix-short": (PREFIX, 1, 0, b"\x11\x00", "", "IPv6 router prefix status requires a revision, selector and one value"),
        "hop-unspecified": (HOP, 1, 0, b"\x11\x00", hop_text(1, 0x11, 0, "unspecified"), ""),
        "hop-max": (HOP, 14, 0, b"\x31\xff", hop_text(14, 0x31, 255, "255"), ""),
        "hop-unsupported": (HOP, 1, 0x80, b"", "", "Get IPv6 dynamic router advertised hop limit failed (completion code 128)"),
        "hop-extra": (HOP, 1, 0, b"\x11\x01\x00", "", "IPv6 router advertised hop limit requires a revision and one data byte"),
    }
    indices = {"prefix-max": 254, "prefix-unspecified": 2, "prefix-reserved": 1, "prefix-wrong-set": 3}
    selectors = {POLICY: 64, SLOTS: 73, PREFIX: 76, HOP: 78}

    def exchanges(_fixture, snapshot, command):
        name = snapshot["state"]
        action, channel, completion, data, *_ = cases[name]
        if action == command:
            yield 12, 2, bytes((channel, selectors[action], indices.get(name, 0), 0)), completion, data

    replay.COMMANDS = tuple(selectors)
    replay.exchanges = exchanges
    fixture = {"snapshots": {name: {"state": name} for name in cases}}
    with tempfile.TemporaryDirectory(prefix="moonipmi-lan6-router-") as work:
        cli = replay.build_replay(Path(work), fixture)
        prefix = [str(cli), "-E", "-H", "fixture.invalid", "-U", "fixture"]
        clean_env = {"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC"}
        for name, (action, channel, _, _, stdout, error) in cases.items():
            args = prefix + action.split() + [str(channel)]
            if action == PREFIX:
                args.append(str(indices.get(name, 0)))
            env = {**clean_env, "PSU_REPLAY": f"{name}/{action}"}
            result = subprocess.run(args, env=env, capture_output=True, text=True, timeout=10)
            if (result.returncode, result.stdout) != (int(bool(error)), stdout) or (
                error not in result.stderr if error else bool(result.stderr)
            ):
                raise SystemExit(f"{name}: {result!r}")
    print("Passed 22 in-memory native LAN6 router cases; exactly one parameter read, no network or settings changes.")


if __name__ == "__main__":
    main()
