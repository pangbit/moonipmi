"""Import a freshly packaged SDK into a separate native app and decode a synthetic FRU."""

import argparse
import json
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
from zipfile import ZipFile


ROOT = Path(__file__).resolve().parents[1]
EXAMPLE = Path("examples/power_supply_replacement")


def unpack_sdk(archive, sdk):
    with ZipFile(archive) as package:
        names = set(package.namelist())
        if {str(EXAMPLE / "reference.c"), str(EXAMPLE / "reference.py")} & names:
            raise SystemExit("the package contains the checkout-only reference adapter")
        if any(Path(name).name in {"ipmitool", "ipmievd", "libipmitool.a"} for name in names):
            raise SystemExit("the package contains a reference binary")
        if not {"LICENSE", "NOTICE", "licenses/ipmitool-BSD.txt"} <= names:
            raise SystemExit("the package is missing a license or notice")
        for name in names:
            path = Path(name)
            if path.is_absolute() or ".." in path.parts or ".git" in path.parts:
                raise SystemExit("unexpected path in the package")
        package.extractall(sdk)


def verify_consumer(archive, workspace):
    sdk = workspace / "sdk"
    app = workspace / "consumer"
    cmd = app / "cmd/main"
    cmd.mkdir(parents=True)
    unpack_sdk(archive, sdk)
    # Mirror the checkout's resolved dependencies. The SDK comes from the ZIP.
    shutil.copytree(ROOT / ".mooncakes", workspace / ".mooncakes")
    (workspace / "moon.work").write_text('members = ["./consumer", "./sdk"]\n')
    version = re.search(r'^version\s*=\s*"([^"]+)"', (sdk / "moon.mod").read_text(), re.M)
    if not version:
        raise SystemExit("the packaged moon.mod has no version")
    (app / "moon.mod").write_text(
        'name = "demo/inventory-consumer"\nversion = "0.1.0"\n'
        f'import {{ "pangbit/moonipmi@{version[1]}" }}\n'
    )
    (cmd / "moon.pkg").write_text(
        'import { "pangbit/moonipmi" @ipmi }\npkgtype(kind: "executable")\n'
        'options(supported_targets: "native")\n'
    )
    fixture = json.loads((sdk / EXAMPLE / "snapshots.json").read_text())
    raw = bytes.fromhex(fixture["snapshots"]["replacement"]["fru_image"])
    literal = "".join(f"\\x{byte:02x}" for byte in raw)
    (cmd / "main.mbt").write_text(
        'fn main raise {\n'
        f'  let product = @ipmi.decode_fru_inventory(b"{literal}").product.unwrap()\n'
        '  println(product.fields[4].text.unwrap())\n'
        '  println(product.fields[5].text.unwrap())\n}\n'
    )
    result = subprocess.check_output(
        ["moon", "run", "cmd/main", "--target", "native", "--deny-warn", "--frozen"],
        cwd=app, text=True,
    )
    if result.splitlines() != ["SN-020", "AT-NEW"]:
        raise SystemExit("the external app did not read the replacement serial and asset tag")
    tree = json.loads(subprocess.check_output(["moon", "tree", "--json"], cwd=app, text=True))
    module = next(item for item in tree["modules"] if item["name"] == "pangbit/moonipmi")
    if module["source"]["kind"] != "local" or Path(module["source"]["path"]).resolve() != sdk:
        raise SystemExit("the external app did not resolve the unpacked SDK")
    print("External native app decoded the replacement serial and asset tag from the packaged SDK.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="moonipmi-consumer-") as tmp:
        workspace = Path(tmp).resolve()
        if workspace.is_relative_to(ROOT):
            raise SystemExit("choose a temporary directory outside the checkout")
        verify_consumer(args.archive, workspace)


if __name__ == "__main__":
    main()
