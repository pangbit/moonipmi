"""Check SDR allocation capability, exact acquisition and sentinel output."""

import importlib.util
import os
from pathlib import Path
import struct
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
REPLAY = ROOT / "examples/power_supply_replacement/replay.py"
COMMANDS = ("sdr allocation", "sdr info")


def main():
    spec = importlib.util.spec_from_file_location("offline_replay", REPLAY)
    replay = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(replay)
    normal = struct.pack("<HHHHB", 1024, 16, 0, 0, 4)
    absent = struct.pack("<HHHHB", 0, 0, 0x1234, 0x0201, 0xff)
    states = {
        "normal": (True, 0, normal),
        "unspecified": (True, 0, absent),
        "not-advertised": (False, 0, b""),
        "failed": (True, 0xc1, b""),
        "short": (True, 0, normal[:-1]),
        "long": (True, 0, normal + b"\0"),
    }

    def exchanges(_fixture, snapshot, command):
        advertised, code, reply = states[snapshot["state"]]
        info = struct.pack("<BHHIIB", 0x51, 3, 0xffff, 0, 0, 3 if advertised else 2)
        yield 10, 0x20, b"", 0, info
        if advertised and command == "sdr allocation":
            yield 10, 0x21, b"", code, reply

    replay.COMMANDS = COMMANDS
    replay.exchanges = exchanges
    fixture = {"snapshots": {name: {"state": name} for name in states}}
    with tempfile.TemporaryDirectory(prefix="moonipmi-sdr-allocation-") as tmp:
        executable = replay.build_replay(Path(tmp), fixture)

        def run(state, command=COMMANDS[0]):
            return subprocess.run([str(executable), "-E", "-H", "fixture.invalid", "-U", "fixture",
                                   *command.split()],
                                  env={"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC",
                                       "PSU_REPLAY": state + "/" + command},
                                  capture_output=True, text=True, timeout=12)

        def check(test, result):
            if not test:
                raise SystemExit(str(result))

        for state, values in (("normal", (1024, 16, 0, 0, 4)),
                              ("unspecified", ("unspecified", "unspecified", 0x1234, 0x0201, 255))):
            units, size, free, largest, maximum = values
            want = (f"SDR repository allocation\n  Possible allocation units : {units}\n"
                    f"  Allocation unit bytes     : {size}\n  Free allocation units     : {free}\n"
                    f"  Largest free block units  : {largest}\n  Maximum record units      : {maximum}\n")
            result = run(state)
            check((result.returncode, result.stderr, result.stdout) == (0, "", want), result)
        result = run("not-advertised")
        check((result.returncode, result.stderr, result.stdout) ==
              (0, "", "SDR repository allocation information not advertised\n"), result)
        basic = run("normal", command=COMMANDS[1])
        check((basic.returncode, basic.stderr) == (0, "") and
              "Record Count                        : 3" in basic.stdout and
              "Possible allocation units" not in basic.stdout, basic)
        for state, message in (
            ("failed", "Get SDR Repository Allocation Info failed (completion code 193)"),
            ("short", "Get SDR Repository Allocation Info payload must contain 9 bytes"),
            ("long", "Get SDR Repository Allocation Info payload must contain 9 bytes"),
        ):
            result = run(state)
            check(result.returncode == 1 and not result.stdout and message in result.stderr, result)
    print("Passed 7 in-memory native SDR allocation cases; no reservation, writes or real BMC.")


if __name__ == "__main__":
    main()
