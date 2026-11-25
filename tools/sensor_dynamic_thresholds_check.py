"""Exercise explicit dynamic threshold reads with the normal CLI and an in-memory peer."""

import importlib.util
import json
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
NAME = "Outlet Temp"
COMMAND = "sdr dynamic-thresholds"
LABELS = ("Lower noncritical", "Lower critical", "Lower nonrecoverable",
          "Upper noncritical", "Upper critical", "Upper nonrecoverable")


def main():
    script = ROOT / "examples/power_supply_replacement/replay.py"
    spec = importlib.util.spec_from_file_location("offline_replay", script)
    replay = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(replay)
    fixtures = json.loads((ROOT / "tools/sdr_read_fixtures.json").read_text())
    baseline = bytes.fromhex(fixtures["fixed-log"]["sdr_records"][0])

    def build(access=1, analog=0, conversion=0x70, mask=0, fixed=b"\0" * 6,
              owner=0x20, number=0x42):
        record = bytearray(baseline)
        record[11] = (record[11] & ~0x0c) | (access << 2)
        record[18] = mask
        record[20] = analog << 6
        record[23] = conversion
        record[36:42] = fixed[::-1]
        record[5], record[7] = owner, number
        return bytes(record)

    first_scale = b"\xff\x02\x00\xfb\xc0\x00\xf0"  # (2*x - 5) * 0.1
    second_scale = b"\x03\x03\x00\x06\x00\x00\x10"  # (3*x + 6) * 10
    identity_scale = b"\xff\x01\x00\x00\x00\x00\x00"
    mixed = b"\xe9\x80\xfb\xfc\x05\xfa\x80"
    all_six = bytes(range(6))
    states = {
        "readable-deduplicated": (build(analog=2), (0, mixed),
                                  [(0x80, 0, first_scale), (5, 0, second_scale)]),
        "fixed-ones-complement": (build(access=3, analog=1, mask=0x13, fixed=b"\0\xfe\xaa\xbb\xfe\xcc"),
                                 None, [(0, 0, first_scale), (0xfe, 0, first_scale)]),
        "all-six": (build(), (0, b"\x3f" + all_six),
                    [(raw, 0, identity_scale) for raw in all_six]),
        "reserved-mask-only": (build(), (0, b"\xc0" + all_six), []),
        "unadvertised": (build(access=0), None, []),
        "threshold-failed": (build(), (0xcb, b""), []),
        "threshold-short": (build(), (0, b"\x01"), []),
        "factor-failed-after-success": (build(analog=2), (0, mixed),
                                       [(0x80, 0, first_scale), (5, 0xc1, b"")]),
        "factor-short": (build(analog=2), (0, mixed), [(0x80, 0, first_scale[:-1])]),
        "fixed-formula": (build(conversion=2), None, []),
        "oem": (build(conversion=0x71), None, []),
        "foreign": (build(owner=0x22), None, []),
        "reserved-number": (build(number=0xff), None, []),
    }

    def exchanges(_fixture, snapshot, _command):
        record, thresholds, factors = states[snapshot["state"]]
        yield from replay.repository_reads([record])
        if thresholds is not None:
            code, data = thresholds
            yield 4, 0x27, bytes([record[7]]), code, data
        for raw, code, data in factors:
            yield 4, 0x23, bytes([record[7], raw]), code, data

    replay.COMMANDS = (COMMAND,)
    replay.exchanges = exchanges
    fixture = {"snapshots": {key: {"state": key} for key in states}}
    with tempfile.TemporaryDirectory(prefix="moonipmi-dynamic-thresholds-") as tmp:
        executable = replay.build_replay(Path(tmp), fixture)

        def run(state):
            return subprocess.run([str(executable), "-E", "-H", "fixture.invalid",
                                   "-U", "fixture", *COMMAND.split(), NAME],
                                  env={"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC",
                                       "PSU_REPLAY": state + "/" + COMMAND},
                                  capture_output=True, text=True, timeout=12)

        def check(condition, result):
            if not condition:
                raise SystemExit(str(result))

        def report(source, values):
            fields = [f"Sensor {NAME}: dynamic thresholds (raw bytes from {source})"]
            assert len(LABELS) == len(values)
            for name, value in zip(LABELS, values):
                text = value if value is not None else "not reported"
                fields.append(f"  {name:21}: {text}")
            return "\n".join(fields) + "\n"

        for key, expected in (
            ("readable-deduplicated", report("sensor read", (
                "-26.100 degrees C (raw 0x80)", None, None, "210 degrees C (raw 0x05)", None,
                "-26.100 degrees C (raw 0x80)"))),
            ("fixed-ones-complement", report("fixed SDR", (
                "-0.500 degrees C (raw 0x00)", "-0.700 degrees C (raw 0xfe)",
                None, None, "-0.700 degrees C (raw 0xfe)", None))),
            ("all-six", report("sensor read", [f"{raw} degrees C (raw 0x{raw:02x})"
                                               for raw in all_six])),
            ("reserved-mask-only", report("sensor read", [None] * 6)),
            ("unadvertised", f"Sensor {NAME}: dynamic thresholds not advertised\n"),
        ):
            result = run(key)
            check((result.returncode, result.stderr, result.stdout) == (0, "", expected), result)
        for key, expected in (
            ("threshold-failed", "Get Sensor Thresholds failed"),
            ("threshold-short", "Get Sensor Thresholds payload must contain 7 bytes"),
            ("factor-failed-after-success", "Get Sensor Reading Factors failed (completion code 193)"),
            ("factor-short", "Get Sensor Reading Factors payload must contain 7 bytes"),
            ("fixed-formula", "dynamic thresholds require a standard 0x70 Full analog threshold sensor"),
            ("oem", "dynamic thresholds require a standard 0x70 Full analog threshold sensor"),
            ("foreign", "unsupported sensor owner/channel/LUN"),
            ("reserved-number", "reserved sensor number"),
        ):
            result = run(key)
            check(result.returncode == 1 and not result.stdout and expected in result.stderr, result)
    print("Passed 13 in-memory native dynamic threshold cases; no measurement, device or writes.")


if __name__ == "__main__":
    main()
