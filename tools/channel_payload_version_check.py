"""Verify one explicit payload format-version read with an in-memory peer."""

import importlib.util
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
COMMAND = "channel payload-version"


def main():
    spec = importlib.util.spec_from_file_location(
        "offline_replay", ROOT / "examples/power_supply_replacement/replay.py")
    replay = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(replay)
    versions = {
        "ipmi-current": (14, "ipmi", b"\x20", "2.0"),
        "sol-current": (14, "sol", b"\x12", "1.2"),
        "zero": (0, "ipmi", b"\x00", "0.0"),
        "upper-bcd": (11, "sol", b"\x99", "9.9"),
    }
    limits = "Get Channel Payload Version payload must contain 1 byte"
    bcd = "channel payload format version is not valid BCD"
    errors = {
        "unavailable": (15, "sol", 0x80, b"", "Get Channel Payload Version failed (completion code 128)"),
        "short": (1, "ipmi", 0, b"", limits),
        "extra": (1, "sol", 0, b"\x12\x34", limits),
        "minor-bcd": (1, "sol", 0, b"\x1f", bcd),
        "major-bcd": (1, "ipmi", 0, b"\xa1", bcd),
    }
    cases = {key: (channel, payload, 0, data) for key, (channel, payload, data, _) in versions.items()}
    cases.update({key: value[:4] for key, value in errors.items()})

    def exchanges(_fixture, snapshot, _command):
        channel, payload, completion, data = cases[snapshot["state"]]
        yield 6, 0x4f, bytes([channel, 1 if payload == "sol" else 0]), completion, data

    replay.COMMANDS = (COMMAND,)
    replay.exchanges = exchanges
    fixture = {"snapshots": {key: {"state": key} for key in cases}}
    with tempfile.TemporaryDirectory(prefix="moonipmi-channel-version-") as tmp:
        binary = replay.build_replay(Path(tmp), fixture)

        def run(key):
            channel, payload, _, _ = cases[key]
            return subprocess.run([str(binary), "-E", "-H", "fixture.invalid", "-U", "fixture",
                                   *COMMAND.split(), str(channel), payload],
                                  env={"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC",
                                       "PSU_REPLAY": key + "/" + COMMAND},
                                  capture_output=True, text=True, timeout=10)

        for key, (channel, payload, data, version) in versions.items():
            name = "Serial over LAN" if payload == "sol" else "IPMI Messaging"
            expected = (f"Channel {channel} {name} payload format version (reported)\n"
                        f"  Version : {version} (raw 0x{data[0]:02x})\n")
            result = run(key)
            if (result.returncode, result.stderr, result.stdout) != (0, "", expected):
                raise SystemExit(str(result))
        for key, (_, _, _, _, message) in errors.items():
            result = run(key)
            if result.returncode != 1 or result.stdout or message not in result.stderr:
                raise SystemExit(str(result))
    print("Passed 9 in-memory native payload version cases; no activation, fallback or device connection.")


if __name__ == "__main__":
    main()
