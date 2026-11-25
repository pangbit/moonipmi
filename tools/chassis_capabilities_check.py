"""Inspect declared chassis capabilities with the native CLI and in-memory peer."""

import importlib.util
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
COMMAND = "chassis capabilities"


def main():
    spec = importlib.util.spec_from_file_location(
        "offline_replay", ROOT / "examples/power_supply_replacement/replay.py")
    replay = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(replay)
    expect = {
        "omitted": (b"\xf9\x20\x00\x23\x26", ("advertised", "not advertised", "not advertised", "advertised"),
                    ("declared 7-bit 0x10 (raw 0x20)", "unspecified (raw 0x00)",
                     "unrecognized (raw 0x23)", "declared 7-bit 0x13 (raw 0x26)", "not reported")),
        "bridge": (b"\x06\x22\x24\x26\x28\x20", ("not advertised", "advertised", "advertised", "not advertised"),
                   ("declared 7-bit 0x11 (raw 0x22)", "declared 7-bit 0x12 (raw 0x24)",
                    "declared 7-bit 0x13 (raw 0x26)", "declared 7-bit 0x14 (raw 0x28)",
                    "declared 7-bit 0x10 (raw 0x20)")),
        "unspecified-bridge": (b"\x00\0\0\0\0\0", ("not advertised",) * 4, ("unspecified (raw 0x00)",) * 5),
    }
    errors = {
        "zero": (0, b"", "Chassis Capabilities must contain 5 or 6 bytes"),
        "short": (0, b"\0" * 4, "Chassis Capabilities must contain 5 or 6 bytes"),
        "extra": (0, b"\0" * 7, "Chassis Capabilities must contain 5 or 6 bytes"),
        "unsupported": (0xc1, b"", "Get Chassis Capabilities failed (completion code 193)"),
    }
    states = {key: (0, data) for key, (data, _, _) in expect.items()}
    states.update({key: value[:2] for key, value in errors.items()})

    def exchanges(_fixture, snapshot, _command):
        completion, body = states[snapshot["state"]]
        yield 0, 0, b"", completion, body

    replay.COMMANDS = (COMMAND,)
    replay.exchanges = exchanges
    fixture = {"snapshots": {key: {"state": key} for key in states}}
    with tempfile.TemporaryDirectory(prefix="moonipmi-chassis-capabilities-") as tmp:
        executable = replay.build_replay(Path(tmp), fixture)

        def run(key):
            return subprocess.run([str(executable), "-E", "-H", "fixture.invalid", "-U", "fixture", *COMMAND.split()],
                                  env={"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC",
                                       "PSU_REPLAY": key + "/" + COMMAND},
                                  capture_output=True, text=True, timeout=10)

        labels = ("Flags (raw)", "Intrusion sensor", "Front-panel lockout", "Diagnostic interrupt",
                  "Power interlock", "FRU address", "SDR address", "SEL address", "System mgmt address", "Bridge address")
        for key, (body, flags, addresses) in expect.items():
            result = run(key)
            lines = result.stdout.splitlines()
            actual = [tuple(word.strip() for word in line.split(":", 1)) for line in lines[1:]]
            expected = list(zip(labels, (f"0x{body[0]:02x}", *flags, *addresses)))
            if (result.returncode or result.stderr or not lines or
                    lines[0] != "Chassis capabilities (declarations, not current state)" or actual != expected):
                raise SystemExit(str(result))
        for key, (_, _, text) in errors.items():
            result = run(key)
            if result.returncode != 1 or result.stdout or text not in result.stderr:
                raise SystemExit(str(result))
    print("Passed 7 in-memory native chassis capabilities cases; no reported address was followed.")


if __name__ == "__main__":
    main()
