"""Test the saved-inventory consumer's package membership boundary, offline."""

import importlib.util
from pathlib import Path
import tempfile
from zipfile import ZIP_DEFLATED, ZipFile


ROOT = Path(__file__).resolve().parents[1]
EXAMPLE = "examples/power_supply_replacement"


def main():
    spec = importlib.util.spec_from_file_location("saved_inventory", ROOT / EXAMPLE / "replay_saved_inventory.py")
    check = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(check)
    required = {
        "moon.mod", "moon.pkg", "build.py", "native_crypto/moon.pkg",
        "LICENSE", "NOTICE", "licenses/ipmitool-BSD.txt",
        f"{EXAMPLE}/snapshots.json", f"{EXAMPLE}/saved_inventory_sel.json",
        f"{EXAMPLE}/saved_inventory_reader.mbt.in", f"{EXAMPLE}/replay_saved_inventory.py",
    }
    with tempfile.TemporaryDirectory(prefix="moonipmi-member-check-") as work:
        directory = Path(work).resolve()
        check.ROOT = directory / "pretend-source"
        placeholders = {name: ("fixture bytes for " + name).encode() for name in required}
        prohibited = {
            "local-artifacts/fixture.txt": b"local placeholder",
            ".local-evidence/fixture.txt": b"local placeholder",
            f"{EXAMPLE}/reference.c": b"reference placeholder",
            "ipmitool": b"binary placeholder",
        }
        for name, content in (placeholders | prohibited).items():
            source = check.ROOT / name
            source.parent.mkdir(parents=True, exist_ok=True)
            source.write_bytes(content)

        def archive(name, contents):
            path = directory / (name + ".zip")
            with ZipFile(path, "w", compression=ZIP_DEFLATED) as writer:
                for member, content in sorted(contents.items()):
                    writer.writestr(member, content)
            return path

        matching = directory / "matching"
        check.unpack_matching_sdk(archive("valid", placeholders), matching)
        assert {str(file.relative_to(matching)): file.read_bytes()
                for file in matching.rglob("*") if file.is_file()} == placeholders
        bad = [
            ({k: v for k, v in placeholders.items() if k != absent}, f"missing required SDK members: {absent}")
            for absent in ("LICENSE", "NOTICE", "licenses/ipmitool-BSD.txt")
        ]
        bad += [(placeholders | {member: content}, f"Unexpected SDK member: {member}")
                for member, content in prohibited.items()]
        bad += [
            (placeholders | {"NOTICE": b"shorter"}, "SDK member differs from this checkout: NOTICE"),
            (placeholders | {"NOTICE": b"!" * len(placeholders["NOTICE"])}, "SDK member differs from this checkout: NOTICE"),
        ]
        for number, (contents, expected) in enumerate(bad):
            try:
                check.unpack_matching_sdk(archive(f"invalid-{number}", contents), directory / f"result-{number}")
            except SystemExit as error:
                if expected not in str(error):
                    raise
            else:
                raise SystemExit(f"accepted bad package case {number}")
    print(f"Passed {1 + len(bad)} offline package membership cases; only synthetic placeholder files were used.")


if __name__ == "__main__":
    main()
