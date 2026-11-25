"""Exercise the regular native CLI on saved synthetic host-capability payloads."""

import os
from pathlib import Path
import subprocess
import sys
import tempfile


def main():
    if len(sys.argv) != 2:
        raise SystemExit("Usage: python3 tools/host_capabilities_file_check.py <normal native CLI>")
    cli = Path(sys.argv[1]).resolve(strict=True)
    command = ("host", "decode-capabilities")
    with tempfile.TemporaryDirectory(prefix="moonipmi-host-capability-file-") as tmp:
        fixture = Path(tmp) / "stored payload.bin"

        def run(kind, data, *options):
            fixture.write_bytes(data)
            if kind is None:
                action = ("host", "decode-message-flags")
            elif kind == "event-buffer":
                action = ("host", "decode-event-buffer")
            else:
                action = (*command, kind)
            result = subprocess.run([str(cli), *options, *action, str(fixture)],
                                    env={"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC"},
                                    capture_output=True, text=True, timeout=8)
            assert fixture.read_bytes() == data
            return result

        for kind, raw, details in (
            ("ssif", b"\x00\x88\x41\x3f",
             ("Interface Version: 1 (code 0)", "Transactions     : multipart start, middle and end",
              "PEC              : advertised", "Input Bytes      : 65", "Output Bytes     : 63")),
            ("ssif", b"\xa5\xc7\x20\x20",
             ("Interface Version: unrecognized (code 7)", "Transactions     : unrecognized",
              "PEC              : not advertised", "Input Bytes      : 32", "Output Bytes     : 32")),
            ("kcs", b"\x88\xf0\xff", ("Interface Version: 1 (code 0)", "Input Byte Limit : 255 or more")),
            ("smic", b"\x00\x02\x20", ("Interface Version: unrecognized (code 2)", "Input Byte Limit : 32")),
            ("bt", b"\x02\xff\x80\x1e\x03",
             ("Outstanding      : 2", "Input Length Max : 255", "Output Length Max: 128",
              "Response Seconds : 30", "Reported Retries : 3")),
        ):
            result = run(kind, raw)
            title = f"Saved {kind.upper()} host interface capabilities (reported, not verified)\n"
            expected = title + f"  Raw Payload      : {raw.hex()}\n" + "".join("  " + row + "\n" for row in details)
            if (result.returncode, result.stderr, result.stdout) != (0, "", expected):
                raise SystemExit(str(result))
        for kind, raw, error, options in (
            ("ssif", b"\x00\x00\x20", "SSIF capability payload must contain 4 bytes", ()),
            ("kcs", b"\x00\x00\x00", "KCS or SMIC reported a zero input limit", ()),
            ("bt", b"\x02\xff\x80\x1f\x03", "BT capability payload contains an invalid count, size or timeout", ()),
            ("bt", b"\0" * 6, "host capability payload exceeds the 5-byte limit", ()),
            ("smic", b"\x00\x02\x20", "host decode-capabilities accepts no BMC or CSV options", ("-E",)),
        ):
            result = run(kind, raw, *options)
            if result.returncode != 1 or result.stdout or error not in result.stderr:
                raise SystemExit(str(result))
        labels = ("Receive Message Available", "Event Message Buffer Full", "Watchdog Pre-timeout")
        for value, expected in (
            (0xf4, ("not reported", "not reported", "not reported")),
            (0x03, ("reported", "reported", "not reported")),
            (0x08, ("not reported", "not reported", "reported")),
        ):
            result = run(None, bytes([value]))
            lines = result.stdout.splitlines()
            if (result.returncode or result.stderr or not lines or
                    lines[0] != "Saved host message flags (reported, no queue was read)" or
                    [tuple(part.strip() for part in line.split(":", 1)) for line in lines[1:]] !=
                    [("Flags (raw)", f"0x{value:02x}"), *zip(labels, expected)]):
                raise SystemExit(str(result))
        for raw, message, options in (
            (b"", "Get Message Flags payload must contain 1 byte", ()),
            (b"\x01\x02", "host message flags payload exceeds the 1-byte limit", ()),
            (b"\x01", "host decode-message-flags accepts no BMC or CSV options", ("-E",)),
        ):
            result = run(None, raw, *options)
            if result.returncode != 1 or result.stdout or message not in result.stderr:
                raise SystemExit(str(result))
        event = b"\x02\x00\x00\x00\x20\x20\x00\x04\x25\x31\x6f\x00\xff\xff"
        for prefix, label in (
            (b"\xff\xff", "not established (reserved raw record ID)"),
            (b"\x00\x00", "not established (reserved raw record ID)"),
            (b"\xfe\xff", "0xfffe (reported, not verified)"),
        ):
            raw = prefix + event
            result = run("event-buffer", raw)
            if (result.returncode or result.stderr or
                    "Saved host event buffer record (no queue was read)" not in result.stdout or
                    f"Reported SEL ID  : {label}\n" not in result.stdout or raw.hex() not in result.stdout or
                    "Description      : Present" not in result.stdout or "Product Serial" in result.stdout):
                raise SystemExit(str(result))
        for raw, message, options in (
            (event, "SEL record must contain 16 bytes", ()),
            (b"\0" * 17, "host event buffer payload exceeds the 16-byte limit", ()),
            (b"\xff\xff" + event, "host decode-event-buffer accepts no BMC or CSV options", ("-E",)),
        ):
            result = run("event-buffer", raw, *options)
            if result.returncode != 1 or result.stdout or message not in result.stderr:
                raise SystemExit(str(result))
    print("Passed 10 native host capability file cases; no host interface or network was opened.")
    print("Passed 6 native host message flags file cases; no queue was read or changed.")
    print("Passed 6 native saved host event buffer cases; no log or queue was contacted.")


if __name__ == "__main__":
    main()
