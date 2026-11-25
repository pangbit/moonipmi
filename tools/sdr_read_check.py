"""Check named SDR commands with a native CLI and an in-memory fixture."""

import importlib.util
import json
import os
from pathlib import Path
import shlex
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
REPLAY = ROOT / "examples/power_supply_replacement/replay.py"
FIXTURE = Path(__file__).with_name("sdr_read_fixtures.json")


def main():
    scenarios = json.loads(FIXTURE.read_text())
    spec = importlib.util.spec_from_file_location("offline_replay", REPLAY)
    replay = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(replay)

    def exchanges(_fixture, scenario, command):
        if command not in scenario["commands"]:
            return
        yield from replay.repository_reads([bytes.fromhex(record) for record in scenario["sdr_records"]])
        for sensor, response, *request in scenario["commands"][command]["reads"]:
            code, = request or [0x2d]
            assert code in (0x27, 0x2d), "the fixture only reads sensors or thresholds"
            yield 4, code, bytes([sensor]), 0, bytes.fromhex(response)

    replay.COMMANDS = tuple(dict.fromkeys(command for s in scenarios.values() for command in s["commands"]))
    replay.exchanges = exchanges
    verified = 0
    with tempfile.TemporaryDirectory(prefix="moonipmi-sdr-reads-") as tmp:
        exe = replay.build_replay(Path(tmp), {"snapshots": scenarios})
        for name, scenario in scenarios.items():
            for cli, expected in scenario["commands"].items():
                argv = [str(exe), "-E", "-H", "fixture.invalid", "-U", "fixture", *shlex.split(cli)]
                env = {"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC", "PSU_REPLAY": name + "/" + cli}
                output = subprocess.run(argv, env=env, text=True, capture_output=True, timeout=15)
                if (output.returncode, output.stdout, output.stderr) != (
                        expected["exit"], "".join(expected["stdout"]), "".join(expected.get("stderr", []))):
                    raise SystemExit(f"{name} / {cli}: {output}")
                verified += 1
    print(f"Passed {verified} in-memory native named SDR command cases.")


if __name__ == "__main__":
    main()
