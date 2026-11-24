"""Verify the offline SDK, source and saved captures using preinstalled native dependencies."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import re
import shutil
import subprocess
import sys
import tempfile
from zipfile import ZipFile

ENV = {**os.environ, "RUST_LOG": "error", "PYTHONDONTWRITEBYTECODE": "1", "LC_ALL": "C", "TZ": "UTC"}


def sha(data):
    return hashlib.sha256(data).hexdigest()


def command(args, cwd):
    result = subprocess.run(args, cwd=cwd, env=ENV, capture_output=True, text=True, timeout=150)
    if result.returncode:
        raise RuntimeError(f"{args[0]} exited {result.returncode}\n{result.stdout}\n{result.stderr}")
    return result.stdout


def check_archive(path, role, expected):
    try:
        actual = sha(path.read_bytes())
    except OSError as exc:
        raise SystemExit(f"Cannot read {role} ZIP {path}: {exc.strerror}") from None
    if actual != expected:
        raise SystemExit(
            f"{role} ZIP SHA-256 mismatch for {path.name}\n"
            f"  expected {expected}\n  received {actual}\n"
            "Supply the SDK ZIP first and its matching Git source ZIP second."
        )


def check_capture_files(root, expected):
    mismatches = {}
    for role, files in expected.items():
        try:
            actual = {p.name: sha(p.read_bytes()) for p in (root / role).iterdir()}
        except OSError as exc:
            raise SystemExit(f"Cannot read captures/{role}: {exc.strerror}. Restore it from the replay kit.") from None
        if actual != files:
            mismatches[role] = actual
    if not mismatches:
        return
    if (mismatches.get("original") == expected["replacement"]
            and mismatches.get("replacement") == expected["original"]):
        raise SystemExit(
            "captures/original and captures/replacement are swapped. "
            "Exchange these two directories and run verification again."
        )
    paths = ", ".join(f"captures/{role}" for role in mismatches)
    raise SystemExit(f"Capture files differ from manifest.json in {paths}. Restore them from the replay kit.")


def check_inputs(kit, manifest, package, source):
    check_archive(package, "SDK", manifest["sdk_zip_sha256"])
    check_archive(source, "Source", manifest["source_archive_sha256"])
    check_capture_files(kit / "captures", manifest["captures"])
    if not __debug__:
        raise SystemExit("Replay checks require assertions. Remove -O/-OO and unset PYTHONOPTIMIZE.")
    sel = (kit / "sel-fixture.json").read_bytes()
    assert sha(sel) == manifest["sel_fixture_sha256"]
    assert sha((kit / "reader/cmd/main/main.mbt").read_bytes()) == manifest["consumer_source_sha256"]
    assert sha((kit / "reader/moon.mod").read_bytes()) == manifest["consumer_module_sha256"]
    with ZipFile(package) as sdk, ZipFile(source) as src:
        assert sdk.testzip() is None and src.testzip() is None
        assert src.comment.decode() == manifest["sdk_commit"]
        assert len(sdk.namelist()) == len(set(sdk.namelist())) == manifest["sdk_file_count"]
        assert sum(not i.is_dir() for i in src.infolist()) == manifest["source_file_count"]
        for name in sdk.namelist():
            assert sdk.read(name) == src.read(manifest["source_archive_prefix"] + name), name
        mod = sdk.read("moon.mod").decode()
        assert re.search(r'^version\s*=\s*"0\.2\.0"$', mod, re.M)
        fixture = sdk.read(manifest["inventory_fixture_path"])
        assert sha(fixture) == manifest["inventory_fixture_sha256"]
    inventory = json.loads(fixture)
    saved = json.loads(sel)
    assert inventory["sdr_records"] == saved["sdr_records"]
    for label in manifest["captures"]:
        folder = kit / "captures" / label
        selected = saved["sel_records"][:saved["snapshots"][label]["sel_entries"]]
        assert (folder / "sel.bin").read_bytes() == b"".join(bytes.fromhex(rec) for rec in selected)
        assert (folder / "sdr.bin").read_bytes() == b"".join(bytes.fromhex(rec) for rec in inventory["sdr_records"])
        if inventory["snapshots"][label]["fru_image"] is None:
            assert not (folder / "fru.bin").exists()
        else:
            assert (folder / "fru.bin").read_bytes() == bytes.fromhex(inventory["snapshots"][label]["fru_image"])


def check_observations(rows):
    expected = {
        "empty-slot": ("Absent", 203, None, None, 2),
        "original": ("Present", 0, "SN-010", "AT-ORIGINAL", 1),
        "replacement": ("Present", 0, "SN-020", "AT-NEW", 3),
        "original-fru-unreadable": ("Present", 203, None, None, 1),
    }
    retained = [(33, 1700000000, "Present"), (23, 1700000060, "Absent"), (50, 1700000120, "Present")]
    for label, (presence, completion, serial, tag, count) in expected.items():
        row = rows[label]
        assert (row["controller"], row["slot"], row["sensor"]) == ("fixture-controller", "10.1", "PSU 1 presence")
        assert (row["fru_id"], row["locator_keys"]) == (10, 1)
        assert row["aliases"] == ["PSU inventory", "PSU slot alias"]
        assert (row["presence"], row["completion"], row["serial"], row["tag"]) == (presence, completion, serial, tag)
        assert [(e["id"], e["timestamp"], e["label"]) for e in row["events"]] == retained[:count]
        assert all(e["sensor"] == 49 for e in row["events"])
    assert rows["original"]["events"] == rows["original-fru-unreadable"]["events"]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("sdk_zip", type=Path)
    parser.add_argument("source_zip", type=Path)
    parser.add_argument("dependency_cache", type=Path, nargs="?", help="preinstalled MoonBit dependency cache for the native replay")
    parser.add_argument("--kit-dir", type=Path, default=Path(__file__).resolve().parent,
                        help="unpacked SEL replay kit (default: next to this script)")
    parser.add_argument("--inputs-only", action="store_true",
                        help="verify the archives and capture files, then exit before the native replay")
    args = parser.parse_args()
    if not args.inputs_only and args.dependency_cache is None:
        parser.error("the native replay requires dependency_cache (or use --inputs-only)")
    kit = args.kit_dir.resolve()
    if not (kit / "manifest.json").is_file():
        parser.error("cannot find manifest.json: supply the unpacked SEL replay directory with --kit-dir")
    manifest = json.loads((kit / "manifest.json").read_text())
    package, source = args.sdk_zip.resolve(), args.source_zip.resolve()
    check_inputs(kit, manifest, package, source)
    if args.inputs_only:
        print(f"Verified SDK and source ZIPs and saved capture inputs for {manifest['sdk_commit']}.")
        return
    cache = args.dependency_cache.resolve()
    with tempfile.TemporaryDirectory(prefix="moonipmi-020-reader-") as tmp:
        ws = Path(tmp).resolve()
        assert not ws.is_relative_to(kit)
        app, sdk = ws / "reader", ws / "sdk"
        with ZipFile(package) as archive:
            archive.extractall(sdk)
        shutil.copytree(kit / "reader", app)
        shutil.copytree(cache, ws / ".mooncakes")
        (ws / "moon.work").write_text('members = ["./reader", "./sdk"]\n')
        command(["moon", "build", "cmd/main", "--target", "native", "--deny-warn", "--frozen"], app)
        tree = json.loads(command(["moon", "tree", "--json"], app))
        mods = {m["name"]: m for m in tree["modules"]}
        resolved = mods["pangbit/moonipmi"]
        assert resolved["version"] == "0.2.0" and resolved["source"]["kind"] == "local"
        assert Path(resolved["source"]["path"]).resolve() == sdk and mods["moonbitlang/async"]["version"] == "0.22.1"
        exe = ws / "_build/native/debug/build/demo/saved-inventory/cmd/main/main.exe"

        def observe(labels):
            paths = [kit / "captures" / n for n in labels]
            lines = command([exe, *paths], app).splitlines()
            assert len(lines) == len(labels)
            return dict(zip(labels, map(json.loads, lines)))

        known = observe(["empty-slot", "original", "replacement"])
        missing = observe(["original-fru-unreadable", "replacement"])
        assert known["replacement"] == missing["replacement"]
        rows = {**known, **missing}
        check_observations(rows)
        with ZipFile(package) as archive:
            assert all((sdk / n).read_bytes() == archive.read(n) for n in archive.namelist())
        # This driver builds the packaged CLI with its in-memory transport in a new temporary tree.
        (sdk / ".mooncakes").symlink_to(ws / ".mooncakes", target_is_directory=True)
        cli = command([sys.executable, "examples/power_supply_replacement/replay.py"], sdk)
        assert cli.count("$ moonipmi ") == 8
        assert "All eight command results matched recorded ipmitool 1.8.19 output." in cli
        moon = command(["moon", "version"], app).splitlines()[0]
    report = {
        "platform": platform.platform(), "moon": moon, "sdk_version": resolved["version"],
        "sdk_commit": manifest["sdk_commit"], "sdk_zip_sha256": sha(package.read_bytes()),
        "source_zip_sha256": sha(source.read_bytes()), "source_members": manifest["source_file_count"],
        "sdk_members_matched_to_source": manifest["sdk_file_count"],
        "sdk_resolved_from_extracted_zip": True, "async_version": mods["moonbitlang/async"]["version"],
        "sel_fixture_commit": manifest["sel_fixture_commit"], "sel_fixture_sha256": manifest["sel_fixture_sha256"],
        "native_cli_comparisons_to_recorded_ipmitool": 8, "external_reader_processes": 2,
        "standalone_captures": 4, "identical_replacement_with_missing_earlier_inventory": True,
        "observations": rows,
    }
    (kit / f"{sys.platform}-results.json").write_text(json.dumps(report, indent=2) + "\n")
    (kit / f"{sys.platform}-cli.log").write_text(cli)
    print(f"{report['platform']} | SDK {resolved['version']} from ZIP | 8 CLI comparisons | 3 offline scenarios passed")


if __name__ == "__main__":
    main()
