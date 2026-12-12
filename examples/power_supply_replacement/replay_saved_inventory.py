"""Check the three synthetic power-supply scenarios with a separately built SDK caller."""

import argparse
from hashlib import sha256
import json
import os
from pathlib import Path, PurePosixPath
import re
import shutil
import stat
import subprocess
import sys
import tempfile
from zipfile import ZipFile


EXAMPLE = Path(__file__).resolve().parent
ROOT = EXAMPLE.parents[1]
ROLES = ("empty-slot", "original", "original-fru-unreadable", "replacement")
SCENARIO_RESULT_SCHEMA = "moonipmi.saved-inventory-scenarios/v1"
SCENARIOS = (
    ("empty_slot_vs_present_unreadable", "empty slot differs from present with unreadable FRU; both identities remain unknown."),
    ("one_local_fru_with_changed_identity", "two aliases resolve to one local FRU; same slot and ID, different serial and asset tag."),
    ("no_backfill_for_earlier_sel", "independent saved SEL/SDR/FRU snapshots; missing earlier identity stays unknown."),
)


def unpack_matching_sdk(archive, sdk):
    """Accept only ZIP members matching files in the same checkout."""
    required = {
        "moon.mod", "moon.pkg", "build.py", "native_crypto/moon.pkg",
        "LICENSE", "NOTICE", "licenses/ipmitool-BSD.txt",
        "examples/power_supply_replacement/snapshots.json",
        "examples/power_supply_replacement/saved_inventory_sel.json",
        "examples/power_supply_replacement/saved_inventory_reader.mbt.in",
        "examples/power_supply_replacement/replay_saved_inventory.py",
    }
    with ZipFile(archive) as package:
        entries = [item for item in package.infolist() if not item.is_dir()]
        names = {item.filename for item in entries}
        if len(entries) != len(names) or not required <= names:
            missing = ", ".join(sorted(required - names))
            reason = f"missing required SDK members: {missing}" if missing else "duplicate SDK members"
            raise SystemExit("Build the SDK ZIP from this checkout before replay: " + reason)
        for item in entries:
            name = item.filename
            rel = PurePosixPath(name)
            mode = stat.S_IFMT(item.external_attr >> 16) if item.create_system == 3 else 0
            if (rel.is_absolute() or ".." in rel.parts or str(rel) != name
                    or "\\" in name or set(rel.parts) & {".git", ".mooncakes", "_build", ".local-evidence", "local-artifacts"}
                    or any(part == ".env" or part.startswith(".env.") for part in rel.parts)
                    or rel.suffix.lower() in {".pem", ".key", ".pcap", ".pcapng"}
                    or mode not in {0, stat.S_IFREG}
                    or name in {"examples/power_supply_replacement/reference.c",
                                "examples/power_supply_replacement/reference.py"}
                    or rel.name in {"ipmitool", "ipmievd", "libipmitool.a"}):
                raise SystemExit(f"Unexpected SDK member: {name}")
            checkout = ROOT / name
            if (not checkout.is_file() or checkout.resolve() != checkout
                    or checkout.stat().st_size != item.file_size):
                raise SystemExit(f"SDK member differs from this checkout: {name}")
            payload = package.read(item)
            if checkout.read_bytes() != payload:
                raise SystemExit(f"SDK member differs from this checkout: {name}")
            dest = sdk / name
            dest.parent.mkdir(parents=True, exist_ok=True)
            dest.write_bytes(payload)


