"""Run the documented native quickstart and a synthetic FRU from the SDK ZIP."""

import argparse
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile


ROOT = Path(__file__).resolve().parents[1]
EXAMPLE = Path("examples/power_supply_replacement")
sys.path.insert(0, str(ROOT / EXAMPLE))
from replay_saved_inventory import copy_declared_async, sdk_declared_versions, unpack_matching_sdk


def first_code_block(document, language):
    _, begin, rest = document.partition(f"```{language}\n")
    code, end, _ = rest.partition("```")
    if not begin or not end:
        raise SystemExit(f"the packaged quickstart is missing its {language} example")
    return code


def consumer_environment():
    allow = ("PATH", "HOME", "TMPDIR", "MOON_HOME", "PKG_CONFIG_PATH", "PKG_CONFIG_LIBDIR")
    env = {key: os.environ[key] for key in allow if key in os.environ}
    env.update(LC_ALL="C", TZ="UTC", RUST_LOG="error", HOMEBREW_NO_AUTO_UPDATE="1")
    return env


def verify_consumer(archive, workspace):
    sdk = workspace / "moonipmi-local"
    app = workspace / "moonipmi-offline"
    env = consumer_environment()
    unpack_matching_sdk(archive, sdk)
    for member in ("docs/QUICKSTART.md", "examples/offline/main.mbt", "examples/offline/moon.pkg", "cmd/moonipmi/moon.pkg"):
        if not (sdk / member).is_file():
            raise SystemExit(f"the packaged quickstart is missing {member}")
    version, async_version = sdk_declared_versions(sdk)
    copy_declared_async(ROOT / ".mooncakes", workspace, async_version)
    subprocess.run(["moon", "new", app.name, "--user", "demo"], cwd=workspace, env=env,
                   stdout=subprocess.DEVNULL, timeout=30, check=True)
    subprocess.run(["moon", "work", "init", app.name, sdk.name], cwd=workspace, env=env,
                   stdout=subprocess.DEVNULL, timeout=30, check=True)
    cmd = app / "cmd/main"
    module = app / "moon.mod"
    module.write_text(module.read_text() + f'\nimport {{ "pangbit/moonipmi@{version}" }}\n')
    instructions = (sdk / "docs/QUICKSTART.md").read_text()
    (cmd / "moon.pkg").write_text(first_code_block(instructions, "text"))
    example = first_code_block(instructions, "moonbit")
    if example.count("fn main raise {") != 1:
        raise SystemExit("the documented quickstart needs a single fn main raise entry point")
    example = example.replace("fn main raise {", "fn quickstart() -> Unit raise {", 1)
    fixture = json.loads((sdk / EXAMPLE / "snapshots.json").read_text())
    raw = bytes.fromhex(fixture["snapshots"]["replacement"]["fru_image"])
    literal = "".join(f"\\x{byte:02x}" for byte in raw)
    (cmd / "main.mbt").write_text(
        example + '\n///|\nfn main raise {\n  quickstart()\n'
        f'  let product = @ipmi.decode_fru_inventory(b"{literal}").product.unwrap()\n'
        '  println(product.fields[4].text.unwrap())\n'
        '  println(product.fields[5].text.unwrap())\n}\n'
    )
    result = subprocess.check_output(
        ["moon", "run", "cmd/main", "--target", "native", "--deny-warn", "--frozen"],
        cwd=app, env=env, text=True, timeout=150,
    )
    lines = result.splitlines()
    if (len(lines) != 6 or lines[0] != "Offline Get Device ID request (no network I/O):" or
            lines[2:4] != ["RMCP+ Open Session payload bytes: 32",
                           "Cipher suite 17, User privilege. No session has been authenticated."] or
            lines[4:] != ["SN-020", "AT-NEW"]):
        raise SystemExit("the external app did not produce the documented request and synthetic FRU outcomes")
    tree = json.loads(subprocess.check_output(["moon", "tree", "--json"], cwd=app, env=env, text=True, timeout=30))
    module = next(item for item in tree["modules"] if item["name"] == "pangbit/moonipmi")
    if module["source"]["kind"] != "local" or Path(module["source"]["path"]).resolve() != sdk:
        raise SystemExit("the external app did not resolve the unpacked SDK")
    print(f"External native app ran the packaged quickstart with only moonbitlang/async {async_version} preinstalled.")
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
