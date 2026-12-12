"""Exercise a single addressed Device SDR inventory using an in-memory peer."""

import importlib.util
import json
import os
from pathlib import Path
import struct
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[1]
EXAMPLE = ROOT / "examples/power_supply_replacement"
COMMAND = "sdr device-dump result.sdr"
DEVICE_ID = bytes.fromhex("12 83 01 23 02 01 57 01 00 34 12")
RESERVATION = 0x1234
TIMEOUT_MARKER = 0xCE


def inventory_records():
    fixture = json.loads((EXAMPLE / "snapshots.json").read_text())
    records = [bytes.fromhex(raw) for raw in fixture["sdr_records"]]
    return [
        struct.pack("<H", record_id) + next(row[2:] for row in records if row[3] == kind)
        for record_id, kind in ((42, 2), (7, 0x11))
    ]


def info(count, indicator=0x01020304):
    flags = 0x81 if count else 0x80
    return 4, 0x20, b"\x01", 0, struct.pack("<BBI", count, flags, indicator)


def fragments(record, selector, next_id):
    record_id, = struct.unpack_from("<H", record)
    next_bytes = struct.pack("<H", next_id)
    yield 4, 0x21, struct.pack("<HHBB", 0, selector, 0, 5), 0, next_bytes + record[:5]
    for offset in range(5, len(record), 16):
        data = record[offset:offset + 16]
        request = struct.pack("<HHBB", RESERVATION, record_id, offset, len(data))
        yield 4, 0x21, request, 0, next_bytes + data


def rejected(exchange, code):
    netfn, command, data, _, _ = exchange
    return netfn, command, data, code, b""


def cases(records):
    identity = (6, 1, b"", 0, DEVICE_ID)
    repository_only = (6, 1, b"", 0, bytes.fromhex("12 03 01 23 02 03 57 01 00 34 12"))
    reserve = (4, 0x22, b"", 0, struct.pack("<H", RESERVATION))
    start = [identity, info(2), reserve]
    first = list(fragments(records[0], 0, 7))
    second = list(fragments(records[1], 7, 0xFFFF))
    inventory = start + first + second
    completed = inventory + [info(2)]
    first_complete = start + first
    netfn, command, request, code, data = first[1]
    wrong_next = (netfn, command, request, code, b"\xff\xff" + data[2:])
    return {
        "complete": (completed, b"".join(records), None),
        "empty": ([identity, info(0)], b"", None),
        "repository_only": ([repository_only], None, "target does not advertise Device SDRs"),
        "reservation_denied": (start[:-1] + [rejected(reserve, 0xC1)], None,
                                "Reserve Device SDR Repository failed (completion code 193)"),
        "lost_header": (first_complete + [rejected(second[0], TIMEOUT_MARKER)], None,
                        "operation did not complete"),
        "failed_body": (first_complete + second[:1] + [rejected(second[1], 0xC0)], None,
                        "Get Device SDR failed (completion code 192)"),
        "early_end": (start + list(fragments(records[0], 0, 0xFFFF)), None,
                      "SDR chain ended before advertised record count"),
        "zero_link": (start + [next(fragments(records[0], 0, 0))], None,
                      "invalid next SDR record ID"),
        "changed_next_id": (start + [first[0], wrong_next], None,
                            "SDR next-record ID changed during read"),
        "changed_population": (inventory + [info(2, 0x01020305)], None,
                               "Device SDR Info changed during collection"),
        "existing": (completed, b"original capture", "output already exists"),
    }


def main():
    spec = importlib.util.spec_from_file_location("offline_replay", EXAMPLE / "replay.py")
    replay = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(replay)
    scenarios = cases(inventory_records())
    replay.COMMANDS = (COMMAND,)
    replay.exchanges = lambda _fixture, snapshot, _command: scenarios[snapshot["state"]][0]
    inputs = {"snapshots": {name: {"state": name} for name in scenarios}}
    with tempfile.TemporaryDirectory(prefix="moonipmi-device-dump-") as tmp:
        work = Path(tmp)
        # A test-only marker makes the simulated transport lose a reply before
        # it reaches the protocol decoder. All other exchanges use the normal fixture.
        template = (EXAMPLE / "memory_client.mbt.in").read_text()
        anchor = "  decode_response(response, netfn, command, sequence)"
        if template.count(anchor) != 1:
            raise SystemExit("The memory client fixture layout changed")
        replay.EXAMPLE = work
        timeout = (
            f"  if response[6] == {TIMEOUT_MARKER} {{\n"
            "    @async.with_timeout(1, async fn() { @async.sleep(200) })\n"
            "  }\n"
        )
        (work / "memory_client.mbt.in").write_text(template.replace(anchor, timeout + anchor))
        exe = replay.build_replay(work, inputs)
        env = {"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC"}
        for name, (_, expected_capture, diagnostic) in scenarios.items():
            directory = work / name
            directory.mkdir()
            path = directory / "result.sdr"
            if name == "existing":
                path.write_bytes(expected_capture)
            result = subprocess.run(
                [str(exe), "-E", "-H", "fixture.invalid", "-U", "fixture", *COMMAND.split()],
                cwd=directory, env={**env, "PSU_REPLAY": f"{name}/{COMMAND}"},
                capture_output=True, text=True, timeout=12,
            )
            if diagnostic is None:
                value = (0, "Dumping Device SDRs to 'result.sdr'\n", "")
                if (result.returncode, result.stdout, result.stderr) != value:
                    raise SystemExit(f"{name}: {result!r}")
            elif result.returncode != 1 or result.stdout or diagnostic not in result.stderr:
                raise SystemExit(f"{name}: {result!r}")
            observed = path.read_bytes() if path.exists() else None
            if observed != expected_capture or list(directory.glob(".moonipmi-*")):
                raise SystemExit(f"{name}: unexpected artifact or temporary file")
    print(f"Passed {len(scenarios)} in-memory Device SDR dump cases.")


if __name__ == "__main__":
    main()
