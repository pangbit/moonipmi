"""Check the actual one-name sensor get path with a synthetic read transport."""

import importlib.util
import json
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
REPLAY = ROOT / "examples/power_supply_replacement/replay.py"
COMMAND = "sensor get"
NAME = "Outlet Temp"


def main():
    spec = importlib.util.spec_from_file_location("offline_replay", REPLAY)
    replay = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(replay)
    fixtures = json.loads((ROOT / "tools/sdr_read_fixtures.json").read_text())
    full = next(data for text in fixtures["get-full"]["sdr_records"]
                if (data := bytes.fromhex(text))[3] == 1 and data.endswith(NAME.encode()))
    compact = next(data for text in fixtures["get-drive-slot"]["sdr_records"]
                   if (data := bytes.fromhex(text))[3] == 2)
    leading_metadata = [bytes.fromhex(row) for row in fixtures["named-metadata-first"]["sdr_records"]]

    def declared(access, *, owner=0x20, record_id=None, number=0x42):
        data = bytearray(full)
        data[5], data[7] = owner, number
        data[11] = (data[11] & ~0x0c) | (access << 2)
        data[18] = 0x3f
        data[36:42] = b"\xff\xa0\x70\x31\x12\x00"
        if record_id is not None:
            data[:2] = record_id.to_bytes(2, "little")
        return bytes(data)

    value = (0, b"\x7d\xc0\x00\x00")
    queried = (0, b"\x15\x13\x25\x37\x49\x5b\x6d")
    cases = {
        "fixed": ([declared(3)], value, None, NAME),
        "queried": ([declared(1)], value, queried, NAME),
        "not-advertised": ([declared(0)], value, None, NAME),
        "unavailable": ([declared(1)], (0, b"\x7d\xe0\x00\x00"), queried, NAME),
        "missing-status": ([declared(0)], (0, b"\x7d\xc0"), None, NAME),
        "duplicate": ([declared(3), declared(1, record_id=0x20, number=0x55)], value, None, NAME),
        "get-failed": ([declared(1)], (0xc1, b""), None, NAME),
        "get-short": ([declared(1)], (0, b"\x7d"), None, NAME),
        "threshold-failed": ([declared(1)], value, (0xc1, b""), NAME),
        "threshold-short": ([declared(1)], value, (0, b"\x00"), NAME),
        "foreign": ([declared(1, owner=0x22)], None, None, NAME),
        "metadata-first": (leading_metadata, None, None, NAME),
        "compact": ([compact], None, None, "Bay 1 drive"),
        "missing": ([declared(3)], None, None, "outlet temp"),
    }

    def exchanges(_fixture, snapshot, _command):
        records, reading, threshold, _name = cases[snapshot["state"]]
        yield from replay.repository_reads(records)
        if reading is not None:
            code, data = reading
            yield 4, 0x2d, b"\x42", code, data
        if threshold is not None:
            code, data = threshold
            yield 4, 0x27, b"\x42", code, data

    replay.COMMANDS = (COMMAND,)
    replay.exchanges = exchanges
    fixture = {"snapshots": {name: {"state": name} for name in cases}}
    with tempfile.TemporaryDirectory(prefix="moonipmi-sensor-get-") as tmp:
        executable = replay.build_replay(Path(tmp), fixture)

        def run(state):
            name = cases[state][3]
            return subprocess.run(
                [str(executable), "-E", "-H", "fixture.invalid", "-U", "fixture", *COMMAND.split(), name],
                env={"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC",
                     "PSU_REPLAY": state + "/" + COMMAND},
                capture_output=True, text=True, timeout=12,
            )

        labels = ("Lower noncritical", "Lower critical", "Lower nonrecoverable",
                  "Upper noncritical", "Upper critical", "Upper nonrecoverable")
        prefix = (
            "Sensor ID              : Outlet Temp (0x42)\n"
            " Entity ID             : 10.1 (Power Supply)\n"
            " Sensor Type (Threshold)  : Temperature (0x01)\n"
        )
        fixed = ("0x00", "0x12", "0x31", "0x70", "0xa0", "0xff")
        absent = "not reported"
        current = ("0x13", absent, "0x37", absent, "0x5b", absent)
        normal = "12.500 (+/- 0) degrees C"
        for state, rendered, status, source, values in (
            ("fixed", normal, "ok", "fixed SDR", fixed),
            ("queried", normal, "ok", "sensor read", current),
            ("not-advertised", normal, "ok", None, None),
            ("unavailable", "No Reading", "Not Available", "sensor read", current),
            ("missing-status", normal, "Not Available", None, None),
            ("duplicate", normal, "ok", "fixed SDR", fixed),
        ):
            want = prefix + f" Sensor Reading        : {rendered}\n Status                : {status}\n\n"
            if source is None:
                want += f"Sensor {NAME}: thresholds not advertised\n"
            else:
                want += f"Sensor {NAME}: thresholds (raw bytes from {source})\n"
                want += "".join(f"  {label:21}: {raw}\n" for label, raw in zip(labels, values))
            result = run(state)
            if (result.returncode, result.stdout, result.stderr) != (0, want, ""):
                raise SystemExit(str(result))
        for state, message in (
            ("get-failed", "Get Sensor Reading failed (completion code 193)"),
            ("get-short", "Get Sensor Reading payload must contain 2..4 bytes"),
            ("threshold-failed", "Get Sensor Thresholds failed (completion code 193)"),
            ("threshold-short", "Get Sensor Thresholds payload must contain 7 bytes"),
            ("foreign", "unsupported sensor owner/channel/LUN"),
            ("metadata-first", "sensor get requires a standard Full analog threshold sensor"),
            ("compact", "sensor get requires a standard Full analog threshold sensor"),
            ("missing", "Unable to find sensor id"),
        ):
            result = run(state)
            if result.returncode != 1 or result.stdout or message not in result.stderr:
                raise SystemExit(str(result))
    print("Passed 14 in-memory native sensor get cases; no new route or writes.")


if __name__ == "__main__":
    main()