def write_saved_inputs(root, *, create_root=False):
    inventory = json.loads((EXAMPLE / "snapshots.json").read_text())
    sel = json.loads((EXAMPLE / "saved_inventory_sel.json").read_text())
    if set(inventory["snapshots"]) != set(ROLES) or set(sel) != set(ROLES):
        raise SystemExit("Incomplete saved inventory inputs.")
    sdr = [bytes.fromhex(record) for record in inventory["sdr_records"]]
    fru_ids = {record[6] for record in sdr if record[3] == 0x11}
    sensors = [record[7] for record in sdr
               if record[3] in (1, 2) and record[12:14] == b"\x25\x6f"]
    if len(fru_ids) != 1 or len(sensors) != 1:
        raise SystemExit("The synthetic fixture must contain one local FRU and one presence sensor.")
    replays = {}
    for role in ROLES:
        snapshot = inventory["snapshots"][role]
        readings = bytes.fromhex(snapshot["sensor_reading"])
        completion = snapshot["fru_info_completion"]
        sel_records = [bytes.fromhex(record) for record in sel[role]]
        if not sel_records or any(len(record) != 16 for record in sel_records):
            raise SystemExit(f"Invalid saved SEL entries: {role}")
        files = {
            "controller.txt": b"fixture-controller",
            "sdr.bin": b"".join(sdr),
            "sensor-request.bin": bytes([0x10, 0x2d, sensors[0]]),
            "sensor-reply.bin": b"\x14\x2d\x00" + readings,
            "fru-request.bin": bytes([0x28, 0x10, next(iter(fru_ids))]),
            "fru-reply.bin": bytes([0x2c, 0x10, completion]),
            "sel.bin": b"".join(sel_records),
        }
        if completion == 0 and snapshot["fru_image"] is not None:
            files["fru.bin"] = bytes.fromhex(snapshot["fru_image"])
            files["fru-reply.bin"] += len(files["fru.bin"]).to_bytes(2, "little") + b"\x00"
        elif completion == 0 or snapshot["fru_image"] is not None:
            raise SystemExit(f"Inconsistent saved FRU status: {role}")
        replays[role] = files
    if create_root:
        root.mkdir()
    for role, files in replays.items():
        path = root / role
        path.mkdir()
        for name, data in files.items():
            with (path / name).open("xb") as output:
                output.write(data)


def sdk_declared_versions(sdk):
    module = (sdk / "moon.mod").read_text()
    sdk_version = re.search(r'^version\s*=\s*"([^"]+)"$', module, re.M)
    async_version = re.search(r'"moonbitlang/async@([^"]+)"', module)
    if sdk_version is None or async_version is None:
        raise SystemExit("Cannot determine the checkout's SDK and async versions.")
    return sdk_version[1], async_version[1]


def copy_declared_async(cache, workspace, version):
    cached = cache / "moonbitlang/async"
    manifest = next((cached / name for name in ("moon.mod", "moon.mod.json")
                     if (cached / name).is_file()), None)
    if manifest is None or not re.search(
        r'\bversion(?:"\s*:\s*|\s*=\s*)"' + re.escape(version) + '"', manifest.read_text()
    ):
        raise SystemExit(f"Preinstalled moonbitlang/async {version} is required for offline verification.")
    shutil.copytree(cached, workspace / ".mooncakes/moonbitlang/async")


def build_reader(workspace, sdk, cache, env, *, build_output=None):
    sdk_version, async_version = sdk_declared_versions(sdk)
    copy_declared_async(cache, workspace, async_version)
    app = workspace / "reader"
    command = app / "cmd/main"
    command.mkdir(parents=True)
    (workspace / "moon.work").write_text('members = ["./reader", "./sdk"]\n')
    (app / "moon.mod").write_text(
        'name = "demo/saved-inventory"\nversion = "0.1.0"\npreferred_target = "native"\n'
        f'import {{ "pangbit/moonipmi@{sdk_version}", "moonbitlang/async@{async_version}" }}\n'
    )
    (command / "moon.pkg").write_text(
        'import {\n  "pangbit/moonipmi" @ipmi,\n'
        '  "moonbitlang/async/fs",\n  "moonbitlang/async/os_error",\n'
        '  "moonbitlang/core/json",\n  "moonbitlang/core/env",\n  "moonbitlang/core/encoding/utf8",\n'
        '}\npkgtype(kind: "executable")\noptions(supported_targets: "native")\n'
    )
    shutil.copyfile(EXAMPLE / "saved_inventory_reader.mbt.in", command / "main.mbt")
    subprocess.run(
        ["moon", "build", "cmd/main", "--target", "native", "--deny-warn", "--frozen"],
        cwd=app, env=env, timeout=150, check=True, stdout=build_output,
    )
    return workspace / "_build/native/debug/build/demo/saved-inventory/cmd/main/main.exe"


