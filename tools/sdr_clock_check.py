"""Check the exact SDR clock request and its unmodified timestamp classes."""

import importlib.util
import os
from pathlib import Path
import struct
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
REPLAY = ROOT / "examples/power_supply_replacement/replay.py"
COMMAND = "sdr time get"


def main():
    spec = importlib.util.spec_from_file_location("offline_replay", REPLAY)
    replay = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(replay)
    times = {
        "zero": (0, "relative (no calendar time)"),
        "last-relative": (0x1fffffff, "relative (no calendar time)"),
        "first-unix": (0x20000000, "Unix seconds"),
        "unspecified": (0xffffffff, "unspecified"),
    }
    malformed = {
        "not-implemented": (0xc1, b"", "Get SDR Repository Time failed (completion code 193)"),
        "short": (0, b"\x01\x02\x03", "Get SDR Repository Time payload must contain 4 bytes"),
        "long": (0, b"\x01\x02\x03\x04\x05", "Get SDR Repository Time payload must contain 4 bytes"),
    }

    def exchanges(_fixture, snapshot, _command):
        state = snapshot["state"]
        if state in times:
            yield 0x0a, 0x28, b"", 0, struct.pack("<I", times[state][0])
        else:
            code, data, _message = malformed[state]
            yield 0x0a, 0x28, b"", code, data

    replay.COMMANDS = (COMMAND,)
    replay.exchanges = exchanges
    fixture = {"snapshots": {state: {"state": state} for state in times | malformed}}
    with tempfile.TemporaryDirectory(prefix="moonipmi-sdr-clock-") as tmp:
        executable = replay.build_replay(Path(tmp), fixture)

        def run(state):
            return subprocess.run(
                [str(executable), "-E", "-H", "fixture.invalid", "-U", "fixture", *COMMAND.split()],
                env={"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC",
                     "PSU_REPLAY": state + "/" + COMMAND},
                capture_output=True, text=True, timeout=12,
            )

        for state, (raw, time_class) in times.items():
            want = f"SDR repository clock (raw) : {raw}\nTimestamp class            : {time_class}\n"
            result = run(state)
            if (result.returncode, result.stdout, result.stderr) != (0, want, ""):
                raise SystemExit(str(result))
        for state, (_code, _data, message) in malformed.items():
            result = run(state)
            if result.returncode != 1 or result.stdout or message not in result.stderr:
                raise SystemExit(str(result))
    print("Passed 7 in-memory native SDR clock cases; no SEL fallback, writes or real BMC.")


if __name__ == "__main__":
    main()
