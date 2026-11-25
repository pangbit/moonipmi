"""Exercise the native channel payload metadata read against a bounded in-memory peer."""

import importlib.util
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
COMMAND = "channel payload-support"


def main():
    spec = importlib.util.spec_from_file_location(
        "offline_replay", ROOT / "examples/power_supply_replacement/replay.py")
    replay = importlib.util.module_from_spec(spec)
    advertised = b"\x83\x18\x34\x12\x78\x56\xef\xcd"
    replies = {
        "current": (14, 0, advertised),
        "explicit": (11, 0, b"\x02\x00\x03\x00\xff\xff\x00\x00"),
        "ipmb-no-standard": (0, 0, b"\0\0\x03\0\x03\0\0\0"),
        "system-unsupported": (15, 0xc1, b""),
        "short": (1, 0, advertised[:-1]),
        "long": (1, 0, advertised + b"\0"),
        "empty": (1, 0, b""),
    }
    spec.loader.exec_module(replay)

    def exchanges(_fixture, snapshot, _command):
        channel, completion, body = replies[snapshot["state"]]
        yield 6, 0x4e, bytes([channel]), completion, body

    replay.COMMANDS = (COMMAND,)
    replay.exchanges = exchanges
    fixture = {"snapshots": {key: {"state": key} for key in replies}}
    with tempfile.TemporaryDirectory(prefix="moonipmi-channel-payload-") as tmp:
        binary = replay.build_replay(Path(tmp), fixture)

        def run(key):
            channel = replies[key][0]
            return subprocess.run([str(binary), "-E", "-H", "fixture.invalid", "-U", "fixture",
                                   *COMMAND.split(), str(channel)],
                                  env={"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC",
                                       "PSU_REPLAY": key + "/" + COMMAND},
                                  capture_output=True, text=True, timeout=10)

        names = ("Standard Mask", "Session Setup Mask", "OEM Mask", "Reserved Mask (raw)",
                 "IPMI Messaging", "Serial over LAN")
        for key, values in (
            ("current", ("0x1883", "0x1234", "0x5678", "0xcdef", "advertised", "advertised")),
            ("explicit", ("0x0002", "0x0003", "0xffff", "0x0000", "not advertised", "advertised")),
            ("ipmb-no-standard", ("0x0000", "0x0003", "0x0003", "0x0000", "not advertised", "not advertised")),
        ):
            result = run(key)
            title = f"Channel {replies[key][0]} payload support (reported, not active)\n"
            text = title + "".join(f"  {name:20}: {value}\n" for name, value in zip(names, values))
            if (result.returncode, result.stderr, result.stdout) != (0, "", text):
                raise SystemExit(str(result))
        for key, contains in (
            ("system-unsupported", "Get Channel Payload Support failed (completion code 193)"),
            *((key, "Get Channel Payload Support payload must contain 8 bytes") for key in ("short", "long", "empty")),
        ):
            result = run(key)
            if result.returncode != 1 or result.stdout or contains not in result.stderr:
                raise SystemExit(str(result))
    print("Passed 7 in-memory native channel payload support cases; no activation or device connection.")


if __name__ == "__main__":
    main()