def observe(reader, captures, env, *roles):
    result = subprocess.run(
        [str(reader), *(str(captures / role) for role in roles)],
        env=env, capture_output=True, text=True, timeout=15, check=True,
    )
    rows = list(map(json.loads, result.stdout.splitlines()))
    if result.stderr or len(rows) != len(roles):
        raise SystemExit("Unexpected output from the native saved inventory reader.")
    return dict(zip(roles, rows))


def verify_presence_replies(reader, captures, env, original):
    # Keep the same FRU image and SEL history while varying only the sensor evidence.
    capture = captures / "presence-reply-check"
    source = captures / "original"
    shutil.copytree(source, capture, ignore=shutil.ignore_patterns("sensor-request.bin", "sensor-reply.bin"))
    reply = capture / "sensor-reply.bin"
    for case in ("no saved exchange", "empty saved reply"):
        if case == "empty saved reply":
            shutil.copyfile(source / "sensor-request.bin", capture / "sensor-request.bin")
            reply.write_bytes(b"")
        result = subprocess.run([str(reader), str(capture)], env=env, capture_output=True, timeout=15)
        if result.returncode == 0 or result.stdout:
            raise SystemExit(f"An incomplete input produced an inventory observation: {case}")

    for payload, code, assumption in (
        ("14 2d cb", 0xCB, "Absent"),          # Requested sensor not present
        ("14 2d c0", 0xC0, None),              # Busy
        ("14 2d 00 00 e0 01 00", 0, None),     # Success, reading unavailable
    ):
        reply.write_bytes(bytes.fromhex(payload))
        row = observe(reader, captures, env, capture.name)[capture.name]
        expected = dict(original, presence_completion_code=code)
        del expected["presence"]
        if assumption is not None:
            expected["presence_assumption"] = assumption
        if row != expected:
            raise SystemExit(f"Saved sensor reply changed the wrong inventory fields: {payload}")


def verify_missing_image(reader, captures, env, original, replacement):
    source = captures / "original"
    prior = captures / "original-without-image"
    shutil.copytree(source, prior, ignore=shutil.ignore_patterns("fru.bin"))
    observed = observe(reader, captures, env, prior.name, "replacement")
    expected = dict(original, fru_status="image_not_supplied", serial=None, tag=None)
    if observed != {prior.name: expected, "replacement": replacement}:
        raise SystemExit("Missing the earlier FRU image changed presence, SEL or replacement evidence.")

    def reject(detail, diagnostic=""):
        result = subprocess.run([str(reader), str(prior)], env=env, capture_output=True, text=True, timeout=15)
        if result.returncode == 0 or result.stdout or not result.stderr or diagnostic not in result.stderr:
            raise SystemExit(f"Invalid saved FRU evidence ({detail}): {result!r}")

    image = prior / "fru.bin"
    image.mkdir()
    reject("image path is a directory")
    image.rmdir()
    image.write_bytes(b"")
    reject("empty saved image", "stored FRU image size differs from the saved declaration")
    shutil.copyfile(source / "fru.bin", image)
    shutil.copyfile(captures / "original-fru-unreadable/fru-reply.bin", prior / "fru-reply.bin")
    reject("supplied image conflicts with failed Area Info",
           "failed saved FRU Area Info reply has unexpected data or image")


def require_capture_files(directory, recorded_digests):
    changed = [name for name, digest in recorded_digests.items()
               if sha256((directory / name).read_bytes()).digest() != digest]
    if changed:
        raise ValueError("Files differ from capture evidence: " + ", ".join(changed))


