"""Trace the two independent read-only GUID commands in a native in-memory CLI."""

import importlib.util
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
CONTROLLER = "mc controller-guid"
SYSTEM = "mc guid dump"


def main():
    spec = importlib.util.spec_from_file_location(
        "offline_replay", ROOT / "examples/power_supply_replacement/replay.py")
    replay = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(replay)
    controller = bytes.fromhex("828143990506070809a0abcdba0eeaff")
    system = bytes.fromhex("bb00ffeedd5566778899aabbccddeeff")
    cases = {
        "controller": (CONTROLLER, 0, controller, 0, f"Controller GUID (raw): {controller.hex()}\n", ""),
        "controller-alias": (CONTROLLER, 0, bytes(16), 0, f"Controller GUID (raw): {'00' * 16}\n", ""),
        "controller-short": (CONTROLLER, 0, controller[:15], 1, "", "Get Device GUID payload must contain 16 bytes"),
        "controller-overlong": (CONTROLLER, 0, controller + b"\x00", 1, "", "Get Device GUID payload must contain 16 bytes"),
        "controller-unsupported": (CONTROLLER, 0xc1, b"", 1, "", "Get Device GUID failed (completion code 193)"),
        "system-legacy": (SYSTEM, 0, system, 0, f"System GUID   : {system.hex().upper()}\n", ""),
        "system-short": (SYSTEM, 0, system[:15], 1, "", "Unexpected data length received."),
        "system-unsupported": (SYSTEM, 0xc1, b"", 1, "", "IPMI command failed: Invalid command"),
    }

    def exchanges(_fixture, snapshot, command):
        selected, completion, payload, *_ = cases[snapshot["case"]]
        if selected == command:
            yield 6, 0x08 if command == CONTROLLER else 0x37, b"", completion, payload

    replay.COMMANDS = (CONTROLLER, SYSTEM)
    replay.exchanges = exchanges
    fixture = {"snapshots": {name: {"case": name} for name in cases}}
    with tempfile.TemporaryDirectory(prefix="moonipmi-controller-guid-") as work:
        cli = replay.build_replay(Path(work), fixture)
        prefix = [str(cli), "-E", "-H", "fixture.invalid", "-U", "fixture"]
        clean_env = {"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC"}
        for name, (command, _, _, rc, stdout, stderr) in cases.items():
            args = command.split()
            if name == "controller-alias":
                args[0] = "bmc"
            env = {**clean_env, "PSU_REPLAY": f"{name}/{command}"}
            result = subprocess.run(prefix + args, env=env, capture_output=True, text=True, timeout=10)
            if (result.returncode, result.stdout) != (rc, stdout) or (
                stderr not in result.stderr if stderr else bool(result.stderr)
            ):
                raise SystemExit(f"{name}: {result!r}")
        for args in (["mc", "controller-guid", "dump"], ["-c", "bmc", "controller-guid"]):
            result = subprocess.run(prefix + args, env=clean_env, capture_output=True, text=True, timeout=10)
            if result.returncode != 1 or result.stdout or "without extra or CSV options" not in result.stderr:
                raise SystemExit(str(result))
    print("Passed 10 in-memory native GUID cases; distinct read opcodes, no alternate query or device.")


if __name__ == "__main__":
    main()
