"""Verify native SOL configuration reads via synthetic in-memory responses."""

import importlib.util
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
COMMAND = "sol config"


def main():
    spec = importlib.util.spec_from_file_location(
        "offline_replay", ROOT / "examples/power_supply_replacement/replay.py")
    replay = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(replay)

    def text(kind, channel, revision, *rows):
        return f"SOL {kind} on channel {channel} (reported configuration)\n" + (
            f"  Revision (raw)    : 0x{revision:02x}\n" + "\n".join(rows) + "\n")

    cases = {
        "enabled": ("enabled", 14, 0, b"\x31\xff", text("enable setting", 14, 0x31,
                    "  Configured Enabled: yes (raw 0xff)"), ""),
        "disabled": ("enabled", 1, 0, b"\x11\xfe", text("enable setting", 1, 0x11,
                     "  Configured Enabled: no (raw 0xfe)"), ""),
        "buffer-max": ("buffering", 11, 0, b"\x11\xff\xff", text("buffering", 11, 0x11,
                       "  Accumulation      : 1275 ms (raw 0xff)", "  Send Threshold    : 255 (raw 0xff)"), ""),
        "buffer-min": ("buffering", 1, 0, b"\x11\x01\x01", text("buffering", 1, 0x11,
                       "  Accumulation      : 5 ms (raw 0x01)", "  Send Threshold    : 1 (raw 0x01)"), ""),
        "buffer-reserved": ("buffering", 14, 0, b"\xff\x00\x00", text("buffering", 14, 0xff,
                            "  Accumulation      : unrecognized (raw 0x00)",
                            "  Send Threshold    : unrecognized (raw 0x00)"), ""),
        "retry-back-to-back": ("retries", 14, 0, b"\x11\x02\x00", text("retries", 14, 0x11,
                               "  Retry Count       : 2 (raw 0x02)", "  Configured Interval: back-to-back (raw 0x00)"), ""),
        "retry-zero-count": ("retries", 1, 0, b"\x11\xf8\x01", text("retries", 1, 0x11,
                             "  Retry Count       : no retries (raw 0xf8)", "  Configured Interval: 10 ms (raw 0x01)"), ""),
        "retry-max": ("retries", 11, 0, b"\x21\xff\xff", text("retries", 11, 0x21,
                      "  Retry Count       : 7 (raw 0xff)", "  Configured Interval: 2550 ms (raw 0xff)"), ""),
        "enable-unsupported": ("enabled", 1, 0x80, b"", "", "Get SOL Enable configuration failed (completion code 128)"),
        "buffer-bad-width": ("buffering", 14, 0, b"\x11\x11", "",
                             "SOL buffering configuration requires a revision and two value bytes"),
        "retry-bad-width": ("retries", 1, 0, b"\x11\x01\x01\x01", "",
                            "SOL retry configuration requires a revision and two value bytes"),
        "rate-nonvolatile": ("nonvolatile-bit-rate", 11, 0, b"\x11\xa7", text("nonvolatile bit rate", 11, 0x11,
                             "  Configured Bit Rate: 19200 bps (raw 0xa7)"), ""),
        "rate-volatile": ("volatile-bit-rate", 14, 0, b"\x21\x0a", text("volatile bit rate", 14, 0x21,
                          "  Configured Bit Rate: 115200 bps (raw 0x0a)"), ""),
        "rate-follow": ("volatile-bit-rate", 1, 0, b"\x11\xf0", text("volatile bit rate", 1, 0x11,
                         "  Configured Bit Rate: follow serial setting if shared (raw 0xf0)"), ""),
        "rate-reserved": ("nonvolatile-bit-rate", 1, 0, b"\x11\x05", text("nonvolatile bit rate", 1, 0x11,
                           "  Configured Bit Rate: unrecognized (raw 0x05)"), ""),
        "rate-optional-unsupported": ("volatile-bit-rate", 11, 0x80, b"", "",
                                      "Get SOL bit rate configuration failed (completion code 128)"),
        "rate-bad-width": ("nonvolatile-bit-rate", 14, 0, b"\x11\x07\x00", "",
                           "SOL bit rate configuration requires a revision and one value byte"),
    }
    selectors = {"enabled": 1, "buffering": 3, "retries": 4, "nonvolatile-bit-rate": 5, "volatile-bit-rate": 6}

    def exchanges(_fixture, snapshot, _command):
        field, channel, code, data, *_ = cases[snapshot["state"]]
        yield 0x0c, 0x22, bytes((channel, selectors[field], 0, 0)), code, data

    replay.COMMANDS = (COMMAND,)
    replay.exchanges = exchanges
    fixture = {"snapshots": {name: {"state": name} for name in cases}}
    with tempfile.TemporaryDirectory(prefix="moonipmi-sol-config-") as work:
        cli = replay.build_replay(Path(work), fixture)
        args = [str(cli), "-E", "-H", "fixture.invalid", "-U", "fixture", *COMMAND.split()]
        for name, (field, channel, _, _, stdout, error) in cases.items():
            env = {"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC", "PSU_REPLAY": f"{name}/{COMMAND}"}
            result = subprocess.run(args + [str(channel), field], env=env, capture_output=True, text=True, timeout=10)
            if (result.returncode, result.stdout) != (int(bool(error)), stdout) or (
                error not in result.stderr if error else bool(result.stderr)
            ):
                raise SystemExit(f"{name}: {result!r}")
    print("Passed 17 in-memory native SOL configuration cases; one exact read and no writes or serial stream.")


if __name__ == "__main__":
    main()