def verify_independent_captures(reader, captures, env, original, replacement):
    # The collector supplies the controller and capture IDs. Directory names
    # and the labels inside their files only make these fixtures readable.
    first = ("fixture-controller-a", "capture-a")
    second = ("fixture-controller-b", "capture-b")
    left = captures / first[1]
    right = captures / second[1]
    for (controller, role), source in ((first, "original"), (second, "replacement")):
        directory = captures / role
        shutil.copytree(captures / source, directory)
        (directory / "controller.txt").write_text(controller, encoding="utf-8")

    # Keep the locator and SEL IDs, slot, and FRU image sizes identical.
    repository = bytearray((right / "sdr.bin").read_bytes())
    if repository[3] != 0x11:
        raise SystemExit("Expected a FRU locator first in the synthetic SDR data.")
    repository[14] ^= 1  # OEM byte of the first locator.
    (right / "sdr.bin").write_bytes(repository)
    event = dict(original["events"][0], timestamp=original["events"][0]["timestamp"] + 1)
    record = bytearray.fromhex(event["raw_hex"])
    record[3:7] = event["timestamp"].to_bytes(4, "little")
    (right / "sel.bin").write_bytes(record)
    event["raw_hex"] = record.hex()

    # Save digests while the file-to-capture relationship is known. Keep this
    # caller-owned evidence separate from the directories being inspected.
    evidence = {scope: {item.name: sha256(item.read_bytes()).digest()
                        for item in directory.iterdir()}
                for scope, directory in ((first, left), (second, right))}
    for scope, directory in ((first, left), (second, right)):
        require_capture_files(directory, evidence[scope])
    rows = observe(reader, captures, env, left.name, right.name)
    expected_left = dict(original, controller=first[0])
    expected_right = dict(replacement, controller=second[0], events=[event])
    if rows != {left.name: expected_left, right.name: expected_right}:
        raise SystemExit("Separately verified captures produced unexpected rows.")

    # Each substitution preserves the protocol fields that the SDK can check.
    for name, changed in (("sdr.bin", {}),
                          ("fru.bin", {"serial": replacement["serial"], "tag": replacement["tag"]}),
                          ("sel.bin", {"events": [event]})):
        mixed = captures / ("substituted-" + name)
        shutil.copytree(left, mixed)
        shutil.copyfile(right / name, mixed / name)
        try:
            require_capture_files(mixed, evidence[first])
        except ValueError as error:
            if str(error) != "Files differ from capture evidence: " + name:
                raise
        else:
            raise SystemExit("Capture evidence accepted substituted " + name)
        # Intentionally bypass the caller's check to demonstrate the SDK boundary.
        if observe(reader, captures, env, mixed.name)[mixed.name] != dict(expected_left, **changed):
            raise SystemExit("Unexpected unchecked observation for " + name)


