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
            result = subprocess.run([str(cli), *options, *command, kind, str(fixture)],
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
    print("Passed 10 native host capability file cases; no host interface or network was opened.")


if __name__ == "__main__":
    main()
