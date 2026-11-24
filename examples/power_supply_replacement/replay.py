#!/usr/bin/env python3
"""Replay two native CLI commands for one synthetic power supply, entirely in memory."""
import argparse
import json
import os
from pathlib import Path
import shutil
import struct
import subprocess
import tempfile


EXAMPLE = Path(__file__).resolve().parent
ROOT = EXAMPLE.parents[1]
COMMANDS = ("sdr elist all", "fru print")


def repository_info(count):
    return struct.pack("<BHHIIB", 0x51, count, 0xffff, 0, 0, 2)


def repository_reads(records):
    yield 10, 0x20, b"", 0, repository_info(len(records))
    yield 10, 0x22, b"", 0, b"\x01\x00"
    for index, record in enumerate(records):
        record_id = int.from_bytes(record[:2], "little")
        next_id = records[index + 1][:2] if index + 1 < len(records) else b"\xff\xff"
        for offset in [0, *range(5, len(record), 16)]:
            count = 5 if offset == 0 else min(16, len(record) - offset)
            selector = 0 if index == 0 and offset == 0 else record_id
            request = struct.pack("<HHBB", 1, selector, offset, count)
            yield 10, 0x23, request, 0, next_id + record[offset:offset + count]


def exchanges(fixture, snapshot, command):
    records = [bytes.fromhex(row) for row in fixture["sdr_records"]]
    if command == "fru print":
        yield 6, 1, b"", 0, bytes.fromhex(fixture["device_id"])
    yield from repository_reads(records)
    if command == "sdr elist all":
        yield 4, 0x2d, b"\x31", 0, bytes.fromhex(snapshot["sensor_reading"])
        return
    # Two SDR names identify FRU 10 on this controller. Both reads are expected.
    for _ in range(2):
        image = bytes.fromhex(snapshot["fru_image"] or "")
        completion = snapshot["fru_info_completion"]
        info = b"" if completion else struct.pack("<HB", len(image), 0)
        yield 10, 0x10, b"\x0a", completion, info
        for offset in range(0, len(image), 16):
            chunk = image[offset:offset + 16]
            request = struct.pack("<BHB", 10, offset, len(chunk))
            yield 10, 0x11, request, 0, bytes([len(chunk)]) + chunk


def checked(data):
    return data + bytes([-sum(data) % 256])


def literal(data):
    return 'b"' + "".join(f"\\x{byte:02x}" for byte in data) + '"'


def fixture_source(fixture):
    arms = []
    for name, snapshot in fixture["snapshots"].items():
        for command in COMMANDS:
            pairs = []
            for i, (netfn, cmd, data, code, payload) in enumerate(exchanges(fixture, snapshot, command)):
                sequence = (i % 64) << 2
                request = checked(bytes([0x20, netfn << 2])) + checked(bytes([0x81, sequence, cmd]) + data)
                reply = checked(bytes([0x81, (netfn + 1) << 2])) + checked(bytes([0x20, sequence, cmd, code]) + payload)
                pairs.append(f"({literal(request)}, {literal(reply)})")
            key = json.dumps(name + "/" + command)
            arms.append(f"{key} => [" + ",\n".join(pairs) + "]")
    return ("///|\npub fn replacement_fixture(key : String) -> Client {\n"
            "  let exchanges : Array[(Bytes, Bytes)] = match key {\n" + "\n".join(arms) +
            '\n_ => abort("unknown replacement fixture")\n}\n{ exchanges, next: 0 }\n}\n')


def build_replay(work, fixture):
    # Copy just the SDK, its native dependency and the CLI into the disposable module.
    for source in [*ROOT.glob("*.mbt"), ROOT / "moon.mod", ROOT / "moon.pkg", ROOT / "build.py"]:
        if not source.name.endswith(("_test.mbt", "_wbtest.mbt")):
            shutil.copy2(source, work)
    for relative in ("native_crypto", "cmd/moonipmi", ".mooncakes"):
        shutil.copytree(ROOT / relative, work / relative)
    client = work / "client.mbt"
    # Keep the production ReadCommand dispatch. Replace the transport and session only.
    declarations = client.read_text().split("///|")
    read, = [block for block in declarations if "pub async fn Client::read(" in block]
    client.write_text((EXAMPLE / "memory_client.mbt.in").read_text() + "\n///|" + read)
    (work / "replacement_fixture.mbt").write_text(fixture_source(fixture))
    main = work / "cmd/moonipmi/main.mbt"
    text = main.read_text()
    begin = text.index("      let password = password_from_environment()")
    end = text.index("      defer client.abort()", begin)
    main.write_text(text[:begin] +
                    '      let client = @ipmi.replacement_fixture(@env.get_env_var("PSU_REPLAY").unwrap())\n' +
                    text[end:])
    build = subprocess.run(["moon", "build", "cmd/moonipmi", "--target", "native", "--frozen"],
                           cwd=work, env={**os.environ, "RUST_LOG": "error"}, capture_output=True)
    if build.returncode:
        raise SystemExit((build.stdout + build.stderr).decode(errors="replace"))
    return work / "_build/native/debug/build/cmd/moonipmi/moonipmi.exe"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--reference-profile", type=Path, help="existing pinned reference profile.json")
    options = parser.parse_args()
    if options.reference_profile and not (EXAMPLE / "reference.py").is_file():
        parser.error("--reference-profile requires a Git source checkout with the comparison adapter")
    if not (ROOT / ".mooncakes/moonbitlang/async").is_dir():
        raise SystemExit("The checkout needs its existing MoonBit dependencies before offline replay.")
    fixture = json.loads((EXAMPLE / "snapshots.json").read_text())
    with tempfile.TemporaryDirectory(prefix="moonipmi-psu-") as tmp:
        work = Path(tmp)
        executable = build_replay(work, fixture)
        reference = None
        if options.reference_profile:
            from reference import build_reference
            info = repository_info(len(fixture["sdr_records"]))
            reference = build_reference(options.reference_profile, work, fixture, info)
        for index, (name, snapshot) in enumerate(fixture["snapshots"].items()):
            print(f"\n[{name}]")
            for command in COMMANDS:
                env = {"PATH": os.environ["PATH"], "LC_ALL": "C", "TZ": "UTC",
                       "PSU_REPLAY": name + "/" + command}
                args = ["-E", "-H", "fixture.invalid", "-U", "fixture", *command.split()]
                result = subprocess.run([executable, *args], env=env, capture_output=True, timeout=15)
                expected = snapshot["expected"][command]
                output = "".join(expected["stdout"]).encode("ascii")
                if (result.stdout, result.stderr, result.returncode) != (output, b"", expected["exit"]):
                    raise SystemExit(f"{name} / {command} differs from ipmitool 1.8.19: {result!r}")
                if reference:
                    actual = subprocess.run([reference, str(index), *command.split()],
                                            env=env, capture_output=True, timeout=15)
                    if (actual.stdout, actual.stderr, actual.returncode) != (result.stdout, result.stderr, result.returncode):
                        raise SystemExit(f"{name} / {command} differs from the local reference: {actual!r}")
                print(f"$ moonipmi {command}  (exit {result.returncode})")
                print(result.stdout.decode("ascii"), end="")
    comparison = "the local ipmitool 1.8.19 reference" if reference else "recorded ipmitool 1.8.19 output"
    print(f"\nAll eight command results matched {comparison}.")


if __name__ == "__main__":
    main()