def verify(known, missing, captures):
    if set(known) != {"empty-slot", "original", "replacement"} or set(missing) != {
        "original-fru-unreadable", "replacement",
    }:
        raise SystemExit("Unexpected saved inventory scenario roles.")
    if missing["replacement"] != known["replacement"]:
        raise SystemExit("The replacement changed when earlier inventory was missing.")
    rows = known | missing
    expected = {
        "empty-slot": ("Absent", "area_info_failed", 0xCB, None, None, 2),
        "original": ("Present", "image_supplied", 0, "SN-010", "AT-ORIGINAL", 1),
        "replacement": ("Present", "image_supplied", 0, "SN-020", "AT-NEW", 3),
        "original-fru-unreadable": ("Present", "area_info_failed", 0xCB, None, None, 1),
    }
    event_prefix = [
        (33, 1700000000, 49, 0, "Present"),
        (23, 1700000060, 49, 1, "Absent"),
        (50, 1700000120, 49, 0, "Present"),
    ]
    event_keys = {"id", "timestamp", "sensor", "offset", "label", "raw_hex"}
    for role, row in rows.items():
        want = expected[role]
        values = tuple(row.get(k) for k in ("presence", "fru_status", "completion", "serial", "tag"))
        if (values != want[:5] or row["presence_completion_code"] != 0 or "presence_assumption" in row
                or (row["controller"], row["slot"], row["sensor"]) !=
                ("fixture-controller", "10.1", "PSU 1 presence")
                or (row["fru_id"], row["locator_keys"], row["aliases"]) !=
                (10, 1, ["PSU inventory", "PSU slot alias"])):
            raise SystemExit(f"Unexpected inventory observation: {role}")
        events = row["events"]
        actual = [tuple(event.get(key) for key in ("id", "timestamp", "sensor", "offset", "label"))
                  for event in events]
        if any(set(event) != event_keys for event in events) or actual != event_prefix[:want[5]]:
            raise SystemExit(f"Unexpected or attributed SEL events: {role}")
        saved = (captures / role / "sel.bin").read_bytes()
        if [event["raw_hex"] for event in events] != [saved[i:i + 16].hex() for i in range(0, len(saved), 16)]:
            raise SystemExit(f"The original SEL bytes or order changed: {role}")
    if rows["original"]["events"] != rows["original-fru-unreadable"]["events"]:
        raise SystemExit("The earlier events changed when the contemporaneous FRU was unreadable.")
    return [{"id": name, "status": "passed"} for name, _ in SCENARIOS]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("sdk_zip", type=Path, nargs="?", help="SDK ZIP made with moon package from this checkout")
    parser.add_argument("--dependency-cache", type=Path, default=ROOT / ".mooncakes",
                        help="preinstalled MoonBit dependencies (default: this checkout's .mooncakes)")
    parser.add_argument("--json-result", action="store_true", help="write the three scenario results as JSON")
    parser.add_argument("--check-capture-scope", action="store_true",
                        help="also replay two independent captures with colliding local IDs")
    parser.add_argument("--write-fixtures", type=Path, metavar="NEW_DIR",
                        help="write only the bundled synthetic snapshots without building anything")
    args = parser.parse_args()
    if args.write_fixtures is not None:
        if args.sdk_zip is not None or args.json_result or args.check_capture_scope:
            parser.error("--write-fixtures does not take an SDK ZIP, --json-result or --check-capture-scope")
        try:
            write_saved_inputs(args.write_fixtures, create_root=True)
        except FileExistsError:
            raise SystemExit("Choose a new fixture directory; existing paths will not be overwritten.") from None
        except OSError as error:
            raise SystemExit(f"Could not write the synthetic fixture files: {error}") from error
        print("Wrote four bundled synthetic snapshots: " + ", ".join(ROLES))
        return
    if args.sdk_zip is None:
        parser.error("provide an SDK ZIP or --write-fixtures NEW_DIR")
    build_variables = ("PATH", "HOME", "TMPDIR", "MOON_HOME", "PKG_CONFIG_PATH", "PKG_CONFIG_LIBDIR")
    env = {key: os.environ[key] for key in build_variables if key in os.environ}
    env.update(LC_ALL="C", TZ="UTC", RUST_LOG="error", HOMEBREW_NO_AUTO_UPDATE="1")
    with tempfile.TemporaryDirectory(prefix="moonipmi-saved-inventory-") as temp:
        workspace = Path(temp).resolve()
        if ROOT in workspace.parents:
            raise SystemExit("Use temporary storage outside the checkout.")
        sdk = workspace / "sdk"
        unpack_matching_sdk(args.sdk_zip, sdk)
        captures = workspace / "captures"
        write_saved_inputs(captures, create_root=True)
        reader = build_reader(workspace, sdk, args.dependency_cache, env,
                              build_output=sys.stderr if args.json_result else None)
        known = observe(reader, captures, env, "empty-slot", "original", "replacement")
        missing = observe(reader, captures, env, "original-fru-unreadable", "replacement")
        scenarios = verify(known, missing, captures)
        verify_missing_image(reader, captures, env, known["original"], known["replacement"])
        verify_presence_replies(reader, captures, env, known["original"])
        if args.check_capture_scope:
            verify_independent_captures(reader, captures, env, known["original"], known["replacement"])
    print("PASS: saved sensor completions distinguish an inaccessible presence sensor from missing evidence.",
          file=sys.stderr if args.json_result else sys.stdout)
    print("PASS: absent earlier FRU image keeps the raw SEL and unknown identity; invalid image inputs are rejected.",
          file=sys.stderr if args.json_result else sys.stdout)
    if args.check_capture_scope:
        print("PASS: two independent captures preserve their own FRU identity and raw SEL; capture evidence rejects each substituted SDR, FRU or SEL file.",
              file=sys.stderr if args.json_result else sys.stdout)
    for _, description in SCENARIOS:
        print("PASS: " + description, file=sys.stderr if args.json_result else sys.stdout)
    if args.json_result:
        print(json.dumps({"schema": SCENARIO_RESULT_SCHEMA, "scenarios": scenarios}))


if __name__ == "__main__":
    main()
