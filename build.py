#!/usr/bin/env python3
"""Read-only OpenSSL 3 discovery for MoonBit's native build configuration.
No downloads, installation, environment dumps or machine-specific committed files.
"""
import json
import os
from pathlib import Path
import platform
import shlex
import shutil
import subprocess
import sys

OPENSSL_HELP = "macOS: openssl@3; Debian/Ubuntu: libssl-dev"


def read_metadata(command, env):
    try:
        return subprocess.check_output(
            command, env=env, text=True, stderr=subprocess.DEVNULL, timeout=15,
        ).strip()
    except (OSError, subprocess.SubprocessError):
        return ""


def find_openssl(env, system):
    pkg_config = shutil.which("pkg-config", path=env.get("PATH"))
    if pkg_config is None:
        raise SystemExit("moonipmi requires pkg-config and OpenSSL 3 development files")
    search = env.copy()

    def query(option):
        return read_metadata([pkg_config, option, "libcrypto"], search)

    version = query("--modversion")
    if not version.startswith("3.") and system == "Darwin":
        brew = shutil.which("brew", path=search.get("PATH"))
        if brew is not None:
            prefix = read_metadata([brew, "--prefix", "openssl@3"], search)
            if prefix:
                paths = [str(Path(prefix) / "lib/pkgconfig"), search.get("PKG_CONFIG_PATH", "")]
                search["PKG_CONFIG_PATH"] = os.pathsep.join(path for path in paths if path)
                version = query("--modversion")
    if not version.startswith("3."):
        raise SystemExit(f"moonipmi requires OpenSSL major version 3 ({OPENSSL_HELP})")
    include, library = query("--variable=includedir"), query("--variable=libdir")
    if not include or not (Path(include) / "openssl/evp.h").is_file():
        raise SystemExit(f"OpenSSL 3 development headers are missing ({OPENSSL_HELP})")
    if not library or not Path(library).is_dir():
        raise SystemExit(f"OpenSSL 3 library directory reported by pkg-config is missing ({OPENSSL_HELP})")
    return include, library


def main():
    json.load(sys.stdin)  # Consume Moon's build context; do not log environment values.
    env = os.environ.copy()
    include, library = find_openssl(env, platform.system())
    print(json.dumps({
        "vars": {
            "OPENSSL_CFLAGS": shlex.join(["-I" + include]),
            "IANA_CFLAGS": shlex.join([
                "-DMOONIPMI_IANADIR=" + json.dumps(env.get("IANADIR") or "/usr/local/share/misc", ensure_ascii=False),
                "-DMOONIPMI_IANAUSERDIR=" + json.dumps(env.get("IANAUSERDIR") or ".local/usr/share/misc", ensure_ascii=False),
            ]),
        },
        "link_configs": [{
            "package": "pangbit/moonipmi/native_crypto",
            "link_libs": ["crypto"],
            "link_search_paths": [library],
        }],
    }))


if __name__ == "__main__":
    main()
